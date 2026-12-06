# Third-party Calypso components

- `calypso/NET.BIN` is the stock driver from [x16-esp-fw release 9](https://codeberg.org/smrobtzz/x16-esp-fw/src/tag/9). The accompanying `net-bin-source.tar.gz` contains the corresponding source, build recipe and GPL-3.0-only license. Run `make build/net.bin` in its `x16/` directory with 64tass. Driver SHA-256 is `d72b018201759aa1d772cffaff483883e5cf885f6b93aa6274b62dfc6268b1bb`.
- `gillham/libnet.p8` and its loader dependency `lib.p8` are unchanged from [Andrew Gillham's X16 Gopher at 5c159183](https://github.com/gillham/X16/tree/5c159183c57444e2a54ebb270f2736937133dd45/gopher/src). They are covered by the adjacent BSD-2-Clause license.
