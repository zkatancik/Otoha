"""Exercise one-finger widget movement on a portrait iPhone simulator with Otoha installed.

Usage: python3 test/ui/check_widget_drag.py SIMULATOR_UDID [--axe /path/to/axe]
The test uses an offline receiver with its own layout, without contacting hardware.
"""
from contextlib import contextmanager
import argparse
import json
import subprocess
import time
import uuid

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("udid")
parser.add_argument("--axe", default="axe")
parser.add_argument("--bundle-id", default="com.zkatancik.otoha")
args = parser.parse_args()
receiver_id = "widget-drag-" + uuid.uuid4().hex
receiver = {"id": receiver_id, "model": "HK 3770", "name": "Drag check",
            "profile": "stereo", "host": "127.0.0.2"}


def launch(controls='louder, "source.phono"'):
    subprocess.run(["xcrun", "simctl", "launch", "--terminate-running-process", args.udid,
                    args.bundle_id, "-savedStereos.v1", "<" + json.dumps([receiver]).encode().hex() + ">",
                    "-frontPagesByDevice.v1", '{"' + receiver_id + '" = (' + controls + ');}',
                    "-finishedFirstRemoteLayout.v1", "YES", "-choseFreeWithAds.v1", "YES",
                    "-lastAdFreeOfferAt.v1", str(int(time.time()))], check=True, timeout=120)


def axe(*command):
    return subprocess.check_output([args.axe, *map(str, command), "--udid", args.udid], text=True, timeout=45)


def elements(nodes):
    for node in nodes:
        yield node
        yield from elements(node.get("children", []))


def locate(*names):
    deadline = time.monotonic() + 100
    by_name = {}
    while time.monotonic() < deadline:
        try:
            nodes = list(elements(json.loads(axe("describe-ui", "--minimal-keys"))))
        except (subprocess.TimeoutExpired, subprocess.CalledProcessError, json.JSONDecodeError):
            time.sleep(0.5)
            continue
        by_name = {name: node["frame"] for node in nodes for name in
                   (node.get("AXUniqueId"), node.get("AXLabel")) if name}
        if "Ask App Not to Track" in by_name:
            x, y = center(by_name["Ask App Not to Track"])
            axe("tap", "-x", x, "-y", y, *route)
            continue
        if all(name in by_name for name in names):
            return [by_name[name] for name in names]
        time.sleep(0.25)
    raise AssertionError(f"Expected {names}. Visible elements: {list(by_name)}")


def center(rect):
    return round(rect["x"] + rect["width"] / 2), round(rect["y"] + rect["height"] / 2)


def tap(name, hold=False):
    x, y = center(locate(name)[0])
    if hold:
        axe("touch", "--down", "--up", "--delay", "0.8", "-x", x, "-y", y, *route)
    else:
        axe("tap", "-x", x, "-y", y, *route)
    time.sleep(0.45)


def flick_from(name, distance):
    x, y = center(locate(name)[0])
    axe("swipe", "--start-x", x, "--start-y", y, "--end-x", x, "--end-y", y + distance,
        "--duration", "0.055", *route)
    time.sleep(0.5)


@contextmanager
def hold(source):
    point = center(locate(source)[0])
    result = json.loads(axe("--output", "json", "touch", "--verbose", "--down", "-x", point[0], "-y", point[1], *route))
    receipt = result["data"]["result"]
    token = receipt.get("contactToken") or receipt["token"]

    def move(x, y):
        nonlocal point
        point = round(x), round(y)
        axe("touch", "--down", "-x", point[0], "-y", point[1], "--contact-token", token, *route)
        time.sleep(0.32)

    try:
        time.sleep(0.65)
        yield move
    finally:
        axe("touch", "--up", "-x", point[0], "-y", point[1], "--contact-token", token, *route)
        time.sleep(0.35)


def above(first, second):
    a, b = locate(first, second)
    assert center(a)[1] < center(b)[1], (first, a, second, b)


launch()
display = json.loads(axe("--output", "json", "displays"))["data"]["result"]["activeScreen"]
route = ["--input-mode", "selected", "--screen-id", display["id"], "--screen-uuid", display["uuid"]]
above("Volume", "moreInputs")
# Keep one contact on a working Inputs button from normal use through live reflow and release.
with hold("moreInputs") as move:
    locate("finish-editing")
    volume, inputs = locate("placed-volume", "placed-inputs")
    move(*center(volume))
    above("placed-inputs", "placed-volume")
    move(*center(inputs))
    above("placed-volume", "placed-inputs")
    move(*center(volume))
    above("placed-inputs", "placed-volume")
above("placed-inputs", "placed-volume")
tap("finish-editing")
launch()
above("moreInputs", "Volume")
print("Passed continuous hold, live reflow, reversing direction, drop, and relaunch.", flush=True)

