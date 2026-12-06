"""Render the customer reference from the catalog shipped inside Otoha."""
import argparse
import json
import sys
from pathlib import Path
from urllib.parse import urlsplit

ROOT = Path(__file__).resolve().parents[1]
CATALOG = ROOT / "ios/Otoha/supported-devices.json"
REFERENCE = ROOT / "docs/supported-devices.md"


def validate(directory):
    families = [family["name"] for family in directory["families"]]
    if len(families) != len(set(families)) or set(families) != {g["family"] for g in directory["groups"]}:
        raise ValueError("Every family needs a unique definition and at least one model group")
    for family in directory["families"]:
        if family["category"] not in ("Audio", "Infrared") or not family["controls"].strip():
            raise ValueError(f"Missing control description or category for {family['name']}")
    seen = set()
    for group in directory["groups"]:
        if not group["models"] or not all(group[k].strip() for k in ("brand", "source", "evidence")):
            raise ValueError(f"Incomplete catalog group for {group['brand']}")
        url = urlsplit(group["source"])
        if not (url.scheme == "https" and url.netloc) and not (
            group["source"].startswith("docs/") and (ROOT / url.path).is_file()
        ):
            raise ValueError(f"Invalid evidence link for {group['brand']}")
        for model in group["models"]:
            key = (group["family"], group["brand"], model)
            if not model.strip() or key in seen:
                raise ValueError(f"Empty or duplicate model in {key}")
            seen.add(key)
    profiles = json.loads((CATALOG.parent / "receiver-profiles.json").read_text())
    required = {model["model"] for model in profiles["models"].values()}
    listed = {model for family, brand, model in seen if family == "Harman remote" and brand == "Harman Kardon"}
    if required - listed:
        raise ValueError(f"Missing receiver profiles: {sorted(required - listed)}")


def render(directory):
    lines = [
        "# Supported stereos, music players and infrared blasters", "",
        "Find **Supported devices** on Otoha’s setup screen or in the device search screen. "
        "Search by brand or model number, then choose your model to see its controls and setup tips.", "",
        "Turn on your stereo, connect your iPhone to the same home network and tap **Find my stereo**. "
        "You can try this even if your model isn’t listed. To use a handheld remote, choose "
        "**Copy my remote’s buttons**. You’ll need a compatible infrared blaster to copy and send the buttons.", "",
        "Some listings come from manufacturer information or owner reports. Available controls vary by model and setup.", "",
    ]
    for family in directory["families"]:
        lines.extend([f"## {family['displayName']}", "", family["controls"], ""])
        groups = sorted((g for g in directory["groups"] if g["family"] == family["name"]), key=lambda g: g["brand"].casefold())
        for group in groups:
            source = group["source"].removeprefix("docs/")
            lines.extend([f"**{group['brand']}** · {group['evidence']}", ""])
            models = group["models"]
            if len(models) > 16:
                lines.extend("- " + ", ".join(models[start:start + 10]) for start in range(0, len(models), 10))
            else:
                lines.append(", ".join(models))
            lines.append("")
            note = group["note"].strip()
            lines.extend([(note + " " if note else "") + f"[More about this model]({source})", ""])
    lines.extend(["## Keeping the list current", "",
                  "The app and this reference share the [device catalog](../ios/Otoha/supported-devices.json). "
                  "When confirming a product, record the exact model, firmware, connection method, buttons tried and observed results. "
                  "Add its evidence and setup notes to the catalog, then run `python3 scripts/device_directory.py` to refresh this page. "
                  "The native checks flag an outdated reference.", "",
                  "For the model-by-model control evidence, see the [receiver and player control audit](control-protocol-audit.md). "
                  "Additional sources include the [network audio research](network-audio-research.md), "
                  "[receiver profiles](device-compatibility.md), [eISCP captures](eiscp.md), [HEOS player notes](heos.md) "
                  "and [infrared research](infrared-compatibility-research.md).", ""])
    return "\n".join(lines)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true", help="Validate the catalog and check the generated page")
    args = parser.parse_args()
    directory = json.loads(CATALOG.read_text())
    validate(directory)
    page = render(directory)
    if args.check:
        if not REFERENCE.exists() or REFERENCE.read_text() != page:
            sys.exit("Refresh the customer reference with python3 scripts/device_directory.py")
    else:
        REFERENCE.write_text(page)


if __name__ == "__main__":
    main()
