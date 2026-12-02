"""Check Settings on a Duo simulator with an active side toolbar and Otoha installed.

Run on the folded outer display or the open inner display in landscape, full screen or in Split View.
Usage: python3 test/ui/check_duo_settings.py SIMULATOR_UDID [--axe /path/to/axe]
"""
import argparse
import json
import subprocess
import time
import uuid

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("udid")
parser.add_argument("--axe", default="axe")
args = parser.parse_args()


def axe(*command):
    return subprocess.check_output([args.axe, *command, "--udid", args.udid], text=True, timeout=45)


def elements(nodes):
    for node in nodes:
        yield node
        yield from elements(node.get("children", []))


def frame(name, aligned_with=None):
    deadline = time.monotonic() + 45
    while time.monotonic() < deadline:
        nodes = list(elements(json.loads(axe("describe-ui", "--minimal-keys"))))
        privacy_choice = next((node for node in nodes if node.get("AXLabel") == "Ask App Not to Track"), None)
        if privacy_choice:
            tap(privacy_choice["frame"])
            continue
        matches = [node["frame"] for node in nodes if name in (node.get("AXUniqueId"), node.get("AXLabel"))]
        if matches:
            if aligned_with is not None:
                return min(matches, key=lambda rect: abs(center_x(rect) - center_x(aligned_with)))
            return matches[0]
        time.sleep(0.3)
    raise AssertionError(f"Missing {name}")


def center_x(rect):
    return rect["x"] + rect["width"] / 2


def tap(rect):
    command = [args.axe, "tap", "-x", str(center_x(rect)), "-y", str(rect["y"] + rect["height"] / 2),
               "--input-mode", "selected", "--screen-id", str(display["id"]), "--screen-uuid", display["uuid"],
               "--udid", args.udid]
    for _ in range(3):
        result = subprocess.run(command, capture_output=True, text=True, timeout=45)
        if "No input was sent" not in result.stderr:
            break
        time.sleep(0.35)
    # A sheet or system prompt can replace the input surface during the tap.
    # Check the next expected screen before sending any further input.
    if result.returncode and "Some input may have been sent" not in result.stderr:
        raise RuntimeError(result.stderr)
    time.sleep(0.45)


def data(value):
    return "<" + json.dumps(value).encode().hex() + ">"


display = json.loads(axe("--output", "json", "displays"))["data"]["result"]["activeScreen"]
device = dict(id="duo-layout-" + uuid.uuid4().hex, host="127.0.0.2", model="HK 3770", name="Layout test", profile="stereo")
order = ["power", "harman", "volume", "inputs", "playback"]
layout = dict(modules=order, order=order, inputs=["phono", "tv"])
subprocess.run(["xcrun", "simctl", "launch", "--terminate-running-process", args.udid, "com.zkatancik.otoha",
                "-savedStereos.v1", data([device]), "-remoteModulesByDevice.v1", '{ "' + device['id'] + '" = ' + data(layout) + "; }",
                "-finishedFirstRemoteLayout.v1", "YES", "-choseFreeWithAds.v1", "YES",
                "-lastAdFreeOfferAt.v1", str(int(time.time()))], check=True, timeout=60)

# The folded-side Add menu appears over Volume. Tap the overlap with an actual screen contact.
if display["role"] == "outer" and display["orientation"] == "portrait":
    tap(frame("Customize remote"))
    volume = frame("placed-volume")
    tap(frame("add-control"))
    option = frame("Receiver menu")
    x = center_x(option)
    y = option["y"] + option["height"] / 2
    assert volume["x"] < x < volume["x"] + volume["width"] and volume["y"] < y < volume["y"] + volume["height"]
    tap(option)
    frame("placed-navigation")
    tap(frame("finish-editing"))
    print("The Add menu received the tap over Volume and added Receiver menu.")

remote_gear = frame("Settings")
nodes = list(elements(json.loads(axe("describe-ui", "--minimal-keys"))))
assert any(node.get("AXUniqueId") == "linkedEquipment" for node in nodes), "Expected the linked remote"
toolbar = next(node["frame"] for node in nodes if node.get("AXUniqueId") == "Toolbar")
full_inner_display = display["role"] == "inner" and abs(toolbar["width"] - display["width"]) < 1
room_visible = any(node.get("AXUniqueId") == "equipmentScene" for node in nodes)
assert room_visible == full_inner_display, (
    f"Listening room visible={room_visible} in a {toolbar['width']}-point window "
    f"on the {display['width']}-point {display['role']} display"
)
tap(remote_gear)
close = frame("settings-close")
gear = frame("settings-actions")
add = frame("Add device")
for button in (close, gear, add):
    assert abs(center_x(button) - center_x(remote_gear)) < 14, (remote_gear, button)
assert max(close["y"], gear["y"]) - min(close["y"], gear["y"]) >= 35, (close, gear)
tap(gear)
# The underlying pencil and the sheet menu action have the same accessibility label.
tap(frame("Customize remote", aligned_with=frame("Rename stereo")))
tap(frame("finish-editing"))
tap(frame("Settings"))
tap(frame("settings-close"))
frame("Customize remote")
print("Settings, Customize Remote, Done, and Close worked from the side toolbar.")
