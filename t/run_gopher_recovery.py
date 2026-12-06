#!/usr/bin/env python3
"""Exercise the browser UI on a FAT image, with xdotool under Xvfb."""
import os
from pathlib import Path
import re
import subprocess
import tempfile
import threading
import time

from run_gopher_diag import mtool, prepare_disk, ROOT
from gopher_diag_fixture import Handler, PAYLOAD, Server


class RecoveryHandler(Handler):
    def handle(self):
        self.request.settimeout(3)
        request = self.rfile.readline(258)
        self.server.selectors.append(request)
        addr, port = self.request.getsockname()
        if request == b"/lab\r\n":
            body = (f"1Short page\t/cut\t{addr}\t{port}\r\n"
                    f"1Complete page\t/timing-fast\t{addr}\t{port}\r\n"
                    f"1Wide page\t/wide\t{addr}\t{port}\r\n.\r\n").encode()
        elif request == b"/cut\r\n":
            body = PAYLOAD[:4476]
        elif request == b"/timing-fast\r\n":
            body = PAYLOAD
        elif request == b"/wide\r\n":
            body = PAYLOAD[:-3] * 3 + b".\r\n"
        else:
            return
        self.request.sendall(body)


def test_browser(card=None):
    with tempfile.TemporaryDirectory(prefix="gopher-recovery-") as folder, Server(("127.0.0.1", 0), RecoveryHandler) as server:
        server.selectors = []
        worker = threading.Thread(target=server.serve_forever, daemon=True)
        worker.start()
        work = Path(folder)
        fat = prepare_disk(work)
        program = "gopher.prg"
        flags = ["-serialcard"]
        if card == "native":
            mtool("mdel", "-i", fat, "::x16net.bin")
            program = "gopher_calypso.prg"
            flags = ["-calypsocard"]
            mtool("mcopy", "-i", fat, os.environ["CALYPSO_DRIVER"], "::")
        elif card:
            program = "gopher_portable.prg"
            flags = ["-serialcard" if card == "T" else "-calypsocard"]
            (work / "card.cfg").write_text(card)
            mtool("mcopy", "-i", fat, str(work / "card.cfg"), str(ROOT / "build/sockets.bin"),
                  os.environ["CALYPSO_DRIVER"], "::")
        command = [os.environ["X16EMU"], "-rom", os.environ["X16ROM"], "-sdcard", str(work / "sd.img"),
                   *flags, "-prg", str(ROOT / "build" / program), "-run",
                   "-sound", "none", "-echo", "raw"]
        with (work / "emu.log").open("wb") as output:
            guest = subprocess.Popen(command, cwd=work, stdout=output, stderr=subprocess.STDOUT)
        latest = ""
        def expect(pattern):
            nonlocal latest
            deadline = time.monotonic() + 18
            while time.monotonic() < deadline:
                latest = (work / "emu.log").read_text(encoding="latin1")
                if re.search(pattern, latest, re.IGNORECASE):
                    return
                time.sleep(0.1)
            raise AssertionError(f"Missing {pattern!r}, selectors={server.selectors!r}\n{latest}\n"
                                 + (work / "emu.log").read_text(encoding="latin1")[-2000:])
        def key(name):
            subprocess.run(["xdotool", "key", name], check=True)
        def type_text(value):
            subprocess.run(["xdotool", "type", "--delay", "200", value], check=True)
        try:
            expect("MODEM INIT END")
            if card:
                expect("ACTIVE BACKEND " + {"T": "TEXELEC", "C": "CALYPSO", "native": "CALYPSO"}[card])
            windows = subprocess.check_output(["xdotool", "search", "--sync", "--onlyvisible", "--pid",
                                               str(guest.pid)], text=True, timeout=6)
            subprocess.run(["xdotool", "windowfocus", "--sync", windows.split()[0]], check=True)
            type_text("127.0.0.1")
            key("Return")
            time.sleep(0.5)
            type_text(str(server.server_address[1]))
            key("Return")
            time.sleep(0.5)
            type_text("/cut")
            key("Return")
            expect("DRAW END / FETCH END status=69")
            key("g")
            key("Return")
            key("Return")
            type_text("/lab")
            key("Return")
            expect("DRAW END / FETCH END status=0")
            key("Return")
            expect(r"RECEIVE END bytes=4476 .*\s+HANGUP END / PARSE BEGIN close=0\s+PREVIOUS PAGE RESTORED status=69")
            key("d")
            key("Down")
            key("Return")
            key("Down")
            key("Return")
            expect(r"DIAGNOSTIC endpoint=[^\n]+bytes=4476 result=69 dot=0[^\n]+selector=/cut")
            expect("DIAGNOSTIC DETAILS receive=")
            key("Down")
            key("Return")
            expect(r"(?:PREVIOUS PAGE RESTORED status=69[\s\S]+){2}")
            key("Down")
            key("Return")
            expect(r"RECEIVE END bytes=4867 [^\n]+dot=1[\s\S]+DRAW END / FETCH END status=0")
            if card:
                expect(r"WIRE CHECKSUM 33302\s+RECEIVE END bytes=4867")
            key("b")
            expect(r"FETCH BEGIN[^\n]+selector=/timing-fast[\s\S]+FETCH BEGIN[^\n]+selector=/lab[\s\S]+DRAW END / FETCH END status=0")
            key("Return")
            expect(r"selector=/lab[\s\S]+selector=/timing-fast[\s\S]+selector=/lab[\s\S]+selector=/cut[\s\S]+PREVIOUS PAGE RESTORED status=69")
            key("Down")
            key("Down")
            key("Return")
            expect(r"selector=/wide[^\n]*[\s\S]+RECEIVE END bytes=14595 [^\n]+dot=1[\s\S]+PARSE END [^\n]+truncated=1")
            key("q")
            expect("SESSION END")
            assert server.selectors == [b"/cut\r\n", b"/lab\r\n", b"/cut\r\n", b"/cut\r\n",
                                        b"/timing-fast\r\n", b"/lab\r\n", b"/cut\r\n", b"/wide\r\n"], server.selectors
            journal = mtool("mtype", "-i", fat, "::GOPHER.LOG").decode("ascii")
            assert journal.count("TRANSFER ERROR endpoint=") == 4, journal
            assert re.search(r"DIAGNOSTIC endpoint=[^\n]+bytes=4476 result=69 dot=0[^\n]+selector=/cut", journal), journal
            assert "DIAGNOSTIC DETAILS receive=" in journal
            assert re.search(r"DIAGNOSTIC DISPLAYED endpoint=[^\n]+selector=/lab", journal), journal
            evidence_dir = os.environ.get("EVIDENCE_DIR")
            if evidence_dir and card:
                (Path(evidence_dir) / f"browser-{card}.log").write_text(journal)
                (Path(evidence_dir) / f"browser-{card}-selectors.txt").write_text(
                    "\n".join(repr(selector) for selector in server.selectors) + "\n"
                )
            print("ok - Partial first page, restored menu, diagnostic save and retry, navigation, and preview limit.")
        finally:
            guest.terminate()
            guest.wait(timeout=5)
            server.shutdown()
            worker.join(timeout=5)


if __name__ == "__main__":
    test_browser(os.environ.get("TEST_CARD"))
