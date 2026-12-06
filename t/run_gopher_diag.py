#!/usr/bin/env python3
"""Run the X16 journal and actual serial guest against a controlled peer."""
from io import BytesIO
import os
import re
from pathlib import Path
import struct
import subprocess
import sys
import tempfile
import threading
import time

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "tools"))
from gopher_diag_decode import checksum, records
from gopher_diag_fixture import COMPARE, Handler, Server, NO_DOT, PAYLOAD, PROBE, digest

ROOT = Path(__file__).resolve().parents[1]


def checkpoint(sequence, case, phase):
    prefix = b"GD1" + struct.pack("<HBB", sequence, case, phase) + bytes(23)
    return prefix + checksum(prefix)


class TrackingHandler(Handler):
    def handle(self):
        server = self.server
        if server.stall:
            self.request.settimeout(2)
            request = self.rfile.readline(258)
            if request == b"/x16net-fixture\r\n":
                self.request.sendall(PROBE)
                return
            server.received.append(request)
            server.request_arrived.set()
            server.release.wait(15)
        else:
            super().handle()


def mtool(name, *args):
    return subprocess.check_output([str(Path(os.environ.get("MTOOLS", "/usr/bin")) / name), *args])


def prepare_disk(work, fixture=None):
    image = work / "sd.img"
    with image.open("wb") as file:
        file.truncate(41 * 1024 * 1024)
        file.seek(446)
        file.write(bytes.fromhex("002021000cfeffff") + struct.pack("<II", 2048, 81920))
        file.seek(510)
        file.write(bytes.fromhex("55aa"))
    subprocess.run(["mkfs.fat", "-F", "32", "--offset=2048", image, "40960"],
                   check=True, stdout=subprocess.DEVNULL)
    fat = str(image) + "@@1048576"
    files = [str(ROOT / "build/x16net.bin")]
    if fixture:
        config = work / "fixture.cfg"
        config.write_text(fixture + "\n")
        files.append(str(config))
    mtool("mcopy", "-i", fat, *files, "::")
    return fat


def start(work, serialcard=True, program="gopher_diag.prg", interactive=False, card_flag=None):
    command = [os.environ["X16EMU"], "-rom", os.environ["X16ROM"], "-sdcard", str(work / "sd.img")]
    if serialcard:
        command.append("-serialcard")
    if card_flag:
        command.append(card_flag)
    command.extend(["-prg", str(ROOT / "build" / program), "-run", "-echo", "raw", "-sound", "none"])
    env = dict(os.environ, SDL_AUDIODRIVER="dummy")
    if not interactive:
        env["SDL_VIDEODRIVER"] = "dummy"
    with (work / "emu.log").open("wb") as output:
        return subprocess.Popen(command, stdout=output, stderr=subprocess.STDOUT, env=env, cwd=work)


def screen(work):
    return (work / "emu.log").read_bytes().decode("latin1")


def answer_resume(work, process):
    deadline = time.monotonic() + 15
    while "Overwrite and start fresh?" not in screen(work):
        assert time.monotonic() < deadline and process.poll() is None, screen(work)[-2000:]
        time.sleep(.05)
    windows = subprocess.check_output(["xdotool", "search", "--onlyvisible", "--pid", str(process.pid)], text=True)
    subprocess.run(["xdotool", "windowfocus", "--sync", windows.split()[0], "key", "Return"], check=True)


def kill_at_message(work, marker, timeout, serialcard=True, program="gopher_diag.prg", resume=False):
    process = start(work, serialcard, program, interactive=resume)
    try:
        if resume:
            answer_resume(work, process)
        deadline = time.monotonic() + timeout
        while time.monotonic() < deadline:
            if marker in screen(work):
                return
            time.sleep(.02)
        raise AssertionError(screen(work)[-3000:])
    finally:
        process.kill()
        process.wait(timeout=5)


