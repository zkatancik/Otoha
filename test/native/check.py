"""Exercise the Swift remote against local protocol fixtures."""
import ctypes
import http.server
import json
import os
from pathlib import Path
import shutil
import socket
import socketserver
import struct
import subprocess
import sys
import tempfile
import threading
import time
from urllib.parse import parse_qs, urlsplit

root = Path(__file__).resolve().parents[2]
if not __debug__:
    raise SystemExit("The native checks require Python assertions. Run without -O or PYTHONOPTIMIZE.")
subprocess.run([sys.executable, str(root / "scripts/device_directory.py"), "--check"], check=True)
subprocess.run([sys.executable, str(root / "design/verify_products.py")], check=True)
conformance_run = os.environ.get("OTOHA_CONFORMANCE") == "1"
if conformance_run:
    host = "127.0.0.1"
    # Threading servers otherwise print exceptions and let the test continue.
    # A malformed request could then pass a case that expects a rejected write.
    fixture_errors = []
    def record_fixture_error(server, request, client_address):
        error = sys.exc_info()[1]
        if not isinstance(error, (BrokenPipeError, ConnectionResetError)):
            fixture_errors.append(f"{type(server).__name__}: {type(error).__name__}: {error}")
        original_handle_error(server, request, client_address)

    original_handle_error = socketserver.BaseServer.handle_error
    socketserver.BaseServer.handle_error = record_fixture_error
else:
    with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as route:
        route.connect(("239.255.255.250", 1900))
        host = route.getsockname()[0]

frames = []
learned_signal = bytes.fromhex("26 00 06 00 10 11 20 21 40 41")


