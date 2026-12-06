#!/usr/bin/env python3
"""Read the checksummed 32-byte GDIAG.LOG frames."""
import argparse
from pathlib import Path
import struct
from gopher_diag_fixture import COMPARE, NO_DOT, PAYLOAD, SHORT, digest

TARGETS = [
    "Floodgap root", "Floodgap Groundhog", "Floodgap recently verified",
    "SDF Phlogosphere", "jemarch", "keydelk", "divarin1", "nm03", "plyr0", "sharkess",
    "aussies.space", "magical.fish", "hp84.com", "hngopher.com", "gopher.simple-cc.org",
    "gopher.unixwire.com", "invalid hostname", "SDF root", "minimal /fast", "minimal /slow",
    "browser /fast", "browser /slow", "packet /fast", "packet /slow",
    "stream /fast repeat", "stream /slow repeat", "stream /nodot", "packet /nodot",
    "stream /short", "packet /short", "packet /fast repeat", "packet /slow repeat",
    "packet Floodgap Groundhog", "packet jemarch", "packet keydelk", "packet divarin1",
    "raw /menu", "raw /next", "raw /gap", "raw /after-gap",
    "AT&G cached /menu", "AT&G cached /next", "AT&G cached /gap", "AT&G cached /after-gap",
    "AT&G uncached /gap",
    "raw /timing-fast",
    "raw /timing-close",
    "raw /timing-gap",
    "raw /timing-gap-close",
    "raw /timing-gap",
    "raw /timing-gap-close",
    "raw /timing-fast",
    "raw /timing-close",
    "raw /timing-gap-close",
    "raw /timing-gap",
    "raw /timing-close",
    "raw /timing-fast",
    "browser /fast (reconnect after fixture tests)",
]
COMPARE_ROUTES = (b"/menu", b"/next", b"/gap", b"/after-gap") * 2 + (b"/gap",)
ATGET_RESULTS = {
    81: "S45-setup", 82: "request", 83: "header", 84: "zero-announced",
    85: "incomplete-or-no-OK", 86: "sum8-mismatch",
}
PHASES = ["unknown", "started", "finished", "interrupted", "skipped", "cancelled", "blocked"]
SETUP_STAGES = {1: "ATX1S40=16S45=0", 2: "AT&D", 3: "AT&M", 4: "ATF3", 5: "first-XON-poll"}
FIELDS = ("prepare", "result", "receive", "hangup", "lsr", "msr", "dot", "bytes", "digest",
          "first_low_dcd", "bytes_after_low_dcd", "last_byte", "elapsed", "rows", "setup_stage", "line_error")


def checksum(data):
    a = b = 0
    for byte in data:
        a = (a + byte) & 255
        b = (b + a) & 255
    return bytes((a, b))


def records(data):
    offset = 0
    while offset + 32 <= len(data):
        frame = data[offset:offset + 32]
        if frame.startswith(b"GD1") and checksum(frame[:30]) == frame[30:]:
            yield struct.unpack("<HBB", frame[3:7]), frame
            offset += 32
        else:
            offset += 1


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("journal", type=Path)
    data = parser.parse_args().journal.read_bytes()
    count = 0
    for (serial, case, phase), frame in records(data):
        if phase in (9, 10, 11):
            count += 1
            value = frame[7:30].split(b"\x00", 1)[0].decode("ascii", errors="replace")
            label = {9: "fixture", 10: f"endpoint part {case + 1}", 11: "transport"}[phase]
            print(f"{serial:03}  {label}: {value}")
            continue
        if phase == 7:
            count += 1
            value = frame[7:30].split(b"\x00", 1)[0].decode("ascii", errors="replace")
            print(f"{serial:03}  ATI{case} {value or '(unavailable)'}")
            continue
        if phase == 8 and 40 <= case < 45:
            count += 1
            value = frame[7:30].split(b"\x00", 1)[0].decode("ascii", errors="replace")
            print(f"{serial:03}  {case:02} {TARGETS[case]}  modem_reply={value!r}")
            continue
        if case >= len(TARGETS) or not 0 < phase < len(PHASES):
            continue
        count += 1
        print(f"{serial:03}  {case:02} {TARGETS[case]}  {PHASES[phase]}", end="")
        if phase in (2, 5, 6):
            values = struct.unpack_from("<7B7H2B", frame, 7)
            for name, value in zip(FIELDS, values):
                if name == "setup_stage":
                    if value:
                        print(f" setup_stage={SETUP_STAGES.get(value, value)}", end="")
                else:
                    print(f" {name}={value if value != 65535 else '-'}", end="")
            if phase == 2 and 18 <= case < 32 and values[0] == 0 and values[1] in (0, 69):
                expected = NO_DOT if 26 <= case <= 29 else PAYLOAD
                size, actual = values[7:9]
                if case in (28, 29) and (size, actual) == (len(SHORT), digest(SHORT)):
                    print(" fixture=short-as-designed", end="")
                elif (size, actual) == (len(expected), digest(expected)):
                    print(" fixture=exact", end="")
                elif size < len(expected):
                    print(" fixture=short", end="")
                else:
                    print(" fixture=mismatch", end="")
            if case >= 40 and values[1] in ATGET_RESULTS:
                print(f" atget={ATGET_RESULTS[values[1]]}", end="")
            if phase == 2 and case >= 36:
                expected = PAYLOAD if case >= 45 else COMPARE[COMPARE_ROUTES[case - 36]]
                size, actual = values[7:9]
                verdict = "exact" if (size, actual) == (len(expected), digest(expected)) else "mismatch"
                print(f" expected={len(expected)}/{digest(expected)} fixture={verdict}", end="")
        print()
    if len(data) != count * 32:
        print(f"Ignored {len(data) - count * 32} bytes outside valid frames.")


if __name__ == "__main__":
    main()
