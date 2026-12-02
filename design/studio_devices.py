"""Bake the GLBs into the listening room. Run studio_room.py with -- devices [asset ...]."""
import json
import math
import tempfile
from pathlib import Path

import bpy
import numpy as np
import OpenImageIO as oiio
from mathutils import Vector

from product_catalog import directory, emitter_assets


def model_vertices(objects):
    clouds = []
    for obj in objects:
        if obj.type == 'MESH':
            coords = np.empty(len(obj.data.vertices) * 3, dtype=np.float32)
            obj.data.vertices.foreach_get('co', coords)
            matrix = np.array(obj.matrix_world)
            clouds.append(coords.reshape(-1, 3) @ matrix[:3, :3].T + matrix[:3, 3])
    return np.concatenate(clouds)


def place(objects, slot, shelf, projection, origin):
    # Under an orthographic camera, moving in the shelf plane translates the whole silhouette.
    # Anchor its bottom center to the slot while resting its lowest mesh point on the wood.
    points = model_vertices(objects)
    lift = -points[:, 2].min()
    points[:, 2] += lift
    uv = points @ projection.T
    low, high = uv.min(axis=0), uv.max(axis=0)
    pivot = np.linalg.solve(projection[:, :2], [(low[0]+high[0])/2, high[1]])
    points[:, :2] -= pivot

    x, y, width, height = slot
    base = np.array([x+width/2, y+height])
    surface = shelf[:, 2].max()
    anchor = np.linalg.solve(projection[:, :2], base-origin-projection[:, 2]*surface)
    scale = min(width/(high[0]-low[0]), height/(high[1]-low[1]))
    # Deep enclosures must also clear the physical front and back edges of the top.
    for axis in (0, 1):
        lower, upper = points[:, axis].min(), points[:, axis].max()
        if lower < 0:
            scale = min(scale, (anchor[axis]-shelf[:, axis].min())/-lower)
        if upper > 0:
            scale = min(scale, (shelf[:, axis].max()-anchor[axis])/upper)
    scale = float(scale)
    assert scale > 0, 'Device anchor outside cabinet'
    offset = Vector((*anchor, surface)) + scale*Vector((-pivot[0], -pivot[1], lift))
    for obj in objects:
        if obj.parent is None:
            obj.location = offset + scale*obj.location
            obj.scale *= scale
    size = (high-low)*scale
    body = [base[0]-size[0]/2, base[1]-size[1], *size]
    return body, points[:, 2].max()*scale


def save_sprite(rendered, destination, pad):
    # Cycles leaves a little sampling noise on an otherwise clear shadow catcher.
    # Feather only the outside of the shadow margin, including the first and last pixel.
    source = oiio.ImageInput.open(str(rendered))
    pixels = source.read_image(oiio.UINT8)
    source.close()
    height, width = pixels.shape[:2]
    rows, cols = np.ogrid[:height, :width]
    edge = np.minimum(np.minimum(cols, width-1-cols), np.minimum(rows, height-1-rows))
    weight = np.clip(edge / max(1, pad/2), 0, 1)
    pixels = np.rint(pixels * weight[:, :, None]).astype(np.uint8)
    spec = oiio.ImageSpec(width, height, 4, oiio.UINT8)
    spec.attribute('CompressionQuality', 94)
    output = oiio.ImageOutput.create(str(destination))
    if not (output.open(str(destination), spec) and output.write_image(pixels) and output.close()):
        raise RuntimeError(f'Could not encode {destination}: {output.geterror()}')


def render_devices(scene, layers, stage, project, out, models, requested):
    aliases = json.loads((out.parent/'hardware/catalog.json').read_text())
    emitters = emitter_assets(directory(), aliases)
    keys = sorted(set(requested) or set(aliases.values()))
    unknown = set(keys)-set(aliases.values())
    if unknown:
        raise ValueError(f'Unknown device assets: {sorted(unknown)}')

    folder = out/'devices'
    folder.mkdir(exist_ok=True)
    index_file = folder/'frames.json'
    cabinet = scene.objects['Cabinet top']
    shelf = np.array([list(cabinet.matrix_world @ Vector(c)) for c in cabinet.bound_box])
    for objects in layers.values():
        for obj in objects:
            obj.hide_render = obj != cabinet
    cabinet.is_shadow_catcher = True
    scene.render.film_transparent = True
    scene.render.use_border = scene.render.use_crop_to_border = True
    w, h = scene.render.resolution_x, scene.render.resolution_y
    origin = np.array(project(0,0,0))
    projection = np.array([project(*axis) for axis in np.eye(3)]).T - origin[:, None]
    scene.render.image_settings.file_format = 'PNG'
    # Finish the batch off the app's resource path. A failed import or render leaves the
    # previous, matched images and placements available for the next build.
    with tempfile.TemporaryDirectory(dir=models.parent) as scratch:
        batch = Path(scratch)
        rendered = batch/'device.png'
        updated = {}
        for key in keys:
            bpy.ops.import_scene.gltf(filepath=str(models/(key+'.glb')))
            device = list(bpy.context.selected_objects)
            slot = stage['emitterFrame' if key in emitters else 'equipmentFrame']
            body, elevation = place(device, slot, shelf, projection, origin)
            x, y, width, height = body
            # Include the penumbra cast by the room's area lights onto the finite cabinet top.
            pad = math.ceil(elevation / scene.camera.data.ortho_scale * w * 2) + 8
            left, top = max(0, math.floor(x*w)-pad), max(0, math.floor(y*h)-pad)
            right, bottom = min(w, math.ceil((x+width)*w)+pad), min(h, math.ceil((y+height)*h)+pad)
            scene.render.border_min_x, scene.render.border_max_x = left/w, right/w
            scene.render.border_min_y, scene.render.border_max_y = 1-bottom/h, 1-top/h
            scene.render.filepath = str(rendered)
            bpy.ops.render.render(write_still=True)
            save_sprite(rendered, batch/(key+'.webp'), pad)
            updated[key] = {'body': [round(v,7) for v in body],
                            'image': [left/w, top/h, (right-left)/w, (bottom-top)/h]}
            for obj in device:
                bpy.data.objects.remove(obj, do_unlink=True)
            bpy.data.orphans_purge(do_recursive=True)

        index = json.loads(index_file.read_text()) if requested and index_file.exists() else {}
        index.update(updated)
        entries = [f'  {json.dumps(k)}: {json.dumps(index[k])}' for k in sorted(index)]
        (batch/'frames.json').write_text('{\n' + ',\n'.join(entries) + '\n}\n')
        for key in keys:
            (batch/(key+'.webp')).replace(folder/(key+'.webp'))
        (batch/'frames.json').replace(index_file)
