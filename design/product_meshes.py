"""Original enclosure and control geometry. Measurements are millimetres, front is -Y."""

import math

import bpy
import hardware as h
from mathutils import Matrix, Vector

RACK_FORMS = {
    "yamaha-glass",
    "yamaha-aventage-glass",
    "yamaha-aventage-door",
    "yamaha-aventage",
    "yamaha-av",
    "yamaha-slim",
    "yamaha-hifi",
    "yamaha-meters",
    "yamaha-tuner",
    "yamaha-mini-cd",
    "yamaha-cd",
    "onkyo-av",
    "onkyo-rz",
    "onkyo-slim",
    "onkyo-stereo",
    "onkyo-tuner",
    "onkyo-cd",
    "onkyo-mini",
    "integra-av",
    "pioneer-av",
    "pioneer-elite",
    "pioneer-stereo",
    "pioneer-slim",
    "pioneer-mini-cd",
    "sony-av",
    "denon-av",
    "denon-door",
    "denon-hifi",
    "marantz-porthole",
    "marantz-slim",
    "marantz-40",
    "marantz-m4",
    "nad-retro",
    "nad-classic",
    "nad-masters",
    "nad-disc",
    "roksan-attessa",
    "roksan-caspian",
    "teac",
    "melody",
    "ceol",
    "lumin",
    "lumin-billet",
    "linn-akurate",
    "linn-sneaky",
    "cyrus-classic",
    "cyrus-40",
    "heos-avr",
    "bose-console",
    "bose-console-new",
    "bose-small-console",
}
BAR_FORMS = {
    "home-bar",
    "piano-bar",
    "projector-bar",
    "soundbase",
    "pulse-bar",
    "sonos-beam",
    "sonos-ray",
    "sonos-playbar",
    "bose-glass-bar",
}
SPEAKERS = {
    "pulse-flex",
    "pulse-m",
    "pulse-mini",
    "pulse-wide",
    "sonos-play1",
    "sonos-one",
    "sonos-oval",
    "sonos-move",
    "sonos-roam",
    "sonos-wide",
    "bookshelf",
    "wx-compact",
    "wx-horizontal",
    "oval-speaker",
    "install-speaker",
    "home-cloth",
    "home-oval",
    "heos-1",
    "heos-3",
    "heos-5",
    "heos-7",
    "wiim-sound",
    "bose-st10",
    "bose-st20",
    "bose-st30",
}
PLAYERS = {
    "wxa",
    "gen1-player",
    "gen1-vault",
    "node",
    "node-silver",
    "node-nano",
    "node-icon",
    "node-edge",
    "vault",
    "nad-half-display",
    "nad-edge-display",
    "sonos-amp",
    "marantz-mini",
    "heos-amp-new",
    "heos-amp",
    "heos-link",
    "wiim-pro",
    "wiim-amp",
    "wiim-ultra",
    "puck",
    "dali-hub",
    "bose-adapter",
    "bose-sa4",
    "bose-sa5",
}
INSTALL = {
    "quad-zone",
    "install-mini",
    "install-blade",
    "install-amp",
    "gc-module",
    "gc100",
    "gc100-rack",
}


def coat(name, rgb, metal=0.0, rough=0.4):
    return h.material(name, rgb, metal, rough)


def rounded(name, w, d, bottom, height, r, mat, x=0, y=0, bevel=0.6):
    shape = h.outline(
        name,
        h.rounded_rect(w, d, min(r, w * 0.48, d * 0.48)),
        [(bottom, 1), (bottom + height, 1)],
        mat,
        bevel,
    )
    shape.location = h.metres((x, y, 0))
    return shape


def face(name, x, y, z, w, height, depth, mat, bevel=0.5):
    return h.box(name, (x, y, z), (w, depth, height), mat, bevel)


def knob(x, y, z, r, mat=None, depth=None):
    depth = depth or max(2, r * 0.31)
    h.disc("Encoder shadow ring", (x, y - 0.3, z), r * 1.08, 1.7, h.void, True, 0.6)
    h.disc(
        "Turned control",
        (x, y - depth * 0.5 - 0.8, z),
        r,
        depth,
        mat or h.metal,
        True,
        min(1.4, r * 0.1),
    )
    h.disc(
        "Encoder face", (x, y - depth - 1, z), r * 0.87, 0.65, mat or h.metal, True, 0.4
    )


def display(x, y, z, w, height, word=None):
    face("Recessed display bezel", x, y, z, w, height, 1.2, h.void, 1.7)
    face(
        "Smoked display window",
        x,
        y - 0.9,
        z,
        w * 0.965,
        height * 0.87,
        0.9,
        h.glass,
        1.3,
    )
    if word:
        h.typeface(
            word,
            (x, y - 1.5, z - height * 0.12),
            min(height * 0.26, w / (len(word) * 0.73)),
            h.phosphor,
            align="CENTER",
        )


def keys(x, y, z, span, count, vertical=False):
    pitch = span / max(1, count)
    for i in range(count):
        o = (i - (count - 1) / 2) * pitch
        face(
            "Tact switch",
            x if vertical else x + o,
            y,
            z + o if vertical else z,
            5 if vertical else pitch * 0.71,
            pitch * 0.49 if vertical else 2.6,
            1.5,
            h.key,
            0.5,
        )


def markings(p, w, y, height, silver=False):
    ink = h.nickel if silver else h.frost
    h.typeface(
        p.brand.upper(),
        (-w * 0.45, y - 1.8, height * 0.85),
        max(2, min(w * 0.019, height * 0.061)),
        ink,
    )
    # Small product legends on the fascia keep neighbouring generations identifiable up close.
    name = p.name.split(" (")[0].split(" +")[0]
    h.typeface(name, (-w * 0.45, y - 1.8, height * 0.115), min(3.2, w * 0.012), ink)


def vent_grid(w, d, top):
    # One mesh for the stamped vent slots, with separate closed faces for glTF.
    verts = []
    faces = []
    pitch = min(6, w / 56)
    for bank in (-0.23, 0.23):
        for col in range(max(6, int(w * 0.28 / pitch))):
            x = bank * w + col * pitch - w * 0.14
            for row in (-0.12, 0.11):
                y = row * d
                a = len(verts)
                half = pitch * 0.19
                length = d * 0.081
                verts.extend(
                    [
                        (x - half, y - length, top + 0.16),
                        (x + half, y - length, top + 0.16),
                        (x + half, y + length, top + 0.16),
                        (x - half, y + length, top + 0.16),
                    ]
                )
                faces.append((a, a + 1, a + 2, a + 3))
    h.mesh("Stamped cover vents", verts, faces, h.void)


