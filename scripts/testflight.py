#!/usr/bin/env python3
"""Sign an iOS or tvOS archive for App Store Connect and verify its release destination."""
import argparse
import base64
from datetime import datetime, timezone
import fcntl
import json
from pathlib import Path
import os
import plistlib
import secrets
import subprocess
import tempfile
import time

BASE = Path.home() / "Library/Application Support/Otoha"
ASC = BASE / "bin/asc"
PLATFORMS = {"iphoneos": ("IOS", "IOS_APP_STORE"), "appletvos": ("TV_OS", "TVOS_APP_STORE")}


def apple(*args):
    return json.loads(subprocess.check_output([ASC, *args, "--output", "json"]))


def setup_signing(signing):
    """Provision the team distribution identity on this release Mac."""
    signing = signing.resolve()
    signing.mkdir(mode=0o700, parents=True, exist_ok=True)
    receipt = signing / "install.json"
    cert_path = signing / "certificate.json"
    if not receipt.exists():
        # Preserve the CSR key across interrupted attempts until the keychain is ready.
        key = signing / "distribution.key"
        csr = signing / "distribution.csr"
        if not cert_path.exists():
            if not csr.exists():
                subprocess.run(["openssl", "req", "-new", "-newkey", "rsa:2048", "-nodes",
                                "-keyout", key, "-out", csr, "-subj", "/CN=Otoha Release Mac"], check=True)
            cert = apple("certificates", "create", "--certificate-type", "DISTRIBUTION", "--csr", csr)
            cert_path.write_text(json.dumps(cert))
        cert = json.loads(cert_path.read_text())["data"]
        password = signing / "keychain.password"
        if not password.exists():
            password.write_text(secrets.token_hex(32))
        with tempfile.TemporaryDirectory(dir=signing) as tmp:
            folder = Path(tmp)
            der = folder / "distribution.cer"
            der.write_bytes(base64.b64decode(cert["attributes"]["certificateContent"]))
            secret = folder / "identity.password"
            secret.write_text(secrets.token_hex(32))
            p12 = folder / "distribution.p12"
            apple("certificates", "export", "--certificate", der, "--private-key", key,
                  "--password-file", secret, "--p12-out", p12)
            result = apple("signing", "keychain", "install", "--identity", p12,
                           "--identity-password-file", secret, "--keychain", signing / "release.keychain-db",
                           "--keychain-password-file", password, "--add-apple-intermediates",
                           "--add-to-search-list", "--confirm")
            receipt.write_text(json.dumps(result))
        key.unlink()
    cert = json.loads(cert_path.read_text())["data"]
    print(f"Signing assets in {signing} expire {cert['attributes']['expirationDate'][:10]}.")


def archive_metadata(archive):
    info = plistlib.loads((archive / "Info.plist").read_bytes())["ApplicationProperties"]
    app = archive / "Products" / info["ApplicationPath"]
    main = plistlib.loads((app / "Info.plist").read_bytes())
    platform = main["DTPlatformName"]
    if platform not in PLATFORMS:
        raise SystemExit(f"Unsupported archive platform: {platform}")
    bundles = {main["CFBundleIdentifier"]}
    for path in (*app.rglob("*.appex"), *app.rglob("*.app")):
        bundles.add(plistlib.loads((path / "Info.plist").read_bytes())["CFBundleIdentifier"])
    return info, PLATFORMS[platform], sorted(bundles)


def profiles_for(bundles, profile_type, cert_id):
    records = apple("profiles", "list", "--profile-type", profile_type, "--profile-state", "ACTIVE",
                    "--include", "bundleId,certificates", "--paginate")
    identifiers = {b["id"]: b["attributes"]["identifier"] for b in records.get("included", [])
                   if b["type"] == "bundleIds"}
    installed = Path.home() / "Library/Developer/Xcode/UserData/Provisioning Profiles"
    installed.mkdir(parents=True, exist_ok=True)
    profiles = {}
    for bundle in bundles:
        existing = next((p for p in records["data"]
                         if datetime.fromisoformat(p["attributes"]["expirationDate"].replace("Z", "+00:00")) > datetime.now(timezone.utc)
                         and identifiers.get(p["relationships"]["bundleId"]["data"]["id"]) == bundle
                         and any(c["id"] == cert_id for c in p["relationships"]["certificates"]["data"])), None)
        if existing is None:
            matches = apple("bundle-ids", "list", "--identifier", bundle)["data"]
            exact = [b["id"] for b in matches if b["attributes"]["identifier"] == bundle]
            if len(exact) != 1:
                raise SystemExit(f"Register {bundle} on the release team before exporting this archive.")
            existing = apple("profiles", "create", "--bundle", exact[0], "--profile-type", profile_type,
                             "--certificate", cert_id, "--name", f"CLI {bundle} {int(time.time())}")["data"]
        profile = existing["attributes"]
        uuid = profile["uuid"]
        (installed / f"{uuid}.mobileprovision").write_bytes(base64.b64decode(profile["profileContent"]))
        profiles[bundle] = uuid
    return profiles


