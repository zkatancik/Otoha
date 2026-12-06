"""Exercise real eISCP TCP/UDP framing on this computer. Optionally replay local NRI captures."""
from collections import Counter
import contextlib
import errno
import re
from pathlib import Path
import socketserver
import struct
import subprocess
import threading
import xml.etree.ElementTree as ET

from iscp_workbook import main_commands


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
            state = self.server
            prior = b""
            if cmd == "NRIQSTN":
                reply = b"NRI" + state.nri
            elif cmd == "PWRQSTN":
                reply = b"PWR01" if state.on else b"PWR00"
            elif cmd in ("AMTQSTN", "MVLQSTN"):
                if cmd == "MVLQSTN":
                    state.volume_queries += 1
                    status = f"{state.level:02X}"
                else:
                    status = "01" if state.muted else "00"
                if state.feedback_cases and len(state.writes) < len(state.feedback_cases):
                    action, before, _, _ = state.feedback_cases[len(state.writes)]
                    if (action == "mute") == (cmd == "AMTQSTN"):
                        state.feedback_reads.append(cmd)
                        status = before
                if status is None:
                    return  # Older firmware closed its connection on the optional query.
                reply = (cmd[:3] + status).encode()
            else:
                state.writes.append(cmd)
                if state.feedback_cases:
                    _, _, statuses, _ = state.feedback_cases[len(state.writes) - 1]
                    self.wfile.write(b"".join(frame((cmd[:3] + status).encode()) for status in statuses))
                    return
                if cmd in ("PWR00", "PWR01"):
                    on = cmd == "PWR01"
                    if state.on != on:
                        prior = frame(b"PWR01" if state.on else b"PWR00")
                    state.on = on
                    reply = cmd.encode()
                elif cmd == "AMTTG":
                    state.muted = not state.muted
                    reply = b"AMT01" if state.muted else b"AMT00"
                elif cmd in ("MVLUP", "MVLDOWN"):
                    state.volume_writes.append((state.source, cmd))
                    state.level += 1 if cmd == "MVLUP" else -1
                    status = next(state.volume_replies, f"{state.level:02X}")
                    reply = ("MVL" + status).encode()
                elif cmd == state.stale_only:
                    self.wfile.write(frame(("SLI" + state.source).encode()))
                    return
                elif cmd.startswith("SLI") and cmd[3:] in state.inputs:
                    if state.source is not None and state.source != cmd[3:]:
                        prior = frame(("SLI" + state.source).encode())
                    state.source = cmd[3:]
                    reply = cmd.encode()
                else:
                    reply = cmd[:3].encode() + b"N/A"
            # A queued input/power status can have the same command code as the requested change.
            wire = frame(b"LMD00") + prior + frame(reply)
            self.wfile.write(wire[:11])
            self.wfile.write(wire[11:])


@contextlib.contextmanager
def receiver(host, model, nri, inputs=("10",), *, stale_only=None, volume_replies=()):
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
        tcp.nri, tcp.inputs, tcp.writes = nri, set(inputs), []
        tcp.on, tcp.muted, tcp.level = True, False, 20
        tcp.source, tcp.volume_writes = next(iter(inputs), None), []
        tcp.stale_only = stale_only
        tcp.volume_replies = iter(volume_replies)
        tcp.volume_queries, tcp.feedback_cases, tcp.feedback_reads = 0, [], []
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
        with receiver(host, model, xml, stale_only="SLI2B", volume_replies=("C8", "14", "C80", "C90", "FF0", "FF", "C9", "N/A")) as server:
            subprocess.run([str(binary), "--iscp", host, str(server.server_address[1])], check=True, timeout=15)
            expected = ["MVLUP", "MVLDOWN", "AMTTG", "PWR00", "PWR01"]
            if model == "Fixture-Modern":
                expected.extend(["SLI10", "SLI2B"] + ["MVLUP"] * 6)
            assert server.writes == expected, server.writes
    print("Verified eISCP identification, alternate Pioneer discovery request, capabilities, commands and stale-address rejection.")


