"""A HEOS CLI household with two local zones, a remote speaker and an unaddressed player."""
import json
import socketserver
import subprocess
import threading
from urllib.parse import parse_qs, urlsplit


class Control(socketserver.StreamRequestHandler):
    def handle(self):
        while wire := self.rfile.readline():
            assert wire.startswith(b"heos://player/") and wire.endswith(b"\r\n")
            url = urlsplit(wire.decode().strip())
            cmd = url.path[1:]
            args = {k: v[0] for k, v in parse_qs(url.query).items()}
            host = self.server.server_address[0]
            message, payload = "", None
            if cmd == "get_players":
                local = dict(name="Listening room", pid=-42, model="HEOS Drive", lineout=1, serial="DRIVE001", ip=host)
                if self.server.grouped:
                    local["gid"] = 921
                payload = [
                    dict(name="Another room", pid=921, model="HEOS 5", ip="192.0.2.2"),
                    dict(name="Unknown address", pid=7, model="HEOS Link", lineout=2, serial="OTHERANCHOR"),
                    local, dict(name="Line out", pid="18", model="HEOS Drive", lineout="2", serial="DRIVE001", ip=host)]
            else:
                pid = args["pid"]
                assert pid in ("-42", "18") or (pid == "7" and cmd == "get_play_state"), "Unexpected household target"
                message = f"pid={pid}"
                if cmd == "get_play_state":
                    message += "&state=pause"
                elif cmd == "get_volume":
                    assert pid == "-42"
                    message += "&level=37"
                elif cmd == "get_mute":
                    assert pid == "-42"
                    message += "&state=off"
                else:
                    assert pid == "-42" and cmd in ("volume_up", "volume_down", "toggle_mute", "set_play_state", "play_previous", "play_next")
                    self.server.writes.append((cmd, args))
                    if cmd.startswith("volume_"):
                        message += "&step=" + args["step"]
                    if cmd == "set_play_state":
                        message += "&state=" + args["state"]
                    if cmd == "toggle_mute" and self.server.grouped:
                        message = "pid=921"
                    if cmd == "play_previous":
                        self.server.grouped = True
            header = dict(command="player/" + cmd, result="success", message=message)
            response = dict(heos=header)
            if payload is not None:
                response["payload"] = payload
            responses = [dict(heos=dict(command="event/players_changed", result="success", message=""))]
            if cmd == "get_players":
                responses.append(dict(heos=dict(command=header["command"], result="success", message="command under process")))
            responses.append(response)
            data = b"".join(json.dumps(item).encode() + b"\r\n" for item in responses)
            self.wfile.write(data[:13])
            self.wfile.write(data[13:])


def verify(binary, host):
    with socketserver.ThreadingTCPServer((host, 0), Control) as server:
        server.daemon_threads = True
        server.writes, server.grouped = [], False
        threading.Thread(target=server.serve_forever, kwargs={"poll_interval": 0.02}, daemon=True).start()
        try:
            subprocess.run([str(binary), "--heos", host, str(server.server_address[1])], check=True, timeout=20)
            assert server.writes == [
                ("volume_up", {"pid": "-42", "step": "1"}), ("volume_down", {"pid": "-42", "step": "1"}),
                ("toggle_mute", {"pid": "-42"}), ("set_play_state", {"pid": "-42", "state": "play"}),
                ("set_play_state", {"pid": "-42", "state": "pause"}), ("play_next", {"pid": "-42"}),
                ("play_previous", {"pid": "-42"}), ("toggle_mute", {"pid": "-42"})], server.writes
        finally:
            server.shutdown()
    print("Verified HEOS multi-zone discovery, signed player IDs, playback, volume, grouped/fixed restrictions and acknowledgements.")
