# Changelog

## Unreleased

* Build GTIMING, GCOMPARE and GDIAG for native TexElec, native Calypso
  and portable sockets. Run the same shared cases through all four routes.
* Keep separate journals for the alternate routes and show shared and
  ZiModem pass counts. Record a full fixture transfer after the short cases.
* Package the new PRGs with the existing fixture v1 and add an emulator
  matrix covering byte counts, checksums and interrupted-run recovery.

## 0.2.0

* Build the same Gopher browser for native TexElec, native Calypso, and
  portable sockets. Each uses the shared navigation, retry and Diagnostics UI.
* Add the single-stream `sockets.bin` ABI, Prog8 and assembly bindings, and
  SPROBE for explicit TexElec and Calypso backend checks.
* Include stock Calypso release-9 NET.BIN and its corresponding source, plus
  the pinned Gillham Prog8 bindings, loader and license.
* Package all three Gopher builds, the four x16net diagnostics, their source,
  and the shared fixture in the standalone Gopher ZIP.

## 0.1.4

* Recheck the UART receive FIFO before reporting carrier loss. Allow DTR time to
  reach the modem at 8 MHz and drain queued bytes during bounded disconnect.
* Keep a previous page visible and selected after an incomplete response. Show
  persistent magenta errors and distinguish a partial response from a preview limit.
* Add a keyboard-driven Diagnostics screen with the attempted and displayed
  selectors, retry controls and reports appended to `GOPHER.LOG`.
* Ship GDIAG, GCOMPARE and GTIMING with their Prog8 sources, fixture manifest,
  Perl and Python fixture servers, and journal decoder.
* Keep the jump-table ABI and generated Prog8 and assembly bindings compatible.

* Use all 80 columns and 56 content rows in the X16 Gopher demo.
* Scroll character and color bytes through VERA and update selection colors
  without clearing or repainting unchanged content.
* Keep the page visible during loading, search and filename prompts.
* Validate host:port input and explain invalid-address errors clearly.
* Test viewport bounds, both scroll directions, full-width wrapping, prompts
  and no-op redraw behavior in the emulator.

## 0.1.3 — experimental

* Write Gopher integration logs as UTF-8 on Windows, including ROM control bytes.
* Gopher PRG, library binary and ABI are unchanged from 0.1.2.

## 0.1.2 — experimental

* Add the Prog8 Gopher demo: menus, wrapped text, search, eight-location Back
  history and streamed binary downloads with overwrite protection.
* Test the shared protocol module through the full emulator on Linux/Windows,
  including fragmentation, dot-stuffing, malformed menus and size limits.
* Include x16net-gopher.prg with release packages and as a standalone asset.
* Library binary, pure bindings and ABI remain unchanged.
* Preserve credit to David Murray's ROMTERM and TexElec's serial/network card.

## 0.1.1 — experimental

* Write emulator test logs as UTF-8 on Windows; retain exact raw-byte decoding.
* Release packages are gated by native Windows and Linux integration tests.
* Library binary and ABI are unchanged.


## 0.1.0 — experimental

* Full-emulator TCP integration through compiled pure Prog8 bindings and the
  standalone binary, with normal and fragmented replies on Linux and Windows.
* Explicit acknowledgment of David Murray's ROMTERM and TexElec's Commander X16
  Serial & ESP32 Network Card, with a direct link to the card page.
* Binary ABI and payload code remain unchanged.
* Tag-driven releases provide ZIP/tar.gz packages, standalone assets and checksums
  after all model, binding and native networking checks pass.

* Standalone 65C02 binary at $8000 with twelve versioned jump-table entries.
* UART setup, byte/block serial I/O, status, bounded modem preparation,
  quiet raw TCP dialing and DTR disconnect.
* Pure Prog8 extsub bindings and assembly constants generated from one ABI list.
* Caller-buffer validation, partial counts, no zero-page/display/IRQ ownership.
* Machine-code TAP suite, randomized boundary cases, mutation checks, compiled
  examples, stock-emulator ABI smoke test and GitHub Actions.
* Real-card verification remains pending. No TLS or protocol parsers included.