class Descriptor(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        url = urlsplit(self.path)
        if url.path == "/cm":
            command, = parse_qs(url.query)["cmnd"]
            self.server.tasmota_commands.append(command)
            reply = {"GPIO4": {"1056": "IRsend"}} if command == "GPIO 255" else {"IRSend": "Done"}
            self.send_response(200)
            self.end_headers()
            self.wfile.write(json.dumps(reply).encode())
            return
        if self.path == "/unplug-control":
            self.server.control.shutdown()
            self.server.control.server_close()
            self.send_response(200)
            self.end_headers()
            return
        state = self.server.power_state.read_text()
        if state in ("miss-description", "miss-then-slow"):
            self.server.power_state.write_text("slow-description" if state == "miss-then-slow" else "on")
        if state in ("off", "miss-description", "miss-then-slow"):
            self.send_error(503)
            return
        if state == "slow-description":
            time.sleep(0.4)
            self.server.power_state.write_text("on")
        body = b"<root><device><manufacturer>Harman Kardon</manufacturer><modelName>HK 3770</modelName><friendlyName>Test &amp; Stereo</friendlyName><UDN>uuid:otoha-test</UDN></device></root>"
        if self.path == "/renderer.xml":
            body = body.replace(b"</device>", b"<serviceList><service>"
                                b"<serviceType>urn:schemas-upnp-org:service:RenderingControl:1</serviceType>"
                                b"<controlURL>/renderer</controlURL></service></serviceList></device>")
        if self.path == "/avr.xml":
            body = body.replace(b"HK 3770", b"AVR 170").replace(b"otoha-test", b"otoha-avr")
        elif self.path == "/speaker.xml":
            body = body.replace(b"HK 3770", b"Aura").replace(b"otoha-test", b"otoha-speaker")
        elif state == "other":
            body = body.replace(b"otoha-test", b"other-stereo")
        self.send_response(200)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def do_POST(self):
        if self.path == "/renderer":
            if self.server.power_state.read_text() != "silent":
                self.send_error(503)
                return
            assert self.headers["SOAPAction"].endswith('#GetVolume"')
            self.send_response(200)
            self.end_headers()
            self.wfile.write(b"<GetVolumeResponse><CurrentVolume>42</CurrentVolume></GetVolumeResponse>")
            return
        assert self.path == "/messages" and self.headers.get_content_type() == "application/json"
        assert self.headers["X-Requested-With"]
        self.server.ir_messages.append(json.loads(self.rfile.read(int(self.headers["Content-Length"]))))
        self.send_response(200)
        self.end_headers()

    def log_message(self, *args):
        pass


class Receiver(socketserver.StreamRequestHandler):
    def handle(self):
        while request_line := self.rfile.readline():
            assert request_line.lower() in (b"post avr http/1.1\r\n", b"post mm http/1.1\r\n")
            headers = {}
            while (line := self.rfile.readline()) != b"\r\n":
                name, value = line.decode().split(":", 1)
                headers[name] = value.strip()
            body = self.rfile.read(int(headers["Content-Length"])).decode()
            tag = "mm" if request_line.lower().startswith(b"post mm ") else "avr"
            assert body.endswith(f"</control></common></{tag}></harman>")
            key = body.split("<name>")[1].split("</name>")[0]
            if key == "heart-alive":
                state = self.server.power_state.read_text()
                if state == "miss-once":
                    self.server.power_state.write_text("on")
                    return
                if state in ("late", "silent"):
                    self.server.power_state.with_suffix(".probe").touch()
                    time.sleep(0.9 if state == "late" else 2)
                if state in ("off", "booting", "silent"):
                    return
                try:
                    if state == "multiple-frames":
                        self.wfile.write(f"<harman><{tag}><common><status><name>source</name><para>TV</para>"
                                         f"</status></common></{tag}></harman>".encode())
                    self.wfile.write(f"<harman><{tag}><common><status><name>heart-".encode())
                    self.wfile.write(f"alive</name></status></common></{tag}></harman>".encode())
                except (BrokenPipeError, ConnectionResetError):
                    return  # The app may cancel its read during a scene transition.
            else:
                frames.append((key, body.split("<para>")[1].split("</para>")[0]))
                if key == "volume-down" and self.server.power_state.read_text() == "watch-volume":
                    self.server.power_state.with_suffix(".volume").touch()
                if key in ("direct", "Key", "speaker_switch", "tone_control"):
                    zone = "Zone" if key == "tone_control" else "Main Zone"
                    assert f"<zone>{zone}</zone>" in body, body
                if key == "harman_volume":
                    assert request_line == b"POST avr HTTP/1.1\r\n"
                    assert headers["User-Agent"] == "Harman Remote Controller/1.0"
                    assert "<zone>Main Zone</zone><para></para>" in body
                    with self.server.mode_lock:
                        other = self.server.power_state.read_text() == "other"
                        display = self.server.displays[other]
                        now = time.monotonic()
                        # Simulate a front panel that drops tightly spaced key presses.
                        if now - self.server.last_press.get(other, 0) >= 0.30:
                            cycle = ["Off", "Low", "High"] if other else ["Off", "High", "Low"]
                            current = cycle.index(display.read_text())
                            temp = display.with_suffix(".new")
                            temp.write_text(cycle[(current + 1) % len(cycle)])
                            temp.replace(display)
                        self.server.last_press[other] = now


class Blaster(socketserver.DatagramRequestHandler):
    key = bytes.fromhex("097628343fe99e23765c1513accf8b02")
    iv = bytes.fromhex("562e17996d093d28ddb3ba695a2e6f58")
    # Device replies have a 1.5-second deadline. Keep AES in-process so spawning a
    # command for each UDP packet cannot consume the real client's response window.
    aes = ctypes.CDLL("/usr/lib/system/libcommonCrypto.dylib").CCCrypt
    aes.argtypes = [ctypes.c_uint32, ctypes.c_uint32, ctypes.c_uint32,
                    ctypes.c_void_p, ctypes.c_size_t, ctypes.c_void_p, ctypes.c_void_p, ctypes.c_size_t,
                    ctypes.c_void_p, ctypes.c_size_t, ctypes.POINTER(ctypes.c_size_t)]

    def crypt(self, data, key, decrypt=False):
        output = ctypes.create_string_buffer(len(data))
        written = ctypes.c_size_t()
        status = self.aes(int(decrypt), 0, 0, key, len(key), self.iv, data, len(data),
                          output, len(output), ctypes.byref(written))
        assert status == 0 and written.value == len(data)
        return output.raw

    def handle(self):
        data = self.packet
        if data[38] == 6:
            reply = bytearray(128)
            reply[52:54] = struct.pack("<H", self.server.product)
            reply[58:64] = self.server.mac[::-1]
        else:
            op = data[38]
            assert struct.unpack_from("<H", data, 32)[0] == (0xbeaf + sum(data) - sum(data[32:34])) % 65536
            reply = bytearray(56)
            reply[:8] = data[:8]
            if op == 0x65:
                assert self.crypt(data[56:], self.key, True)[4:20] == b"1" * 16
                reply.extend(self.crypt(bytes(4) + bytes(range(16)) + bytes(12), self.key))
            else:
                assert op == 0x6a
                payload = self.crypt(data[56:], bytes(range(16)), True)
                extended = self.server.extended
                if extended:
                    size, = struct.unpack_from("<H", payload)
                    assert 4 <= size <= len(payload) - 2
                    payload = payload[2:2+size]
                action, = struct.unpack_from("<I", payload)
                self.server.actions.append(action)
                answer = struct.pack("<I", action)
                if action == 2:
                    count, = struct.unpack_from("<H", payload, 6)
                    self.server.sent.append(payload[4:8+count])
                elif action == 3:
                    self.server.polls = 0
                else:
                    assert action == 4
                    self.server.polls += 1
                    if self.server.polls <= 2:
                        struct.pack_into("<h", reply, 34, [-5, -10][self.server.polls-1])
                    elif self.server.bad_capture:
                        answer += bytes.fromhex("b2 00 04 00 11 22 33 44")
                        self.server.bad_capture = False
                    else:
                        answer += learned_signal
                if extended:
                    answer = struct.pack("<H", len(answer)) + answer
                reply.extend(self.crypt(answer + bytes(-len(answer) % 16), bytes(range(16))))
            struct.pack_into("<H", reply, 32, (0xbeaf + sum(reply)) % 65536)
        self.wfile.write(reply)


class ITach(socketserver.StreamRequestHandler):
    def handle(self):
        command = bytearray()
        for byte in iter(lambda: self.rfile.read(1), b""):
            if byte != b"\r":
                command.extend(byte)
                continue
            self.server.commands.append(command.decode("ascii"))
            reply = b"IR,1:1,IR" if command == b"get_IR,1:1" else b"completeir,1:1,1"
            self.wfile.write(reply + b"\r")
            command.clear()


class TCPFixture(socketserver.ThreadingTCPServer):
    allow_reuse_address = True
    daemon_threads = True


class RMFixture(socketserver.UDPServer):
    def __init__(self, product, mac):
        super().__init__((host, 0), Blaster)
        self.product = product
        self.extended = product == 0x51da
        self.mac = bytes.fromhex(mac)
        self.sent = []
        self.actions = []
        self.bad_capture = product == 0x51da


def check_pulse_times(emitter, counts, tick_us, expected_us):
    assert len(counts) == len(expected_us), f"{emitter}: wrong number of pulse durations"
    for index, (count, target) in enumerate(zip(counts, expected_us)):
        actual = count * tick_us
        assert abs(actual - target) <= tick_us / 2, f"{emitter} pulse {index}: {actual:.1f} µs, expected {target} µs"


with tempfile.TemporaryDirectory() as folder, http.server.ThreadingHTTPServer((host, 0), Descriptor) as web, \
        TCPFixture((host, 0), Receiver) as stereo, RMFixture(0x2737, "001122334455") as mini, \
        RMFixture(0x51da, "0123456789ab") as rm4, TCPFixture((host, 0), ITach) as itach:
    os.environ["OTOHA_FIXTURE_HARMAN_PORT"] = str(stereo.server_address[1])
    power_state = Path(folder) / "power-state"
    power_state.write_text("on")
    stereo.power_state = web.power_state = power_state
    web.control = stereo
    stereo.mode_lock = threading.Lock()
    stereo.last_press = {}
    stereo.displays = {False: Path(folder) / "display", True: Path(folder) / "other-display"}
    stereo.displays[False].write_text("Off")
    stereo.displays[True].write_text("High")
    web.tasmota_commands = []
    web.ir_messages = []
    itach.commands = []
    for server in (web, stereo, mini, rm4, itach):
        threading.Thread(target=server.serve_forever, daemon=True).start()
    files = ["Diagnostics", "HarmanProtocol", "HarmanNetwork", "NetworkAudio", "BluOSPlayer", "UPnPPlayer", "ISCPReceiver", "SoundTouchPlayer", "HEOSPlayer", "LocalNetwork", "BroadLink", "LocalInfrared", "IRHandset", "Remote", "FrontPage", "WidgetControls"]
    binary = Path(folder) / "check"
    for catalog in ("receiver-profiles.json", "supported-devices.json"):
        shutil.copy(root / "ios/Otoha" / catalog, folder)
    subprocess.run(["xcrun", "swiftc", "-DOTOHA_TEST_FIXTURES", "-o", str(binary), *[str(root / f"ios/Otoha/{name}.swift") for name in files],
                    str(root / "ios/OtohaControls/StereoVolumeCommand.swift"),
                    str(root / "ios/OtohaControls/StereoPowerCommand.swift"),
                    *[str(Path(__file__).with_name(f)) for f in ["ConnectionCheck.swift", "ReceiverRoutingCheck.swift", "ISCPReceiverCheck.swift", "SoundTouchCheck.swift", "PlayerCheck.swift", "BluOSCaptureCheck.swift", "HEOSPlayerCheck.swift"]],
                    str(Path(__file__).with_name("DirectRemoteCheck.swift")),
                    str(Path(__file__).with_name("InfraredExpansionCheck.swift"))], check=True)
    import receiver_routing_fixture
    if "--routing-only" in sys.argv:
        receiver_routing_fixture.verify(binary, host)
        sys.exit(0)
    subprocess.run([str(binary), "--connection", f"http://{host}:{web.server_port}/device.xml", str(power_state)],
                   check=True, timeout=45)
    if "--connection-only" in sys.argv:
        sys.exit(0)
    receiver_routing_fixture.verify(binary, host)
    subprocess.run([str(binary), host, str(web.server_port), str(mini.server_address[1]), str(rm4.server_address[1]),
                    str(power_state), str(itach.server_address[1])], check=True, timeout=45)
    import infrared_expansion
    infrared_expansion.verify(binary, host, RMFixture)
    import network_audio
    network_audio.verify(binary, host)
    import iscp_fixture, soundtouch_fixture, player_fixture, heos_fixture
    for fixture in [iscp_fixture, soundtouch_fixture, player_fixture, heos_fixture]:
        fixture.verify(binary, host)
    replays = {}
    for key, replay in [("OTOHA_ISCP_CAPTURES", iscp_fixture.replay),
                        ("OTOHA_DENON_CAPTURES", network_audio.replay),
                        ("OTOHA_SONOS_CAPTURES", player_fixture.replay_sonos)]:
        if directory := os.environ.get(key):
            if key == "OTOHA_ISCP_CAPTURES" and conformance_run:
                replays[key] = replay(binary, host, directory, require_workbooks=True)
            else:
                replays[key] = replay(binary, host, directory)
    cycle = [("harman_volume", "")]
    recovery_and_steps = [("volume-up", "")] * 7 + [("mute-toggle", "")] + [("volume-down", "")] * 2
    assert frames == ([("standby", ""), ("standby", ""), ("power-on", ""),
                       ("volume-up", ""), ("volume-down", ""), ("mute-toggle", "")] + recovery_and_steps +
                      [("volume-up", ""), ("volume-down", ""), ("mute-on", ""),
                       ("direct", ""), ("Key", "0"), ("speaker_switch", "B"), ("tone_control", ""),
                       ("standby", ""), ("standby", ""), ("power-on", ""), ("volume-up", ""), ("source-selection", "USB"), ("source-selection", "iPod")] +
                      cycle * 3 + [("volume-down", ""), ("power-on", ""), ("standby", "")] + cycle * 4 + [("power-off", "")]), frames
    sys.path.insert(0, str(root / "scripts"))
    from ir_preset import power_on_nec_hex, power_on_pulses
    expected = power_on_pulses()
    widget_wake, preset, captured = mini.sent
    assert widget_wake == preset
    assert captured == learned_signal and rm4.sent == [preset, learned_signal]
    assert preset[:2] == bytes([0x26, 0])
    assert int.from_bytes(preset[2:4], "little") == len(preset) - 4
    wave = iter(preset[4:])
    counts = []
    for value in wave:
        counts.append(value or (next(wave) << 8 | next(wave)))
    check_pulse_times("BroadLink", counts, 1_000_000 / 32768, expected)
    assert mini.actions == [2, 2, 3, 4, 4, 4, 2]
    assert rm4.actions == [2, 3, 4, 4, 4, 3, 4, 4, 4, 2]

    irkit, remo = web.ir_messages
    assert (irkit["format"], irkit["freq"]) == ("raw", 38)
    assert (remo["format"], remo["freq"]) == ("us", 38)
    check_pulse_times("IRKit", irkit["data"], 0.5, expected[:-1])
    check_pulse_times("Nature Remo", remo["data"], 1, expected[:-1])

    pin_check, send_pin_check, ir_send = web.tasmota_commands
    assert pin_check == send_pin_check == "GPIO 255"
    command, body = ir_send.split(" ", 1)
    assert command == "IRSend" and json.loads(body) == {
        "Protocol": "NEC", "Bits": 32, "Data": power_on_nec_hex(), "Repeat": 0}

    get_mode, send_get_mode, send_ir = itach.commands
    assert get_mode == send_get_mode == "get_IR,1:1"
    fields = send_ir.split(",")
    assert fields[:6] == ["sendir", "1:1", "1", "38000", "1", "1"]
    check_pulse_times("iTach / Flex", [int(n) for n in fields[6:]], 1_000_000 / 38000, expected)
    print("Verified HK Power On requests for BroadLink, IRKit, Nature Remo, Tasmota and Global Caché.")
    if conformance_run:
        import broadlink_registry
        import bluos_captures
        from conformance import coverage
        products = broadlink_registry.replay(binary, host, os.environ["OTOHA_BROADLINK_REGISTRY"], RMFixture, learned_signal)
        bluos = bluos_captures.replay(binary, host, os.environ["OTOHA_BLUOS_CAPTURES"])
        if fixture_errors:
            raise RuntimeError("Local fixture handlers failed:\n" + "\n".join(fixture_errors))
        coverage(replays["OTOHA_ISCP_CAPTURES"], replays["OTOHA_DENON_CAPTURES"], replays["OTOHA_SONOS_CAPTURES"],
                 products, bluos, os.environ.get("OTOHA_COVERAGE_REPORT"))
