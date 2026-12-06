"""Exercise real eISCP TCP/UDP framing on this computer. Optionally replay local NRI captures."""
import contextlib
import errno
from pathlib import Path
import socketserver
import struct
import subprocess
import threading
import xml.etree.ElementTree as ET


def wrap(body):
    return struct.pack(">4sIIB3x", b"ISCP", 16, len(body), 1) + body


def frame(command):
    return wrap(b"!1" + command + b"\x1a\r\n")


def announcement(model, port):
    return frame(b"ECN" + model.encode() + b"/%d/DX/020000000052" % port)


class UDP(socketserver.BaseRequestHandler):
    def handle(self):
        message, sock = self.request
        # The legacy fixture only answers Pioneer's discovery destination.
        if message == wrap(b"!pECNQSTN"):
            sock.sendto(announcement(self.server.model, self.server.server_address[1]), self.client_address)


class Control(socketserver.StreamRequestHandler):
    def handle(self):
        while header := self.rfile.read(16):
            magic, header_size, size, version = struct.unpack(">4sIIB3x", header)
            assert (magic, header_size, version) == (b"ISCP", 16, 1)
            raw = self.rfile.read(size)
            assert raw.startswith(b"!1") and raw.endswith(b"\r")
            cmd = raw[2:-1].decode()
            if cmd == "NRIQSTN":
                reply = b"NRI" + self.server.nri
            elif cmd in ("PWRQSTN", "MVLQSTN", "AMTQSTN"):
                reply = {"PWRQSTN": b"PWR01", "MVLQSTN": b"MVL285", "AMTQSTN": b"AMT00"}[cmd]
            else:
                self.server.writes.append(cmd)
                reply = {"MVLUP": b"MVL29", "MVLDOWN": b"MVL285", "AMTTG": b"AMT01",
                         "PWR01": b"PWR01", "PWR00": b"PWR00", "SLI10": b"SLI10"}[cmd]
            # Unsolicited state followed by a fragmented response on the same connection.
            wire = frame(b"LMD00") + frame(reply)
            self.wfile.write(wire[:11])
            self.wfile.write(wire[11:])


@contextlib.contextmanager
def receiver(host, model, nri):
    # eISCP discovery and control share a port number across two OS port spaces.
    for attempt in range(16):
        tcp = socketserver.ThreadingTCPServer((host, 0), Control)
        try:
            udp = socketserver.UDPServer(tcp.server_address, UDP)
            break
        except OSError as error:
            tcp.server_close()
            if error.errno != errno.EADDRINUSE or attempt == 15:
                raise
    with tcp, udp:
        tcp.daemon_threads = True
        udp.model = model
        tcp.nri, tcp.writes = nri, []
        for server in (tcp, udp):
            threading.Thread(target=server.serve_forever, kwargs={"poll_interval": 0.02}, daemon=True).start()
        try:
            yield tcp
        finally:
            tcp.shutdown()
            udp.shutdown()


def verify(binary, host):
    modern = b"""<response status="ok"><device><model>Fixture-Modern</model><macaddress>02:00:00:00:00:52</macaddress>
      <friendlyname>Family Room</friendlyname><zonelist><zone id="1" value="1" volmax="82"/></zonelist><selectorlist>
      <selector id="10" value="1" name="Blu-ray &amp; DVD" zone="03"/><selector id="2b" value="1" name="Network" zone="01"/>
      <selector id="02" value="0" name="Hidden" zone="01"/><selector id="01" value="1" name="Other zone" zone="02"/>
      </selectorlist></device></response>"""
    for model, xml in [("Fixture-Modern", modern), ("Fixture-Legacy", b"N/A")]:
        with receiver(host, model, xml) as server:
            subprocess.run([str(binary), "--iscp", host, str(server.server_address[1])], check=True, timeout=15)
            expected = ["MVLUP", "MVLDOWN", "AMTTG", "PWR00", "PWR01"]
            if model == "Fixture-Modern":
                expected.append("SLI10")
            assert server.writes == expected, server.writes
    print("Verified eISCP identification, alternate Pioneer discovery request, capabilities, commands and stale-address rejection.")


def replay(binary, host, directory):
    """Use doc/ISCP/ReceiverInformation from mkulesh/onpc. MACs in these files are redacted."""
    count = 0
    for file in sorted(Path(directory).glob("*.xml")):
        capture = file.read_bytes()
        # Some receiver logs contain invalid XML in advanced settings after inputs.
        model_and_inputs = capture.split(b"</selectorlist>", 1)[0] + b"</selectorlist></device></response>"
        device = ET.fromstring(model_and_inputs).find("device")
        model = device.findtext("model")
        inputs = [s.attrib["id"].upper() for s in device.findall("selectorlist/selector")
                  if s.get("value") == "1" and int(s.attrib["zone"], 16) & 1]
        with receiver(host, model, capture) as server:
            result = subprocess.check_output([str(binary), "--iscp", host, str(server.server_address[1])],
                                             text=True, timeout=10)
            assert result.strip() == "NRI\t" + model + "\t" + ",".join(dict.fromkeys(inputs)), (file.name, result)
            assert not server.writes
        count += 1
    assert count, "No XML files found"
    print(f"Replayed {count} published eISCP model descriptions; verified all active main-zone input IDs.")
