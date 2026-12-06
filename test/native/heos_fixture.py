"""A HEOS CLI household with two local zones, a remote speaker and an unaddressed player."""
import http.server
import json
import os
import socketserver
import subprocess
import threading
from urllib.parse import parse_qs, urlsplit

from response_delay import CommandReplies


class Control(socketserver.StreamRequestHandler):
    def handle(self):
        while wire := self.rfile.readline():
            assert wire.startswith(b"heos://player/") and wire.endswith(b"\r\n")
            url = urlsplit(wire.decode().strip())
            cmd = url.path[1:]
            args = {k: v[0] for k, v in parse_qs(url.query).items()}
            host = self.server.server_address[0]
            message, payload = "", None
            if self.server.rooms == "offline":
                return
            if cmd == "get_players":
                local = dict(name="Listening room", pid=-42, model="HEOS Drive", lineout=1, serial="DRIVE001", ip=host)
                if self.server.grouped:
                    local["gid"] = 921
                line = dict(name="Line out", pid="18", model="HEOS Drive", lineout="2", serial="DRIVE001", ip=host)
                if self.server.rooms in ("one-usable", "none-usable"):
                    line["gid"] = 921
                if self.server.rooms == "none-usable":
                    local.update(lineout=2, gid=921)
                payload = [
                    dict(name="Another room", pid=921, model="HEOS 5", ip="192.0.2.2"),
                    dict(name="Unknown address", pid=7, model="HEOS Link", lineout=2, serial="OTHERANCHOR"),
                    local]
                if self.server.rooms != "single":
                    payload.append(line)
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
                elif cmd == "get_now_playing_media":
                    if pid == "18":
                        self.server.media_checks += 1
                        payload = dict(type="station", sid="5")
                        if self.server.media_checks == 1:
                            message = "pid=921"
                        elif self.server.media_checks == 2:
                            payload = ["malformed"]
                    else:
                        payload = dict(type="station", sid=1027) if self.server.television else dict(type="song", sid=1024)
                elif pid == "18":
                    assert cmd == "play_next", "Only a supported station command can reach the line-out zone"
                    self.server.replies.record((cmd, args))
                else:
                    assert pid == "-42" and cmd in ("volume_up", "volume_down", "toggle_mute", "set_play_state", "play_previous", "play_next")
                    if cmd.startswith("volume_"):
                        message += "&step=" + args["step"]
                    if cmd == "set_play_state":
                        message += "&state=" + args["state"]
                        if self.server.television and args["state"] == "play":
                            self.server.grouped = True
                    if cmd == "toggle_mute" and self.server.grouped:
                        message = "pid=921"
                    if cmd == "play_previous":
                        self.server.television = True
                    self.server.replies.record((cmd, args))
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


class Chassis(http.server.BaseHTTPRequestHandler):
    """A shared renderer can still answer SOAP when all local HEOS outputs are unavailable."""
    def reply(self, body):
        data = body.encode()
        self.send_response(200)
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def do_GET(self):
        if self.path == "/service.xml":
            self.reply("<scpd><actionList><action><name>GetTransportInfo</name></action>"
                       "<action><name>Play</name></action></actionList></scpd>")
            return
        mode = self.path.strip("/")
        assert mode in ("one-usable", "none-usable", "single", "offline")
        self.server.cli.rooms = mode
        self.reply("<root><device><deviceType>urn:schemas-upnp-org:device:MediaRenderer:1</deviceType>"
                   "<manufacturer>Denon</manufacturer><modelName>HEOS Drive</modelName><UDN>uuid:drive</UDN>"
                   "<serialNumber>DRIVE001</serialNumber><serviceList><service>"
                   "<serviceType>urn:schemas-upnp-org:service:AVTransport:1</serviceType>"
                   "<controlURL>/transport</controlURL><SCPDURL>/service.xml</SCPDURL>"
                   "</service></serviceList></device></root>")

    def do_POST(self):
        assert self.path == "/transport" and "GetTransportInfo" in self.headers["SOAPAction"]
        self.reply('<s:Envelope xmlns:s="http://schemas.xmlsoap.org/soap/envelope/"><s:Body>'
                   '<GetTransportInfoResponse><CurrentTransportState>STOPPED</CurrentTransportState>'
                   '</GetTransportInfoResponse></s:Body></s:Envelope>')

    def log_message(self, *_):
        pass


def verify(binary, host):
    with socketserver.ThreadingTCPServer((host, 0), Control) as server, \
            http.server.ThreadingHTTPServer((host, 0), Chassis) as descriptor:
        server.daemon_threads = True
        server.rooms = "both"
        server.media_checks = 0
        server.replies = CommandReplies()
        server.grouped, server.television = False, False
        descriptor.cli = server
        for service in (server, descriptor):
            threading.Thread(target=service.serve_forever, kwargs={"poll_interval": 0.02}, daemon=True).start()
        try:
            env = dict(os.environ, OTOHA_FIXTURE_HEOS_PORT=str(server.server_address[1]),
                       OTOHA_FIXTURE_HEOS_DESCRIPTOR=f"http://{host}:{descriptor.server_port}")
            subprocess.run([str(binary), "--heos", host, str(server.server_address[1])], env=env, check=True, timeout=25)
            server.replies.verify("HEOS Drive", [
                ("play_next", {"pid": "18"}),
                ("volume_up", {"pid": "-42", "step": "1"}), ("volume_down", {"pid": "-42", "step": "1"}),
                ("toggle_mute", {"pid": "-42"}), ("set_play_state", {"pid": "-42", "state": "play"}),
                ("set_play_state", {"pid": "-42", "state": "pause"}), ("play_next", {"pid": "-42"}),
                ("play_previous", {"pid": "-42"}), ("volume_up", {"pid": "-42", "step": "1"}),
                ("set_play_state", {"pid": "-42", "state": "play"}), ("toggle_mute", {"pid": "-42"})])
        finally:
            server.shutdown()
            descriptor.shutdown()
    print("Verified HEOS multi-zone discovery, signed player IDs, playback, volume, grouped/fixed restrictions and acknowledgements.")