def test_blocked():
    selections = [(None, 22, [(18, 2), (0, 2), (1, 2), (2, 6)], 2), ("127.0.0.1:7070", 37, [], 0)]
    for fixture, total, prior, completed in selections:
        with tempfile.TemporaryDirectory(prefix="gdiag-blocked-") as folder:
            work = Path(folder)
            fat = prepare_disk(work, fixture)
            if prior:
                old = work / "gdiag.log"
                old.write_bytes(b"".join(checkpoint(n, case, phase) for n, (case, phase) in enumerate(prior, start=1)))
                mtool("mcopy", "-i", fat, str(old), "::")
            if fixture:
                kill_at_message(work, "Serial setup failed.", 22, serialcard=False)
                continue
            kill_at_message(work, "Serial card not detected at $9FE0.", 22, serialcard=False, resume=True)
            display = screen(work)
            filled = completed * 20 // total
            bar = "#" * filled + "." * (20 - filled)
            assert display.count(f"Recorded [{bar}] {completed}/{total}") >= 2, display[-1000:]
            assert f"Pass {completed + 1}/{total}  case {completed}  browser" in display, display[-1000:]
            assert "result 4" in display and "Pass [##..] receiving" not in display
            assert "Payload [" not in display
            saved = list(records(mtool("mtype", "-i", fat, "::gdiag.log")))
            assert [entry for entry, _ in saved[-2:]] == [
                (len(prior) + 1, completed, 1), (len(prior) + 2, completed, 6)
            ], saved
            assert saved[-1][1][7:9] == bytes((4, 4)), saved[-1]
    print("OK: live and combined selections retain the blocked checkpoint after an immediate hard stop.")


