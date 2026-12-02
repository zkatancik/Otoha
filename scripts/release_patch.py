"""Prepare an Otoha patch, then submit the tested main commit from the release Mac."""
import argparse
import fcntl
import json
import os
from pathlib import Path
import plistlib
import re
import shutil
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
PROJECT = ROOT / "ios/Otoha.xcodeproj"
BUNDLE = "com.zkatancik.otoha"
TOOLS = Path.home() / "Library/Application Support/Otoha/bin"
LIVE = {"READY_FOR_DISTRIBUTION", "READY_FOR_SALE"}
SUBMITTED = LIVE | {"WAITING_FOR_REVIEW", "IN_REVIEW", "PROCESSING_FOR_DISTRIBUTION",
                    "PROCESSING_FOR_APP_STORE", "PENDING_APPLE_RELEASE"}


def output(*args):
    return subprocess.check_output(args, cwd=ROOT, text=True).strip()


def run(*args):
    subprocess.run(args, cwd=ROOT, check=True)


def asc(*args):
    return json.loads(output("asc", *args, "--output", "json"))


def setting(text, name, pattern):
    values = set(re.findall(r"\b" + name + r" = (" + pattern + r");", text))
    if len(values) != 1:
        raise SystemExit(f"Expected one shared {name} across project configurations.")
    return values.pop()


def next_patch(version):
    major, minor, *patch = map(int, version.split("."))
    return f"{major}.{minor}.{(patch[0] if patch else 0) + 1}"


def version_state(version):
    attrs = version["attributes"]
    return attrs.get("appVersionState") or attrs.get("appStoreState")


