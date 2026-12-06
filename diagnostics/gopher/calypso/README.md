# Gillham’s original Calypso Gopher reference

Andrew Gillham's BSD-2-Clause browser is pinned at
[5c159183](https://github.com/gillham/X16/tree/5c159183c57444e2a54ebb270f2736937133dd45/gopher).
Use its original binary for the native port-70 control. The historical launcher reference build
adds TCP port and starting-selector prompts and compiles with Prog8 14.0-BETA3.

From the Gillham checkout at the pinned revision, apply
`gillham-endpoint.patch` with `git apply --unidiff-zero`, then run `make -C gopher`.
Distribute `gopher/build/main.prg` as `GOPHER.PRG` with the adjacent
`GILLHAM-LICENSE`. Start it with the stock Calypso `NET.BIN` release 9.
That separate GPL-3.0-only driver ships with its corresponding source archive
in the launcher Calypso kit.

Enter the fixture host, port, and `/lab`. The reference test opens the menu
and follows a link. This browser has its own navigation and diagnostics UI.

The shared x16net Gopher browser has its own direct Calypso build. Run
`make calypso-gopher` from x16net and use the resulting
`build/gopher_calypso.prg` alongside the vendored release-9 `NET.BIN`.
This build calls Gillham's `libnet.p8` extsubs and uses the same screen,
navigation, and Diagnostics menu as the TexElec and portable builds.
The stock driver owns the SPI handshakes, which can wait if the firmware
stops responding.
