"""Check the return swipe on a linked simulator remote with at least one More controls widget.

Usage: python3 test/ui/check_paging.py SIMULATOR_UDID [--axe /path/to/axe]
Start on the front page. The check enters and exits editing without changing the layout.
"""
import argparse
import json
import subprocess
import time

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("udid")
parser.add_argument("--axe", default="axe")
args = parser.parse_args()


def axe(*command):
    return subprocess.check_output([args.axe, *command, "--udid", args.udid], text=True)


def elements(tree):
    for node in tree:
        yield node
        yield from elements(node.get("children", []))


def frame(name):
    deadline = time.monotonic() + 6
    while time.monotonic() < deadline:
        for node in elements(json.loads(axe("describe-ui"))):
            if name in (node.get("AXUniqueId"), node.get("AXLabel")):
                return node["frame"]
        time.sleep(0.2)
    raise AssertionError(f"Expected {name} on the active remote page")


def tap(name):
    rect = frame(name)
    x = round(rect["x"] + rect["width"] / 2)
    y = round(rect["y"] + rect["height"] / 2)
    axe("tap", "-x", str(x), "-y", str(y))
    time.sleep(0.5)


tap("Next controls")
tap("Customize remote")
tap("finish-editing")
frame("Previous controls")
viewport = frame("moreControlsScroll")
x = str(round(viewport["x"] + 24))
start = viewport["y"] + 20
end = start + min(220, viewport["height"] * 0.75)
axe("swipe", "--start-x", x, "--end-x", x, "--start-y", str(round(start)),
    "--end-y", str(round(end)), "--duration", "0.36")
frame("Next controls")
print("A downward swipe in More controls returned to the front page after editing.")
