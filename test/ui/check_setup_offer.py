"""Check the first-device offer on a fresh simulator with the free Debug app installed.

Usage: python3 test/ui/check_setup_offer.py SIMULATOR_UDID [--axe /path/to/axe]
This saves a layout on the test simulator. The receiver fixture belongs to the
launch argument domain and doesn't need stereo hardware or a purchase.
"""
import argparse
import json
import subprocess
import time

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("udid")
parser.add_argument("--axe", default="axe")
args = parser.parse_args()


def launch(*arguments):
    subprocess.run(["xcrun", "simctl", "launch", "--terminate-running-process", args.udid,
                    "com.zkatancik.otoha", *arguments], check=True)


def axe(*arguments):
    return subprocess.check_output([args.axe, *arguments, "--udid", args.udid], text=True)

display = json.loads(axe("displays", "--verbose"))["activePanel"]["identity"]


def elements(nodes):
    for node in nodes:
        yield node
        yield from elements(node.get("children", []))


def screen(name):
    deadline = time.monotonic() + 45
    while time.monotonic() < deadline:
        try:
            nodes = list(elements(json.loads(axe("describe-ui", "--minimal-keys"))))
        except (subprocess.CalledProcessError, json.JSONDecodeError):
            time.sleep(0.3)
            continue
        for node in nodes:
            if name in (node.get("AXLabel"), node.get("AXUniqueId")):
                return node, {item.get("AXLabel") for item in nodes}
        time.sleep(0.3)
    raise AssertionError(f"Expected {name} on screen")


def tap(name):
    node, _ = screen(name)
    rect = node["frame"]
    axe("tap", "-x", str(rect["x"] + rect["width"] / 2), "-y", str(rect["y"] + rect["height"] / 2),
        "--input-mode", "selected", "--screen-id", str(display["displayID"]), "--screen-uuid", display["uniqueID"])


launch()
_, welcome = screen("Connect your stereo.")
assert {"Continue free with ads", "Your remote is ready.", "Test mode"}.isdisjoint(welcome)

device = {"id": "uuid:setup-offer-check", "model": "HK 3770", "name": "Layout test",
          "profile": "stereo", "host": "127.0.0.2"}
linked = ["-directReceiver.v1", "<" + json.dumps(device).encode().hex() + ">"]
launch(*linked)
_, editing = screen("finish-editing")
assert {"Continue free with ads", "Test mode"}.isdisjoint(editing)
tap("Layout options")
tap("Restore recommended layout")  # Saves an arrangement without finishing setup.
launch(*linked)
tap("finish-editing")
_, offer = screen("Continue free with ads")
assert "Your remote is ready." in offer and "More choices" in offer
assert "Every control is free with banner ads. Ad measurement is optional." in offer
assert {"Restore purchases", "Redeem a code", "Test mode"}.isdisjoint(offer)
tap("More choices")
screen("Restore purchases")
screen("Redeem a code")

# Quitting the sheet should never turn it into the app's welcome screen.
launch(*linked)
_, remote = screen("Customize remote")
assert "Your remote is ready." not in remote

# Override only the last full offer for each launch. Leave the simulator clock
# and StoreKit's transaction dates alone.
def revisit(days):
    last_shown = int(time.time() - days * 86400)
    launch(*linked, "-lastAdFreeOfferAt.v1", str(last_shown))


revisit(6)
_, ordinary = screen("Go ad-free")
assert "Customize remote" in ordinary and "Otoha without ads" not in ordinary
time.sleep(6)
_, remote = screen("Customize remote")
assert {"Go ad-free", "Otoha without ads"}.isdisjoint(remote)

# Resume the same process from a real background visit.
subprocess.run(["xcrun", "simctl", "launch", args.udid, "com.apple.Preferences"], check=True)
time.sleep(1)
subprocess.run(["xcrun", "simctl", "launch", args.udid, "com.zkatancik.otoha"], check=True)
screen("Go ad-free")

revisit(7)
_, weekly = screen("Otoha without ads")
assert {"Continue free with ads", "More choices"}.issubset(weekly)
assert any(label and label.startswith("Remove ads for life") for label in weekly)
assert {"Go ad-free", "Restore purchases", "Redeem a code"}.isdisjoint(weekly)
tap("Continue free with ads")
_, remote = screen("Customize remote")
assert {"Go ad-free", "Otoha without ads"}.isdisjoint(remote)
launch(*linked)
_, ordinary = screen("Go ad-free")
assert "Otoha without ads" not in ordinary
print("First setup, timed visit banner, background return and automatic weekly sheet passed.")