def verify_feedback(binary, host, model, capture, maximum):
    # The model NRI establishes the scale. The before/after reports are injected faults.
    cases = [
        ("up", "20", ["1F"], False), ("down", "20", ["21"], False),
        ("up", "20", ["20", "1F", "21"], True), ("down", "20", ["21", "1F"], True),
        ("down", "00", ["00"], True), ("up", maximum, [maximum], True),
        ("up", maximum, [f"{int(maximum, 16) + 1:02X}"], False),
        ("up", "20", ["20"], False), ("up", "N/A", ["21"], True),
        ("up", None, ["21"], True),
        ("up", "20", ["N/A"], False), ("down", "20", [], False),
        ("up", "285", ["29"], True), ("down", "29", ["285"], True),
        ("mute", "00", ["00"], False), ("mute", "00", ["00", "01"], True),
        ("mute", "01", ["01", "00"], True), ("mute", "01", [], False),
        ("mute", "N/A", ["01"], True),
    ]
    with receiver(host, model, capture) as server:
        server.feedback_cases = cases
        tokens = [direction + ("+" if success else "-") for direction, _, _, success in cases]
        subprocess.run([str(binary), "--iscp", host, str(server.server_address[1]), "--feedback", *tokens],
                       check=True, timeout=30)
        writes = {"up": "MVLUP", "down": "MVLDOWN", "mute": "AMTTG"}
        assert server.writes == [writes[action] for action, *_ in cases]
        assert server.feedback_reads == [writes[action][:3] + "QSTN" for action, *_ in cases]
    print(f"Verified {len(cases)} {model} rocker and mute feedback cases against its recorded main-zone range.")