def grille(x, y, z, w, height, round_edge=False):
    # A staggered perforation field is compact enough for the shipped mesh.
    # Elliptical corner mask follows curved speaker baffles.
    cols = max(10, min(100, int(w / 3)))
    step = w / cols
    rows = max(3, min(48, int(height / step)))
    verts = []
    faces = []
    for j in range(rows):
        v = (j + 0.5) / rows - 0.5
        for i in range(cols):
            u = (i + 0.28 + 0.45 * (j % 2)) / cols - 0.5
            if abs(u) > 0.493 or (
                round_edge and (abs(u) * 2) ** 5 + (abs(v) * 2) ** 5 > 0.92
            ):
                continue
            xc = x + u * w
            zc = z + v * height
            a = len(verts)
            rx = step * 0.23
            rz = min(step, height / rows) * 0.23
            for n in range(6):
                angle = n * math.tau / 6
                verts.append((xc + rx * math.cos(angle), y, zc + rz * math.sin(angle)))
            faces.append(tuple(range(a, a + 6)))
    if faces:
        h.mesh("Acoustic grille perforations", verts, faces, h.void)


def rear_io(w, d, height, kind):
    y = d * 0.5 + 0.4
    face(
        "Rear I/O panel", 0, y, height * 0.44, w * 0.83, height * 0.60, 1, h.graphite, 1
    )
    # Simplified connector groups. These models are visual guides; HK retains its calibrated callouts.
    if kind == "amp":
        for i in range(4):
            x = -w * 0.34 + i * w * 0.088
            for row in range(2):
                h.disc(
                    "Output terminal",
                    (x, y + 2, height * (0.32 + 0.17 * row)),
                    min(4, height * 0.04),
                    4,
                    h.red if row else h.void,
                    True,
                    0.4,
                )
    face(
        "Network jack recess",
        w * 0.18,
        y + 0.9,
        height * 0.43,
        min(15, w * 0.14),
        min(12, height * 0.24),
        1.6,
        h.void,
    )
    face(
        "Power inlet",
        w * 0.34,
        y + 0.9,
        height * 0.43,
        min(24, w * 0.15),
        min(14, height * 0.28),
        1.6,
        h.void,
    )


