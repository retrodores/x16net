x16net 0.1.4 and X16 Gopher for the Commander X16 Serial & ESP32 Network Card.

- The library rechecks the receive FIFO before reporting carrier loss, allows
  time for the modem to observe DTR, and drains queued input during bounded
  disconnect. The public jump-table ABI and generated bindings are unchanged.
- X16 Gopher keeps the previous page and selected link after an incomplete
  response, shows persistent magenta errors, and distinguishes preview limits
  from interrupted transfers. Press **D** for details, retry, or a report in
  `GOPHER.LOG`.
- Download **x16net-gopher-0.1.4.zip** for GOPHER, GDIAG, GCOMPARE and GTIMING,
  their buildable Prog8 sources, matching `x16net.bin`, the versioned fixture,
  Perl and Python servers, and the log decoder. Start with `START-HERE.md`.
- The standard library ZIP and tar.gz and individual binary and binding
  downloads remain available. Verify files with `SHA256SUMS`.

See the [Gopher and diagnostics wiki](https://github.com/retrodores/x16net/wiki/Gopher-and-Diagnostics).
The original hardware work used a TexElec card with ZiModem 4.0.2 at 8 MHz.
The refreshed Diagnostics interface has been tested in the emulator and still
awaits its physical 8 MHz check.

Credit to David Murray’s ROMTERM and
[TexElec’s Commander X16 Serial & ESP32 Network Card](https://texelec.com/product/commander-x16-serial-network-card/).
