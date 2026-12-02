"""Join customer-facing product identities to enclosure drawings and existing HK/IR assets."""

import json
import re
import unicodedata
from collections import defaultdict
from dataclasses import dataclass
from pathlib import Path

from hardware_catalog import catalog as legacy_catalog

DESIGN = Path(__file__).resolve().parent
APP = DESIGN.parent / "ios/Otoha"
PORTRAITS = APP / "hardware"


def normalized(text):
    return "".join(
        c
        for c in unicodedata.normalize("NFKD", text.casefold())
        if c.isalnum() or c == "+"
    )


def identifier(text):
    return re.sub(r"[^A-Za-z0-9]", "", unicodedata.normalize("NFKD", text))


def names(label):
    main, _, suffix = label.partition(" (")
    result = [label, main]
    if suffix:
        result.append(suffix.removesuffix(")"))
    if main.endswith("/D"):
        result.extend((main[:-2], main[:-2] + "D"))
    return list(dict.fromkeys(result))


def qualified(brand, label):
    return (
        label if normalized(label).startswith(normalized(brand)) else f"{brand} {label}"
    )


@dataclass(frozen=True)
class Product:
    brand: str
    name: str
    form: str
    size: tuple
    key: str
    source: str

    @property
    def label(self):
        return qualified(self.brand, self.name)

    @property
    def aliases(self):
        return tuple(names(self.name))


# Network beacons and retail labels sometimes use different names for the same housing.
REUSE = {
    ("Global Caché", "iTach IP2IR-P (PoE)"): "IP2IR",
    ("Global Caché", "iTach Flex IP"): "FlexIP",
    ("Global Caché", "iTach Flex IP with PoE"): "FlexPoE",
    ("ESPHome", "Configured ESPHome IR transmitters"): "TasmotaIR",
    ("Tasmota", "Tasmota IRsend emitters"): "TasmotaIR",
}
ADVERTISEMENTS = {
    "Global Caché iTachIP2IR": "IP2IR",
    "Global Caché iTachWF2IR": "WF2IR",
    "Global Caché iTachFlexEthernet": "FlexIP",
    "Global Caché iTachFlexEthernetPoE": "FlexPoE",
    "Global Caché iTachFlexWiFi": "FlexWiFi",
    "ESPHome IR": "TasmotaIR",
    "Global Caché IR3": "GlobalCacheGlobalConnectInfraredmodule",
    "Global Caché IR": "GlobalCacheGlobalConnectInfraredmodule",
    "Sonos S1": "SonosS1hardware",
    "Sonos, Inc. S1": "SonosS1hardware",
    "Infrared stereo": "AnybrandLearnedRemote",
}


def directory():
    return json.loads((APP / "supported-devices.json").read_text())["groups"]


def emitter_assets(groups, aliases):
    return {aliases[qualified(group["brand"], model)] for group in groups
            if group["family"] == "IR blasters" for model in group["models"]}


def drawings():
    result = {}
    for line in (DESIGN / "product-forms.tsv").read_text().splitlines():
        if not line or line.startswith("#"):
            continue
        brand, form, size, labels = line.split("|")
        for label in labels.split(";"):
            key = (brand, normalized(label))
            if key in result:
                raise ValueError(f"Duplicate drawing for {brand} {label}")
            result[key] = (form, tuple(map(float, size.split())))
    return result


def load():
    legacy = list(legacy_catalog())
    legacy_aliases = {
        label: model.key for model in legacy for label in (model.label, *model.aliases)
    }
    by_name = {normalized(label): key for label, key in legacy_aliases.items()}
    templates = drawings()
    measurements = json.loads((DESIGN / "product-measurements.json").read_text())
    products = []
    claims = defaultdict(set)
    aliases = dict(legacy_aliases)
    keys = {model.key for model in legacy}
    for group in directory():
        brand = group["brand"]
        for label in group["models"]:
            variants = names(label)
            existing = REUSE.get((brand, label))
            if not existing and brand in {
                "Harman Kardon",
                "BroadLink",
                "IRKit",
                "Nature",
                "Global Caché",
            }:
                existing = next(
                    (
                        by_name[normalized(v)]
                        for v in variants
                        if normalized(v) in by_name
                    ),
                    None,
                )
            asset = existing
            if not asset:
                template = next(
                    (
                        templates[brand, normalized(v)]
                        for v in variants
                        if (brand, normalized(v)) in templates
                    ),
                    None,
                )
                if template is None:
                    raise ValueError(f"Missing enclosure drawing for {brand} {label}")
                form, size = template
                record = measurements.get(brand, {}).get(label, {})
                size = tuple(record.get("size", size))
                short = variants[1] if len(variants) > 1 else label
                if (
                    brand in {"Sonos", "IKEA / Sonos", "Bluesound"}
                    and len(variants) > 1
                ):
                    short = variants[-1]
                asset = identifier(brand) + (
                    identifier(short) if brand != "Any brand" else "LearnedRemote"
                )
                if asset in keys:
                    raise ValueError(f"Duplicate Blender asset key {asset}")
                products.append(
                    Product(
                        brand,
                        label,
                        form,
                        size,
                        asset,
                        record.get("source", group["source"]),
                    )
                )
                keys.add(asset)
            for v in variants:
                for name in (v, qualified(brand, v)):
                    claims[name].add(asset)
            aliases[qualified(brand, label)] = asset
    # A bare "Amp" or "NODE" can describe multiple products. Keep only explicit,
    # unambiguous aliases, including hardware identifiers advertised by players.
    by_normal = defaultdict(set)
    for label, claimed in claims.items():
        by_normal[normalized(label)].update(claimed)
    for label, claimed in claims.items():
        if len(by_normal[normalized(label)]) == 1:
            aliases[label] = next(iter(claimed))
    aliases.update(ADVERTISEMENTS)
    for name, key in aliases.items():
        if key not in keys:
            raise ValueError(f"{name} references missing asset {key}")
    return products, aliases


def save_aliases():
    _, aliases = load()
    (PORTRAITS / "catalog.json").write_text(
        json.dumps(aliases, ensure_ascii=False, indent=2) + "\n"
    )


if __name__ == "__main__":
    save_aliases()
