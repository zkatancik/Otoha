"""Run the hardware-free protocol suite with published, revision-pinned reference data."""
import argparse
import csv
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile
import zipfile


ROOT = Path(__file__).resolve().parents[2]
# Keep the source files in their upstream layout so each replay also works
# against a developer's own checkout of the corresponding repository.
SOURCES = [
    ("mkulesh/onpc", "81b55c2dd24b6f288ceb61a9777796e8a233cf7e", "OTOHA_ISCP_CAPTURES",
     "doc/ISCP/ReceiverInformation", ["doc/ISCP/ISCP_AVR_153.xlsx", "doc/ISCP/PioneerLegacy/Pioneer_AVR_104.xlsx"]),
    ("ol-iver/denonavr", "a8209c44f036661b2ec3e908510464f7904263a2", "OTOHA_DENON_CAPTURES", "tests/xml", []),
    ("svrooij/sonos-api-docs", "ece20b10b007af68df6f10087f855b5d13773720", "OTOHA_SONOS_CAPTURES",
     "generator/sonos-docs/data", []),
    ("mjg59/python-broadlink", "730853e5faf2cf979596662faf9def2b1f8fee6d", "OTOHA_BROADLINK_REGISTRY",
     "broadlink/__init__.py", []),
    ("tbaur/homebridge-bluos", "a90f1e6d30aeca5c2c1ce228b29322fef70d3e4f", "OTOHA_BLUOS_CAPTURES",
     "tests/fixtures", []),
]

# Each of these paths is exercised by check.py before the report is written.
FAMILY_FIXTURES = {"Harman remote", "MusicCast", "BluOS", "SoundTouch", "HEOS", "OpenHome", "Learned infrared"}
IR_FIXTURES = {"IRKit", "Nature", "Global Caché", "Tasmota", "ESPHome"}


def reference_files(cache, workspace, offline):
    env = {}
    for owner_repo, rev, key, path, extra in SOURCES:
        name = owner_repo.split("/")[1]
        repo = cache / (name + ".git")
        git = ["git", "--git-dir", str(repo)]
        if not repo.is_dir() or subprocess.run(git + ["cat-file", "-e", rev + "^{commit}"],
                                               stderr=subprocess.DEVNULL).returncode:
            if offline:
                raise SystemExit(f"Missing cached reference {owner_repo} at {rev}. Run once without --offline.")
            subprocess.run(["git", "init", "--bare", "-q", str(repo)], check=True)
            subprocess.run(git + ["fetch", "--quiet", "--depth=1", "--no-tags", "https://github.com/" + owner_repo + ".git",
                                  rev + ":refs/conformance/" + rev], check=True)
        archive = workspace / (name + ".zip")
        subprocess.run(git + ["archive", "--format=zip", "--output=" + str(archive), rev, "--", path, *extra], check=True)
        with zipfile.ZipFile(archive) as files:
            files.extractall(workspace / name)
        env[key] = str(workspace / name / path)
        print(f"{owner_repo} {rev}", flush=True)
    return env


def coverage(iscp, denon, sonos, broadlink, bluos, report):
    """Join the successfully replayed identities to shipping catalog labels."""
    catalog = json.loads((ROOT / "ios/Otoha/supported-devices.json").read_text())
    rows = []
    unmatched = {"eISCP": set(iscp), "Denon/Marantz AVR": set(denon), "UPnP AV": set(sonos),
                 "BroadLink": set(broadlink), "BluOS": set(bluos)}
    links = {key: f"https://github.com/{repo}/tree/{rev}/{path}" for repo, rev, key, path, _ in SOURCES}
    for group in catalog["groups"]:
        family, brand = group["family"], group["brand"]
        for model in group["models"]:
            key, identity = family, model
            if family == "eISCP":
                evidence = iscp[model]
                reference = links["OTOHA_ISCP_CAPTURES"]
            elif family == "Denon/Marantz AVR":
                evidence = "Deviceinfo identity and advertised controls replayed. Writes exercised on representative receivers."
                reference = links["OTOHA_DENON_CAPTURES"]
            elif family == "UPnP AV" and brand in ("Sonos", "IKEA / Sonos"):
                identity = re.search(r"\((S\d+)\b", model).group(1)
                evidence = "Captured SOAP services and actions exercised against simulated player states."
                reference = links["OTOHA_SONOS_CAPTURES"]
            elif family == "IR blasters" and brand == "BroadLink":
                key = brand
                evidence = f"Native discovery and IR replay checked against {broadlink[model]} published product ID(s)."
                reference = links["OTOHA_BROADLINK_REGISTRY"].replace("/tree/", "/blob/")
            elif family == "BluOS" and model in bluos:
                evidence = bluos[model]
                reference = links["OTOHA_BLUOS_CAPTURES"]
            elif (family in FAMILY_FIXTURES or (family == "UPnP AV" and brand in ("WiiM", "Sony"))
                  or (family == "IR blasters" and brand in IR_FIXTURES)):
                rows.append((family, brand, model, "Family fixture", "Family control path exercised with representative fixtures.",
                             group["evidence"], group["source"], ""))
                continue
            else:
                raise ValueError(f"No conformance fixture for {family} / {brand} / {model}")
            if identity not in unmatched[key]:
                raise ValueError(f"Missing or repeated replay for {family} / {brand} / {model}")
            unmatched[key].remove(identity)
            rows.append((family, brand, model, "Model-specific replay", evidence, group["evidence"], group["source"], reference))
    extra = {family: sorted(ids) for family, ids in unmatched.items() if ids}
    if extra:
        raise ValueError(f"Replayed identities without catalog entries: {extra}")
    matched = sum(row[3] == "Model-specific replay" for row in rows)
    print(f"{len(rows)} catalog entries: {matched} with model-specific replays, {len(rows) - matched} with family fixtures.")
    if report:
        report = Path(report)
        with tempfile.TemporaryDirectory(dir=report.parent) as folder:
            temp = Path(folder) / "coverage.csv"
            with temp.open("w", encoding="utf-8", newline="") as out:
                writer = csv.writer(out)
                writer.writerow(("Family", "Brand", "Model", "Automated coverage", "What passed", "Catalog evidence",
                                 "Catalog reference", "Replay reference"))
                writer.writerows(rows)
            os.replace(temp, report)
        print(f"Coverage report written to {report}")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--cache", type=Path, default=Path.home() / "Library/Caches/Otoha/protocol-references",
                        help="Directory for cached Git objects")
    parser.add_argument("--offline", action="store_true", help="Require cached references and skip downloading")
    parser.add_argument("--report", type=Path, help="Write the coverage of every shipping label to this CSV after a successful run")
    args = parser.parse_args()
    if args.report and not args.report.resolve().parent.is_dir():
        parser.error("The report's parent directory must exist.")
    with tempfile.TemporaryDirectory() as folder:
        env = os.environ | reference_files(args.cache.resolve(), Path(folder), args.offline)
        env.pop("PYTHONOPTIMIZE", None)
        env.update(OTOHA_CONFORMANCE="1", OTOHA_TEST_DELAY_MS="120",
                   OTOHA_COVERAGE_REPORT=str(args.report.resolve()) if args.report else "")
        subprocess.run([sys.executable, "-u", str(ROOT / "test/native/check.py")], env=env, check=True)


if __name__ == "__main__":
    main()
