"""Protocol fixtures for the app and Control Center. Bind to this computer on ephemeral ports."""
import http.server
import json
import os
from pathlib import Path
import socketserver
import subprocess
import tempfile
import threading
import time
import xml.etree.ElementTree as ET
from urllib.parse import parse_qs, unquote, urlsplit

from response_delay import CommandReplies


class AudioDevice(http.server.BaseHTTPRequestHandler):
    def reply(self, body, status=200):
        body = body.encode()
        self.send_response(status)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def do_GET(self):
        server = self.server
        path, query = urlsplit(self.path).path, urlsplit(self.path).query
        command = path.rsplit("/", 1)[-1]
        if path == "/device.xml":
            origin = "http://%s:%d/" % server.server_address
            extra = f'<yamaha:X_device><yamaha:X_URLBase>{origin}</yamaha:X_URLBase></yamaha:X_device>'
            self.reply(f'<root xmlns:yamaha="urn:yamaha"><device><manufacturer>{server.brand}</manufacturer>'
                       f'<friendlyName>Listening room</friendlyName><presentationURL>{origin}</presentationURL>'
                       f'<UDN>uuid:descriptor</UDN></device>{extra}</root>')
        elif path == "/replace":
            server.replaced = True
            self.reply("")
        elif path == "/disable-flags":
            server.disable_flags = int(query)
            self.reply("")
        elif server.brand.startswith("Yamaha") and path.startswith("/YamahaExtendedControl/v1/"):
            result = {"response_code": 0}
            if command == "getDeviceInfo":
                result.update(model_name="WXA-50", api_version=1.12 if server.legacy else 2.0)
                if not server.legacy:
                    result["device_id"] = "replacement" if server.replaced else "001122334455"
            elif command == "getNetworkStatus" and server.legacy:
                result["mac_address"] = {"wired_lan": "001122334466" if server.replaced else "001122334455",
                                         "wireless_lan": "000000000000"}
            elif command == "getFeatures":
                result["zone"] = [dict(id="zone2", func_list=["power"], input_list=["usb"]),
                                  dict(id="main", func_list=["power", "volume", "mute"], input_list=["hdmi1", "phono"],
                                       range_step=[dict(id="volume", min=0, max=100, step=2)])]
            elif command == "getStatus":
                result.update(power=server.power, volume=14, max_volume=15, mute=server.muted)
                if server.disable_flags is not None:
                    result["disable_flags"] = server.disable_flags
            elif command in ("setVolume", "setPower", "setInput", "setMute"):
                args = parse_qs(query)
                if command == "setMute":
                    server.muted = args["enable"] == ["true"]
                if command == "setPower":
                    server.power, = args["power"]
                if args.get("input") == ["phono"]:
                    result["response_code"] = 4
                server.replies.record((command, args))
            else:
                result["response_code"] = 3
            self.reply(json.dumps(result))
        elif not server.brand.startswith("Yamaha") and command == "Deviceinfo.xml":
            mac = "001122334466" if server.replaced else "001122334455"
            code = "1" if server.brand == "Marantz" else "0"
            model = server.model or "*NR1604"
            inputs = "".join(f"<Source><FuncName>{name}</FuncName></Source>" for name in server.extra_inputs)
            self.reply(f"""<Device_Info><BrandCode>{code}</BrandCode><ModelName>{model}</ModelName><MacAddress>{mac}</MacAddress>
              <DeviceZoneCapabilities><Zone><No>1</No></Zone><InputSource><Control>1</Control><List>
              <Source><FuncName>PHONO</FuncName></Source></List></InputSource></DeviceZoneCapabilities>
              <DeviceZoneCapabilities><Zone><No>0</No></Zone><Power><Control>1</Control></Power>
              <Volume><Control>1</Control></Volume><Mute><Control>1</Control></Mute><InputSource><Control>1</Control><List>
              <Source><FuncName>CBL/SAT</FuncName><DefaultName>TV Box</DefaultName></Source>
              {inputs}<Source><FuncName>nonexistent</FuncName></Source></List></InputSource></DeviceZoneCapabilities></Device_Info>""")
        elif command == "formMainZone_MainZoneXml.xml" and server.brand == "Marantz" and not server.model:
            # The second zone keeps the chassis on while the main zone is in standby.
            self.reply(f"<item><Power><value>ON</value></Power><ZonePower><value>{server.power.upper()}</value></ZonePower></item>")
        elif command == "formMainZone_MainZoneXmlStatus.xml" and server.legacy:
            power = "on" if server.brand == "Marantz" and not server.model else server.power
            self.reply(f"<item><Power><value>{power.upper()}</value></Power><Mute><value>{'on' if server.muted else 'off'}</value></Mute></item>")
        elif command == "formiPhoneAppDirect.xml":
            wire = unquote(query)
            if wire in ("MUON", "MUOFF"):
                server.muted = wire == "MUON"
            power = ("PWON", "PWSTANDBY") if server.model in ("DRA-N4", "M-CR510", "M-CR610") else ("ZMON", "ZMOFF")
            if wire in power:
                server.power = "on" if wire == power[0] else "standby"
            server.replies.record(wire)
            self.reply("")
        else:
            self.reply("", 404)

    def do_POST(self):
        query = self.rfile.read(int(self.headers["Content-Length"]))
        if self.path != "/goform/AppCommand.xml" or self.server.legacy:
            self.reply("", 404)
        elif b"GetAllZonePowerStatus" in query:
            self.reply(f"<rx><cmd><zone1>{self.server.power.upper()}</zone1></cmd></rx>")
        elif b"GetAllZoneMuteStatus" in query:
            self.reply(f"<rx><cmd><zone1>{'on' if self.server.muted else 'off'}</zone1></cmd></rx>")
        else:
            self.reply("<rx><error>2</error></rx>")

    def log_message(self, *args):
        pass


