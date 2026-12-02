#!/usr/bin/env python3
"""Serve byte-identical Gopher replies for the X16 diagnostic on a trusted LAN."""
import argparse
import socketserver
import time

PAYLOAD = b"".join(
    f"iDiagnostic line {number:03d} - {'0123456789' * 4}\t\tinvalid\t0\r\n".encode("ascii")
    for number in range(64)
) + b".\r\n"


PROBE = b"iX16NET GOPHER FIXTURE 1\t\tinvalid\t0\r\n.\r\n"
NO_DOT = PAYLOAD[:-3]
SHORT = NO_DOT[:-76]

def menu(link):
    return b"1Follow this link\t" + link + b"\tlocalhost\t70\r\n" + PAYLOAD

COMPARE = {
    b"/menu": menu(b"/next"),
    b"/next": PAYLOAD,
    b"/gap": menu(b"/after-gap"),
    b"/after-gap": PAYLOAD,
}


TIMING = {
    b"/timing-fast": (False, False),
    b"/timing-close": (False, True),
    b"/timing-gap": (True, False),
    b"/timing-gap-close": (True, True),
}


def digest(data):
    value = 0
    for byte in data:
        value = (((value << 1) | (value >> 15)) + byte) & 0xFFFF
    return value


class Handler(socketserver.StreamRequestHandler):
    def handle(self):
        self.request.settimeout(5)
        try:
            selector = self.rfile.readline(258)
            route = selector.removesuffix(b"\r\n")
            if self.server.log_requests:
                print(f"{self.client_address[0]} selector {selector!r}", flush=True)
            if selector.endswith(b"\r\n"):
                if route == b"/x16net-fixture":
                    self.request.sendall(PROBE)
                    return
                if route in TIMING:
                    gap, hold = TIMING[route]
                    if gap:
                        self.request.sendall(PAYLOAD[:185])
                        time.sleep(0.75)
                    self.request.sendall(PAYLOAD[185:] if gap else PAYLOAD)
                    if hold:
                        time.sleep(0.75)
                    return
                if route == b"/cut":
                    self.request.sendall(PAYLOAD[:4476])
                    return
                if route == b"/lab":
                    address, port = self.request.getsockname()
                    self.request.sendall(
                        (f"1Replay the short response\t/cut\t{address}\t{port}\r\n"
                         f"1Open the full response\t/timing-fast\t{address}\t{port}\r\n.\r\n").encode("ascii")
                    )
                    return
            if route in COMPARE and selector.endswith(b"\r\n"):
                payload = COMPARE[route]
                if route in (b"/gap", b"/after-gap"):
                    time.sleep(0.25)
                    self.request.sendall(payload[:185])
                    time.sleep(0.75)
                    payload = payload[185:]
                self.request.sendall(payload)
                return
            reply = {
                b"/fast\r\n": PAYLOAD, b"/slow\r\n": PAYLOAD,
                b"/nodot\r\n": NO_DOT, b"/short\r\n": SHORT,
            }.get(selector)
            if reply is not None:
                self.request.sendall(reply)
                if selector == b"/slow\r\n":
                    time.sleep(0.75)
        except (ConnectionError, TimeoutError):
            pass


class Server(socketserver.ThreadingTCPServer):
    allow_reuse_address = True
    daemon_threads = True
    log_requests = False


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--bind", required=True, help="LAN IPv4 address of this computer")
    parser.add_argument("--port", type=int, default=7070)
    args = parser.parse_args()
    with Server((args.bind, args.port), Handler) as server:
        server.log_requests = True
        print(f"Put @{args.bind}:{server.server_address[1]} in FIXTURE.CFG on the X16 SD card.")
        print(f"Listening for the GDIAG comparison. Ctrl+C stops.")
        try:
            server.serve_forever()
        except KeyboardInterrupt:
            pass


if __name__ == "__main__":
    main()