def rack(p):
    w, d, H = p.size
    f = p.form
    y = -d / 2
    foot = min(9, H * 0.08)
    h.feet(w, d, foot)
    silver = f in {
        "yamaha-meters",
        "yamaha-cd",
        "yamaha-mini-cd",
        "teac",
        "lumin",
        "lumin-billet",
        "onkyo-mini",
        "pioneer-mini-cd",
    }
    front = h.silver if silver else h.metal
    skin = h.graphite
    if f == "nad-retro":
        skin = coat("Walnut veneer", (0.17, 0.075, 0.026), 0.02, 0.38)
    no_vents = f.startswith(("lumin", "linn", "bose", "cyrus", "roksan")) or f in {
        "marantz-m4",
        "melody",
        "ceol",
    }
    if no_vents or f == "nad-retro":
        rounded(
            "Folded enclosure",
            w,
            d,
            foot,
            H - foot,
            min(w * 0.025, 7),
            skin,
            bevel=1.25,
        )
    else:
        h.vented_cover(w, d, H, foot)
    face(
        "Front extrusion",
        0,
        y,
        H * 0.5 + foot * 0.5,
        w * 0.992,
        H - foot,
        3.8,
        front,
        2,
    )
    y -= 2.25
    if f == "nad-retro":
        vent_grid(w, d, H)
    r = min(H * 0.145, w * 0.071)
    if f in {"yamaha-glass", "yamaha-aventage-glass"}:
        face("Black glass fascia", 0, y, H * 0.54, w * 0.987, H * 0.87, 1.4, h.glass, 2)
        knob(0, y - 1, H * 0.56, r * 1.23)
        display(w * 0.28, y - 2, H * 0.63, w * 0.19, H * 0.20, "NET")
        knob(w * 0.40, y - 1, H * 0.44, r * 0.35)
        knob(-w * 0.43, y - 1, H * 0.64, 5)
        keys(-w * 0.24, y - 1, H * 0.31, w * 0.21, 5)
    elif f in {"yamaha-av", "yamaha-slim", "yamaha-aventage", "yamaha-aventage-door"}:
        face(
            "Lacquered display band",
            0,
            y,
            H * 0.68,
            w * 0.99,
            H * 0.53,
            1.8,
            h.glass,
            1,
        )
        display(0, y - 1, H * 0.69, w * 0.41, H * 0.23, "STRAIGHT")
        knob(w * 0.39, y - 1, H * 0.33, r * 1.16)
        if f.startswith("yamaha-aventage"):
            knob(-w * 0.38, y - 1, H * 0.33, r * 0.83)
        if f == "yamaha-aventage-door":
            face(
                "Concealed control door",
                0,
                y - 0.7,
                H * 0.26,
                w * 0.52,
                H * 0.24,
                1.6,
                h.metal,
            )
        else:
            keys(-w * 0.10, y - 1, H * 0.43, w * 0.40, 6)
            keys(-w * 0.08, y - 1, H * 0.28, w * 0.35, 5)
            h.usb(w * 0.18, y, H * 0.21)
            h.socket(-w * 0.39, y - 1, H * 0.22)
        knob(-w * 0.44, y - 1, H * 0.70, 4.8)
    elif f in {
        "denon-av",
        "denon-door",
        "pioneer-av",
        "pioneer-elite",
        "pioneer-slim",
        "pioneer-stereo",
        "sony-av",
        "marantz-slim",
    }:
        display(0, y, H * 0.64, w * 0.51, H * 0.285, "NETWORK")
        for x in (-0.392, 0.392):
            knob(w * x, y, H * 0.60, r * (0.95 if x < 0 else 1.08))
        if f in {"denon-door", "pioneer-elite"}:
            face(
                "Hinged control cover",
                0,
                y - 0.9,
                H * 0.30,
                w * 0.54,
                H * 0.27,
                1.4,
                h.graphite,
                1,
            )
        else:
            keys(0, y - 1, H * 0.40, w * 0.49, 7)
        knob(-w * 0.44, y, H * 0.23, 4.5)
        h.socket(-w * 0.25, y, H * 0.185)
    elif f in {
        "onkyo-av",
        "onkyo-rz",
        "integra-av",
        "onkyo-slim",
        "onkyo-stereo",
        "onkyo-mini",
        "onkyo-tuner",
        "onkyo-cd",
        "pioneer-mini-cd",
    }:
        display(-w * 0.045, y, H * 0.65, w * 0.48, H * 0.23, "NET")
        knob(w * 0.39, y, H * 0.52, r * 1.12)
        knob(-w * 0.44, y, H * 0.73, min(7, H * 0.09))
        keys(-w * 0.04, y - 1, H * 0.47, w * 0.61, 12)
        if f in {"onkyo-av", "onkyo-rz", "integra-av"}:
            for x in [-0.32, -0.24, -0.16]:
                knob(w * x, y, H * 0.26, H * 0.035)
            h.usb(w * 0.26, y, H * 0.19)
            face("Front AV jack", w * 0.14, y, H * 0.19, 12, 4, 1.5, h.void)
            h.typeface("TONE", (-w * 0.32, y - 1.5, H * 0.32), 2, h.nickel)
            h.typeface("AUX INPUT", (w * 0.14, y - 1.6, H * 0.24), 2, h.nickel)
        if f in {"onkyo-rz", "integra-av"}:
            face(
                "Lower equipment door",
                w * 0.05,
                y - 0.6,
                H * 0.21,
                w * 0.47,
                H * 0.21,
                1.4,
                h.metal,
            )
        if f in {"pioneer-mini-cd", "onkyo-cd"}:
            face(
                "Disc tray", -w * 0.08, y - 1, H * 0.82, w * 0.63, H * 0.07, 1.5, h.void
            )
        if f == "onkyo-stereo":
            for x in [-0.23, -0.11, 0.01]:
                knob(w * x, y, H * 0.22, H * 0.052)
        h.socket(-w * 0.38, y, H * 0.22)
    elif f == "marantz-40":
        # The MODEL 40n/60n share a raised centre panel and ribbed side cheeks.
        rain = coat("Marantz side embossing", (0.095, 0.103, 0.113), 0.46, 0.33)
        for side in (-1, 1):
            for i in range(16):
                face(
                    "Embossed side rib",
                    side * w * (0.341 + i * 0.0094),
                    y - 0.8,
                    H * 0.51,
                    1.7,
                    H * 0.77,
                    1.35,
                    rain,
                    0.45,
                )
            face(
                "Side light guide",
                side * w * 0.331,
                y - 2,
                H * 0.51,
                1.6,
                H * 0.78,
                1.1,
                h.nickel,
            )
        face(
            "Floating control fascia",
            0,
            y - 3,
            H * 0.51,
            w * 0.664,
            H * 0.82,
            6,
            h.graphite,
            3,
        )
        panel_y = y - 6.5
        h.disc(
            "Circular OLED bezel",
            (0, panel_y, H * 0.65),
            H * 0.16,
            3,
            h.nickel,
            True,
            1,
        )
        h.disc(
            "Porthole window", (0, panel_y - 2, H * 0.65), H * 0.144, 1.6, h.glass, True
        )
        for x in (-0.265, 0.265):
            knob(w * x, panel_y, H * 0.31, H * 0.107)
        for x in (-0.147, -0.049, 0.049, 0.147):
            knob(w * x, panel_y, H * 0.31, H * 0.067)
        h.socket(w * 0.456, y - 2, H * 0.36)
        h.disc(
            "Standby button", (-w * 0.455, y - 2, H * 0.50), 3.8, 1.2, h.nickel, True
        )
        h.typeface(
            "marantz",
            (0, panel_y - 1, H * 0.86),
            min(7, H * 0.046),
            h.frost,
            align="CENTER",
        )
    elif f in {
        "yamaha-hifi",
        "yamaha-meters",
        "denon-hifi",
        "nad-classic",
        "nad-retro",
        "teac",
    }:
        if f in {"nad-retro", "yamaha-meters"}:
            for x in [-0.15, 0.15]:
                face(
                    "Illuminated level meter",
                    x * w,
                    y - 1,
                    H * 0.70,
                    w * 0.24,
                    H * 0.31,
                    1.6,
                    coat("Meter ivory", (0.65, 0.53, 0.34)),
                    1,
                )
                for tick in range(9):
                    u = (tick - 4) / 4
                    a = math.radians(90 - 38 * u)
                    xx = x * w + u * w * 0.094
                    zz = H * (0.735 - 0.04 * u * u)
                    h.rod(
                        "Scale mark",
                        [
                            (xx, y - 2, zz),
                            (xx + math.cos(a) * 1.7, y - 2, zz + math.sin(a) * 1.7),
                        ],
                        0.28,
                        h.void,
                    )
                h.rod(
                    "Needle",
                    [
                        (x * w, y - 2.2, H * 0.59),
                        (x * w + 0.046 * w, y - 2.2, H * 0.74),
                    ],
                    0.5,
                    h.void,
                )
        else:
            display(-w * 0.08, y, H * 0.68, w * 0.38, H * 0.22, "NETWORK")
        knob(w * 0.37, y, H * 0.38, r * 1.30)
        knob(-w * 0.33, y, H * 0.36, r * 0.80)
        if f in {
            "yamaha-hifi",
            "yamaha-meters",
            "denon-hifi",
            "nad-retro",
        }:
            for x in (-0.15, -0.045, 0.06, 0.165):
                knob(w * x, y, H * 0.275, H * 0.057)
        if f == "teac":
            for x in [-0.47, 0.47]:
                h.rod(
                    "Protective side handle",
                    [
                        (w * x, y + 2, H * 0.16),
                        (w * x, y - 9, H * 0.23),
                        (w * x, y - 9, H * 0.77),
                        (w * x, y + 2, H * 0.85),
                    ],
                    2,
                    h.silver,
                )
        h.socket(-w * 0.43, y, H * 0.21)
    elif f == "marantz-porthole":
        for x in [-0.326, 0.326]:
            knob(w * x, y, H * 0.63, r * 1.10)
        h.disc("Porthole rim", (0, y, H * 0.68), H * 0.138, 3, h.nickel, True, 1)
        h.disc("Circular glass", (0, y - 2, H * 0.68), H * 0.119, 1.5, h.glass, True)
        face("Control door", 0, y - 0.5, H * 0.29, w * 0.52, H * 0.32, 1.6, h.graphite)
        for x in [-0.38, 0.38]:
            face("Fascia cheek seam", x * w, y - 1, H * 0.5, 1.3, H * 0.80, 0.8, h.void)
    elif f in {
        "yamaha-mini-cd",
        "yamaha-cd",
        "yamaha-tuner",
        "melody",
        "ceol",
        "nad-disc",
        "nad-masters",
    }:
        display(0, y, H * 0.52, w * 0.43, H * 0.26, "NETWORK")
        if f in {"yamaha-mini-cd", "yamaha-cd", "melody", "nad-disc"}:
            face("Disc loading slot", 0, y - 0.8, H * 0.78, w * 0.54, 2.4, 1.1, h.void)
        if f == "melody":
            for x in [-0.40, 0.40]:
                face(
                    "Curved side cheek",
                    w * x,
                    y,
                    H * 0.54,
                    w * 0.13,
                    H * 0.79,
                    5,
                    h.glass,
                    4,
                )
                knob(w * x, y - 2, H * 0.47, r * 0.62)
        elif f == "nad-masters":
            display(-w * 0.08, y - 1.6, H * 0.51, w * 0.40, H * 0.61, "BluOS")
            knob(w * 0.38, y, H * 0.52, r * 1.15)
        else:
            knob(w * 0.38, y, H * 0.45, r * 0.8)
            keys(-w * 0.29, y, H * 0.38, w * 0.20, 4)
    elif f.startswith("roksan"):
        display(-w * 0.11, y, H * 0.51, w * 0.22, H * 0.32, "STREAM")
        knob(
            w * 0.31,
            y,
            H * 0.5,
            H * 0.26,
            coat("Champagne trim", (0.42, 0.30, 0.16), 0.75, 0.25),
        )
        keys(-w * 0.34, y, H * 0.50, w * 0.14, 3)
    elif f.startswith(("lumin", "linn", "cyrus")):
        panel = h.silver if f.startswith("lumin") else h.key
        if f.startswith("lumin"):
            face(
                "Overhanging machined lip", 0, y - 1, H * 0.89, w, H * 0.15, 5, panel, 2
            )
        if f.startswith("cyrus"):
            for side in (-1, 1):
                for k in range(7):
                    h.box(
                        "Die-cast side cooling rib",
                        (side * (w * 0.48), d * (k / 9 - 0.32), H * 0.38),
                        (w * 0.055, d * 0.033, H * 0.60),
                        h.metal,
                        1,
                    )
        if f != "linn-sneaky":
            display(
                0,
                y - 2,
                H * 0.47,
                w * (0.53 if f.startswith("cyrus") else 0.23),
                H * 0.29,
                "STREAM",
            )
        if f.startswith("cyrus"):
            keys(0, y - 2, H * 0.23, w * 0.54, 6)
        if f == "linn-akurate":
            knob(w * 0.31, y, H * 0.45, H * 0.085)
    elif f == "marantz-m4":
        knob(0, y, H * 0.50, H * 0.18)
        keys(-w * 0.42, y, H * 0.45, w * 0.07, 2)
    else:
        face("Infrared window", 0, y - 1, H * 0.60, w * 0.66, H * 0.21, 1.4, h.glass, 2)
        if f == "bose-small-console":
            display(0, y - 2, H * 0.54, w * 0.38, H * 0.27, "TV")
        keys(w * 0.32, y, H * 0.38, w * 0.15, 4)
    if f != "marantz-40":
        markings(p, w, y, H, silver)
    rear_io(
        w, d, H, "amp" if not f.startswith(("cyrus", "lumin", "bose")) else "player"
    )


