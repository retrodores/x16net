#!/usr/bin/env python3
"""Compare the three compiled diagnostic builds through all four guest routes."""
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
import struct
import subprocess
import tempfile
import threading
import time

from run_gopher_diag import ROOT, answer_resume, mtool, prepare_disk, records, screen, start, wait_for_screen
from gopher_diag_fixture import COMPARE, Handler, NO_DOT, PAYLOAD, SHORT, Server, digest
from gopher_diag_decode import COMPARE_ROUTES

ROUTES = (
    ("", "-serialcard", "", "", "TEXELEC NATIVE"),
    ("calypso/", "-calypsocard", "", "c", "CALYPSO NATIVE"),
    ("sockets/", "-serialcard", "T", "t", "TEXELEC SOCKETS"),
    ("sockets/", "-calypsocard", "C", "s", "CALYPSO SOCKETS"),
)
SHARED_DIAG = {18, 19, 20, 21, 24, 25, 26, 28, 57}


def run(work, program, flag, marker, resume=False):
    timing = program.endswith("gtiming.prg")
    guest = start(work, serialcard=False, program=program, interactive=timing, card_flag=flag)
    try:
        if timing:
            wait_for_screen(work, "Fixture IP address or hostname")
            windows = subprocess.check_output(
                ["xdotool", "search", "--sync", "--onlyvisible", "--pid", str(guest.pid)],
                text=True, timeout=6)
            subprocess.run(["xdotool", "windowfocus", "--sync", windows.split()[0], "key", "Return"], check=True)
            wait_for_screen(work, "Fixture TCP port")
            subprocess.run(["xdotool", "key", "Return"], check=True)
        if resume:
            answer_resume(work, guest)
        deadline = time.monotonic() + 180
        while marker not in screen(work):
            assert time.monotonic() < deadline and guest.poll() is None, screen(work)[-3500:]
            time.sleep(.025)
    finally:
        guest.kill()
        guest.wait(timeout=5)


def verify(route, endpoint, suite):
    directory, flag, card, prefix, label = route
    with tempfile.TemporaryDirectory(prefix="gopher-parity-") as folder:
        work = Path(folder)
        config = ("!" if suite == "gdiag" else "@") + endpoint
        fat = prepare_disk(work, config)
        if card:
            (work / "CARD.CFG").write_text(card + "\n")
            mtool("mcopy", "-i", fat, str(work / "CARD.CFG"), str(ROOT / "build/sockets.bin"), "::")
        if flag == "-calypsocard":
            mtool("mcopy", "-i", fat, str(ROOT / "third_party/calypso/NET.BIN"), "::")
        binary = directory + ("gopher_diag" if not prefix and suite == "gdiag" else suite) + ".prg"
        journal = prefix + {"gdiag": "gdiag", "gcompare": "compare", "gtiming": "timing"}[suite] + ".log"
        marker = "Return " + journal.upper()
        if suite == "gtiming" and card == "C":
            run(work, binary, flag, "Pass 2/12")
            prior = mtool("mtype", "-i", fat, "::" + journal)
            assert any(entry[1:] == (45, 2) for entry, _ in records(prior))
            run(work, binary, flag, marker, resume=True)
        else:
            prior = b""
            run(work, binary, flag, marker)
        data = mtool("mtype", "-i", fat, "::" + journal)
        assert data.startswith(prior)
        parsed = list(records(data))
        assert label in screen(work)
        if prefix:
            assert any(entry[2] == 11 and frame[7:30].rstrip(b"\0") == label.encode()
                       for entry, frame in parsed), parsed[:3]
        finished = [(case, frame) for (_, case, phase), frame in parsed if phase == 2]
        if suite == "gtiming":
            cases = set(range(45, 57))
        elif suite == "gcompare":
            cases = set(range(36, 40))
        else:
            cases = SHARED_DIAG
        shared = [(case, frame) for case, frame in finished if case in cases]
        assert {case for case, _ in shared} == cases and len(shared) == len(cases), finished
        if prefix or suite == "gtiming":
            assert len(finished) == len(cases)
        for case, frame in shared:
            expected = PAYLOAD
            if suite == "gcompare":
                expected = COMPARE[COMPARE_ROUTES[case - 36]]
            elif case == 26:
                expected = NO_DOT
            elif case == 28:
                expected = SHORT
            assert frame[7] == 0 and frame[8] == 0, (case, frame.hex())
            assert struct.unpack_from("<HH", frame, 14) == (len(expected), digest(expected)), (case, frame.hex())
            if suite == "gtiming":
                assert frame[9] == 6 and frame[13] == 1, (case, frame.hex())
            if prefix:
                assert frame[11:13] == bytes(2) and frame[18:20] == b"\xff\xff"
        print(f"ok - {label} {suite.upper()} {len(shared)}/{len(cases)} shared transfers", flush=True)


def main():
    with Server(("127.0.0.1", 0), Handler) as fixture:
        thread = threading.Thread(target=fixture.serve_forever, daemon=True)
        thread.start()
        endpoint = f"127.0.0.1:{fixture.server_address[1]}"
        try:
            with ThreadPoolExecutor(max_workers=4) as pool:
                runs = [pool.submit(verify, route, endpoint, suite)
                        for suite in ("gcompare", "gdiag") for route in ROUTES]
                for route in ROUTES:
                    verify(route, endpoint, "gtiming")
                for run_result in runs:
                    run_result.result()
        finally:
            fixture.shutdown()
            thread.join(3)


if __name__ == "__main__":
    main()
