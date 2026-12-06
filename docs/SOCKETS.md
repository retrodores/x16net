# Portable sockets ABI 1.0

`make portable-gopher` builds `build/sockets.bin`,
`build/gopher_portable.prg`, and `build/socket_probe.prg`. The two PRGs
use one TCP stream and the same binaries on both cards. Keep `sockets.bin`
beside both programs. Add the matching x16net library and stock Calypso
release-9 driver for the backends you want to run.

Write ASCII `T` or `C` as the first byte of `CARD.CFG` to select TexElec
or Calypso. With no recognized selection, the guest offers the keyboard
choices. Launch the probe with `FIXTURE.CFG` containing `@host:port`.
For the browser, enter the fixture host, port, and `/lab` at its prompts.
Use the browser's **D** menu to save a report. Both programs log the active
backend in `GOPHER.LOG`, so give each run its own folder.

## Memory and calling convention

All addresses are hexadecimal. Load the headerless library into writable
unbanked RAM at `$8800`. It uses the stock TexElec ABI at `$8000` or
the Calypso release-9 ABI at bank 4 `$A000`. Keep the linked program and all
caller buffers below `$8000`. Browser bank 2 stores the saved page and bank 3
stores history. Preserve these banks while running the browser. Library calls
are single-instance, non-reentrant, and for foreground use.

| Entry | Input | Result |
| --- | --- | --- |
| `$8800 INIT` | A selects 1 TexElec or 2 Calypso | Status |
| `$8803 SHUTDOWN` | None | Status |
| `$8806 CONNECT` | XY points to validated ASCII `host:port` and NUL | Status |
| `$8809 DISCONNECT` | None | Status |
| `$880C READ` | XY buffer, A length (0 means 256) | Status and XY bytes read |
| `$880F WRITE` | XY buffer, A length (0 means 256) | Status and XY bytes written |
| `$8812 BACKEND` | None | A is 0 inactive, 1 TexElec, or 2 Calypso |

X is the low byte and Y the high byte. Status is in A and carry is clear on
success. Codes 1–9 follow the x16net ABI. Observe the returned count even on
EOF or partial progress. At most 255 bytes move in one Calypso call. Advance
the pointer and retry only the remainder. The Calypso adapter saves the
caller’s RAM bank and the driver's zero-page workspace `$02..$1B` across
calls. The header at offset 21 is ASCII SOCK, major, minor, entry count,
and a little-endian binary length.

The wrapper checks for the Calypso firmware signature before initialization
and bounds the connection-state polling. The stock Calypso `NET.BIN` still
owns SPI command handshakes and can wait inside a command if firmware stops
responding. Use the matching firmware and driver for evaluation. Hardware
verification is separate from the emulator matrix.

## Emulator checks

Set `X16EMU` and `X16ROM` to the R49 serial/network overlay 0.3.0 and its ROM,
and `CALYPSO_DRIVER` to the pinned release-9 `NET.BIN`.
The probe checks two immediately closed 40-byte responses, then checks
`/timing-gap-close` with a pause between chunks and before close.
On Linux with dosfstools, mtools, Xvfb, and xdotool installed, run:

```sh
python3 t/run_socket_probe.py
TEST_CARD=T xvfb-run -a python3 t/run_gopher_recovery.py
TEST_CARD=C xvfb-run -a python3 t/run_gopher_recovery.py
```