def draw(p):
    if p.form in RACK_FORMS:
        rack(p)
    elif p.form in SPEAKERS:
        speaker(p)
    elif p.form in PLAYERS:
        player(p)
    elif p.form in BAR_FORMS:
        soundbar(p)
    elif p.form in INSTALL:
        installation(p)
    else:
        special(p)


def wrap_grille(w, d, r, bottom, height, spacing):
    # Sample holes at equal distances along a rounded rectangle. Retain the grille
    # around the sides when a customer examines the GLB from a different angle.
    pts = h.rounded_rect(w, d, min(r, w * 0.48, d * 0.48))
    edges = []
    length = 0
    for i, (x, y) in enumerate(pts):
        xx, yy = pts[(i + 1) % len(pts)]
        span = math.hypot(xx - x, yy - y)
        if span > 0.001:
            edges.append((length, x, y, (xx - x) / span, (yy - y) / span, span))
            length += span
    cols = min(220, max(26, round(length / spacing)))
    rows = min(46, max(4, round(height / spacing)))
    step = length / cols
    dy = height / rows
    verts = []
    faces = []
    for j in range(rows):
        edge = 0
        for i in range(cols):
            dist = (i + 0.22 + 0.48 * (j % 2)) * step
            while edge + 1 < len(edges) and edges[edge + 1][0] <= dist:
                edge += 1
            s, x, y, tx, ty, _ = edges[edge]
            x += (dist - s) * tx + 0.17 * ty
            y += (dist - s) * ty - 0.17 * tx
            z = bottom + (j + 0.5) * dy
            a = len(verts)
            for k in range(6):
                angle = k * math.tau / 6
                u = math.cos(angle) * min(step, dy) * 0.244
                verts.append((x + tx * u, y + ty * u, z + math.sin(angle) * dy * 0.23))
            faces.append(tuple(range(a, a + 6)))
    h.mesh("Wraparound acoustic perforations", verts, faces, h.void)


def touch_strip(x, y, z, w, d, count=3):
    rounded("Touch surface", w, d, z, 1.0, min(d * 0.43, w * 0.15), h.glass, x, y, 0.2)
    for k in range(count):
        xx = x + (k - (count - 1) / 2) * w / (count + 1)
        sz = min(d * 0.19, w * 0.065)
        if k == count // 2:
            h.mesh(
                "Playback symbol",
                [
                    (xx - sz * 0.48, y - sz, z + 1.2),
                    (xx + sz * 0.70, y, z + 1.2),
                    (xx - sz * 0.48, y + sz, z + 1.2),
                ],
                [(0, 1, 2)],
                h.nickel,
            )
        else:
            h.box(
                "Volume glyph",
                (xx, y, z + 1.25),
                (sz * 1.45, 0.74, 0.32),
                h.nickel,
                0.12,
            )
            if k > count // 2:
                h.box(
                    "Plus glyph",
                    (xx, y, z + 1.26),
                    (0.74, sz * 1.45, 0.32),
                    h.nickel,
                    0.12,
                )