def verify(binary, host):
    configurations = [
        ("Yamaha Corporation", False, "", [], []), ("Yamaha Corporation", True, "", [], []),
        ("Denon", False, "AVC-A10H", ["GAME1", "GAME2"], ["SIGAME1", "SIGAME2"]),
        ("Denon", False, "AVR-X4100W", ["Favorites", "Media Server", "Internet Radio", "GAME2"],
         ["SIFAVORITES", "SISERVER", "SIIRADIO"]),
        ("Denon", False, "DRA-N4", ["BLUETOOTH", "USB", "DIGITALIN1", "ANALOGIN", "Internet Radio",
                                    "Music Server", "SpotifyConnect", "Favorites"],
         ["SIBLUETOOTH", "SIUSB", "SIDIGITALIN1", "SIANALOGIN", "SIIRADIO", "SISERVER", "SISPOTIFY"]),
        ("Marantz", True, "M-CR510", ["AUX4", "AUX2"], ["SIAUXD", "SIAUXB"]),
        ("Marantz", True, "M-CR610", ["AUX4", "AUX2", "AUX3", "CD", "TUNER"], ["SIAUXD", "SIAUXB", "SIAUXC", "SICD", "SITUNER"]),
        ("Marantz", True, "", ["GAME1", "GAME2"], [])
    ]
    for brand, legacy, model, inputs, source_commands in configurations:
        with http.server.ThreadingHTTPServer((host, 0), AudioDevice) as server:
            server.model, server.extra_inputs = model, inputs
            server.brand, server.legacy = brand, legacy
            server.power = "standby"
            server.replaced = server.muted = False
            server.disable_flags = None
            server.replies = CommandReplies()
            threading.Thread(target=server.serve_forever, daemon=True).start()
            try:
                subprocess.run([str(binary), "--network-audio", "http://%s:%d/device.xml" % server.server_address,
                                brand], check=True, timeout=20)
                if brand.startswith("Yamaha"):
                    expected = [("setInput", {"input": ["hdmi1"]}), ("setInput", {"input": ["phono"]}),
                                ("setPower", {"power": ["on"]}), ("setPower", {"power": ["standby"]}),
                                *[("setPower", {"power": [value]}) for value in ("on", "standby", "on", "standby")],
                                ("setVolume", {"volume": ["15" if legacy else "up"]}),
                                ("setVolume", {"volume": ["12" if legacy else "down"]}),
                                ("setMute", {"enable": ["true"]}), ("setMute", {"enable": ["false"]})]
                else:
                    stereo = model in ("DRA-N4", "M-CR510", "M-CR610")
                    expected = ([] if stereo else ["SISAT/CBL"]) + source_commands
                    expected += (["PWON", "PWSTANDBY"] if stereo else ["ZMON", "ZMOFF"]) * 3 + ["MVUP", "MVDOWN", "MUON", "MUOFF"]
                config = model or ("NR1604" if brand == "Marantz" else "WXA-50")
                server.replies.verify(f"{brand} {config} ({'legacy' if legacy else 'current'} API)", expected)
            finally:
                server.shutdown()
    print("Verified Yamaha MusicCast, Denon and Marantz discovery, commands, capability filtering, reconnect and Control Center.")
    class Handset(socketserver.StreamRequestHandler):
        def handle(self):
            target, tag = ("AVR", "avr") if self.server.profile == "avr" else ("HK_APP", "bds")
            assert self.rfile.readline().rstrip() == f"POST {target} HTTP/1.1".encode()
            headers = http.client.parse_headers(self.rfile)
            control = ET.fromstring(self.rfile.read(int(headers["Content-Length"]))).find(f"{tag}/common/control")
            key = control.findtext("name")
            if key == "heart-alive":
                self.wfile.write(f"<harman><{tag}><common><status><name>heart-alive</name></status></common></{tag}></harman>".encode())
            else:
                assert control.findtext("zone") == "Main Zone"
                self.server.presses.append((key, time.monotonic()))
                if self.server.profile == "avr" and len(self.server.presses) == 3:
                    self.server.first_press.touch()

    for profile in ("avr", "bds3"):
      with socketserver.TCPServer((host, 0), Handset) as handset, tempfile.TemporaryDirectory() as tmp:
        handset.profile, handset.presses = profile, []
        handset.first_press = Path(tmp) / "batch-first-press"
        threading.Thread(target=handset.serve_forever, daemon=True).start()
        try:
            env = os.environ | {"OTOHA_FIXTURE_HARMAN_PORT": str(handset.server_address[1])}
            subprocess.run([str(binary), "--harman-handset", host, profile, str(handset.first_press)], env=env, check=True, timeout=10)
        finally:
            handset.shutdown()
        if profile == "avr":
            assert [k for k, _ in handset.presses] == ["volume-up"] * 3, handset.presses
            assert handset.presses[1][1] - handset.presses[0][1] >= 0.55, handset.presses
        else:
            assert [k for k, _ in handset.presses] == ["mute-on", "mute-off", "mute-on"], handset.presses
    print("Verified AVR 161 handset timing and discrete BDS G3 mute in the app and Control Center.")


