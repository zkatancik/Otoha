"""Protocol fixtures for the app and Control Center. Bind to this computer on ephemeral ports."""
import http.server
import json
import subprocess
import threading
from urllib.parse import parse_qs, unquote, urlsplit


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
        elif server.brand.startswith("Yamaha") and path.startswith("/YamahaExtendedControl/v1/"):
            result = {"response_code": 0}
            if command == "getDeviceInfo":
                result.update(model_name="WXA-50", device_id="replacement" if server.replaced else "001122334455",
                              api_version=1.12 if server.legacy else 2.0)
            elif command == "getFeatures":
                result["zone"] = [dict(id="zone2", func_list=["power"], input_list=["usb"]),
                                  dict(id="main", func_list=["power", "volume", "mute"], input_list=["hdmi1", "phono"],
                                       range_step=[dict(id="volume", min=0, max=100, step=2)])]
            elif command == "getStatus":
                result.update(power=server.power, volume=14, max_volume=15, mute=server.muted)
            elif command in ("setVolume", "setPower", "setInput", "setMute"):
                args = parse_qs(query)
                server.writes.append((command, args))
                if command == "setMute":
                    server.muted = args["enable"] == ["true"]
                if command == "setPower":
                    server.power, = args["power"]
                if args.get("input") == ["phono"]:
                    result["response_code"] = 4
            else:
                result["response_code"] = 3
            self.reply(json.dumps(result))
        elif not server.brand.startswith("Yamaha") and command == "Deviceinfo.xml":
            mac = "001122334466" if server.replaced else "001122334455"
            code, model = ("1", "*NR1604") if server.brand == "Marantz" else ("0", server.model)
            inputs = "".join(f"<Source><FuncName>{name}</FuncName></Source>" for name in server.extra_inputs)
            self.reply(f"""<Device_Info><BrandCode>{code}</BrandCode><ModelName>{model}</ModelName><MacAddress>{mac}</MacAddress>
              <DeviceZoneCapabilities><Zone><No>1</No></Zone><InputSource><Control>1</Control><List>
              <Source><FuncName>PHONO</FuncName></Source></List></InputSource></DeviceZoneCapabilities>
              <DeviceZoneCapabilities><Zone><No>0</No></Zone><Power><Control>1</Control></Power>
              <Volume><Control>1</Control></Volume><Mute><Control>1</Control></Mute><InputSource><Control>1</Control><List>
              <Source><FuncName>CBL/SAT</FuncName><DefaultName>TV Box</DefaultName></Source>
              {inputs}<Source><FuncName>nonexistent</FuncName></Source></List></InputSource></DeviceZoneCapabilities></Device_Info>""")
        elif command == "formMainZone_MainZoneXmlStatus.xml" and server.legacy:
            self.reply(f"<item><Power><value>{server.power.upper()}</value></Power><Mute><value>{'on' if server.muted else 'off'}</value></Mute></item>")
        elif command == "formiPhoneAppDirect.xml":
            wire = unquote(query)
            server.writes.append(wire)
            if wire in ("MUON", "MUOFF"):
                server.muted = wire == "MUON"
            if wire in ("ZMON", "ZMOFF"):
                server.power = "on" if wire == "ZMON" else "standby"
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
        ("Marantz", True, "", ["GAME1", "GAME2"], [])
    ]
    for brand, legacy, model, inputs, source_commands in configurations:
        with http.server.ThreadingHTTPServer((host, 0), AudioDevice) as server:
            server.model, server.extra_inputs = model, inputs
            server.brand, server.legacy = brand, legacy
            server.power = "standby"
            server.replaced = server.muted = False
            server.writes = []
            threading.Thread(target=server.serve_forever, daemon=True).start()
            try:
                subprocess.run([str(binary), "--network-audio", "http://%s:%d/device.xml" % server.server_address,
                                brand], check=True, timeout=20)
                if brand.startswith("Yamaha"):
                    expected = [("setInput", {"input": ["hdmi1"]}), ("setInput", {"input": ["phono"]}),
                                ("setPower", {"power": ["on"]}), ("setPower", {"power": ["standby"]}),
                                ("setVolume", {"volume": ["15" if legacy else "up"]}),
                                ("setVolume", {"volume": ["12" if legacy else "down"]}),
                                ("setMute", {"enable": ["true"]}), ("setMute", {"enable": ["false"]})]
                else:
                    expected = ([] if model == "DRA-N4" else ["SISAT/CBL"]) + source_commands + ["ZMON", "ZMOFF", "MVUP", "MVDOWN", "MUON", "MUOFF"]
                assert server.writes == expected, (server.writes, expected)
            finally:
                server.shutdown()
    print("Verified Yamaha MusicCast, Denon and Marantz discovery, commands, capability filtering, reconnect and Control Center.")
