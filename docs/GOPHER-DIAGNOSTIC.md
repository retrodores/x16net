# X16 Gopher comparison on the TexElec serial card

Use this build on your 8 MHz Commander X16 with Wi-Fi already configured on the card. It uses the current 115,200 baud serial setting.

1. Extract the ZIP on a PC. Copy `GCOMPARE.PRG` and `x16net.bin` into a fresh directory on the X16 SD card.
2. On the Windows PC on the X16's network, open PowerShell in the extracted folder and run `perl .\gopher_diag_fixture.pl`. Strawberry Perl includes the modules it needs. Leave that window open. If Windows asks, allow Perl on your private network.
3. Copy the generated `FIXTURE.CFG` beside `GCOMPARE.PRG` on the SD card. If the server lists several addresses, use `ipconfig` to identify the PC's Wi-Fi or Ethernet IPv4 address on the X16's LAN. Save the matching line (including its leading `@`) as `FIXTURE.CFG` using ASCII or UTF-8 without a BOM. If a config file already exists, check its contents against the printed line.
4. In the X16 directory enter `LOAD"GCOMPARE.PRG",8`, then `RUN`. A fresh run starts at `Pass 1/9`, case 36, `/menu`. If the machine freezes, reset and relaunch from the same directory. The journal tracks interrupted passes and skips a pass after two interruptions. Esc stops at a safe point and leaves the current pass pending.
5. Return `COMPARE.LOG`. If a pass failed to reach the fixture, also include the fixture console output if handy. It prints the exact selector each time the fixture receives one. To read the journal on the PC, use `python gopher_diag_decode.py COMPARE.LOG`.

The diagnostic requests `/menu` and its linked selector `/next` in order, followed by `/gap` and `/after-gap`. It runs the same four selectors through raw TCP and through `AT&G` with `S45=0`. The two gap responses pause before the first bytes and between bursts. Each response closes immediately after the last byte. The ninth pass probes `S45=3` using `/gap`.

The run and pass bars update between operations. The result shows bytes received, the fixture reference and rolling checksum, elapsed time, and cleanup result. The journal also stores the modem's text reply for `AT&G` if one arrived. A staged reply includes the advertised length and the modem's 8-bit sum. The independent rolling checksum compares the body received on the X16 against the fixture. The `S45=3` result can report a zero announcement even when some body bytes arrived.

The raw passes use the browser receive and cleanup path. This diagnostic follows the known selectors from the fixture in order. If a pass fails, it still attempts the next pass so the journal shows whether a second request can start after the failure. The staged tests temporarily set `S45` and use ZiModem's own temporary cache. The card continues to use its installed firmware.

The comparison build requires a fixture configuration and writes to its own journal. A missing configuration or a missing `@` produces a setup message before any network activity.

## Earlier diagnostic modes (GDIAG.PRG)


Run on the 8 MHz Commander X16 with the TexElec serial card, Wi-Fi already configured, and a FAT32 SD card.

1. Extract `GDIAG.PRG` and `x16net.bin` into a fresh directory on the SD card. Keep both files together.
2. On a PC on the same network, run `python gopher_diag_fixture.py --bind 192.168.1.25` with the PC's LAN IPv4 address. Leave the console open. Allow the Python listener on your private network if Windows prompts.
3. Beside the PRG on the SD card, create `FIXTURE.CFG` containing that address and port on one line, for example `192.168.1.25:7070`. A leading `!` runs just the controlled comparisons. Leave it off to also visit the live Gopher servers.
4. In the X16 directory, enter `LOAD"GDIAG.PRG",8` and then `RUN`. If the machine freezes, reset and relaunch from the same directory. The journal tracks interrupted cases and skips a case after a second interruption.
5. Send back `GDIAG.LOG`. To read it on the PC, run `python gopher_diag_decode.py GDIAG.LOG`. Use a fresh directory or move the previous log aside before starting a new run.

## Reading the X16 display

The run bar gives the number of recorded or skipped passes out of the selected tests. A fixture-only run has 15 passes on native TexElec, a live-only run has 22, and a combined run has 37 on native TexElec. Relaunching in the same directory restores the count from `GDIAG.LOG`. A cancelled or blocked pass stays pending. Before stopping, the diagnostic reopens the journal and checks that it can read the final saved sequence number.

Each heading shows the pass number, journal case number, receive mode (browser, stream or packet), host and selector. The four marks show when the diagnostic begins modem preparation, starts the dial/receive operation, starts saving, and finishes recording. During an active transfer the display holds on the receive mark so drawing and SD writes do not interrupt UART servicing.

After each recorded attempt the screen shows received bytes, the rolling checksum, elapsed time in seconds, the result code and hangup code. Elapsed time covers modem preparation and the transfer including cleanup. It excludes the progress messages, post-shutdown wait and journal writes. If observed, a carrier drop is shown with its tick and the number of bytes read afterward. One tick is 1/60 second.

Completed fixture transfers also show a payload bar against the reference byte count. “Fixture exact” means both length and checksum matched. The intentional `/short` response contains 4,788 of the 4,864 reference bytes and has checksum 53,952. Its verdict is “Fixture short as designed” when both values match. Live servers have no reference length or checksum. A packet setup failure names the command or first XON poll on screen and in the decoded journal.

The fixture sends identical data with immediate and delayed close. The journal records stream, browser, and packet results, and reads the firmware version and build with ATI4 and ATI8. Packet mode requests at most 16 bytes per poll. The firmware's CRC-8 is checked before counting a packet, with one retransmission request on a mismatch. The modem's profile is used temporarily without writing it to flash. After packet cases, the program issues a hangup and restores the diagnostic's normal RTS/CTS and short modem responses.

The decoder validates the Gopher fixture's byte count and rolling checksum independently of whether the server sent a dot. The `/short` cases intentionally deliver a prefix of the known `/nodot` menu. Result 69 means the connection closed without a dot. Result 71 in a packet case means setup or the initial empty-packet probe failed. Results 72 and 73 identify connection and selector-send failures, respectively. Results 76 and 77 identify a bad or missing frame and a checksum/retransmission failure. Check the recorded hangup result independently of the transfer result.

The emulator can verify stream comparisons, journal resumption, and the fallback when packet mode is unavailable. The compiled packet receiver can be exercised with the scripted test peer. This build's behavior on the physical card remains to be measured.
