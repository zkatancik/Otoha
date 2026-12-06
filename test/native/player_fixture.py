"""Exercise the native BluOS and UPnP clients with isolated LAN services."""
import http.server
import json
from pathlib import Path
from xml.sax.saxutils import escape
import subprocess
import threading
import xml.etree.ElementTree as ET
from urllib.parse import parse_qs, urlsplit

from response_delay import CommandReplies


# Pre-write and returned local-output states. The request trace independently checks the sign and target.
BLUOS_VOLUME_REPLIES = {
    "reverse-percent": ('<volume>20</volume>', '<volume>19</volume>'),
    "reverse-db": ('<volume db="-30">20</volume>', '<volume db="-29">20</volume>'),
    "same-db": ('<volume db="-30">20</volume>', '<volume db="-30">20</volume>'),
    "rounded-percent": ('<volume>20</volume>', '<volume>20</volume>'),
    "partial-step": ('<volume db="-30.3">20</volume>', '<volume db="-30">20</volume>'),
    "maximum": ('<volume db="0">100</volume>', '<volume db="0">100</volume>'),
    "minimum": ('<volume db="-80">0</volume>', '<volume db="-80">0</volume>'),
    "muted-level": ('<volume mute="1" db="-100" muteDb="-43.1" muteVolume="11">0</volume>',
                    '<volume mute="1" db="-100" muteDb="-44.1" muteVolume="10">0</volume>'),
    "muted-reverse": ('<volume mute="1" db="-100" muteDb="-43.1" muteVolume="11">0</volume>',
                      '<volume mute="1" db="-100" muteDb="-42.1" muteVolume="12">0</volume>'),
}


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
        if s.family == "sonos" and u.path.startswith("/sonos-volume/"):
            s.mode = u.path.rsplit("/", 1)[1]
            s.level = {"at-maximum": 100, "at-minimum": 0}.get(s.mode, 20)
            s.stale_level = None
            return self.reply("")
        if u.path in ("/tv", "/fixed", "/music", "/zero-limit"):
            s.mode = u.path[1:]
            return self.reply("")
        if s.family.startswith("bluos"):
            if u.path.startswith("/fixture/volume/"):
                case = u.path.rsplit("/", 1)[1]
                assert case in BLUOS_VOLUME_REPLIES
                s.volume_case = case
                s.level = int(ET.fromstring(BLUOS_VOLUME_REPLIES[case][0]).text)
                return self.reply("")
            if u.path == "/fixture/tv":
                s.television = True
                return self.reply("")
            if u.path == "/fixture/fixed":
                s.level = -1
                return self.reply("")
            if u.path == "/SyncStatus":
                mac = "00:11:22:33:44:66" if s.replaced else "00:11:22:33:44:55"
                master = '<master port="11000">192.0.2.2</master>' if s.television else ""
                return self.reply(f'<SyncStatus volume="{s.level}" name="Kitchen" modelName="NODE" mac="{mac}">{master}</SyncStatus>')
            if u.path == "/Status":
                if s.television:
                    return self.reply('<status><state>stream</state><streamUrl>Capture:spdif</streamUrl></status>')
                return self.reply('<status><state>pause</state></status>')
            if u.path == "/Volume":
                if q:
                    assert q.pop("tell_slaves") == ["0"], "Only the addressed player may change"
                    (parameter, values), = q.items()
                    raw_value, = values
                    value = int(raw_value)
                    if s.volume_case:
                        s.replies.record((s.volume_case, parameter, value))
                        return self.reply(BLUOS_VOLUME_REPLIES[s.volume_case][1])
                    if parameter == "db":
                        s.level += value
                    else:
                        assert parameter == "mute" and value in (0, 1)
                        if not s.television:
                            s.muted = value
                    source = "grouped optical" if s.television else "music"
                    s.replies.record((source, parameter, value, s.level, s.muted))
                elif s.volume_case:
                    return self.reply(BLUOS_VOLUME_REPLIES[s.volume_case][0])
                return self.reply(f'<volume mute="{s.muted}">{s.level}</volume>')
            if u.path in ("/Play", "/Pause", "/Skip", "/Back"):
                s.replies.record(u.path)
                if u.path in ("/Skip", "/Back"):
                    return self.reply("<id>1</id>")
                return self.reply("<state>stream</state>" if s.television else f"<state>{u.path[1:].lower()}</state>")
        elif u.path in ("/device", "/server", "/foreign"):
            kind = "MediaServer" if u.path == "/server" else "MediaRenderer"
            uid = "other" if s.replaced else "renderer"
            services = ""
            definitions = [("RenderingControl", "rc"), ("AVTransport", "av")]
            if s.family.startswith("openhome"):
                kind = "Source"
                definitions = [] if u.path == "/server" else [("Volume", "volume"), ("Playlist", "playlist")]
                if s.family == "openhome-mixed" and definitions:
                    definitions.append(("RenderingControl", "rc"))
            for name, short in definitions:
                prefix = "urn:av-openhome-org:service:" if short in ("volume", "playlist") else "urn:schemas-upnp-org:service:"
                version = 2 if s.family == "openhome-mixed" and short == "volume" else 1
                endpoint = f"http://203.0.113.1/{short}" if u.path == "/foreign" else f"/ctl/{short}"
                services += f'<service><serviceType>{prefix}{name}:{version}</serviceType><controlURL>{endpoint}</controlURL><SCPDURL>/defs/{short}</SCPDURL></service>'
            maker = "Sonos, Inc." if s.family == "sonos" else "Test"
            return self.reply(f'<root><device><manufacturer>{maker}</manufacturer><modelName>Audio</modelName><deviceList><device>'
                              f'<deviceType>urn:schemas-upnp-org:device:{kind}:1</deviceType><friendlyName>Kitchen</friendlyName>'
                              f'<UDN>uuid:{uid}</UDN><serviceList>{services}</serviceList></device></deviceList></device></root>')
        elif u.path.startswith("/defs/"):
            actions = {"rc": "GetVolume SetVolume GetMute SetMute", "av": "GetTransportInfo Play Pause Next Previous",
                       "volume": "Volume VolumeInc VolumeDec VolumeLimit Mute SetMute", "playlist": "TransportState Play Pause Next Previous"}[u.path.rsplit("/",1)[1]].split()
            if s.family == "sonos":
                actions += ["SetRelativeVolume", "GetOutputFixed"] if u.path == "/defs/rc" else ["GetCurrentTransportActions"]
            if s.family == "openhome-mixed" and u.path == "/defs/volume":
                actions.append("UnityGain")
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
        assert request.findtext("InstanceID") == (None if "av-openhome-org" in service else "0")
        fields = ""
        if self.path == "/ctl/volume":
            if action in ("VolumeInc", "VolumeDec"):
                s.level += 1 if action == "VolumeInc" else -1
                s.replies.record((action,s.level))
            elif action == "SetMute":
                s.muted = int(request.findtext("Value"))
                s.replies.record((action,s.muted))
            else:
                values = {"Volume": s.level, "VolumeLimit": 0 if s.mode == "zero-limit" else 100, "Mute": s.muted, "UnityGain": int(s.mode == "fixed")}
                fields = f"<Value>{values[action]}</Value>"
        elif action == "TransportState":
            fields = "<Value>Playing</Value>"
        elif action == "GetCurrentTransportActions":
            fields = "<Actions>" + ("Play, Pause, Next, Previous" if s.mode == "music" else "") + "</Actions>"
        elif action == "GetOutputFixed":
            assert request.find("Channel") is None
            fields = f"<CurrentFixed>{int(s.mode == 'fixed')}</CurrentFixed>"
        elif self.path == "/ctl/rc":
            assert request.findtext("Channel") == "Master"
            if action == "GetVolume":
                level = s.stale_level if s.stale_level is not None else s.level
                s.stale_level = None
                fields = f"<CurrentVolume>{level}</CurrentVolume>"
            if action == "GetMute": fields = f"<CurrentMute>{s.muted}</CurrentMute>"
            if action == "SetVolume":
                requested = int(request.findtext("DesiredVolume"))
                if s.mode != "fixed":
                    s.level = requested
                s.replies.record((action, requested))
            if action == "SetRelativeVolume":
                delta = int(request.findtext("Adjustment"))
                if s.mode == "concurrent-up":
                    s.level += 1  # Another controller adjusted the room after Otoha's read.
                previous = s.level
                requested = min(100, max(0, previous + delta))
                if s.mode not in ("ignored-write", "unchanged"):
                    s.level = requested
                if s.mode == "delayed-readback":
                    s.stale_level = previous
                reported = {"wrong-reply": previous - delta, "ignored-write": requested}.get(s.mode, s.level)
                fields = f"<NewVolume>{reported}</NewVolume>"
                s.replies.record((action, s.mode, delta, s.level, reported))
            if action == "SetMute":
                s.muted = int(request.findtext("DesiredMute"))
                s.replies.record((action, s.muted))
        elif action == "GetTransportInfo":
            fields = "<CurrentTransportState>STOPPED</CurrentTransportState>"
        else:
            s.replies.record(action)
        self.reply(f'<s:Envelope xmlns:s="http://schemas.xmlsoap.org/soap/envelope/"><s:Body><u:{action}Response xmlns:u="{service}">{fields}</u:{action}Response></s:Body></s:Envelope>')

    def log_message(self, *args):
        pass