def speaker(p):
    w, d, H = p.size
    f = p.form
    cloth = coat("Charcoal acoustic knit", (0.047, 0.053, 0.057), 0.06, 0.78)
    grille_mat = coat("Perforated graphite", (0.073, 0.078, 0.082), 0.26, 0.46)
    rounded(
        "Isolation pad", w * 0.83, d * 0.84, 0, H * 0.05, min(w, d) * 0.26, h.rubber
    )
    corner = min(w, d) * (
        0.38
        if f
        in {
            "sonos-move",
            "sonos-oval",
            "oval-speaker",
            "pulse-m",
            "home-oval",
            "wiim-sound",
        }
        else 0.16
    )
    lo = H * 0.07
    hi = H * 0.94
    if f == "sonos-roam":
        # Rounded triangular cross-section with rubber ends.
        outline = h.triangle_points(w, d)
        for name, a, b, scale, mat in [
            ("Lower end cap", 0, 0.08, 0.98, h.rubber),
            ("Triangular grille", 0.08, 0.94, 1, grille_mat),
            ("Upper end cap", 0.94, 1, 0.98, h.rubber),
        ]:
            h.outline(name, outline, [(a * H, scale), (b * H, scale)], mat, 1)
        touch_strip(0, -d * 0.04, H, w * 0.53, d * 0.19)
        h.typeface(
            "SONOS", (0, -d * 0.37, H * 0.48), w * 0.14, h.nickel, align="CENTER"
        )
        return
    if f.startswith("heos-"):
        # The first-generation HEOS speakers have faceted asymmetric cabinets.
        poly = [
            (-w * 0.49, -d * 0.29),
            (-w * 0.32, -d * 0.50),
            (w * 0.38, -d * 0.46),
            (w * 0.50, -d * 0.25),
            (w * 0.35, d * 0.40),
            (-w * 0.10, d * 0.50),
            (-w * 0.47, d * 0.21),
        ]
        h.outline(
            "Faceted speaker cabinet",
            poly,
            [(lo, 0.92), (hi * 0.38, 1), (hi, 0.94)],
            cloth,
            2,
        )
        h.outline("Faceted cap", poly, [(hi, 0.94), (H, 0.87)], h.key, 1)
        face("Acoustic baffle", 0, -d * 0.47, H * 0.47, w * 0.60, H * 0.66, 1, cloth, 2)
        grille(0, -d * 0.48, H * 0.47, w * 0.58, H * 0.62, True)
        if f in {"heos-5", "heos-7"}:
            rounded(
                "Recessed carry grip",
                w * 0.34,
                d * 0.16,
                hi + 0.04 * H,
                1.0,
                d * 0.07,
                h.void,
                0,
                d * 0.13,
            )
        keys(w * 0.37, -d * 0.4, H * 0.47, H * 0.25, 3, True)
    elif f.startswith("bose-st"):
        mat = grille_mat
        rounded("SoundTouch enclosure", w, d, lo, H - lo, corner, h.graphite, bevel=1.5)
        face("Front grille", 0, -d * 0.497, H * 0.50, w * 0.965, H * 0.855, 3, mat, 3)
        grille(0, -d * 0.498 - 1.7, H * 0.51, w * 0.935, H * 0.80, True)
        if f != "bose-st10":
            display(0, -d * 0.51, H * 0.68, w * 0.185, H * 0.22, "AUX")
        else:
            for i in range(4):
                h.disc(
                    "Source indicator",
                    (-w * 0.24 + i * 6, -d * 0.508, H * 0.86),
                    1.4,
                    1,
                    h.nickel,
                    True,
                )
        rounded(
            "Preset control inset",
            w * 0.51,
            d * 0.42,
            H - 0.1,
            1.2,
            5,
            h.rubber,
            0,
            -d * 0.065,
        )
        for i in range(6):
            x = (i - 2.5) * w * 0.066
            h.box(
                "Station preset",
                (x, -d * 0.05, H + 1.4),
                (w * 0.052, d * 0.12, 0.9),
                h.key,
                1,
            )
        h.typeface(
            "BOSE", (0, -d * 0.512 - 0.8, H * 0.22), w * 0.053, h.frost, align="CENTER"
        )
        return
    elif f in {"pulse-mini", "pulse-wide"}:
        poly = [
            (-w * 0.49, -d * 0.10),
            (-w * 0.42, -d * 0.46),
            (0, -d * 0.50),
            (w * 0.42, -d * 0.46),
            (w * 0.49, -d * 0.10),
            (w * 0.42, d * 0.36),
            (w * 0.12, d * 0.50),
            (-w * 0.30, d * 0.45),
        ]
        h.outline(
            "Faceted Pulse enclosure",
            poly,
            [(lo, 0.82), (H * 0.37, 0.97), (hi, 1), (H, 0.94)],
            cloth,
            3,
        )
        face(
            "Acoustic baffle", 0, -d * 0.481, H * 0.57, w * 0.76, H * 0.63, 2, cloth, 3
        )
        grille(0, -d * 0.49 - 1, H * 0.55, w * 0.74, H * 0.63, True)
        touch_strip(0, d * 0.05, H, w * 0.25, d * 0.24)
    else:
        if f == "bookshelf":
            corner = 3
        if f == "sonos-play1":
            lo = H * 0.13
            hi = H * 0.92
        if f in {"sonos-move", "pulse-m"}:
            lo = H * 0.22
        if f == "install-speaker":
            corner = min(w, d) * 0.11
        wrapped = f.startswith(("sonos", "home-", "pulse-")) or f in {
            "wiim-sound",
            "oval-speaker",
        }
        band = grille_mat if f.startswith("sonos") else cloth
        rounded(
            "Lower moulding",
            w * 0.985,
            d * 0.985,
            H * 0.03,
            lo - H * 0.03 + 0.4,
            corner,
            h.rubber,
        )
        rounded(
            "Acoustic cabinet",
            w,
            d,
            lo,
            hi - lo,
            corner,
            band if wrapped else h.graphite,
        )
        rounded("Top cap", w * 0.991, d * 0.991, hi, H - hi, corner, h.graphite)
        if wrapped:
            wrap_grille(
                w, d, corner, lo + 1.7, hi - lo - 3.4, max(2.6, min(w * 0.024, 4.2))
            )
        else:
            face(
                "Fabric grille",
                0,
                -d * 0.5 - 0.4,
                (lo + hi) / 2,
                w * 0.94,
                (hi - lo) * 0.975,
                2,
                cloth,
                2,
            )
            grille(0, -d * 0.5 - 1.6, (lo + hi) / 2, w * 0.90, (hi - lo) * 0.92, True)
        if f == "bookshelf":
            keys(0, -d * 0.51, H * 0.055, w * 0.62, 3)
        elif f in {"home-cloth", "home-oval"}:
            touch_strip(0, d * 0.06, H, w * 0.69, d * 0.41, 5)
        elif f == "sonos-move":
            touch_strip(0, 0, H, w * 0.49, d * 0.15)
            face(
                "Rear handle recess",
                0,
                d * 0.48,
                H * 0.81,
                w * 0.57,
                H * 0.21,
                d * 0.06,
                h.void,
                7,
            )
        elif f == "wiim-sound":
            h.disc(
                "Round screen rim",
                (0, -d * 0.499, H * 0.59),
                w * 0.19,
                2,
                h.void,
                True,
                1,
            )
            h.disc(
                "Round touch display",
                (0, -d * 0.499 - 1.2, H * 0.59),
                w * 0.17,
                1,
                h.glass,
                True,
            )
            h.typeface(
                "08 32",
                (0, -d * 0.50 - 2, H * 0.57),
                w * 0.053,
                h.frost,
                align="CENTER",
            )
            touch_strip(0, 0, H, w * 0.52, d * 0.14)
        else:
            touch_strip(0, -d * 0.10, H, w * 0.51, d * 0.17)
    if f != "wiim-sound":
        h.typeface(
            p.brand.upper(),
            (0, -d * 0.505 - 1.5, H * (0.76 if f.startswith("sonos") else 0.16)),
            min(6, w * 0.067),
            h.nickel,
            align="CENTER",
        )
    face(
        "Service recess", 0, d * 0.49, H * 0.17, min(w * 0.42, 76), H * 0.12, 3, h.void
    )


def soundbar(p):
    w, d, H = p.size
    f = p.form
    r = min(d * 0.28, H * 0.42)
    rounded("Underside", w * 0.95, d * 0.81, 0, H * 0.07, r, h.rubber)
    finish = coat("Soundbar woven charcoal", (0.047, 0.050, 0.055), 0.08, 0.66)
    rounded("Soundbar grille", w, d, H * 0.07, H * 0.88, r, finish, bevel=1.3)
    rounded(
        "Upper deck",
        w * 0.996,
        d * 0.992,
        H * 0.944,
        H * 0.056,
        r,
        h.glass if f == "bose-glass-bar" else h.graphite,
    )
    grille(0, -d * 0.50 - 0.20, H * 0.53, w - 2 * r, H * 0.79, True)
    if f == "sonos-playbar":
        for z in (0.13, 0.88):
            face("Aluminium trim rail", 0, -d * 0.50, z * H, w * 0.998, 2, 2, h.nickel)
    touch_strip(
        w * 0.30 if f in {"piano-bar", "projector-bar"} else 0,
        0,
        H,
        w * 0.086,
        d * 0.13,
    )
    h.typeface(
        p.brand.upper(),
        (0, -d * 0.50 - 0.55, H * 0.43),
        min(9, H * 0.11),
        h.nickel,
        align="CENTER",
    )
    rear_io(w, d, H, "player")


