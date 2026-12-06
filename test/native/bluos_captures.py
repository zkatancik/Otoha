"""Replay the firmware 4.16.6 XML in tbaur/homebridge-bluos tests/fixtures."""
from collections import Counter
import http.server
import json
from pathlib import Path
import subprocess
import threading
from urllib.parse import parse_qs, urlsplit
import xml.etree.ElementTree as ET


# Hardware model code, retail label and expected response counts at the pinned revision.
PRODUCTS = {
    "C658": ("C 658", 1, 1),
    "CI-S2": ("CI-S2", 6, 4),
    "P125": ("PULSE FLEX 2i (P125)", 2, 0),
    "P430": ("PULSE SOUNDBAR+ (P430)", 1, 0),
}

# Route each synthetic write to a separate, unmodified recorded response.
# The owner captured these snapshots independently, not as a request/response trace.
# Reusing a reading tests an ignored write, or an outward step at zero.
VOLUME_CASES = {
    "nad-c658": ("louder", "rejected", "db", "1", "nad-c658"),
    "nad-ci-s2-zone-one": ("louder", "rejected", "db", "1", "nad-ci-s2-zone-one"),
    "nad-ci-s2-zone-two": ("mute", "accepted", "mute", "1", "nad-ci-s2-zone-two-muted"),
    "nad-ci-s2-zone-two-muted": ("mute", "accepted", "mute", "0", "nad-ci-s2-zone-two"),
    "nad-ci-s2-zone-two-level-zero": ("quieter", "accepted", "db", "-1", "nad-ci-s2-zone-two-level-zero"),
}


class Player(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        url = urlsplit(self.path)
        if url.path == "/SyncStatus" and not url.query:
            body = self.server.identity
        elif url.path == "/Status" and not url.query:
            # Needed for the real app's online check; no /Status was captured.
            body = b"<status><state>stop</state></status>"
        elif url.path == "/Volume" and self.server.volume is not None:
            if url.query:
                self.server.writes.append(parse_qs(url.query, keep_blank_values=True))
                body = self.server.after
            else:
                self.server.volume_reads += 1
                body = self.server.volume
        else:
            self.send_error(404)
            return
        self.send_response(200)
        self.send_header("Content-Type", "application/xml")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, *_):
        pass


def replay(binary, host, directory):
    """Return per-retail-label evidence after production setup and all recorded states pass."""
    directory = Path(directory)
    identities = sorted(directory.glob("*.syncstatus.xml"))
    volumes = {p.name.removesuffix(".volume.xml"): p.read_bytes() for p in directory.glob("*.volume.xml")}
    assert set(volumes) == set(VOLUME_CASES), "BluOS volume corpus changed"
    identity_counts, volume_counts = Counter(), Counter()
    with http.server.ThreadingHTTPServer((host, 0), Player) as server:
        threading.Thread(target=server.serve_forever, daemon=True).start()
        address = f"{host}:{server.server_port}"
        try:
            for path in identities:
                case = path.name.removesuffix(".syncstatus.xml")
                server.identity = path.read_bytes()
                raw = ET.fromstring(server.identity)
                assert raw.tag == "SyncStatus" and raw.get("version") == "4.16.6", path
                code = raw.attrib["model"]
                assert code in PRODUCTS, path
                identity_counts[code] += 1
                server.volume = volumes.get(case)
                server.writes, server.volume_reads = [], 0
                command = [str(binary), "--bluos-capture", address]
                expected = []
                if case in VOLUME_CASES:
                    volume_counts[code] += 1
                    button, result, parameter, value, after = VOLUME_CASES[case]
                    server.after = volumes[after]
                    command.extend((button, result))
                    expected.append({"tell_slaves": ["0"], parameter: [value]})
                device = json.loads(subprocess.check_output(command, text=True, timeout=15))
                assert device["id"] == f"bluos.{raw.attrib['mac'].upper()}.{server.server_port}", path
                assert device["host"] == host and device["descriptionURL"] == f"http://{address}/SyncStatus", path
                assert (device["model"], device["name"], device["artworkManufacturer"], device["artworkModelNumber"]) == (
                    raw.attrib["modelName"], raw.attrib["name"], raw.attrib["brand"], code), path
                assert {"louder", "quieter", "mute"} <= set(device["networkControls"]["actions"]), path
                assert server.writes == expected and server.volume_reads == len(expected), path
        finally:
            server.shutdown()
    reports = {}
    for code, (label, identities_expected, volumes_expected) in PRODUCTS.items():
        assert (identity_counts[code], volume_counts[code]) == (identities_expected, volumes_expected), label
        evidence = f"App setup linked {identities_expected} recorded SyncStatus response" + ("s" if identities_expected != 1 else "")
        if volumes_expected:
            evidence += f". Simulated writes exercised {volumes_expected} recorded Volume response" + ("s" if volumes_expected != 1 else "")
        reports[label] = evidence + "."
    print(f"Replayed {sum(identity_counts.values())} BluOS identities and {sum(volume_counts.values())} "
          f"volume recordings across {len(reports)} catalog models.")
    return reports