# A stationary hold enters editing. An invalid release discards the live preview.
tap("moreInputs", hold=True)
above("placed-inputs", "placed-volume")
with hold("placed-volume") as move:
    move(*center(locate("placed-inputs")[0]))
    above("placed-volume", "placed-inputs")
    move(*center(locate("finish-editing")[0]))
above("placed-inputs", "placed-volume")
tap("Layout options")
tap("Choose favorite inputs")
locate("quick-input-phono")
tap("Done")
print("Passed stationary entry, cancellation, and favorite inputs.", flush=True)

# Carry Volume across the footer, then bring it back with the add badge.
with hold("placed-volume") as move:
    move(*center(locate("Next controls")[0]))
    locate("Previous controls")
    move(*center(locate("library-harman")[0]))
    locate("library-volume")
locate("add-volume")
tap("add-volume")
locate("placed-volume")
tap("remove-volume")
tap("Next controls")
locate("add-volume")
with hold("library-volume") as move:
    move(*center(locate("Previous controls")[0]))
    locate("Next controls")
    move(*center(locate("placed-inputs")[0]))
    locate("placed-volume")
tap("finish-editing")
locate("Volume")
print("Passed page-edge drag in both directions, removal, and addition.", flush=True)

receiver_id = "widget-drag-" + uuid.uuid4().hex
receiver["id"] = receiver_id
launch("standby, harman")
tap("Customize remote")
power, mode = locate("placed-power", "placed-harman")
if abs(center(power)[1] - center(mode)[1]) < 5:
    with hold("placed-power") as move:
        move(center(mode)[0], mode["y"] + mode["height"] + 30)
        above("placed-harman", "placed-power")
    with hold("placed-power") as move:
        mode = locate("placed-harman")[0]
        move(mode["x"] + mode["width"] * 0.76, center(mode)[1])
        power, mode = locate("placed-power", "placed-harman")
        assert abs(center(power)[1] - center(mode)[1]) < 5 and center(mode)[0] < center(power)[0]
    tap("Split row")
    above("placed-harman", "placed-power")
    tap("Pair with Sound mode")
    power, mode = locate("placed-power", "placed-harman")
    assert abs(center(power)[1] - center(mode)[1]) < 5 and center(mode)[0] < center(power)[0]
    tap("Split row")
    above("placed-harman", "placed-power")
    # Approach the lower card slowly. Its eventual paired frame is above this target.
    with hold("placed-harman") as move:
        power = locate("placed-power")[0]
        x = power["x"] + power["width"] * 0.72
        for y in (power["y"] - 3, power["y"] + 12, center(power)[1]):
            move(x, y)
        power, mode = locate("placed-power", "placed-harman")
        assert abs(center(power)[1] - center(mode)[1]) < 5 and center(power)[0] < center(mode)[0]
    print("Passed one-tap pairing and splitting, and drag pairing from both directions.", flush=True)
tap("finish-editing")
# Empty space supports entering and leaving edit mode, and a short press still opens Inputs.
footer = locate("Next controls")[0]
empty_x, empty_y = center(footer)[0], round(footer["y"] - 32)
axe("touch", "--down", "--up", "--delay", "0.75", "-x", empty_x, "-y", empty_y, *route)
locate("finish-editing")
footer = locate("Next controls")[0]
axe("tap", "-x", center(footer)[0], "-y", round(footer["y"] - 32), *route)
locate("Customize remote")
receiver_id = "widget-drag-" + uuid.uuid4().hex
receiver["id"] = receiver_id
launch()
tap("moreInputs")
locate("More inputs", "Done")
tap("Done")
locate("Customize remote")
print("Passed empty-space hold and tap, and ordinary remote button taps.", flush=True)

# Pin a complete keypad and replace a transport key using the panel pickers.
receiver_id = "panel-controls-" + uuid.uuid4().hex
receiver["id"] = receiver_id
launch("play")
# A quick flick beginning on a panel opener should turn the page in either direction.
flick_from("All playback options", -52)
locate("Previous controls")
flick_from("moreInputs", 52)
locate("Next controls")
tap("All playback options")
locate("Playback options", "Done")
tap("Done")
tap("Customize remote")
tap("edit-options-playback")
tap("pin-playback-next")
tap("pin-playback-stop")
tap("Done")
tap("add-control")
tap("Tuner")
tap("edit-options-tuner")
tap("pin-tuner-digit")
tap("Done")
tap("finish-editing")
launch("play")
digits = locate(*["tuner-digit-" + str(n) for n in range(10)])
for upper, lower in [(1, 4), (4, 7), (7, 0)]:
    assert digits[upper]["y"] + digits[upper]["height"] <= digits[lower]["y"] + 1
locate("quick-stop", "Next controls")
assert "extra-next" not in [node.get("AXUniqueId") for node in elements(json.loads(axe("describe-ui", "--minimal-keys")))]
print("Passed per-panel selection, four keypad rows on the front page, and relaunch.", flush=True)
