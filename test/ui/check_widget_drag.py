"""Exercise one-finger widget movement on a portrait iPhone simulator with Otoha installed.

Usage: python3 test/ui/check_widget_drag.py SIMULATOR_UDID [--axe /path/to/axe]
The test uses an offline receiver with its own layout, without contacting hardware.
"""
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
        if all(name in by_name for name in names):
            return [by_name[name] for name in names]
        time.sleep(0.25)
    raise AssertionError(f"Expected {names}. Visible elements: {list(by_name)}")


def center(rect):
    return round(rect["x"] + rect["width"] / 2), round(rect["y"] + rect["height"] / 2)


def tap(name, hold=False):
    x, y = center(locate(name)[0])
    axe("tap", "-x", x, "-y", y, *(["--hold", "0.8"] if hold else []), *route)


def drag(source, target):
    start = center(locate(source)[0])
    result = json.loads(axe("--output", "json", "touch", "--down", "-x", start[0], "-y", start[1], *route))
    receipt = result["data"]["result"]
    token = receipt["contactToken"]
    end = start
    try:
        time.sleep(0.6)
        end = (start[0], start[1] - 12)
        axe("touch", "--down", "-x", end[0], "-y", end[1], "--contact-token", token, *route)
        end = center(locate(target)[0])
        axe("touch", "--down", "-x", end[0], "-y", end[1], "--contact-token", token, *route)
    finally:
        axe("touch", "--up", "-x", end[0], "-y", end[1], "--contact-token", token, *route)
    time.sleep(0.35)


def above(first, second):
    a, b = locate(first, second)
    assert center(a)[1] < center(b)[1], (first, a, second, b)


launch()
display = json.loads(axe("--output", "json", "displays"))["data"]["result"]["activeScreen"]
route = ["--input-mode", "selected", "--screen-id", display["id"], "--screen-uuid", display["uuid"]]
above("Volume", "moreInputs")
# Begin on a working button inside Inputs. This must stay one touch through entry into editing.
drag("moreInputs", "drop-row-volume")
locate("finish-editing")
above("placed-inputs", "placed-volume")
tap("finish-editing")
launch()
above("moreInputs", "Volume")

tap("Customize remote")
drag("placed-volume", "drop-row-inputs")
above("placed-volume", "placed-inputs")
tap("placed-inputs", hold=True)
locate("quick-input-phono")
tap("Done")
tap("finish-editing")

tap("moreInputs", hold=True)
locate("quick-input-phono")
tap("Done")
locate("Customize remote")
# A utility pair can split into separate rows and join again without using a grip.
receiver_id = "widget-drag-" + uuid.uuid4().hex
receiver["id"] = receiver_id
launch("standby, harman")
tap("Customize remote")
power, mode = locate("placed-power", "placed-harman")
if abs(center(power)[1] - center(mode)[1]) < 5:
    drag("placed-power", "drop-row-harman")
    power, mode = locate("placed-power", "placed-harman")
    assert abs(center(power)[1] - center(mode)[1]) > 20
    drag("placed-power", "drop-right-harman")
    power, mode = locate("placed-power", "placed-harman")
    assert abs(center(power)[1] - center(mode)[1]) < 5 and center(mode)[0] < center(power)[0]
    print("Passed full-row and right-half drops.")
tap("finish-editing")
print("Passed continuous drag from normal use, edit-mode drag, saved placement, and stationary Inputs holds.")
