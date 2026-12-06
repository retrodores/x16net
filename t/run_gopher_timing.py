#!/usr/bin/env python3
"""Exercise the timing journal with the Strawberry Perl fixture."""
import os
from pathlib import Path
import socket
import struct
import subprocess
import tempfile
import time

from run_gopher_diag import mtool, prepare_disk, records, ROOT, screen
from gopher_diag_fixture import PAYLOAD, TIMING, digest
from gopher_diag_decode import TARGETS


def run_guest(work, addr=None, port=None, answer=None, stop="Return TIMING.LOG"):
    command = [os.environ["X16EMU"], "-rom", os.environ["X16ROM"],
               "-sdcard", str(work / "sd.img"), "-serialcard", "-prg",
               str(ROOT / "build/gtiming.prg"), "-run", "-echo", "raw", "-sound", "none", "-scale", "1"]
    with (work / "emu.log").open("wb") as output:
        guest = subprocess.Popen(command, stdout=output, stderr=subprocess.STDOUT, cwd=work)
    try:
        def expect(marker, seconds):
            deadline = time.monotonic() + seconds
            while time.monotonic() < deadline:
                if marker in screen(work):
                    return
                time.sleep(.05)
            raise AssertionError(screen(work)[-3000:])

        expect("Fixture IP address or hostname", 15)
        windows = subprocess.check_output(["xdotool", "search", "--sync", "--onlyvisible", "--pid",
                                          str(guest.pid)], text=True, timeout=6)
        subprocess.run(["xdotool", "windowfocus", "--sync", windows.split()[0]], check=True)
        if addr:
            subprocess.run(["xdotool", "type", "--delay", "200", addr], check=True)
        subprocess.run(["xdotool", "key", "Return"], check=True)
        expect("Fixture TCP port", 4)
        if port:
            subprocess.run(["xdotool", "type", "--delay", "200", "65536"], check=True)
            subprocess.run(["xdotool", "key", "Return"], check=True)
            expect("Enter a port from 1 to 65535.", 4)
            time.sleep(.4)
            subprocess.run(["xdotool", "type", "--delay", "200", port], check=True)
        subprocess.run(["xdotool", "key", "Return"], check=True)
        if answer:
            expect("Overwrite and start fresh?", 12)
            subprocess.run(["xdotool", "key", answer], check=True)
        expect(stop, 300)
    finally:
        guest.kill()
        guest.wait(timeout=5)


def test_timing():
    with tempfile.TemporaryDirectory(prefix="gopher-timing-") as folder:
        work = Path(folder)
        # Keep the fixture selector log to verify all requests, including the case order.
        with (work / "fixture.log").open("wb") as log:
            server = subprocess.Popen(["perl", str(ROOT / "tools/gopher_diag_fixture.pl"),
                                       "--bind", "127.0.0.1", "--port", "0"], cwd=work, stdout=log)
        try:
            deadline = time.monotonic() + 5
            while not (work / "FIXTURE.CFG").exists():
                assert time.monotonic() < deadline and server.poll() is None
                time.sleep(.025)
            config = (work / "FIXTURE.CFG").read_text().strip()
            addr, port = config[1:].split(":")
            # Check server timings independently of the emulator's UART and DCD behavior.
            for route, (gap, hold) in TIMING.items():
                with socket.create_connection((addr, int(port)), timeout=4) as peer:
                    mark = time.monotonic()
                    peer.sendall(route + b"\r\n")
                    prefix = peer.recv(8192)
                    assert time.monotonic() - mark < .5
                    if gap:
                        assert prefix == PAYLOAD[:185]
                    data = prefix + peer.makefile("rb").read()
                    assert data == PAYLOAD, route
                    assert time.monotonic() - mark >= .70 * (gap + hold)
            start = (work / "fixture.log").stat().st_size
            fat = prepare_disk(work)
            run_guest(work, addr, port)
            saved = list(records(mtool("mtype", "-i", fat, "::timing.log")))
            metadata = [item for item in saved if item[0][2] in (9, 10)]
            assert [item[0][2] for item in metadata] == [9, 10], metadata
            assert metadata[0][1][7:24] == b"Gopher fixture v1"
            cases = [item for item in saved if item[0][2] in (1, 2)]
            assert len(cases) == 24, saved
            for offset, (entry, frame) in enumerate(cases):
                assert entry == (offset+3, 45+offset//2, 1+offset%2), entry
                if offset % 2:
                    assert frame[7:9] == bytes(2) and frame[9] in (0, 6) and frame[10] == 0, frame.hex()
                    assert struct.unpack_from("<HH", frame, 14) == (len(PAYLOAD), digest(PAYLOAD)), frame.hex()
                    assert frame[13] == 1 and frame[29] == 0, frame.hex()
            with (work / "fixture.log").open() as log:
                log.seek(start)
                observed = [line.split("[",1)[1].split("\\x",1)[0] for line in log]
            assert observed == ["/x16net-fixture"] + [target.split()[1] for target in TARGETS[45:57]], observed
            config_file = work / "FIXTURE.CFG"
            mtool("mcopy", "-i", fat, str(config_file), "::")
            run_guest(work, answer="Return")
            assert f"Fixture IP address or hostname [{addr}]" in screen(work)
            assert f"Fixture TCP port [{port}]" in screen(work)
            assert list(records(mtool("mtype", "-i", fat, "::timing.log"))) == saved
            # Recreate a crash after pass 45 was journaled. Resume at pass 46.
            previous = b"".join(frame for _, frame in saved[:4])
            seed = work / "timing.log"
            seed.write_bytes(previous)
            mtool("mcopy", "-o", "-i", fat, str(seed), "::")
            run_guest(work, answer="Return", stop="Pass 2/12")
            actual = mtool("mtype", "-i", fat, "::timing.log")
            assert actual.startswith(previous)
            # A failed preflight must preserve the journal even after confirming overwrite.
            old_config = work / "fixture.cfg"
            with socket.socket() as listener:
                listener.bind(("127.0.0.1", 0))
                listener.listen()
                old_config.write_text(f"@127.0.0.1:{listener.getsockname()[1]}\n")
                mtool("mcopy", "-o", "-i", fat, str(old_config), "::")
                import threading
                seen = []
                def legacy():
                    peer, _ = listener.accept()
                    with peer:
                        seen.append(peer.makefile("rb").readline())
                worker = threading.Thread(target=legacy, daemon=True)
                worker.start()
                run_guest(work, answer="y", stop="No fixture reply.")
                worker.join(3)
                assert seen == [b"/x16net-fixture\r\n"], seen
                assert mtool("mtype", "-i", fat, "::timing.log") == actual
            mtool("mcopy", "-o", "-i", fat, str(config_file), "::")
            run_guest(work, answer="y", stop="Pass 1/12")
            new_journal = mtool("mtype", "-i", fat, "::timing.log")
            assert not any(entry[2] == 2 for entry, _ in records(new_journal)), new_journal
            print("ok - Manual IP and port, invalid port rejection, twelve passes, and defaults on resume.")
        finally:
            server.terminate()
            server.wait(timeout=5)


if __name__ == "__main__":
    test_timing()