def export(archive, scratch, signing, destination=None):
    info, (_, profile_type), bundles = archive_metadata(archive)
    identity = json.loads((signing / "install.json").read_text())
    if identity["teamId"] != info["Team"]:
        raise SystemExit("Archive and signing identity belong to different Apple teams.")
    apple("signing", "keychain", "unlock", "--keychain", identity["keychainPath"],
          "--keychain-password-file", signing / "keychain.password")
    cert = json.loads((signing / "certificate.json").read_text())["data"]
    profiles = profiles_for(bundles, profile_type, cert["id"])
    destination = destination or scratch / "export"
    options = dict(method="app-store-connect", destination="export", signingStyle="manual",
                   signingCertificate=identity["certificateSha1"], teamID=identity["teamId"],
                   provisioningProfiles=profiles, manageAppVersionAndBuildNumber=False)
    plist = scratch / "ExportOptions.plist"
    plist.write_bytes(plistlib.dumps(options))
    subprocess.run(["xcodebuild", "-exportArchive", "-archivePath", archive,
                    "-exportOptionsPlist", plist, "-exportPath", destination], check=True)
    ipa, = destination.glob("*.ipa")
    return ipa


def distribute(archive, signing, upload_only, group_name):
    info, (platform, _), _ = archive_metadata(archive)
    bundle = info["CFBundleIdentifier"]
    records = apple("apps", "list", "--bundle-id", bundle)["data"]
    matches = [app for app in records if app["attributes"]["bundleId"] == bundle]
    if len(matches) != 1:
        raise SystemExit(f"An accessible App Store Connect record for {bundle} is required for upload.")
    app = matches[0]
    app_id = app["id"]
    if not upload_only:
        groups = apple("testflight", "groups", "list", "--app", app_id, "--paginate")["data"]
        choices = [g for g in groups if g["attributes"]["isInternalGroup"]
                   and (not group_name or group_name in (g["id"], g["attributes"]["name"]))]
        if len(choices) != 1:
            raise SystemExit("Select one internal group using --group NAME or ID.")
        group = choices[0]
    version, build = info["CFBundleShortVersionString"], info["CFBundleVersion"]
    selector = ["--app", app_id, "--platform", platform, "--version", version, "--build-number", build]
    # A stale reservation may coexist with a completed upload for the same build.
    uploads = apple("builds", "uploads", "list", "--app", app_id, "--platform", platform,
                    "--cf-bundle-short-version", version, "--cf-bundle-version", build, "--paginate")["data"]
    states = {row["attributes"]["state"]["state"] for row in uploads}
    builds = apple("builds", "list", *selector, "--processing-state", "all")["data"]
    if not builds and states.isdisjoint({"PROCESSING", "COMPLETE"}):
        with tempfile.TemporaryDirectory() as tmp:
            ipa = export(archive, Path(tmp), signing)
            subprocess.run([ASC, "builds", "upload", "--app", app_id, "--ipa", ipa, "--version", version,
                            "--build-number", build, "--checksum"], check=True)

    subprocess.run([ASC, "builds", "wait", *selector, "--timeout", "40m", "--fail-on-invalid"], check=True)
    build_record, = apple("builds", "list", *selector, "--processing-state", "VALID")["data"]
    build_id = build_record["id"]
    if upload_only:
        print(f"{app['attributes']['name']} {version} ({build}) is processed and available in App Store Connect.")
        return

    if build_record["attributes"]["expired"]:
        raise SystemExit("This TestFlight build has expired. Archive a new build number.")

    def assigned():
        return any(g["id"] == group["id"] for g in apple("builds", "groups", "list", "--build-id", build_id)["groups"])

    if not assigned():
        apple("builds", "add-groups", "--build-id", build_id, "--group", group["id"])
    for _ in range(30):
        state = apple("builds", "build-beta-detail", "view", "--build-id", build_id)["data"]["attributes"]
        if state["internalBuildState"] == "IN_BETA_TESTING" and assigned():
            print(f"{app['attributes']['name']} {version} ({build}) is available to {group['attributes']['name']}.")
            return
        time.sleep(10)
    raise SystemExit(f"Internal testing still pending ({state['internalBuildState']}). Rerun to resume.")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    action = parser.add_mutually_exclusive_group(required=True)
    action.add_argument("archive", type=Path, nargs="?")
    action.add_argument("--setup-signing", action="store_true")
    parser.add_argument("--signing-dir", type=Path, default=BASE / "signing")
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--export-dir", type=Path, help="Export a signed IPA locally to an empty directory.")
    mode.add_argument("--upload-only", action="store_true", help="Upload and verify processing for an App Store release.")
    parser.add_argument("--group", help="Internal TestFlight group name or ID (defaults to the only internal group).")
    args = parser.parse_args()
    if args.setup_signing and (args.export_dir or args.upload_only or args.group):
        parser.error("release options require an archive")
    if args.group and (args.export_dir or args.upload_only):
        parser.error("--group applies to internal TestFlight distribution")
    os.umask(0o077)
    BASE.mkdir(parents=True, exist_ok=True)
    with (BASE / "testflight.lock").open("a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        if args.setup_signing:
            setup_signing(args.signing_dir)
        elif args.export_dir:
            folder = args.export_dir.resolve()
            folder.mkdir(parents=True, exist_ok=True)
            if any(folder.iterdir()):
                parser.error("--export-dir requires an empty destination")
            with tempfile.TemporaryDirectory() as tmp:
                print(export(args.archive.resolve(), Path(tmp), args.signing_dir, folder))
        else:
            distribute(args.archive.resolve(), args.signing_dir, args.upload_only, args.group)
