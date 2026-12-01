"""Rebuild the additional editable Blender libraries, GLBs and equipment portraits.

Run in Blender with -b --factory-startup --python-exit-code 1 -P design/build_products.py.
Pass -- PACK to rebuild one pack or -- --model ASSET for a single GLB and portrait.
Plain Python with --list prints the pack names for batch rendering.
"""

import sys
from pathlib import Path

DESIGN = Path(__file__).resolve().parent
sys.path.insert(0, str(DESIGN))
sys.dont_write_bytecode = True
from product_catalog import identifier, load, save_aliases


def packs():
    from collections import defaultdict

    by_brand = defaultdict(list)
    for product in load()[0]:
        by_brand[identifier(product.brand)].append(product)
    result = {}
    for brand, products in by_brand.items():
        products.sort(key=lambda p: p.key)
        for start in range(0, len(products), 24):
            name = brand if len(products) <= 24 else f"{brand}-{1 + start // 24}"
            result[name] = products[start : start + 24]
    return result


def build_product(product):
    import hardware as h
    import product_meshes

    scene = h.new_scene(product.label)
    scene["catalog_model"] = product.name
    scene["brand"] = product.brand
    scene["reference"] = product.source
    scene["enclosure_drawing"] = product.form
    product_meshes.draw(product)
    w, _d, height = product.size
    wide = w > height * 1.90 and product.form not in {
        "turntable",
        "puck",
        "handset",
        "atom",
    }
    h.bake(scene, product, list(scene.objects), "rack" if wide else "compact")
    return scene


def run(args):
    if args == ["--list"]:
        print("\n".join(packs()))
        return
    import bpy
    import hardware as h

    if args == ["--check-libraries"]:
        for name, products in packs().items():
            path = DESIGN / "Product Libraries" / (name + ".blend")
            with bpy.data.libraries.load(str(path)) as (available, _):
                scenes = set(available.scenes)
            expected = {product.label for product in products}
            if scenes != expected:
                raise ValueError(
                    f"{name}: missing {expected - scenes}, unexpected {scenes - expected}"
                )
        print("Verified all editable product scene names.")
        return
    if args[:1] == ["--model"]:
        (product,) = [p for p in load()[0] if p.key == args[1]]
        h.initialize_materials()
        build_product(product)
        return
    batches = packs()
    names = args or list(batches)
    if set(names) - set(batches):
        raise ValueError(f"Unknown pack: {set(names) - set(batches)}")
    out = DESIGN / "Product Libraries"
    out.mkdir(exist_ok=True)
    for name in names:
        bpy.ops.wm.read_factory_settings(use_empty=True)
        empty = bpy.context.scene
        h.initialize_materials()
        scenes = [build_product(p) for p in batches[name]]
        bpy.context.window.scene = scenes[0]
        bpy.data.scenes.remove(empty)
        for screen in bpy.data.screens:
            for area in screen.areas:
                if area.type == "VIEW_3D":
                    area.spaces.active.region_3d.view_perspective = "CAMERA"
                    area.spaces.active.overlay.show_overlays = False
        bpy.context.preferences.filepaths.save_version = 0
        bpy.ops.wm.save_as_mainfile(
            filepath=str(out / (name + ".blend")), compress=True
        )
    if not args:
        save_aliases()


if __name__ == "__main__":
    args = (
        sys.argv[sys.argv.index("--") + 1 :]
        if "--" in sys.argv
        else sys.argv[1:]
        if "--list" in sys.argv
        else []
    )
    run(args)
