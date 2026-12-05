"""Run the new infrared transports against loopback-style LAN fixtures only."""
from contextlib import ExitStack
import http.server
import json
import socketserver
import subprocess
import threading
from urllib.parse import unquote


class Emitter(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        server = self.server
        path = unquote(self.path)
        if path == "/messages" and server.mode in ("raw", "us"):
            assert self.headers["X-Requested-With"]
            server.reads += 1
            # Identical stale reads on Remo must not be learned.
            stale = server.reads <= (2 if server.mode == "us" else 1)
            reply = {"format": server.mode, "freq": 38, "data": [2100 if stale else 4200, 1800, 950]}
        elif path == "/button/" + server.mode:
            ident = "button/Otoha HK Power On" if server.mode == "Otoha HK Power On" else "button-otoha_hk_power_on"
            reply = {"id": ident, "internal": False}
        else:
            self.send_error(404)
            return
        self.send_response(200)
        self.end_headers()
        self.wfile.write(json.dumps(reply).encode())

    def do_POST(self):
        path = unquote(self.path)
        if self.server.mode in ("raw", "us"):
            assert path == "/messages" and self.headers["X-Requested-With"]
            body = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
            assert body == {"format": self.server.mode, "freq": 38, "data": [4200, 1800, 950]}
        else:
            assert path == "/button/" + self.server.mode + "/press"
        self.server.writes += 1
        self.send_response(200)
        self.end_headers()

    def log_message(self, *args):
        pass


class GlobalCache(socketserver.StreamRequestHandler):
    def handle(self):
        cmd = bytearray()
        for byte in iter(lambda: self.rfile.read(1), b""):
            if byte != b"\r":
                cmd.extend(byte)
                continue
            text = cmd.decode()
            if text.startswith("get_IR,"):
                self.wfile.write(("IR," + text.split(",")[1] + ",IR\r").encode())
            elif text == "get_IRL":
                self.wfile.write(b"IR Learner Enabled\rsendir,1:1,1,38400,1,1,37,12,30,90\r")
            else:
                self.server.writes.append(text)
                output = text.split(",")[1]
                self.wfile.write(f"completeir,{output},1\r".encode())
            cmd.clear()


def verify(binary, host, rm_fixture):
    with ExitStack() as stack:
        http_emitters = []
        for mode in ("raw", "us", "Otoha HK Power On", "otoha_hk_power_on"):
            server = stack.enter_context(http.server.ThreadingHTTPServer((host, 0), Emitter))
            server.mode, server.writes, server.reads = mode, 0, 0
            http_emitters.append(server)
        gc = stack.enter_context(socketserver.ThreadingTCPServer((host, 0), GlobalCache))
        gc.writes = []
        rm = stack.enter_context(rm_fixture(0x2737, "001122334455"))
        for server in [*http_emitters, gc, rm]:
            threading.Thread(target=server.serve_forever, daemon=True).start()
            stack.callback(server.shutdown)
        subprocess.run([str(binary), "--ir-expansion", host, *[str(s.server_port) for s in http_emitters],
                        str(gc.server_address[1]), str(rm.server_address[1])], timeout=25, check=True)
        assert [data[4] for data in rm.sent] == [0x11, 0x12, 0x12, 0x12, 0x13]
        assert [s.writes for s in http_emitters] == [2, 1, 1, 1]
        assert [s.reads for s in http_emitters[:2]] == [2, 3]
        assert [cmd.split(",")[1] for cmd in gc.writes] == ["2:1", "4:1", "1:1", "1:1"]
        assert gc.writes[2] == "sendir,1:1,1,38400,1,1,37,12,30,90"
    print("Verified IR handset persistence and directed replay, HTTP learning, ESPHome and Global Caché IR commands.")
