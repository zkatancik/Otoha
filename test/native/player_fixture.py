"""Exercise the native BluOS and UPnP clients with isolated LAN services."""
import http.server
import subprocess
import threading
import xml.etree.ElementTree as ET
from urllib.parse import parse_qs, urlsplit


class Player(http.server.BaseHTTPRequestHandler):
    def reply(self, body, status=200):
        data = body.encode()
        self.send_response(status)
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def do_GET(self):
        s = self.server
        u = urlsplit(self.path)
        q = parse_qs(u.query)
        if u.path == "/replace":
            s.replaced = True
            return self.reply("")
        if s.family.startswith("bluos"):
            if u.path == "/SyncStatus":
                mac = "00:11:22:33:44:66" if s.replaced else "00:11:22:33:44:55"
                return self.reply(f'<SyncStatus volume="{s.level}" name="Kitchen" modelName="NODE" mac="{mac}"/>')
            if u.path == "/Status":
                return self.reply('<status><state>pause</state></status>')
            if u.path == "/Volume":
                if q:
                    assert q["tell_slaves"] == ["0"]
                    if "db" in q:
                        s.level += int(q["db"][0])
                    else:
                        s.muted = int(q["mute"][0])
                    s.commands.append(u.path)
                return self.reply(f'<volume mute="{s.muted}">{s.level}</volume>')
            if u.path in ("/Play", "/Pause", "/Skip", "/Back"):
                s.commands.append(u.path)
                return self.reply('<id>1</id>' if u.path in ("/Skip", "/Back") else '<state>play</state>')
        elif u.path in ("/device", "/server", "/foreign"):
            kind = "MediaServer" if u.path == "/server" else "MediaRenderer"
            uid = "other" if s.replaced else "renderer"
            services = ""
            prefix = "urn:schemas-upnp-org:service:"
            definitions = [("RenderingControl", "rc"), ("AVTransport", "av")]
            if s.family == "openhome":
                kind, prefix = "Source", "urn:av-openhome-org:service:"
                definitions = [] if u.path == "/server" else [("Volume", "volume"), ("Playlist", "playlist")]
            for name, short in definitions:
                endpoint = f"http://203.0.113.1/{short}" if u.path == "/foreign" else f"/ctl/{short}"
                services += f'<service><serviceType>{prefix}{name}:1</serviceType><controlURL>{endpoint}</controlURL><SCPDURL>/defs/{short}</SCPDURL></service>'
            return self.reply(f'<root><device><manufacturer>Test</manufacturer><modelName>Audio</modelName><deviceList><device>'
                              f'<deviceType>urn:schemas-upnp-org:device:{kind}:1</deviceType><friendlyName>Kitchen</friendlyName>'
                              f'<UDN>uuid:{uid}</UDN><serviceList>{services}</serviceList></device></deviceList></device></root>')
        elif u.path.startswith("/defs/"):
            actions = {"rc": "GetVolume SetVolume GetMute SetMute", "av": "GetTransportInfo Play Pause Next Previous",
                       "volume": "Volume VolumeInc VolumeDec VolumeLimit Mute SetMute", "playlist": "TransportState Play Pause Next Previous"}[u.path.rsplit("/",1)[1]].split()
            return self.reply('<scpd><actionList>' + ''.join(f'<action><name>{a}</name></action>' for a in actions) +
                              '</actionList><serviceStateTable><stateVariable><name>Volume</name><allowedValueRange>'
                              '<minimum>0</minimum><maximum>50</maximum><step>2</step></allowedValueRange></stateVariable></serviceStateTable></scpd>')
        self.reply("", 404)

    def do_POST(self):
        s = self.server
        service, action = self.headers["SOAPAction"].strip('"').split("#")
        root = ET.fromstring(self.rfile.read(int(self.headers["Content-Length"])))
        request = root.find(".//{" + service + "}" + action)
        assert request is not None
        assert request.findtext("InstanceID") == (None if s.family == "openhome" else "0")
        fields = ""
        if self.path == "/ctl/volume":
            if action in ("VolumeInc", "VolumeDec"):
                s.level += 1 if action == "VolumeInc" else -1
                s.commands.append((action,s.level))
            elif action == "SetMute":
                s.muted = int(request.findtext("Value"))
                s.commands.append((action,s.muted))
            else:
                values = {"Volume": s.level, "VolumeLimit": 100, "Mute": s.muted}
                fields = f"<Value>{values[action]}</Value>"
        elif action == "TransportState":
            fields = "<Value>Playing</Value>"
        elif self.path == "/ctl/rc":
            assert request.findtext("Channel") == "Master"
            if action == "GetVolume": fields = f"<CurrentVolume>{s.level}</CurrentVolume>"
            if action == "GetMute": fields = f"<CurrentMute>{s.muted}</CurrentMute>"
            if action == "SetVolume":
                s.level = int(request.findtext("DesiredVolume"))
                s.commands.append((action, s.level))
            if action == "SetMute":
                s.muted = int(request.findtext("DesiredMute"))
                s.commands.append((action, s.muted))
        elif action == "GetTransportInfo":
            fields = "<CurrentTransportState>STOPPED</CurrentTransportState>"
        else:
            s.commands.append(action)
        self.reply(f'<s:Envelope xmlns:s="http://schemas.xmlsoap.org/soap/envelope/"><s:Body><u:{action}Response xmlns:u="{service}">{fields}</u:{action}Response></s:Body></s:Envelope>')

    def log_message(self, *args):
        pass


def verify(binary, host):
    for family in ("bluos", "bluos-fixed", "upnp", "openhome"):
        with http.server.ThreadingHTTPServer((host, 0), Player) as server:
            server.family, server.replaced, server.muted, server.commands = family, False, 0, []
            server.level = -1 if family == "bluos-fixed" else 20
            threading.Thread(target=server.serve_forever, daemon=True).start()
            try:
                url = "http://%s:%s/device" % server.server_address
                subprocess.run([str(binary), "--player", url, family], check=True, timeout=20)
                if family == "upnp":
                    expected = [("SetVolume", 22), ("SetVolume", 20), ("SetMute", 1), ("SetMute", 0), "Play", "Pause", "Next", "Previous"]
                elif family == "openhome":
                    expected = [("VolumeInc",21), ("VolumeDec",20), ("SetMute",1), ("SetMute",0), "Play", "Pause", "Next", "Previous"]
                else:
                    expected = ([] if family == "bluos-fixed" else ["/Volume"] * 4) + ["/Play", "/Pause", "/Skip", "/Back"]
                assert server.commands == expected, (family, server.commands)
            finally:
                server.shutdown()
    print("Verified native BluOS and embedded UPnP/OpenHome renderers, fixed output, advertised volume steps and target identity.")
