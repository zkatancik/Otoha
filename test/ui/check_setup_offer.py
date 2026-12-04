"""Check the first-device offer on a fresh simulator with the free Debug app installed.

Usage: python3 test/ui/check_setup_offer.py SIMULATOR_UDID [--axe /path/to/axe]
This saves a layout on the test simulator. The receiver fixture belongs to the
launch argument domain and doesn't need stereo hardware or a purchase.
"""
import argparse
import json
from pathlib import Path
import plistlib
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
    return subprocess.check_output([args.axe, *arguments, "--udid", args.udid], text=True, timeout=45)

display = json.loads(axe("displays", "--verbose"))["activePanel"]["identity"]


def elements(nodes):
    for node in nodes:
        yield node
        yield from elements(node.get("children", []))


def tap_node(node):
    rect = node["frame"]
    axe("tap", "-x", str(rect["x"] + rect["width"] / 2), "-y", str(rect["y"] + rect["height"] / 2),
        "--post-delay", "0.6",
        "--input-mode", "selected", "--screen-id", str(display["displayID"]), "--screen-uuid", display["uniqueID"])


def screen(name, *, absent=()):
    nodes = []
    deadline = time.monotonic() + 90
    while time.monotonic() < deadline:
        try:
            nodes = list(elements(json.loads(axe("describe-ui", "--minimal-keys"))))
        except (subprocess.CalledProcessError, subprocess.TimeoutExpired, json.JSONDecodeError):
            time.sleep(0.3)
            continue
        tracking = next((node for node in nodes if node.get("AXLabel") == "Ask App Not to Track"), None)
        if tracking:
            tap_node(tracking)
            continue
        labels = {item.get("AXLabel") for item in nodes}
        if labels.isdisjoint(absent):
            for node in nodes:
                if name in (node.get("AXLabel"), node.get("AXUniqueId")):
                    return node, labels
        time.sleep(0.3)
    raise AssertionError(f"Expected {name} on screen. Visible labels: {[n.get('AXLabel') for n in nodes]}")


def tap(name):
    node, _ = screen(name)
    tap_node(node)


launch()
_, welcome = screen("Connect your stereo.")
assert {"Continue free with ads", "Your remote is ready."}.isdisjoint(welcome)
screen("Go ad-free")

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
assert "Every control is free with ads. You can say no to ad tracking." in offer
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
time.sleep(11)
_, remote = screen("Customize remote")
assert "Go ad-free" in remote and "Otoha without ads" not in remote

if "Remote options" in remote:
    tap("Remote options")
tap("Settings")
# The Settings sheet can still be animating when its accessibility tree appears.
axe("tap", "--id", "settings-go-ad-free", "--pre-delay", "1", "--wait-timeout", "10")
_, settings = screen("Privacy policy")
assert "Ads & purchases" in settings
assert any(label and label.startswith("Remove ads for life") for label in settings)
tap("BackButton")
screen("settings-go-ad-free")
tap("settings-close")

# Resume the same process from a real background visit.
subprocess.run(["xcrun", "simctl", "launch", args.udid, "com.apple.Preferences"], check=True)
time.sleep(1)
subprocess.run(["xcrun", "simctl", "launch", args.udid, "com.zkatancik.otoha"], check=True)
tap("Go ad-free")
screen("Otoha without ads")
tap("Continue free with ads")
screen("Customize remote", absent=["Otoha without ads"])

before_weekly = time.time()
revisit(7)
_, weekly = screen("Otoha without ads")
assert {"Continue free with ads", "More choices"}.issubset(weekly)
assert "Remove ads from Otoha with a one-time purchase." in weekly
assert any(label and label.startswith("Remove ads for life") for label in weekly)
assert {"Go ad-free", "Restore purchases", "Redeem a code"}.isdisjoint(weekly)
tree = json.loads(axe("describe-ui", "--minimal-keys"))
offer_scroll = next(node for node in elements(tree) if node.get("type") == "ScrollArea"
                    and any(child.get("AXLabel") == "Otoha without ads" for child in elements(node.get("children", []))))
assert offer_scroll["frame"]["height"] >= 0.85 * tree[0]["frame"]["height"]
tap("Continue free with ads")
_, remote = screen("Customize remote", absent=["Otoha without ads"])
assert "Go ad-free" in remote and "Otoha without ads" not in remote
launch(*linked)
_, ordinary = screen("Go ad-free")
assert "Otoha without ads" not in ordinary
container = subprocess.check_output(["xcrun", "simctl", "get_app_container", args.udid, "com.zkatancik.otoha", "data"],
                                    text=True).strip()
with (Path(container) / "Library/Preferences/com.zkatancik.otoha.plist").open("rb") as preferences:
    assert plistlib.load(preferences)["lastAdFreeOfferAt.v1"] >= before_weekly
print("First setup, persistent upgrade button above the footer, Settings upgrade, background return and weekly reminder passed.")
