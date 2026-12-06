# X16 Gopher hardware follow-up

This kit contains the updated browser, the matching x16net library, a restartable timing diagnostic, and the Perl fixture server. Keep the server script with its matching `fixture.json`. If using the launcher server, select the fixture version bundled with these PRGs. Use the 8 MHz X16 with the TexElec serial card and ZiModem already connected to Wi-Fi.

## Choose a browser

Each folder has its own `GOPHER.PRG`. Run it from that folder so it can find
its driver. Use R49 Serial/Network overlay 0.3.0 for Calypso emulation.

| Folder | Browser | Runtime files |
| --- | --- | --- |
| ZIP root | Native TexElec | `x16net.bin` |
| `CALYPSO/` | Native Calypso | `NET.BIN` |
| `SOCKETS/` | Portable | `sockets.bin` and the selected backend driver |

For portable runs, put ASCII `T` or `C` in `CARD.CFG` or choose the card at
startup. Write `@host:port` to `FIXTURE.CFG` in `SOCKETS/` to run
`SPROBE.PRG`. It checks the fixture, reconnect and delayed replies. The
diagnostics GDIAG, GCOMPARE and GTIMING in the ZIP root use native TexElec.
The separate TPROBE and CPROBE are maintained in
[X16 For All Time](https://github.com/retrodores/x16-for-all-time).

## Start the fixture on Windows

Extract the ZIP to a new folder and open CMD there. Run one of these commands and leave CMD open.

| Test | CMD command |
|---|---|
| Emulator on the same PC | `perl gopher_diag_fixture.pl --bind 127.0.0.1 --port 0` |
| Physical X16 over the LAN | `perl gopher_diag_fixture.pl --bind 192.168.0.238 --port 0` |

For a physical X16, replace the example address with the IPv4 address of the PC's active Ethernet or Wi-Fi adapter. Windows picks an available port. Keep the IP and port printed by Perl.

Keep `GOPHER.PRG`, `GTIMING.PRG` and `x16net.bin` together. Copy them into a fresh directory on the physical X16's SD card, or leave them in the extracted folder for the emulator. In X16 For All Time, use **Run once…** on each extracted PRG. Choose R49 with the Serial/Network overlay, turn on **Enable serial card**, and leave the SD image unset to keep the logs beside the PRGs.

## Run the timing passes

Launch `GTIMING.PRG`. On a physical X16, use these commands from the SD directory.

```basic
LOAD"GTIMING.PRG",8
RUN
```

Enter the IP address and the port at the separate prompts. If `FIXTURE.CFG` is present, the prompts show its address and port as defaults. Press Enter to accept each displayed default, or type a new value. Esc cancels setup.

The twelve passes use the same 4,867-byte page with checksum 33,302. Each timing runs three times.

| Selector | Gap after first 185 bytes | Wait before server disconnect |
|---|---:|---:|
| `/timing-fast` | 0 ms | 0 ms |
| `/timing-close` | 0 ms | 750 ms |
| `/timing-gap` | 750 ms | 0 ms |
| `/timing-gap-close` | 750 ms | 750 ms |

The diagnostic waits for the server to close and saves the outcome of each pass to `TIMING.LOG`. If it freezes or you press Esc, relaunch in the same directory to resume. The journal skips a pass after two interruptions.

If a journal already exists, the program shows its progress and asks if you
want to overwrite it. Press **Y** to start fresh, or **N** / **Enter** to
resume. A completed run exits if you decline. The program checks the fixture
before changing the existing journal. A browser session appends when you
decline to overwrite.

The kit also includes `GCOMPARE.PRG` and `GDIAG.PRG`. GCOMPARE accepts an
`@host:port` line in `FIXTURE.CFG` or prompts for the address and port. GDIAG can
run its public tests without a local fixture.

## Try the browser

```basic
LOAD"GOPHER.PRG",8
RUN
```

1. At the IP address or hostname prompt, enter the fixture IP. Enter the printed port at the TCP port prompt. At the selector prompt, type `/lab`.
2. Press Enter on **Replay the short response**. The server sends exactly 4,476 bytes. Check for a magenta incomplete-response message and confirm the same link is still selected.
3. Press **D**. Use the arrow keys and Enter to open **Technical details** and **Save report to GOPHER.LOG**. The attempted selector should be `/cut` and the displayed page should be `/lab`. Press Esc to return to the same selected link or use **Retry request** from the menu.
4. Press Down and Enter on **Open the full response**. If it loads, press **B** to return to the two-link menu. The real hardware may still truncate the fast response. If this happens, the browser should stay on the menu and respond to keys.
5. Press **G** to try your usual Floodgap weather and SDF recent-pages links. Enter the hostname, then the port and selector. Press Enter at the port prompt to use the displayed default. Enter at the selector prompt opens the root menu.

Return `TIMING.LOG` and `GOPHER.LOG`. If anything freezes, include the last message you saw on the X16 and any selector lines still visible in CMD.

## Build the kit from source

The `source/` directory contains the browser, all three diagnostics, the
Prog8 modules and bindings, and the assembly source for `x16net.bin`.
With Prog8 14.0-BETA3, 64tass, Make and Python 3 installed, run
`make gopher-kit` from `source/`. The four compiled programs, library binary
and rebuilt kit are written to `source/build/`. The two additional Gopher
builds and SPROBE are also compiled by that target. The source tree's README
describes the optional emulator and machine-code tests.
