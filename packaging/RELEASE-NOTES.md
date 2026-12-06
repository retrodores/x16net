x16net 0.2.0 brings the same Gopher browser and Diagnostics UI to native
TexElec, native Calypso, and portable sockets on the Commander X16.

**Download `x16net-gopher-0.2.0.zip`** and read `START-HERE.md`.

- The ZIP root contains native TexElec Gopher, GDIAG, GCOMPARE, GTIMING,
  `x16net.bin`, and its Prog8 binding.
- `CALYPSO/` contains native Calypso Gopher, stock Calypso release-9
  `NET.BIN`, Andrew Gillham’s `libnet.p8` and loader, and the corresponding
  driver source archive and licenses.
- `SOCKETS/` contains portable Gopher and SPROBE, `sockets.bin`,
  its Prog8 and assembly bindings, and both card drivers. The same PRG
  runs on either card. Select the backend in `CARD.CFG` or at startup.
- All three builds share navigation, incomplete-response recovery, retry,
  and **D** for Diagnostics and report saving. The kit includes their
  buildable sources, the fixture manifest, Perl and Python fixture
  servers, and the log decoder.

The standard x16net ZIP and tar.gz include the two libraries. Individual
binary and binding downloads are also available. Verify downloads with
`SHA256SUMS`. The x16net library keeps its existing ABI. The portable
single-stream TCP interface has its own ABI documented in `docs/SOCKETS.md`.

Emulator coverage includes both cards and the portable selection matrix on
R49 overlay 0.3.0. Physical-card validation for the new routes is pending.
The separate Windows launcher draft has an open intermittent portable-probe
failure on a delayed response.

- [x16net wiki and diagnostic source map](https://github.com/retrodores/x16net/wiki/Gopher-and-Diagnostics)
- [X16 For All Time](https://github.com/retrodores/x16-for-all-time) maintains the launcher, bundled kits, and native TPROBE and CPROBE.
- [Serial/Network emulator overlay 0.3.0](https://github.com/oodler577/x16-emulator/releases/tag/serial-network-v0.3.0) adds the emulated network cards to [X16Emu](https://github.com/X16Community/x16-emulator).
- [Andrew Gillham’s X16 Gopher](https://github.com/gillham/X16/tree/5c159183c57444e2a54ebb270f2736937133dd45/gopher) supplies the vendored Prog8 bindings and loader.
- [Calypso firmware release 9](https://codeberg.org/smrobtzz/x16-esp-fw/src/tag/9) supplies the stock driver.

Credit to David Murray’s ROMTERM and
[TexElec’s Commander X16 Serial & ESP32 Network Card](https://texelec.com/product/commander-x16-serial-network-card/).