def player(p):
    w, d, H = p.size
    f = p.form
    y = -d * 0.50
    r = min(w, d) * 0.09
    shell = h.graphite
    if f in {"node-silver", "wiim-amp", "wiim-ultra", "wxa", "dali-hub"}:
        shell = h.silver
    if f in {"gen1-player", "gen1-vault"}:
        rounded("First-generation cube", w, d, 0, H, min(w, d) * 0.17, h.glass, bevel=4)
        face(
            "Vertical control spine",
            0,
            y - 0.7,
            H * 0.49,
            w * 0.115,
            H * 0.95,
            2.5,
            h.silver,
            2,
        )
        touch_strip(0, 0, H, w * 0.13, d * 0.65)
        if f == "gen1-vault":
            face("Disc loading slot", 0, y - 2, H * 0.49, 2, H * 0.68, 1, h.void)
    elif f == "puck":
        h.shell(
            "Circular streamer",
            [(0, w * 0.42), (2, w * 0.49), (H - 2, w * 0.50), (H, w * 0.46)],
            h.graphite,
        )
        h.disc("Gloss touch lid", (0, 0, H), w * 0.44, 0.8, h.glass, bevel=0.4)
        touch_strip(0, -d * 0.13, H + 0.6, w * 0.57, d * 0.16)
    elif f in {"heos-link", "heos-amp"}:
        pts = [
            (-w * 0.5, -d * 0.35),
            (-w * 0.38, -d * 0.48),
            (w * 0.36, -d * 0.5),
            (w * 0.50, -d * 0.34),
            (w * 0.48, d * 0.43),
            (0, d * 0.5),
            (-w * 0.48, d * 0.41),
        ]
        h.outline(
            "Angled HEOS chassis",
            pts,
            [(0, 0.91), (H * 0.30, 1), (H * 0.88, 0.95), (H, 0.84)],
            shell,
            2,
        )
        face("Status light", 0, y - 0.5, H * 0.17, w * 0.18, 1.4, 1, h.blue)
    else:
        rounded("Non-slip base", w * 0.91, d * 0.88, 0, H * 0.09, r, h.rubber)
        rounded(
            "Main chassis", w, d, H * 0.08, H * 0.89, r, shell, bevel=min(H * 0.04, 2.3)
        )
        rounded(
            "Top deck",
            w * 0.993,
            d * 0.993,
            H * 0.965,
            H * 0.035,
            r,
            h.glass if f.startswith(("nad-", "node")) else shell,
        )
        if f.startswith(("node", "vault")):
            rounded("Lower plinth seam", w * 1.001, d, H * 0.27, 1.3, r, h.void)
            touch_strip(0, d * 0.035, H, w * 0.65, d * 0.43, 5)
            if f == "node-icon":
                display(0, y - 0.7, H * 0.55, w * 0.65, H * 0.65, "BluOS")
            if f == "vault":
                face("Disc slot", 0, y - 0.8, H * 0.61, w * 0.62, 2.1, 1.2, h.void)
        elif f in {"nad-half-display", "nad-edge-display"}:
            display(
                -w * 0.09 if f == "nad-half-display" else 0,
                y,
                H * 0.55,
                w * (0.54 if f == "nad-half-display" else 0.85),
                H * 0.68,
                "BluOS",
            )
            if f == "nad-half-display":
                knob(w * 0.32, y, H * 0.51, H * 0.22)
        elif f in {"wiim-amp", "wiim-ultra", "dali-hub", "wxa"}:
            knob(w * 0.32 if f != "dali-hub" else 0, y, H * 0.53, H * 0.255)
            if f == "wiim-ultra":
                display(-w * 0.15, y, H * 0.53, w * 0.47, H * 0.66, "WiiM")
            else:
                keys(-w * 0.21, y - 0.6, H * 0.43, w * 0.27, 3)
        elif f == "wiim-pro":
            keys(-w * 0.12, y, H * 0.49, w * 0.40, 4)
        elif f == "sonos-amp":
            h.disc(
                "Circular cooling inset", (0, 0, H), w * 0.39, 1.1, h.void, bevel=0.4
            )
            h.disc("Central lid", (0, 0, H + 0.61), w * 0.38, 1, h.graphite, bevel=0.5)
            keys(0, y, H * 0.48, w * 0.29, 3)
        elif f == "marantz-mini":
            vent_grid(w, d, H)
            keys(w * 0.19, y, H * 0.43, w * 0.25, 3)
        elif f in {"bose-sa4", "bose-sa5"}:
            for i in range(15):
                h.box(
                    "Cooling extrusion",
                    ((i - 7) * w * 0.053, 0, H),
                    (w * 0.022, d * 0.88, 2.6),
                    h.graphite,
                    0.7,
                )
        elif f == "heos-amp-new":
            touch_strip(0, 0, H, w * 0.46, d * 0.14)
        else:
            h.disc("Status indicator", (0, y - 0.4, H * 0.45), 0.9, 0.7, h.blue, True)
    if f not in {"puck", "gen1-vault", "gen1-player"}:
        h.typeface(
            p.brand.upper(), (-w * 0.42, y - 1, H * 0.22), min(5, H * 0.09), h.nickel
        )
    rear_io(
        w,
        d,
        H,
        "amp"
        if f in {"wiim-amp", "sonos-amp", "heos-amp", "bose-sa5", "wxa"}
        else "player",
    )