def submit(version, build, notes, folder):
    sha = output("git", "rev-parse", "HEAD")
    if output("git", "status", "--porcelain") or output("git", "ls-remote", "origin", "refs/heads/main").split()[0] != sha:
        raise SystemExit("Submit from a clean checkout of the exact commit pushed to origin/main.")
    app = asc("apps", "view", "--id", BUNDLE, "--fields", "bundleId")["data"]
    if app["attributes"]["bundleId"] != BUNDLE:
        raise SystemExit("App Store Connect returned a different app.")
    app_id = app["id"]
    versions = asc("versions", "list", "--app", app_id, "--platform", "IOS", "--paginate")["data"]
    target = next((v for v in versions if v["attributes"]["versionString"] == version), None)
    job = folder / f"{version}-{build}"
    receipt = job / "commit"
    if target and version_state(target) in SUBMITTED and receipt.exists() and receipt.read_text() == sha:
        attached = asc("versions", "view", "--version-id", target["id"], "--include", "build")
        if any(item["type"] == "builds" and item["attributes"]["version"] == build for item in attached.get("included", [])):
            print(f"Otoha {version} ({build}): {version_state(target)}")
            return
        raise SystemExit("Apple has a different build on this version. Check the submission.")
    live = [v["attributes"]["versionString"] for v in versions if version_state(v) in LIVE]
    if not live or next_patch(max(live, key=lambda v: tuple(map(int, v.split("."))))) != version:
        raise SystemExit("Only the next patch of a live iOS version can be submitted.")
    if target and (version_state(target) != "PREPARE_FOR_SUBMISSION" or not receipt.is_file()):
        raise SystemExit("This Apple version already exists outside this pending release. Check its status.")
    os.environ.update(SENTRY_ORG="orchestrate-gt", SENTRY_PROJECT="otoha")
    job.mkdir(exist_ok=True)
    if receipt.exists() and receipt.read_text() != sha:
        raise SystemExit("Another commit already claimed this version and build.")
    builds = asc("builds", "list", "--app", app_id, "--platform", "IOS", "--version", version,
                 "--build-number", build, "--processing-state", "all")["data"]
    started = job / "upload-started"
    if builds and not started.exists():
        raise SystemExit("Apple already has this build from a different upload.")
    receipt.write_text(sha)
    archive = job / "Otoha.xcarchive"
    ipa = job / "Otoha.ipa"
    if not ipa.exists():
        with tempfile.TemporaryDirectory(dir=job) as tmp:
            scratch = Path(tmp)
            new_archive = scratch / "Otoha.xcarchive"
            run("xcodebuild", "-project", PROJECT, "-scheme", "Otoha", "-configuration", "Release",
                "-destination", "generic/platform=iOS", "-archivePath", new_archive, "-allowProvisioningUpdates",
                f"OTOHA_GIT_COMMIT={sha}", "OTOHA_DIAGNOSTICS_ENVIRONMENT=production", "archive")
            release_cli = shutil.which("apple-release")
            if release_cli:
                run(release_cli, new_archive, "--export-dir", scratch / "export")
            else:
                options = scratch / "ExportOptions.plist"
                options.write_bytes(plistlib.dumps({"method": "app-store-connect", "destination": "export",
                                                    "signingStyle": "automatic", "manageAppVersionAndBuildNumber": False,
                                                    "uploadSymbols": True}))
                run("xcodebuild", "-exportArchive", "-archivePath", new_archive, "-exportOptionsPlist", options,
                    "-exportPath", scratch / "export", "-allowProvisioningUpdates")
            run("sentry", "debug-files", "upload", "--wait", new_archive / "dSYMs/Otoha.app.dSYM",
                new_archive / "dSYMs/OtohaControls.appex.dSYM")
            if archive.exists():
                shutil.rmtree(archive)
            new_archive.rename(archive)
            (scratch / "export/Otoha.ipa").rename(ipa)
    if not builds:
        started.touch()
        run("asc", "builds", "upload", "--app", app_id, "--ipa", ipa, "--wait")
    run("asc", "builds", "wait", "--app", app_id, "--platform", "IOS", "--version", version,
        "--build-number", build, "--fail-on-invalid", "--timeout", "40m")
    if target:
        run("asc", "versions", "update", "--version-id", target["id"], "--release-type", "AFTER_APPROVAL")
    else:
        run("asc", "versions", "create", "--app", app_id, "--platform", "IOS", "--version", version,
            "--release-type", "AFTER_APPROVAL")
    locales = asc("localizations", "list", "--app", app_id, "--version", version, "--paginate")["data"]
    if not locales:
        raise SystemExit("Apple returned no localizations for the new version.")
    for loc in locales:
        run("asc", "localizations", "update", "--id", loc["id"], "--whats-new", notes)
    # Apple can bundle subscription changes into the same draft. A bugfix release covers this app version only.
    drafts = asc("review", "submissions", "list", "--app", app_id, "--platform", "IOS",
                 "--state", "READY_FOR_REVIEW", "--paginate")["data"]
    target_id = asc("versions", "view", "--app", app_id, "--version", version, "--platform", "IOS")["data"]["id"]
    for draft in drafts:
        items = asc("review", "items", "list", "--submission", draft["id"], "--paginate")["data"]
        if any(item.get("relationships", {}).get("appStoreVersion", {}).get("data") !=
               {"type": "appStoreVersions", "id": target_id} for item in items):
            raise SystemExit("Apple has other items in an iOS review submission. Check before submitting this patch.")
    run("asc", "review", "submit", "--app", app_id, "--platform", "IOS", "--version", version,
        "--build-number", build, "--wait", "--confirm")
    print(f"Submitted Otoha {version} ({build}) at {sha} for App Review with automatic release.")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("action", choices=["plan", "bump", "submit"])
    parser.add_argument("--notes", help="Customer-facing What's New text for this patch.")
    args = parser.parse_args()
    path = PROJECT / "project.pbxproj"
    text = path.read_text()
    version = setting(text, "MARKETING_VERSION", r"\d+\.\d+(?:\.\d+)?")
    build = setting(text, "CURRENT_PROJECT_VERSION", r"\d+")
    if args.action in {"plan", "bump"}:
        new = next_patch(version)
        number = str(int(build) + 1)
        print(f"{version} ({build}) -> {new} ({number})")
        if args.action == "bump":
            path.write_text(text.replace(f"MARKETING_VERSION = {version};", f"MARKETING_VERSION = {new};")
                                .replace(f"CURRENT_PROJECT_VERSION = {build};", f"CURRENT_PROJECT_VERSION = {number};"))
        return
    if not args.notes or not args.notes.strip():
        parser.error("submit requires --notes")
    os.environ["PATH"] = str(TOOLS) + os.pathsep + os.environ["PATH"]
    os.environ["DO_NOT_TRACK"] = "1"
    folder = Path.home() / "Library/Application Support/Otoha/releases"
    folder.mkdir(mode=0o700, parents=True, exist_ok=True)
    with (folder / "release.lock").open("a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        submit(version, build, args.notes.strip(), folder)


if __name__ == "__main__":
    main()