def replay(binary, host, directory, *, require_workbooks=False):
    """Check live app writes against published inputs and available manufacturer command tables."""
    directory = Path(directory)
    captures = {}
    for file in sorted(directory.glob("*.xml")):
        capture = file.read_bytes()
        # Some receiver logs contain invalid XML in advanced settings after inputs.
        model_and_inputs = capture.split(b"</selectorlist>", 1)[0] + b"</selectorlist></device></response>"
        device = ET.fromstring(model_and_inputs).find("device")
        model = device.findtext("model")
        zone = device.find("zonelist/zone[@id='1']")
        assert zone.get("value") == "1" and model not in captures, file
        inputs = [s.attrib["id"].upper() for s in device.findall("selectorlist/selector")
                  if s.get("value") == "1" and int(s.attrib["zone"], 16) & 1]
        inactive = {s.attrib["id"].upper() for s in device.findall("selectorlist/selector")} - set(inputs)
        captures[model] = (capture, list(dict.fromkeys(inputs)), inactive, int(zone.get("volmax")) > 0)
    assert captures, "No eISCP receiver captures found"

    matrix = {}
    # Independently transcribed totals across the captured models in each pinned
    # CMND(MAIN) sheet. Column/section parsing errors must not become "unlisted".
    # Each tuple counts unconditional Yes, explicit No, and footnoted Yes cells.
    references = {
        "ISCP_AVR_153.xlsx": (26, {"PWR": (96, 8, 0), "AMT": (104, 0, 0),
                                  "MVL": (90, 40, 0), "SLI": (499, 592, 23)}),
        "PioneerLegacy/Pioneer_AVR_104.xlsx": (5, {"PWR": (17, 3, 0), "AMT": (20, 0, 0),
                                                  "MVL": (25, 0, 0), "SLI": (99, 121, 0)}),
    }
    for name, (model_count, coverage) in references.items():
        workbook = directory.parent / name
        if require_workbooks or workbook.exists():
            tables = main_commands(workbook, captures)
            if require_workbooks:
                assert len(tables) == model_count, (name, len(tables), model_count)
                assert all(table.get("MVLQSTN") == "Yes" for table in tables.values()), name
                for prefix, expected in coverage.items():
                    marks = Counter(mark for table in tables.values() for command, mark in table.items()
                                    if command.startswith(prefix))
                    observed = (marks["Yes"], marks["No"], sum(n for mark, n in marks.items() if mark.startswith("Yes*")))
                    assert observed == expected, (name, prefix, observed, expected)
            matrix.update(tables)

    # Same advertised maximum of 82, but volstep=0 and volstep=1 respectively.
    for model, maximum in (("TX-8270", "A4"), ("TX-NR676", "52")):
        if model in captures:
            verify_feedback(binary, host, model, captures[model][0], maximum)

    evidence = Counter()
    reports = {}
    total_writes = total_sources = fixed_models = total_rejections = 0
    for model, (capture, inputs, inactive, volume) in captures.items():
        table = matrix.get(model, {})
        # Attempt every explicitly unsupported input in the model column, plus
        # inputs that the receiver reports as disabled or assigned to other zones.
        unsupported = {cmd[3:] for cmd, mark in table.items()
                       if mark == "No" and re.fullmatch(r"SLI[0-9A-F]{2}", cmd)}
        rejected = sorted(unsupported | inactive)
        # Captures have redacted identities. Pair the original NRI with a synthetic
        # discovery ID and state replies; only the input list and volume range are recorded.
        with receiver(host, model, capture, inputs) as server:
            result = subprocess.check_output([str(binary), "--iscp", host, str(server.server_address[1]), *rejected],
                                             text=True, timeout=30)
            assert result.rstrip("\n").split("\t") == ["NRI", model, ",".join(inputs), str(len(rejected))], (model, result)
            expected = ["PWR00", "PWR01", "AMTTG"]
            for source in inputs:
                expected.append("SLI" + source)
                if volume:
                    expected.extend(["MVLUP", "MVLDOWN"])
            assert server.writes == expected, (model, server.writes, expected)
            expected_volume = [(source, command) for source in inputs for command in ("MVLUP", "MVLDOWN")] if volume else []
            assert server.volume_writes == expected_volume, (model, server.volume_writes, expected_volume)
            assert server.volume_queries == len(expected_volume), (model, server.volume_queries)
            assert server.on and server.muted and server.level == 20, model
        # Classify each distinct wire command once per model. A blank or absent
        # column supplies no command evidence. An explicit No is a contradiction.
        statuses = Counter()
        qualified = []
        for command in sorted(set(expected)):
            mark = table.get(command)
            if mark is None:
                statuses["unlisted"] += 1
            elif mark == "Yes":
                statuses["yes"] += 1
            elif mark.startswith("Yes*"):
                statuses["conditional"] += 1
                qualified.append(f"{command} {mark}")
            else:
                raise AssertionError(f"{model} sent {command}, manufacturer matrix marks {mark!r}")
        evidence.update(statuses)
        range_note = "volume up/down per input" if volume else "zero-range rocker presses rejected"
        if model in matrix:
            documentation = f"{statuses['yes']} distinct commands marked Yes in the model workbook"
            if qualified:
                documentation += ", conditional " + ", ".join(qualified)
            if statuses["unlisted"]:
                documentation += f", {statuses['unlisted']} without a table entry"
            documentation += f", {len(unsupported)} explicitly unsupported input IDs rejected"
        else:
            documentation = "no exact-model column in the supplied workbooks"
        reports[model] = (f"{len(inputs)} captured main-zone inputs selected, {range_note}, "
                          f"power and mute exercised with simulated replies. Workbook evidence includes {documentation}.")
        total_writes += len(expected)
        total_sources += len(inputs)
        fixed_models += not volume
        total_rejections += len(rejected)
    print(f"Replayed {len(captures)} eISCP models: {total_writes} app writes across {total_sources} captured model/input pairs; "
          f"{fixed_models} zero-volume profiles rejected rocker presses; "
          f"{total_rejections} disabled, other-zone or table-unsupported input requests rejected.")
    print(f"Main-zone workbook coverage: {len(matrix)} models, {evidence['yes']} supported model/command pairs, "
          f"{evidence['conditional']} qualified, {evidence['unlisted']} without a table entry.")
    return reports