def installation(p):
    w, d, H = p.size
    f = p.form
    y = -d * 0.50
    globalcache = f.startswith("gc")
    steel = coat("Installer satin aluminium", (0.31, 0.34, 0.36), 0.65, 0.37)
    front = steel if globalcache else h.metal
    rounded("Extruded enclosure", w, d, 1, H - 1, 2.0, h.graphite)
    face("Connector faceplate", 0, y, H * 0.5, w - 1, H - 2, 1.8, front, 0.8)
    if globalcache:
        # The GC-100 hosts its terminals and emitters on one long face.
        for x in [-0.475, 0.475]:
            for z in [0.16, 0.84]:
                h.disc("Panel screw", (x * w, y - 1.2, H * z), 1.6, 1, h.nickel, True)
        if f == "gc-module":
            # The plug-in IR card uses its chassis network connection.
            positions = [(w * fraction, H * 0.50) for fraction in (-0.25, 0, 0.25)]
        else:
            start = -w * 0.46 + (15 if f == "gc100-rack" else 0)
            h.disc("DC barrel jack", (start + 3, y - 1, H * 0.50), 4.0, 2, h.void, True)
            face("Ethernet jack", start + 20, y - 1, H * 0.50, 14, 12, 2, h.void)
            serial_count = 1 if p.name == "GC-100-06" else 2
            for i in range(serial_count):
                x = start + 47 + i * 33
                face("DB9 connector shell", x, y - 1.5, H * 0.50, 26, 11, 2, h.nickel)
                face("Serial insert", x, y - 2.7, H * 0.50, 21, 7, 1, h.void)
                for row, count in enumerate((5, 4)):
                    for pin in range(count):
                        h.disc(
                            "Serial pin",
                            (
                                x + (pin - (count - 1) / 2) * 2.75,
                                y - 3.3,
                                H * 0.50 + (row - 0.5) * 2.8,
                            ),
                            0.58,
                            1,
                            h.nickel,
                            True,
                        )
            if serial_count == 2:
                green = coat("Green relay terminal", (0.035, 0.26, 0.09), 0.12, 0.46)
                for i in range(3):
                    x = start + 109 + i * 8
                    face("Relay terminal", x, y - 1.8, H * 0.50, 7.6, 12, 4, green)
                    face("Terminal opening", x, y - 4, H * 0.47, 5, 4, 1, h.void)
            first_ir = start + (73 if serial_count == 1 else 143)
            positions = [(first_ir + i * 11, H * 0.50) for i in range(serial_count * 3)]
        for x, z in positions:
            h.disc("IR output collar", (x, y - 1, z), 3.8, 1.5, h.metal, True, 0.3)
            h.disc("Emitter socket", (x, y - 2, z), 2.3, 1, h.void, True)
        h.typeface(
            "GLOBAL CACHE", (-w * 0.44, y - 1.7, H * 0.75), min(3, H * 0.10), h.void
        )
    else:
        n = 4 if f in {"install-amp", "quad-zone"} else 1
        for i in range(n):
            x = w * ((i + 0.5) / n - 0.5)
            h.disc(
                "Power / status",
                (x, y - 1, H * 0.46),
                min(2.0, w * 0.02),
                1,
                h.blue,
                True,
            )
            h.typeface(
                str(i + 1), (x + 4, y - 1.5, H * 0.40), min(4, H * 0.12), h.nickel
            )
        h.typeface(
            p.brand.upper(), (-w * 0.45, y - 1.6, H * 0.65), min(6, w * 0.027), h.frost
        )
        vent_grid(w, d, H)
        rear_io(w, d, H, "amp")
    if f in {"install-amp", "quad-zone", "gc100-rack"}:
        for side in (-1, 1):
            x = side * w * 0.49
            face("Rack ear", x, y, H * 0.50, w * 0.052, H, 2.4, h.metal)
            for z in [0.22, 0.76]:
                face(
                    "Rack mounting slot",
                    x,
                    y - 1.4,
                    H * z,
                    w * 0.018,
                    4,
                    1.0,
                    h.void,
                    1,
                )


def monitors(p):
    w, d, H = p.size
    for side in (-1, 1):
        before = set(bpy.context.scene.objects)
        rounded("Monitor cabinet", w, d, 2, H - 2, 4, h.graphite)
        face(
            "Driver baffle", 0, -d * 0.50, H * 0.5, w * 0.975, H * 0.965, 3, h.metal, 2
        )
        for z, r in [(H * 0.67, w * 0.11), (H * 0.37, w * 0.31)]:
            y = -d * 0.50 - 2
            h.disc("Driver mounting plate", (0, y, z), r * 1.15, 2, h.void, True, 1)
            # Shallow axisymmetric cone with rolled surround and dust cap.
            driver = h.shell(
                "Loudspeaker cone",
                [
                    (0, r),
                    (1.8, r),
                    (0.8, r * 0.87),
                    (-3, r * 0.43),
                    (-1, r * 0.26),
                    (1, r * 0.05),
                ],
                h.key,
            )
            driver.rotation_euler.x = math.pi / 2
            driver.location = h.metres((0, y - 2, z))
        h.typeface(
            p.brand,
            (0, -d * 0.5 - 2, H * 0.09),
            min(6, w * 0.045),
            h.nickel,
            align="CENTER",
        )
        for obj in set(bpy.context.scene.objects) - before:
            obj.location.x += side * w * 0.62 * h.MM