class CapturedSonos(Player):
    def do_GET(self):
        capture, services = self.server.capture, self.server.services
        if self.path == "/device":
            uid = "replacement" if self.server.replaced else capture["model"]
            entries = "".join(f'<service><serviceType>{escape(s["serviceType"])}</serviceType>'
                              f'<SCPDURL>{escape(s["discoveryUri"])}</SCPDURL><controlURL>{escape(s["controlURL"])}</controlURL></service>'
                              for s in services)
            return self.reply(f'<root><device><manufacturer>Sonos, Inc.</manufacturer><modelName>{escape(capture["modelDescription"])}</modelName>'
                              '<deviceList><device><deviceType>urn:schemas-upnp-org:device:MediaRenderer:1</deviceType>'
                              f'<UDN>uuid:{escape(uid)}</UDN><serviceList>{entries}</serviceList></device></deviceList></device></root>')
        for service in services:
            if self.path == service["discoveryUri"]:
                actions = "".join(f'<action><name>{escape(action["name"])}</name></action>' for action in service["actions"])
                return self.reply(f'<scpd><actionList>{actions}</actionList></scpd>')
        super().do_GET()

    def do_POST(self):
        routes = {"RenderingControl": "/ctl/rc", "AVTransport": "/ctl/av"}
        self.path = next(routes[s["name"]] for s in self.server.services if self.path == s["controlURL"])
        super().do_POST()