def replay(binary, host, directory):
    """Replay the pinned denonavr tests/xml archive referenced in docs/receiver-control-audit.md."""
    class Capture(http.server.BaseHTTPRequestHandler):
        def do_GET(self):
            assert self.path == "/goform/Deviceinfo.xml"
            self.send_response(200)
            self.end_headers()
            self.wfile.write(self.server.capture)

        def log_message(self, *args):
            pass

    names, accepted, rejected = set(), 0, 0
    with http.server.ThreadingHTTPServer((host, 0), Capture) as server:
        threading.Thread(target=server.serve_forever, daemon=True).start()
        try:
            for path in sorted(Path(directory).glob("*-Deviceinfo*.xml")):
                server.capture = path.read_bytes()
                url = "http://%s:%d/goform/Deviceinfo.xml" % server.server_address
                output = subprocess.check_output([str(binary), "--denon-capture", url], text=True, timeout=6).strip()
                if b"<Device_Info>" not in server.capture:
                    assert output == "unsupported", path.name
                    rejected += 1
                    continue
                root = ET.fromstring(server.capture)
                model, payload = output.split("\t")
                assert model == root.findtext("ModelName").strip("* "), path.name
                controls = json.loads(payload)
                assert set(controls["actions"]) == {"wake", "standby", "louder", "quieter", "mute"}, model
                sources = {source["id"]: source["wire"] for source in controls["sources"]}
                if model in ("M-CR510", "M-CR610"):
                    assert sources["aux2"] == "AUXB" and sources["aux4"] == "AUXD", model
                if model == "M-CR610":
                    assert sources["aux3"] == "AUXC", model
                if model == "DRA-N4":
                    assert sources["bt"] == "BLUETOOTH" and sources["digitalin1"] == "DIGITALIN1", model
                names.add(model)
                accepted += 1
        finally:
            server.shutdown()
    assert (accepted, len(names), rejected) == (22, 20, 6), (accepted, names, rejected)
    print(f"Replayed {accepted} Denon/Marantz descriptors across {len(names)} receivers and rejected {rejected} HTML responses.")
    return names