def special(p):
    w, d, H = p.size
    f = p.form
    if f == "monitor-pair":
        monitors(p)
    elif f == "turntable":
        h.feet(w, d, 13)
        rounded("Turntable plinth", w, d, 13, 51, 8, h.graphite, bevel=2)
        for r, z, mat in [(w * 0.342, 68, h.nickel), (w * 0.336, 72, h.rubber)]:
            h.disc("Platter", (-w * 0.073, 0, z), r, 6, mat, bevel=0.8)
        h.disc("Spindle", (-w * 0.073, 0, 78), 3, 8, h.silver)
        h.disc("Tonearm pivot", (w * 0.32, d * 0.28, 76), 18, 24, h.metal, bevel=2)
        h.rod(
            "Offset tonearm",
            [
                (w * 0.32, d * 0.28, 86),
                (w * 0.33, -d * 0.03, 86),
                (w * 0.26, -d * 0.27, 82),
            ],
            2.6,
            h.silver,
        )
        h.box("Headshell", (w * 0.25, -d * 0.28, 80), (15, 25, 9), h.graphite, 2)
        h.disc("Speed control", (-w * 0.39, -d * 0.37, 66), 9, 5, h.silver, bevel=0.7)
        cover = coat("Acrylic dust cover", (0.72, 0.79, 0.82), 0.0, 0.10)
        shader = cover.node_tree.nodes.get("Principled BSDF")
        # glTF exports alpha blending on this part, so the platter is visible in the viewer.
        shader.inputs["Alpha"].default_value = 0.13
        cover.diffuse_color = (0.72, 0.79, 0.82, 0.13)
        before_lid = set(bpy.context.scene.objects)
        h.box("Dust cover roof", (0, 0, H - 1), (w - 4, d - 4, 2), cover, 1.0)
        for x in [-1, 1]:
            h.box(
                "Dust cover side",
                (x * (w / 2 - 3), 0, (64 + H) / 2),
                (2, d - 4, H - 64),
                cover,
                1,
            )
        for y in [-1, 1]:
            h.box(
                "Dust cover end",
                (0, y * (d / 2 - 3), (64 + H) / 2),
                (w - 8, 2, H - 64),
                cover,
                1,
            )
        # Show the platter and tonearm with the dust cover raised on its rear hinges.
        angle = math.radians(-48)
        hinge = Vector(h.metres((0, d / 2 - 4, 64)))
        rotation = Matrix.Rotation(angle, 3, "X")
        for part in set(bpy.context.scene.objects) - before_lid:
            part.location = hinge + rotation @ (part.location - hinge)
            part.rotation_euler.x = angle
    elif f in {"restio", "restio-small"}:
        face("Square fabric baffle", 0, 0, H * 0.55, w, H * 0.90, d * 0.66, h.key, 8)
        grille(0, -d * 0.33 - 0.2, H * 0.55, w * 0.94, H * 0.83, True)
        display(0, -d * 0.335, H * 0.69, w * 0.38, H * 0.12, "10:08")
        h.rod(
            "Table support",
            [(0, d * 0.18, H * 0.45), (0, d * 0.32, H * 0.06), (0, 0, 3)],
            min(6, w * 0.018),
            h.silver,
        )
        rounded("Table foot", w * 0.55, d * 0.86, 0, 4, 4, h.silver)
    elif f == "sony-lantern":
        h.shell(
            "All-direction speaker",
            [
                (2, w * 0.36),
                (H * 0.10, w * 0.45),
                (H * 0.22, w * 0.42),
                (H * 0.32, w * 0.48),
                (H * 0.52, w * 0.47),
                (H * 0.85, w * 0.36),
                (H * 0.94, w * 0.31),
            ],
            h.graphite,
        )
        h.shell(
            "Lower light diffuser",
            [(H * 0.10, w * 0.45), (H * 0.12, w * 0.45), (H * 0.15, w * 0.43)],
            coat("Frosted light ring", (0.30, 0.51, 0.59), 0.15, 0.29),
        )
        h.shell(
            "Top acoustic grille",
            [
                (H * 0.62, w * 0.452),
                (H * 0.84, w * 0.37),
                (H * 0.94, w * 0.315),
                (H, w * 0.22),
            ],
            h.key,
        )
        h.disc("Top control", (0, 0, H), w * 0.13, 1.8, h.glass, bevel=0.5)
        h.typeface(
            "SONY", (0, -w * 0.47, H * 0.41), w * 0.047, h.nickel, align="CENTER"
        )
    elif f == "ceiling":
        h.disc(
            "In-ceiling back can",
            (0, 0, H * 0.50),
            w * 0.405,
            H * 0.88,
            h.graphite,
            bevel=4,
        )
        h.disc(
            "Paintable grille rim",
            (0, 0, H * 0.96),
            w * 0.50,
            H * 0.055,
            h.porcelain,
            bevel=2,
        )
        h.disc("Acoustic face", (0, 0, H * 0.99), w * 0.469, H * 0.018, h.bone, bevel=1)
        verts = []
        faces = []
        for j in range(-21, 22):
            for i in range(-21, 22):
                x = (i + 0.5 * (j % 2)) * w * 0.021
                y = j * w * 0.021
                if math.hypot(x, y) > w * 0.45:
                    continue
                a = len(verts)
                verts += [
                    (
                        x + math.cos(k * math.tau / 6) * w * 0.004,
                        y + math.sin(k * math.tau / 6) * w * 0.004,
                        H * 1.001,
                    )
                    for k in range(6)
                ]
                faces.append(tuple(range(a, a + 6)))
        h.mesh("Circular grille perforations", verts, faces, h.nickel)
    elif f in {"cube-pair", "jewel-pair"}:
        for x in [-w * 0.73, w * 0.73]:
            for i in range(2 if f == "jewel-pair" else 1):
                height = H / 2 if f == "jewel-pair" else H
                rounded(
                    "Satellite enclosure",
                    w,
                    d,
                    i * height + 2,
                    height - 2,
                    4,
                    h.graphite,
                    x,
                )
                face(
                    "Satellite grille",
                    x,
                    -d * 0.5,
                    i * height + height * 0.5,
                    w * 0.94,
                    height * 0.90,
                    2,
                    h.key,
                    2,
                )
                grille(
                    x,
                    -d * 0.50 - 1.1,
                    i * height + height * 0.5,
                    w * 0.90,
                    height * 0.82,
                )
    elif f == "wave":
        rounded("SoundTouch pedestal", w * 0.94, d * 0.92, 0, H * 0.15, 8, h.graphite)
        poly = h.rounded_rect(w, d, 12)
        h.outline(
            "Waveguide cabinet",
            poly,
            [(H * 0.15, 0.96), (H * 0.35, 1), (H * 0.89, 0.96), (H, 0.88)],
            h.key,
            1.4,
        )
        for side in (-1, 1):
            face(
                "Acoustic panel",
                side * w * 0.336,
                -d * 0.467,
                H * 0.54,
                w * 0.265,
                H * 0.60,
                3,
                h.graphite,
                3,
            )
            for i in range(15):
                face(
                    "Louvred sound outlet",
                    side * w * 0.336,
                    -d * 0.467 - 1.8,
                    H * (0.31 + i * 0.03),
                    w * 0.24,
                    1.25,
                    1,
                    h.void,
                )
        display(0, -d * 0.49, H * 0.64, w * 0.30, H * 0.20, "10:08")
        face("CD slot", 0, -d * 0.49 - 1, H * 0.40, w * 0.32, 2.3, 1.2, h.void)
    elif f == "videowave":
        face("Display housing", 0, 0, H * 0.55, w, H * 0.88, d * 0.68, h.graphite, 7)
        face("Acoustic bezel", 0, -d * 0.34, H * 0.55, w * 0.98, H * 0.84, 4, h.key, 5)
        face(
            "LCD panel",
            0,
            -d * 0.34 - 2.8,
            H * 0.57,
            w * 0.923,
            H * 0.752,
            2,
            h.glass,
            2,
        )
        for side in [-1, 1]:
            h.box(
                "Table foot",
                (side * w * 0.31, 0, H * 0.052),
                (w * 0.10, d, H * 0.09),
                h.metal,
                3,
            )
    elif f == "atom":
        rounded("ATOM enclosure", w, d, 0, H, 2.2, h.graphite)
        rounded("Push-button top", w * 0.82, d * 0.82, H - 0.2, 0.85, 2.2, h.key)
        h.disc("RGB light pipe", (0, 0, H + 0.65), 2, 0.4, h.frost)
        face("USB-C opening", 0, -d / 2, H * 0.48, 8, 3, 1, h.void, 1)
        face("Grove connector", 0, d / 2, H * 0.5, 10, 5, 0.9, h.bone)
        h.disc("IR window", (w * 0.32, -d * 0.50, H * 0.72), 1.25, 0.8, h.irblue, True)
    elif f == "athom":
        rounded("Infrared bridge", w, d, 1, H - 1, 8, h.glass, bevel=2)
        rounded("Optical top", w * 0.90, d * 0.90, H - 0.3, 0.7, 7, h.irblue)
        face("USB inlet", 0, d * 0.5, H * 0.37, 8, 3, 1, h.void)
        h.disc(
            "Activity light", (w * 0.28, -d * 0.47, H * 0.56), 0.8, 0.5, h.blue, True
        )
    elif f == "handset":
        rounded("Representative IR handset", w, d, 0, H, 8, h.graphite, bevel=2)
        for symbol, y in [("+", 0.14), ("−", -0.05), ("MUTE", -0.31)]:
            r = w * (0.18 if symbol != "MUTE" else 0.23)
            h.disc("Learnable button", (0, d * y, H + 0.6), r, 2, h.rubber, bevel=0.6)
            h.typeface(
                symbol,
                (0, d * y - r * 0.28, H + 1.8),
                r * (0.58 if symbol == "MUTE" else 1.45),
                h.frost,
                True,
                "CENTER",
            )
        h.disc(
            "Power key", (-w * 0.25, d * 0.36, H + 0.6), w * 0.083, 2, h.red, bevel=0.6
        )
        face("IR window", 0, d * 0.5, H * 0.58, w * 0.40, H * 0.35, 1.6, h.irblue, 2)
    else:
        raise ValueError(f"Missing mesh builder for {p.form}")
