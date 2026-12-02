"""Verify the equipment directory, editable libraries and offline iOS resources."""

import argparse
import json
import struct
from collections import defaultdict
from pathlib import Path
from urllib.parse import quote

from build_products import packs
from hardware_catalog import catalog as legacy_catalog
from product_catalog import DESIGN, PORTRAITS, directory, emitter_assets, load, normalized, qualified


def model_index(groups, aliases, libraries):
    rows = defaultdict(dict)
    for group in groups:
        brand = group["brand"]
        for model in group["models"]:
            key = aliases[qualified(brand, model)]
            previous = rows[brand].setdefault(model, key)
            if previous != key:
                raise ValueError(f"Conflicting model identities for {brand} {model}")
    lines = [
        "# Otoha equipment models",
        "",
        (
            "In Otoha, open **Supported devices**, search for a model, and choose **View in 3D**. "
            "Drag to rotate the equipment or use **Show back** and **Show front**."
        ),
        "",
        (
            "Find an illustration, a standalone 3D file and its editable Blender scene below. "
            "Related products can share a family drawing. A home-theater package may show its primary component. "
            "Finishes, fittings and panel details are approximate. Generic ESPHome and Tasmota transmitters "
            "show an example board. The learned-stereo entry shows a handset because its enclosure depends on your equipment."
        ),
        "",
        (
            "See the [preview board](product-library.jpg) for examples and the [compatibility directory](../docs/supported-devices.md) "
            "for controls, setup and evidence for each device."
        ),
        "",
    ]
    for brand in sorted(rows, key=str.casefold):
        lines.extend(
            [
                f"## {brand}",
                "",
                "| Product | Portrait | 3D file | Blender scene library |",
                "| --- | --- | --- | --- |",
            ]
        )
        for name, key in sorted(
            rows[brand].items(), key=lambda item: item[0].casefold()
        ):
            library = libraries[key]
            lines.append(
                f"| {name} | [View](../ios/Otoha/hardware/{key}.webp) | [GLB](models/{key}.glb) | [{library.stem}]({quote(library.as_posix())}) |"
            )
        lines.append("")
    return "\n".join(lines)


def glb(path):
    data = path.read_bytes()
    signature, version, length, json_length, kind = struct.unpack_from("<4sIII4s", data)
    if (signature, version, length, kind) != (b"glTF", 2, len(data), b"JSON"):
        raise ValueError(f"Invalid GLB header in {path}")
    binary = 20 + json_length
    length, kind = struct.unpack_from("<I4s", data, binary)
    scene = json.loads(data[20:binary])
    primitives = [p for mesh in scene["meshes"] for p in mesh["primitives"]]
    if (
        kind != b"BIN\0"
        or binary + 8 + length != len(data)
        or not scene["scenes"][scene["scene"]]["nodes"]
        or not scene["materials"]
        or not primitives
        or any(
            "KHR_draco_mesh_compression" not in p.get("extensions", {})
            for p in primitives
        )
        or any(
            "uri" in resource for resource in scene.get("images", []) + scene["buffers"]
        )
    ):
        raise ValueError(f"Missing or non-local geometry in {path}")


def contains(outer, inner):
    x, y, w, h = inner
    left, top, width, height = outer
    tolerance = 1e-6  # Camera coordinates are exported to seven decimal places.
    return (w > 0 and h > 0 and x >= left-tolerance and y >= top-tolerance
            and x+w <= left+width+tolerance and y+h <= top+height+tolerance)


def check_files(keys, asset_root, model_root, room_root, emitters):
    stage = json.loads((room_root.parent / "stage.json").read_text())
    frames = json.loads((room_root / "frames.json").read_text())
    if set(frames) != keys:
        raise ValueError("The listening room is missing device placements or has stale entries")
    for folder, ext in ((asset_root, "webp"), (model_root, "glb"), (room_root, "webp")):
        found = {path.stem for path in folder.glob(f"*.{ext}")}
        if keys != found:
            raise ValueError(
                f"{folder}: missing {sorted(keys - found)}, extra {sorted(found - keys)}"
            )
    for key in keys:
        glb(model_root / f"{key}.glb")
        frame = frames[key]
        slot = stage["emitterFrame" if key in emitters else "equipmentFrame"]
        if not (contains(slot, frame["body"]) and contains(frame["image"], frame["body"])):
            raise ValueError(f"Device {key} extends outside its shelf slot or render")
        for folder in (asset_root, room_root):
            path = folder / f"{key}.webp"
            portrait = path.read_bytes()
            if (portrait[:4] != b"RIFF" or portrait[8:12] != b"WEBP"
                    or int.from_bytes(portrait[4:8], "little") + 8 != len(portrait)):
                raise ValueError(f"Invalid equipment artwork: {path}")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--write-index", action="store_true", help="refresh the model reference"
    )
    parser.add_argument(
        "--bundle", type=Path, help="also compare an iOS app against its source assets"
    )
    args = parser.parse_args()
    products, aliases = load()
    groups = directory()
    libraries = {model.key: Path("Otoha Hardware.blend") for model in legacy_catalog()}
    for name, items in packs().items():
        libraries.update(
            {p.key: Path("Product Libraries") / f"{name}.blend" for p in items}
        )
    index = DESIGN / "product-library.md"
    expected = model_index(groups, aliases, libraries)
    if args.write_index:
        index.write_text(expected)
        return
    if index.read_text() != expected:
        raise ValueError(
            "Regenerate the model reference with design/verify_products.py --write-index"
        )
    if json.loads((PORTRAITS / "catalog.json").read_text()) != aliases:
        raise ValueError("Regenerate the lookup with design/product_catalog.py")
    lookup = {}
    for name, key in aliases.items():
        if lookup.setdefault(normalized(name), key) != key:
            raise ValueError(f"Ambiguous artwork alias {name}")
    keys = set(libraries)
    if keys != set(aliases.values()):
        raise ValueError("The alias table and editable libraries disagree")
    for library in set(libraries.values()):
        if (DESIGN / library).stat().st_size < 1024:
            raise ValueError(f"Empty Blender library {library}")
    model_root = DESIGN / "models"
    room_root = PORTRAITS.parent / "Studio/devices"
    check_files(keys, PORTRAITS, model_root, room_root, emitter_assets(groups, aliases))
    if args.bundle:
        for folder, source_dir, pattern in (
            ("hardware", PORTRAITS, "*.webp"),
            ("models", model_root, "*.glb"),
            ("Studio/devices", room_root, "*.webp"),
        ):
            bundled_dir = args.bundle / folder
            if {p.stem for p in bundled_dir.glob(pattern)} != keys:
                raise ValueError(f"Incomplete packaged asset set in {bundled_dir}")
            for path in source_dir.glob(pattern):
                if (bundled_dir / path.name).read_bytes() != path.read_bytes():
                    raise ValueError(f"Outdated packaged asset {path.name}")
        if (args.bundle / "Studio/devices/frames.json").read_bytes() != (room_root / "frames.json").read_bytes():
            raise ValueError("The packaged listening room placements are out of date")
        packaged = json.loads((args.bundle / "hardware/catalog.json").read_text())
        if packaged != aliases:
            raise ValueError("The packaged model aliases are out of date")
    total = sum(len(g["models"]) for g in groups)
    print(
        f"Verified {total} directory entries, {len(keys)} offline models and portraits, "
        f"{len(products)} new scenes, and {len(set(libraries.values()))} Blender libraries."
    )


if __name__ == "__main__":
    main()