def replay_sonos(binary, host, directory):
    models = "S1 S3 S6 S9 S13 S14 S16 S17 S18 S21 S27 S33 S36 S38 S39".split()
    verified = set()
    for model in models:
        capture = json.loads((Path(directory) / f"sonos-{model}-2.json").read_text())
        assert capture["model"] == model, (model, capture["model"])
        rendering = next(s for s in capture["services"] if s["name"] == "RenderingControl")
        actions = {a["name"]: a for a in rendering["actions"]}
        for name, direction, field, variable in [
            ("GetVolume", "outputs", "CurrentVolume", "Volume"),
            ("SetRelativeVolume", "inputs", "Adjustment", "A_ARG_TYPE_VolumeAdjustment"),
            ("SetRelativeVolume", "outputs", "NewVolume", "Volume"),
        ]:
            argument = next(a for a in actions[name][direction] if a["name"] == field)
            assert argument["relatedStateVariableName"] == variable, (model, name, argument)
        verify(binary, host, ("sonos",), capture=capture)
        verified.add(capture["model"])
    print(f"Replayed {len(verified)} Sonos and IKEA service descriptions.")
    return verified


def verify(binary, host, families=("bluos", "bluos-fixed", "upnp", "openhome", "openhome-mixed", "sonos"), capture=None):
    for family in families:
        with http.server.ThreadingHTTPServer((host, 0), CapturedSonos if capture else Player) as server:
            if capture:
                server.capture = capture
                server.services = [s for s in capture["services"] if s["name"] in ("RenderingControl", "AVTransport")]
            server.family, server.replaced, server.muted = family, False, 0
            server.replies = CommandReplies()
            server.level = -1 if family == "bluos-fixed" else 20
            server.stale_level = None
            server.volume_case = None
            server.television = False
            server.mode = "music"
            threading.Thread(target=server.serve_forever, daemon=True).start()
            try:
                url = "http://%s:%s/device" % server.server_address
                subprocess.run([str(binary), "--player", url, family], check=True, timeout=20)
                if family == "upnp":
                    expected = [("SetVolume", 22), ("SetVolume", 20), ("SetMute", 1), ("SetMute", 0), "Play", "Pause", "Next", "Previous", ("SetVolume", 18)]
                elif family == "sonos":
                    expected = [("SetRelativeVolume", "music", 1, 21, 21), ("SetRelativeVolume", "music", -1, 20, 20),
                                ("SetMute", 1), ("SetMute", 0), "Play", "Pause", "Next", "Previous",
                                ("SetRelativeVolume", "tv", 1, 21, 21), ("SetMute", 1), "Next",
                                ("SetRelativeVolume", "wrong-reply", 1, 21, 19),
                                ("SetRelativeVolume", "ignored-write", -1, 20, 19),
                                ("SetRelativeVolume", "unchanged", 1, 20, 20),
                                ("SetRelativeVolume", "delayed-readback", -1, 19, 19),
                                ("SetRelativeVolume", "concurrent-up", 1, 22, 22)]
                elif family.startswith("openhome"):
                    expected = [("VolumeInc",21), ("VolumeDec",20), ("SetMute",1), ("SetMute",0), "Play", "Pause", "Next", "Previous"]
                    if family == "openhome-mixed":
                        expected += [("SetMute", 1), ("VolumeInc", 21)]
                else:
                    expected = ["/Play", "/Pause", "/Skip", "/Back"]
                    if family == "bluos":
                        expected = [
                            ("music", "db", 1, 21, 0), ("music", "db", -1, 20, 0),
                            ("music", "mute", 1, 20, 1), ("music", "mute", 0, 20, 0),
                            *expected,
                            ("grouped optical", "db", 1, 21, 0), ("grouped optical", "db", -1, 20, 0),
                            "/Play", "/Pause", ("grouped optical", "mute", 1, 20, 0),
                            ("reverse-percent", "db", 1), ("reverse-db", "db", -1), ("same-db", "db", 1),
                            ("rounded-percent", "db", -1), ("partial-step", "db", 1), ("maximum", "db", 1),
                            ("minimum", "db", -1), ("muted-level", "db", -1), ("muted-reverse", "db", -1),
                        ]
                label = capture["modelDescription"] + " " + capture["model"] if capture else family
                server.replies.verify(label, expected)
            finally:
                server.shutdown()
    if not capture:
        print("Verified native BluOS and embedded UPnP/OpenHome renderers, fixed output, advertised volume steps and target identity.")
