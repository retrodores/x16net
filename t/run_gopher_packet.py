#!/usr/bin/env python3
"""Execute the compiled packet receiver with a scripted Zimodem peer."""
from collections import deque
from pathlib import Path
import re
from py65.devices.mpu65c02 import MPU

SETUP_COMMANDS = ["ATX1S40=16S45=0", "AT&D", "AT&M", "ATF3"]
ROOT = Path(__file__).resolve().parents[1]


def crc(data):
    value = 0
    for byte in data:
        value ^= byte
        for _ in range(8):
            value = (value >> 1) ^ (0x8C if value & 1 else 0)
    return value


def frame(data, checksum=None):
    return f"[ 7 {len(data)} {crc(data) if checksum is None else checksum} ]\r".encode() + data


def run(mode):
    labels = {}
    for row in (ROOT / "build/gopher_diag.vice-mon-list").read_text().splitlines():
        fields = row.split()
        if len(fields) == 3 and fields[0] == "al":
            labels[fields[2]] = int(fields[1], 16)
    cpu = MPU()
    program = (ROOT / "build/gopher_diag.prg").read_bytes()
    base = int.from_bytes(program[:2], "little")
    cpu.memory[base:base + len(program) - 2] = program[2:]
    packet = ".p8b_zpacket:p8s_"
    for name, data in (("endpoint", b"127.0.0.1:7070\0"), ("selector", b"/fast\0")):
        ptr = labels[f".p8b_gopher:p8v_{name}"]
        cpu.memory[ptr:ptr + len(data)] = data

    received = deque()
    outgoing = bytearray()
    raw = bytearray()
    commands = []
    polls = 0
    ticks = 0
    calls = 0
    last = b"hello\r\n.\r\n"

    def put(value):
        nonlocal polls
        if raw:
            raw.append(value)
            if len(raw) == 8:
                assert raw[1:] == b"/fast\r\n"
                raw.clear()
                received.extend(b"\rOK\r")
            return
        if value == 17 and not outgoing:
            polls += 1
            if mode == "unsupported" and polls == 1:
                return
            if polls == 1:
                received.extend(b"[ 0 0 0 ]\r")
            elif polls == 2:
                received.extend(b"[ 7 0 0 ]\r")
            elif polls == 3:
                cpu.memory[0x9FE6] = 0
                if mode == "crc":
                    received.extend(frame(last, crc(last) ^ 1))
                elif mode == "wrong-id":
                    received.extend(frame(last).replace(b"[ 7 ", b"[ 8 "))
                elif mode in ("no-dot", "short"):
                    received.extend(frame(last[:-3] if mode == "no-dot" else last[:3]))
                else:
                    received.extend(frame(last[:6]))
            elif polls == 4 and mode == "complete":
                received.extend(frame(last[6:]))
            else:
                if polls == 4:
                    received.extend(b"\rNO CARRIER 7\r")
                received.extend(b"[ 7 0 0 ]\r")
            return
        if value != 13:
            outgoing.append(value)
            return
        command = bytes(outgoing)
        outgoing.clear()
        commands.append(command)
        if mode in SETUP_COMMANDS and command == mode.encode("ascii"):
            received.extend(b"ERROR\r")
        elif command == b"ATT7":
            raw.append(0)
        elif command == b"ATI4":
            received.extend(b"4.0.2\rOK\r")
        elif command == b"ATI8":
            received.extend(b"Jun 18 2024 15:08:21\rOK\r")
        elif command.startswith(b'ATC"'):
            assert command == b'ATC"127.0.0.1:7070"'
            received.extend(b"\rCONNECT 7\r")
        elif command == b"ATL0":
            received.extend(frame(last))
        else:
            received.extend(b"\rOK\r")

    def invoke(address):
        nonlocal ticks, calls
        cpu.stPushWord(0x8FFF)
        cpu.pc = address
        for step in range(2_000_000):
            pc = cpu.pc
            if pc == 0x9000:
                return cpu.a
            if pc == labels[".cbm:RDTIM16"]:
                ticks += 1
                cpu.a, cpu.y = ticks & 255, ticks >> 8
            elif pc == 0xFFE4:
                cpu.a = 0
            elif pc == 0x8009:
                put(cpu.a)
                cpu.p &= ~1
            elif pc == 0x8006:
                calls += 1
                if received and calls % 3:
                    cpu.a = received.popleft()
                    cpu.p &= ~1
                else:
                    cpu.a = 1
                    cpu.p |= 1
            else:
                cpu.step()
                continue
            cpu.pc = cpu.stPopWord() + 1
        raise AssertionError(f"CPU budget exceeded at {cpu.pc:04x}")

    cpu.memory[0x9FE6] = 0x80
    invoke(labels[".p8b_gopher:p8s_diag_reset"])
    status = invoke(labels[packet + "fetch"])
    assembly = (ROOT / "build/gopher_diag.asm").read_text()
    count = int(re.search(r"^p8v_received\s*=\s*(\d+)", assembly, re.MULTILINE)[1])
    count = int.from_bytes(bytes(cpu.memory[count:count + 2]), "little")
    expected = {
        "complete": (0, len(last)), "crc": (0, len(last)), "wrong-id": (76, 0),
        "unsupported": (71, 0), "no-dot": (69, len(last) - 3), "short": (69, 3),
    }
    expected.update({cmd: (71, 0) for cmd in SETUP_COMMANDS})
    assert (status, count) == expected[mode], (mode, status, count, polls, commands)
    assert invoke(labels[packet + "cleanup"]) == 0
    stage_ptr = labels.get(".p8b_zpacket:p8v_failure_stage")
    if stage_ptr is None:
        stage_ptr = int(re.search(r"^p8v_failure_stage\s*=\s*(\d+)", assembly, re.MULTILINE)[1])
    expected_stages = {cmd: n for n, cmd in enumerate(SETUP_COMMANDS, start=1)}
    expected_stages["unsupported"] = 5
    assert cpu.memory[stage_ptr] == expected_stages.get(mode, 0), (mode, cpu.memory[stage_ptr])
    assert commands[-2:] == [b"ATH", b"ATF0X0S40=127S45=0"]
    print(f"ok - {mode}")


if __name__ == "__main__":
    for scenario in ("complete", "crc", "wrong-id", "unsupported", "no-dot", "short", *SETUP_COMMANDS):
        run(scenario)
