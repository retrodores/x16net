#!/usr/bin/env python3
"""Exercise compiled AT&G transfer framing against a scripted ZiModem peer."""
from collections import deque
from pathlib import Path
import re
import sys
from py65.devices.mpu65c02 import MPU

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "tools"))
from gopher_diag_fixture import COMPARE, digest


def run(scenario):
    labels = {}
    for row in (ROOT / "build/gopher_diag.vice-mon-list").read_text().splitlines():
        fields = row.split()
        if len(fields) == 3 and fields[0] == "al":
            labels[fields[2]] = int(fields[1], 16)
    asm = (ROOT / "build/gopher_diag.asm").read_text()

    def address(block, symbol):
        label = labels.get(f".p8b_{block}:p8v_{symbol}")
        if label is None:
            label = int(re.search(rf"^p8v_{symbol}\s*=\s*(\d+)", asm, re.MULTILINE)[1])
        return label

    cpu = MPU()
    program = (ROOT / "build/gopher_diag.prg").read_bytes()
    base = int.from_bytes(program[:2], "little")
    cpu.memory[base:base + len(program) - 2] = program[2:]
    for name, value in (("endpoint", b"127.0.0.1:7070\0"), ("selector", b"/gap\0")):
        ptr = address("gopher", name)
        cpu.memory[ptr:ptr + len(value)] = value
    page_pointer = address("gopher", "page")
    cpu.memory[page_pointer:page_pointer + 2] = [0, 0x50]
    payload = COMPARE[b"/gap"]
    probe = scenario.startswith("zero")
    advertised = sum(payload) & 255
    if scenario == "bad-sum":
        advertised ^= 1
    received = deque()
    pending = b""
    release_at = 0
    commands = []
    outgoing = bytearray()
    ticks = 0

    def put(value):
        nonlocal pending, release_at
        if value == 3 and not outgoing:
            received.extend(b"\rOK\r")
            return
        if value != 13:
            outgoing.append(value)
            return
        command = bytes(outgoing)
        outgoing.clear()
        commands.append(command)
        if command == b'AT&G"gopher://127.0.0.1:7070//gap"':
            if scenario == "error":
                received.extend(b"ERROR\r")
            elif scenario == "bad-header":
                received.extend(b"[ 0 4294967295 ]\r")
            else:
                header = b"[ 0 0 ]\r" if probe else f"[ 0 {len(payload)} {advertised} ]\r".encode()
                received.extend(header)
                if scenario == "short":
                    received.extend(payload[:400])
                elif scenario == "zero-empty":
                    received.extend(b"\rOK\r")
                else:
                    received.extend(payload[:185])
                    pending = payload[185:] + (b"\rOK\r" if scenario != "no-ok" else b"\rERROR\r")
                    release_at = ticks + 45
        elif command == b"ATI4":
            received.extend(b"4.0.2\rOK\r")
        elif command == b"ATI8":
            received.extend(b"Jul 7 2024 11:17:34\rOK\r")
        elif command in (b"ATS45=0", b"ATS45=3"):
            received.extend(b"OK\r")
        else:
            raise AssertionError(command)

    def invoke(name, argument=0):
        nonlocal ticks, pending
        cpu.stPushWord(0x8FFF)
        cpu.a = argument
        cpu.pc = labels[name]
        for _ in range(3_000_000):
            pc = cpu.pc
            if pc == 0x9000:
                return cpu.a
            if pc == labels[".cbm:RDTIM16"]:
                ticks += 1
                if pending and ticks >= release_at:
                    received.extend(pending)
                    pending = b""
                cpu.a, cpu.y = ticks & 255, ticks >> 8
            elif pc == 0xFFE4:
                cpu.a = 0
            elif pc == 0x8009:
                put(cpu.a)
                cpu.a = 0
                cpu.p &= ~1
            elif pc == 0x8006:
                if received:
                    cpu.a = received.popleft()
                    cpu.p &= ~1
                else:
                    cpu.a = 1
                    cpu.p |= 1
            elif pc == 0x800C:
                target = cpu.x | cpu.y << 8
                count = min(cpu.a, len(received))
                for offset in range(count):
                    cpu.memory[target + offset] = received.popleft()
                cpu.a = int(count < cpu.a)
                cpu.x, cpu.y = count, 0
                cpu.p = cpu.p | 1 if cpu.a else cpu.p & ~1
            elif pc == 0x8012:
                cpu.a, cpu.x, cpu.y = 0, 0x60, 0
                cpu.p &= ~1
            else:
                cpu.step()
                continue
            cpu.pc = cpu.stPopWord() + 1
        raise AssertionError(f"CPU budget exceeded at {cpu.pc:04x}")

    invoke(".p8b_gopher:p8s_diag_reset")
    result = invoke(".p8b_zget:p8s_fetch", int(probe))
    expected = {
        "exact": (0, payload), "bad-sum": (86, payload), "no-ok": (85, payload),
        "short": (85, payload[:400]), "zero-with-body": (84, payload), "zero-empty": (84, b""),
        "error": (83, b""), "bad-header": (83, b""),
    }
    code, body = expected[scenario]

    def word(name):
        ptr = address("gopher", name)
        return int.from_bytes(bytes(cpu.memory[ptr:ptr + 2]), "little")

    assert (result, word("received"), word("diag_sum")) == (code, len(body), digest(body)), (
        scenario, result, word("received"), word("diag_sum"), commands)
    assert invoke(".p8b_zget:p8s_cleanup") == 0
    assert commands[-1] == b"ATS45=0"
    print(f"ok - {scenario}")


if __name__ == "__main__":
    for case in ("exact", "bad-sum", "no-ok", "short", "zero-with-body", "zero-empty", "error", "bad-header"):
        run(case)