def run():
    with tempfile.TemporaryDirectory(prefix="gdiag-") as folder, Server(("127.0.0.1", 0), TrackingHandler) as server:
        server.stall = True
        server.received = []
        server.request_arrived = threading.Event()
        server.release = threading.Event()
        thread = threading.Thread(target=server.serve_forever, daemon=True)
        thread.start()
        work = Path(folder)
        fat = prepare_disk(work, f"!127.0.0.1:{server.server_address[1]}")

        def kill_after_selector(resume=False):
            server.request_arrived.clear()
            process = start(work, interactive=resume)
            try:
                if resume:
                    answer_resume(work, process)
                assert server.request_arrived.wait(22), (work / "emu.log").read_bytes()[-3000:]
                display = screen(work)
                assert "Recorded [....................] 0/15" in display, display
                assert "Pass 1/15  case 18  stream" in display, display
                assert "Pass [#...] preparing" in display, display
                assert "Pass [##..] receiving" in display, display
            finally:
                process.kill()
                process.wait(timeout=5)

        def journal():
            return mtool("mtype", "-i", fat, "::gdiag.log")

        try:
            kill_after_selector()
            first = journal()
            assert [entry for entry,_ in records(first)] == [(1,0,9),(2,0,10),(3,18,1)]
            torn = work / "gdiag.log"
            torn.write_bytes(first + checkpoint(4, 18, 3)[:13])
            mtool("mcopy", "-o", "-i", fat, str(torn), "::")
            kill_after_selector(resume=True)
            assert [entry for entry,_ in records(journal())] == [(1,0,9),(2,0,10),(3,18,1),(4,18,3),(5,0,9),(6,0,10),(7,18,1)]
            server.release.set()
            server.stall = False
            kill_at_message(work, "Return GDIAG.LOG", 110, resume=True)
            result = list(records(journal()))
            assert [e for e,_ in result][7:9] == [(8,18,3),(9,18,4)]
            for case in [19,20,21,57]:
                frame, = [f for (_,i,event),f in result if i==case and event==2]
                assert frame[8]==0 and struct.unpack_from("<HH",frame,14)==(len(PAYLOAD),digest(PAYLOAD)), frame.hex()
            for case in [22,23,27,29,30,31]:
                frame, = [f for (_,i,event),f in result if i==case and event==2]
                assert frame[8]==71, frame.hex()
            display = screen(work)
            assert "Recorded [####################] 15/15" in display, display
            passes = re.split(r"(?=Pass \d+/15  case )", display)[1:]
            assert len(passes) == 15, display
            frames = {case: frame for (_, case, phase), frame in result if phase == 2}
            methods = ("stream", "stream", "browser", "browser", "packet", "packet", "stream",
                       "stream", "stream", "packet", "stream", "packet", "packet", "packet", "browser")
            for ordinal, (segment, method) in enumerate(zip(passes, methods), start=1):
                case = 17 + ordinal if ordinal < 15 else 57
                assert segment.startswith(f"Pass {ordinal}/15  case {case}  {method}  "), segment
                filled = ordinal * 20 // 15
                bar = "#" * filled + "." * (20 - filled)
                assert f"Recorded [{bar}] {ordinal}/15" in segment, segment
                if case == 18:
                    assert "Skipped after two interruptions." in segment, segment
                    continue
                assert "Pass [###.] saving results" in segment, segment
                assert "Pass [####] recorded" in segment, segment
                frame = frames[case]
                count, checksum_value = struct.unpack_from("<HH", frame, 14)
                expected = NO_DOT if 26 <= case <= 29 else PAYLOAD
                ticks, = struct.unpack_from("<H", frame, 24)
                seconds = f"{ticks // 60}.{ticks % 60 // 6} s"
                stats = f"Bytes {count}/{len(expected)}  checksum {checksum_value}  time {seconds}"
                assert stats in segment, (case, stats, segment)
                if frame[8] in (0, 69):
                    filled = min(20, count * 20 // len(expected))
                    payload_bar = "#" * filled + "." * (20 - filled)
                    assert f"Payload [{payload_bar}]" in segment, (case, segment)
                else:
                    assert "Payload [" not in segment, (case, segment)
                if count == len(expected) and checksum_value == digest(expected):
                    assert "Fixture exact" in segment, (case, segment)
                if case == 28:
                    assert "Fixture short as designed" in segment, (case, segment)
                assert f"  result {frame[8]}  hangup {frame[10]}" in segment, (case, segment)
                drop_tick, bytes_after_drop = struct.unpack_from("<HH", frame, 18)
                if drop_tick != 65535:
                    carrier = f"Carrier dropped at tick {drop_tick}  bytes read afterward {bytes_after_drop}"
                    assert carrier in segment, (case, carrier, segment)
            print("OK: selected-pass count, pre-transfer progress, per-case statistics, completed run bar.")
            print("OK: FAT journal, two hard stops, torn record, skip, both browser close timings, minimal receiver checksum.")
        finally:
            server.release.set()
            server.shutdown()
            thread.join(3)


def wait_for_screen(work, marker, timeout=15):
    deadline = time.monotonic() + timeout
    while marker not in screen(work):
        assert time.monotonic() < deadline, screen(work)[-3000:]
        time.sleep(.05)


def guest_keys(process, *keys):
    windows = subprocess.check_output(["xdotool", "search", "--sync", "--onlyvisible",
                                       "--pid", str(process.pid)], text=True, timeout=6)
    subprocess.run(["xdotool", "windowfocus", "--sync", windows.split()[0],
                    "key", "--delay", "120", *keys], check=True)


def enter_fixture(work, process, port):
    wait_for_screen(work, "Fixture IP address or hostname")
    guest_keys(process, "1", "2", "7", "period", "0", "period", "0", "period", "1", "Return")
    wait_for_screen(work, "Fixture TCP port")
    guest_keys(process, *"65536", "Return")
    wait_for_screen(work, "Enter a port from 1 to 65535.")
    guest_keys(process, *str(port), "Return")


def test_comparison_config():
    for config in (None, "127.0.0.1:7070", "@", "@127.0.0.1:65536",
                   "@127.0.0.1:7070 unexpected"):
        with tempfile.TemporaryDirectory(prefix="gcompare-config-") as folder:
            work = Path(folder)
            fat = prepare_disk(work, config)
            guest = start(work, program="gcompare.prg", interactive=True)
            try:
                wait_for_screen(work, "Fixture IP address or hostname")
                marker = "Invalid FIXTURE.CFG" if config else "Could not open FIXTURE.CFG"
                assert marker in screen(work), screen(work)
                ready_count = screen(work).count("READY.")
                guest_keys(guest, "Escape")
                deadline = time.monotonic() + 15
                while screen(work).count("READY.") == ready_count:
                    assert time.monotonic() < deadline, screen(work)[-3000:]
                    time.sleep(.05)
                assert ".LOG" not in mtool("mdir", "-b", "-i", fat, "::").decode().upper()
            finally:
                guest.kill()
                guest.wait(timeout=5)
    print("OK: missing and malformed config prompt for input and can cancel cleanly.")


class EmptyProbeHandler(Handler):
    def handle(self):
        self.rfile.readline(258)


def test_comparison(program="gopher_diag.prg", journal="gdiag.log", manual=False, stale=False):
    selectors = []

    class StrictTrackingHandler(Handler):
        def handle(self):
            request = self.rfile.readline(258)
            selectors.append(request)
            with self.rfile:
                self.rfile = BytesIO(request)
                super().handle()

    with tempfile.TemporaryDirectory(prefix="gdiag-compare-") as folder, Server(("127.0.0.1", 0), StrictTrackingHandler) as server:
        thread = threading.Thread(target=server.serve_forever, daemon=True)
        thread.start()
        try:
            work = Path(folder)
            port = server.server_address[1]
            fat = prepare_disk(work, None if manual else f"@127.0.0.1:{port}")
            if stale:
                seed = checkpoint(1, 36, 1)
                (work / journal).write_bytes(seed)
                mtool("mcopy", "-i", fat, str(work / journal), "::")
                wrong = Server(("127.0.0.1", 0), EmptyProbeHandler)
                config = work / "fixture.cfg"
                config.write_text(f"@127.0.0.1:{wrong.server_address[1]}\n")
                mtool("mcopy", "-o", "-i", fat, str(config), "::")
                wrong_worker = threading.Thread(target=wrong.serve_forever, daemon=True)
                wrong_worker.start()
                guest = start(work, program=program, interactive=True)
                try:
                    wait_for_screen(work, "Overwrite and start fresh?")
                    guest_keys(guest, "y")
                    wait_for_screen(work, "Enter/R retry, E edit, Esc quit.")
                    assert "No fixture reply." in screen(work)
                    assert mtool("mtype", "-i", fat, f"::{journal}") == seed
                    guest_keys(guest, "Return")
                    deadline = time.monotonic() + 15
                    while screen(work).count("Enter/R retry, E edit, Esc quit.") < 2:
                        assert time.monotonic() < deadline, screen(work)[-3000:]
                        time.sleep(.05)
                    assert mtool("mtype", "-i", fat, f"::{journal}") == seed
                    guest_keys(guest, "e")
                    enter_fixture(work, guest, port)
                    wait_for_screen(work, f"Return {journal.upper()}", 85)
                finally:
                    guest.kill()
                    guest.wait(timeout=5)
                    wrong.shutdown()
                    wrong_worker.join(3)
                    wrong.server_close()
            elif manual:
                guest = start(work, program=program, interactive=True)
                try:
                    enter_fixture(work, guest, port)
                    wait_for_screen(work, f"Return {journal.upper()}", 85)
                finally:
                    guest.kill()
                    guest.wait(timeout=5)
            else:
                kill_at_message(work, f"Return {journal.upper()}", 85, program=program)
                assert "Fixture IP address or hostname" not in screen(work), screen(work)
            saved = list(records(mtool("mtype", "-i", fat, f"::{journal}")))
            finished = {case: frame for (_, case, phase), frame in saved if phase == 2}
            assert sorted(finished) == list(range(36, 45)), sorted(finished)
            expected_routes = tuple(COMPARE) * 2 + (b"/gap",)
            assert selectors == [b"/x16net-fixture\r\n"] + [
                route + b"\r\n" for route in expected_routes
            ], selectors
            headers = {case: frame[7:30].split(b"\0", 1)[0] for (_, case, phase), frame in saved if phase == 8}
            for case, selector in enumerate(expected_routes, start=36):
                payload = COMPARE[selector]
                frame = finished[case]
                assert frame[8] == 0 and frame[10] == 0, (selector, frame.hex())
                assert struct.unpack_from("<HH", frame, 14) == (len(payload), digest(payload)), selector
                if case >= 40:
                    sum_field = f" {sum(payload) & 255}" if case < 44 else ""
                    assert headers[case] == f"[ 0 {len(payload)}{sum_field} ]".encode(), headers
            assert "Recorded [####################] 9/9  Passed 9" in screen(work)
        finally:
            server.shutdown()
            thread.join(3)
    print("OK: raw paired menus and gap fixture, AT&G framed transfers, FAT journal and 9/9 progress.")


if __name__ == "__main__":
    test_blocked()
    run()
    test_comparison()
    if (ROOT / "build/gcompare.prg").exists():
        test_comparison_config()
        test_comparison("gcompare.prg", "compare.log")
        test_comparison("gcompare.prg", "compare.log", manual=True)
        test_comparison("gcompare.prg", "compare.log", stale=True)
