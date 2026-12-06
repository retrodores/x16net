x16net 0.2.1 ships the Gopher browser and the same shared diagnostics
for native TexElec, native Calypso, and portable sockets on either card.

**Download `x16net-gopher-0.2.1.zip`** and read `START-HERE.md`.
Each route includes `GOPHER.PRG`, `GTIMING.PRG`, `GCOMPARE.PRG` and
`GDIAG.PRG`, with companion drivers and Prog8 bindings. Use the ZIP root
for TexElec native, `CALYPSO/` for stock Calypso NET.BIN, or `SOCKETS/`
for either card using sockets.bin. The sockets folder also contains SPROBE.

- **GTIMING** runs the same twelve transfers through four timing conditions.
  Each expects 4,867 bytes and checksum 33,302.
- **GCOMPARE** runs four shared fixture cases. Native TexElec also runs five
  ZiModem AT&G cases and reports them separately.
- **GDIAG** runs nine shared fixture cases, including a deliberate short
  response and a subsequent full transfer. Native TexElec adds modem
  packet checks. The public Gopher test mode is also available.
- Each route uses its own resumable journal. The updated decoder reads
  older GD1 journals. The kit includes buildable sources and the version 1
  fixture with Perl and Python servers.

The Gopher browser includes menu, text, search and download support. Use
**D** to inspect a short response, retry, or save a diagnostic report.
The standard x16net ZIP and tar.gz contain the two libraries. Verify
downloads with `SHA256SUMS`.

The Linux R49 overlay 0.3.0 passed all 100 shared cases and a hard-stop
resume on Calypso sockets. Physical checks for the expanded diagnostics
and Windows launcher integration are pending.

- [x16net wiki and diagnostic source map](https://github.com/retrodores/x16net/wiki/Gopher-and-Diagnostics)
- [X16 For All Time](https://github.com/retrodores/x16-for-all-time) maintains the launcher, bundled kits, and native TPROBE and CPROBE.
- [Serial/Network emulator overlay 0.3.0](https://github.com/oodler577/x16-emulator/releases/tag/serial-network-v0.3.0) adds the emulated network cards to [X16Emu](https://github.com/X16Community/x16-emulator).
- [Andrew Gillham’s X16 Gopher](https://github.com/gillham/X16/tree/5c159183c57444e2a54ebb270f2736937133dd45/gopher) supplies the vendored Prog8 bindings and loader.
- [Calypso firmware release 9](https://codeberg.org/smrobtzz/x16-esp-fw/src/tag/9) supplies the stock driver.

Credit to David Murray’s ROMTERM and
[TexElec’s Commander X16 Serial & ESP32 Network Card](https://texelec.com/product/commander-x16-serial-network-card/).
