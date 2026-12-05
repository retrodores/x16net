#!/usr/bin/env python3
"""Verify the same portable binaries on each released R49 overlay configuration."""
import os
from pathlib import Path
import subprocess
import tempfile
import threading
import time

from run_gopher_diag import ROOT, mtool, prepare_disk
from gopher_diag_fixture import Handler, Server


class TrackingFixture(Handler):
    def handle(self):
        self.server.requests += 1
        super().handle()


def run(server, card, flags, expected, absent=False):
    with tempfile.TemporaryDirectory(prefix="socket-probe-") as directory:
        work = Path(directory)
        fat = prepare_disk(work, f"@127.0.0.1:{server.server_address[1]}")
        card_config = work / "CARD.CFG"
        card_config.write_text(card, encoding="ascii")
        mtool("mcopy", "-i", fat, str(card_config), str(ROOT / "build/sockets.bin"),
              os.environ["CALYPSO_DRIVER"], "::")
        args = [os.environ["X16EMU"], "-rom", os.environ["X16ROM"], *flags, "-sdcard",
                str(work / "sd.img"), "-prg", str(ROOT / "build/socket_probe.prg"),
                "-run", "-echo", "raw", "-sound", "none"]
        env = dict(os.environ, SDL_VIDEODRIVER="dummy", SDL_AUDIODRIVER="dummy")
        logfile = work / "guest.log"
        start_requests = server.requests
        with logfile.open("wb") as out:
            guest = subprocess.Popen(args, cwd=work, env=env, stdout=out, stderr=out)
        marker = "ACTIVE BACKEND NONE INIT STATUS 4" if absent else "RECONNECT PASS"
        try:
            deadline = time.monotonic() + 16
            while time.monotonic() < deadline:
                if marker.encode() in logfile.read_bytes():
                    break
                time.sleep(.05)
            else:
                raise AssertionError((card, flags, logfile.read_bytes()[-2600:]))
        finally:
            guest.terminate()
            guest.wait(timeout=5)
        journal = mtool("mtype", "-i", fat, "::GOPHER.LOG").decode("ascii")
        assert f"ACTIVE BACKEND {expected}" in journal, journal
        assert server.requests - start_requests == (0 if absent else 3), journal
        if not absent:
            assert journal.count("FIXTURE bytes=40 checksum=52824") == 2, journal
            assert "FIXTURE bytes=4867 checksum=33302" in journal, journal
        evidence_dir = os.environ.get("EVIDENCE_DIR")
        if evidence_dir:
            mode = "absent" if absent else "dual" if len(flags) == 2 else "single"
            (Path(evidence_dir) / f"probe-{card}-{mode}.log").write_text(journal)
        print(f"ok - {card} {flags} reports {expected} and {'fails clearly' if absent else 'passes probe, reconnect and delayed response'}", flush=True)


if __name__ == "__main__":
    with Server(("127.0.0.1", 0), TrackingFixture) as server:
        server.requests = 0
        server.log_requests = True
        threading.Thread(target=server.serve_forever, daemon=True).start()
        try:
            run(server, "T", ["-serialcard"], "TEXELEC")
            run(server, "C", ["-calypsocard"], "CALYPSO")
            run(server, "T", ["-calypsocard", "-serialcard"], "TEXELEC")
            run(server, "C", ["-serialcard", "-calypsocard"], "CALYPSO")
            run(server, "T", ["-calypsocard"], "NONE", absent=True)
            run(server, "C", ["-serialcard"], "NONE", absent=True)
        finally:
            server.shutdown()
