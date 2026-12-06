"""Run Otoha's SoundTouch manual discovery, remote and Control Center against a local fixture."""
import http.server
import subprocess
import threading
import xml.etree.ElementTree as ET


class SoundTouch(http.server.BaseHTTPRequestHandler):
    def reply(self, body, code=200):
        data = body.encode()
        self.send_response(code)
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def do_GET(self):
        s = self.server
        identifier = 'deviceID="' + s.mac + '"'
        if self.path == "/info":
            self.reply(f'<info {identifier}><name>Kitchen</name><type>Lifestyle 650</type></info>')
        elif self.path == "/volume":
            self.reply(f'<volume {identifier}><targetvolume>{s.level}</targetvolume>'
                       f'<actualvolume>{s.level}</actualvolume><muteenabled>false</muteenabled></volume>')
        elif self.path == "/sources":
            self.reply(f'<sources {identifier}><sourceItem source="AUX" sourceAccount="AUX" status="READY">Aux</sourceItem>'
                       '<sourceItem source="BLUETOOTH" status="READY">Bluetooth</sourceItem>'
                       '<sourceItem source="PRODUCT" sourceAccount="TV" status="READY">TV</sourceItem>'
                       '<sourceItem source="PRODUCT" sourceAccount="HDMI_1" status="UNAVAILABLE">HDMI</sourceItem>'
                       '<sourceItem source="SPOTIFY" status="READY">Account</sourceItem></sources>')
        elif self.path == "/fixture/wrong-state-id":
            s.wrong_state_id = True
            self.reply("<status>OK</status>")
        elif self.path == s.state_path:
            if s.wrong_state_id:
                identifier = 'deviceID="001122AABBCC"'
            self.reply(f'<nowPlaying {identifier} source="{s.source}"/>')
        elif self.path == "/fixture/replaced":
            s.mac = "001122AABBCC"
            self.reply("<status>OK</status>")
        else:
            self.reply("", 404)

    def do_POST(self):
        state = self.server
        msg = ET.fromstring(self.rfile.read(int(self.headers["Content-Length"])))
        if self.path == "/volume":
            state.level = int(msg.text)
            state.events.append(("volume", state.source, state.level))
        elif self.path == "/key":
            assert msg.attrib["sender"] == "Gabbo"
            state.events.append(("key", msg.text, msg.attrib["state"]))
            if msg.text == "POWER" and msg.attrib["state"] == "release":
                state.source = "AUX" if state.source == "STANDBY" else "STANDBY"
        elif self.path == "/select":
            state.events.append(("source", msg.attrib))
            if msg.attrib.get("source") == "BLUETOOTH":
                self.reply('<errors><error name="NOT_AVAILABLE"/></errors>')
                return
            state.source = msg.attrib["source"]
        else:
            self.reply("", 404)
            return
        self.reply("<status>" + self.path + "</status>")

    def log_message(self, *args):
        pass


def verify(binary, host):
    for state_path in ("/now_playing", "/nowPlaying"):
        verify_state_path(binary, host, state_path)
    print("Verified SoundTouch power checks with both firmware endpoint spellings.")


def verify_state_path(binary, host, state_path):
    with http.server.ThreadingHTTPServer((host, 0), SoundTouch) as server:
        server.mac, server.source, server.level = "001122334455", "AIRPLAY", 12
        server.state_path = state_path
        server.wrong_state_id = False
        server.events = []
        threading.Thread(target=server.serve_forever, daemon=True).start()
        try:
            subprocess.run([str(binary), "--soundtouch", "http://%s:%d/info" % server.server_address],
                           check=True, timeout=45)
            power = [("key", "POWER", "press"), ("key", "POWER", "release")]
            assert server.events == ([("volume", "AIRPLAY", 13)] + power * 2 +
                                     [("volume", "AUX", n) for n in (12, 11, 10, 9)] + [
                                      ("key", "MUTE", "press"), ("key", "MUTE", "release"),
                                      ("source", {"source": "AUX", "sourceAccount": "AUX"}),
                                      ("source", {"source": "PRODUCT", "sourceAccount": "TV"}),
                                      ("volume", "PRODUCT", 10),
                                      ("source", {"source": "BLUETOOTH"})]), server.events
        finally:
            server.shutdown()
    print("Verified SoundTouch identity, power-state checks, local sources, volume, mute and Control Center.")
