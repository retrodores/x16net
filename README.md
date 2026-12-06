# x16net

A small standalone networking library for the Commander X16 Serial & ESP32 Network
Card, with Prog8 bindings and a documented machine-code interface for other languages.

**Current release: 0.2.0.** The standalone Gopher kit includes native TexElec,
native Calypso, and portable sockets builds. The new builds have emulator
coverage. Physical-card confirmation of the new paths is pending.

**Try it in our extended emulator:** the
[oodler577/x16-emulator fork, `serial-network` branch](https://github.com/oodler577/x16-emulator/tree/serial-network)
adds serial-card emulation and a host network bridge on Windows and Linux.
Enable it with `-serialcard`; connectivity uses your computer's network and DNS,
so real Wi-Fi configuration is unnecessary. The fork's `master` tracks upstream;
use **`serial-network`** for these extensions.
[Download emulator builds](https://github.com/oodler577/x16-emulator/releases)
and see the [setup guide and supported features](https://github.com/oodler577/x16-emulator/blob/serial-network/SERIAL-NETWORK.md).
The emulator packages include `x16net.bin`, the Gopher PRG, and launchers.

The implementation is independent 65C02 assembly built with 64tass. The binary
provides a callable UART/network interface for programs written in any language.
Credit goes to **David Murray's ROMTERM**, whose UART behavior provided a valuable
reference, and to **TexElec** for the
[Commander X16 Serial & ESP32 Network Card](https://texelec.com/product/commander-x16-serial-network-card/)
and its hardware/programming documentation. ROMTERM is linked from that card page.
See [source acknowledgments](docs/SOURCES.md) for the full references.

## What is included

* Headerless `x16net.bin`, loaded into writable unbanked RAM at `$8000`.
* Twelve stable JMP entry points; ABI version/header and no zero-page allocation.
* Explicit UART selection, eight baud rates, 8N1, hardware FIFO and RTS/CTS.
* Nonblocking byte and caller-buffer reads/writes with partial-transfer counts.
* Zimodem preparation, one raw TCP stream, carrier status and DTR disconnect.
* Bounded command/connect/disconnect waits, binary byte preservation, and errors.
* Generated Prog8 and assembly bindings; HTTP request and ABI smoke examples.
* A [Gopher browser demo](docs/GOPHER.md): menus, text, search, Back history and
  binary downloads, using the pure Prog8 bindings. Releases include its PRG.
* TAP tests executing the shipping machine code, seeded boundary tests, mutation
  checks, reproducible binary checks, compiled Prog8 ABI smoke testing, and
  full-emulator TCP integration on Linux and Windows.

The [Gopher diagnostics](diagnostics/gopher/README.md) include a restartable
hardware timing test and a versioned fixture shared with the Windows launcher.
The standalone Gopher ZIP includes all three browser builds, shared x16net
diagnostics and their sources. The Calypso target uses stock NET.BIN with
[Gillham’s Prog8 bindings and upstream driver credits](third_party/README.md).
See [the portable sockets ABI](docs/SOCKETS.md) and the
[X16 For All Time launcher](https://github.com/retrodores/x16-for-all-time) for
the fixture and bundled runs. See the
[Gopher and diagnostics wiki](https://github.com/retrodores/x16net/wiki/Gopher-and-Diagnostics).

The Gopher parser lives in the demo application. No HTTP parser, TLS/HTTPS, UDP, concurrent sockets, IRQ driver,
Wi-Fi provisioning, or full serial-card emulator is bundled in this library.
TCP/IP and DNS are supplied by the ESP32's installed Zimodem firmware.

## Build and test

On Debian/Ubuntu install 64tass, Python 3 with venv, Make, and Java 21. Install
Prog8 14.0-BETA3 as `prog8c`, or use the pinned download helper:

```sh
python3 -m venv .venv
.venv/bin/pip install -r requirements-test.txt
sh tools/fetch-prog8.sh
make check PYTHON=.venv/bin/python PROG8C="$PWD/.tools/prog8c"
.venv/bin/python t/mutations.py
make package PYTHON=.venv/bin/python PROG8C="$PWD/.tools/prog8c"
```

The binary itself needs only `make build/x16net.bin`; Java/Prog8 are needed for
the examples, and Python/py65 for tests. CI does not contact public test servers.

## Using it

Download a tested package from [Releases](https://github.com/retrodores/x16net/releases).
The checked-in binary is also in [bin/](bin/); CI rebuilds it and verifies byte equality.
Copy it to the X16 disk as `x16net.bin`. Load the headerless file at `$8000`
(use Prog8 `diskio.load_raw`, or the equivalent loader in your language).
Reserve `$8000..$9eff` in the caller; Prog8 examples use `%memtop $8000`.
Import [prog8/x16net.p8](prog8/x16net.p8) through the compiler source path.

For a physical serial/network card:

1. Configure Wi-Fi beforehand using ROMTERM and `AT+CONFIG`.
2. Leave the modem in its normal ASCII AT command mode, at a known baud rate.
3. Initialize UART `$9fe0`, baud index 4 (115200), then call `prepare`.
4. Connect using a NUL-terminated ASCII endpoint such as `example.com:80`.
5. Read/write raw bytes; retry `ERR_AGAIN` in your event loop, preserving partial
   counts. Your application controls its transfer/idle deadline.
6. Disconnect explicitly when finished; this discards unread received data.

The library takes exclusive ownership of the selected UART and modem session.
`prepare` closes existing modem connections/listeners, changes volatile command
settings, and does not save them to flash. Baud changes must also match the ESP32;
initializing the UART does not change the modem's baud.

See [the ABI](docs/ABI.md), [Prog8 usage](docs/PROG8.md),
[testing](docs/TESTING.md), and [hardware validation](docs/HARDWARE_TESTING.md).

## Why quiet mode?

A terminal can display `NO CARRIER`; a binary download must not receive those bytes
as file contents. After a confirmed preparation exchange, dialing uses `ATQ1D`
and watches DCD rather than parsing a CONNECT line. Failed/unsupported dials return
TIMEOUT, not a fabricated detailed network error. The library does not search
payloads for modem strings: payload bytes `OK`, `NO CARRIER`, NUL and $ff are data.

Carrier detection and ESP32 queued-output timing still require real-card
validation. EOF currently means DCD is inactive and the UART FIFO is empty; it
cannot prove that an ESP32 firmware queue has drained. Protocol-level lengths and
checksums should be verified during hardware tests before relying on downloads.

## Follow-up

The extended emulator linked above provides serial-card emulation and a host
network bridge. [ROADMAP.md](docs/ROADMAP.md) tracks protocol helpers and further
work gated on physical-card results.

MIT licensed. This project is not an official TexElec or Commander X16 release.

## Publishing

VERSION sets the package version. Push a matching v* tag to build and test all
platforms, then publish the package, individual binary/bindings and checksums.
The publisher records its CI results and publication provenance in refs/notes/releases.
