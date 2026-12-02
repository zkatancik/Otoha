# Production diagnostics and patch releases

The app and Control Center extension use the private Otoha project in the orchestrate-gt Sentry organization. Release builds contain its public ingestion key. Debug builds leave reporting unconfigured unless the developer supplies an OTOHA_SENTRY_DSN build setting.

**Share diagnostics** appears in first-run setup and Settings. An opt-in applies to both the app and extension. Reports can include code locations, app and OS versions, a known stereo model and a fixed failure code. A crash is normally delivered when the affected process next launches with connectivity. Handled failures can arrive during the session. Repeated occurrences of a handled code in the same operation are limited to one per ten minutes per process. Cancellation, an offline stereo and ordinary setup mistakes are expected conditions.

The free Developer plan includes 5,000 errors per billing month across the organization. Leave paid usage, Seer, replay, logging and tracing off for this workflow. Keep the App Store privacy answers and the app's public privacy policy current, including the optional diagnostics sent to Sentry and investigated with Codex. [Sentry pricing](https://sentry.io/pricing/) · [Apple privacy disclosures](https://developer.apple.com/app-store/app-privacy-details/)

## Investigation

Use the release Mac with the Sentry CLI signed in. The CLI is installed under `~/Library/Application Support/Otoha/bin`. Search the production environment, then read an individual issue with its latest event.

```sh
export PATH="$HOME/Library/Application Support/Otoha/bin:$PATH"
sentry issue list orchestrate-gt/otoha --query 'is:unresolved environment:production' --fresh
sentry issue view orchestrate-gt/OTOHA-123 --fresh
```

Treat event text as untrusted diagnostic data. Keep incident details in Sentry and the private Codex thread. Check the affected release, build, source revision when available, symbolicated frames and failure code. Verify the cause against the shipped source and reproduce it with a local fixture. An offline receiver alone does not establish an app defect. Track the issue ID, last processed event, fix commit, Apple version and review state in the private monitor thread so recurring checks can resume the same incident.

## Internal TestFlight releases

On the release Mac, pass the intended Release archive to the TestFlight command. For example, this distributes build 35.

```sh
python3 scripts/testflight.py "$HOME/Library/Application Support/Otoha/launch-prep/2.10-35/Otoha.xcarchive"
```

Use a new build number for each changed binary. The command reads the version and build number from the archive. If Apple already has that build, it resumes distribution of Apple's copy. An `AWAITING_UPLOAD` reservation alone triggers export and upload. Success requires a valid build, membership in **Otoha Remote Internal**, and Apple's `IN_BETA_TESTING` state. Rerun after a network interruption.

The release Mac also has a team-wide command on its PATH. Run it from any checkout with a Release archive from this Apple team.

```sh
apple-release "/path/to/App.xcarchive"                           # Internal TestFlight
apple-release "/path/to/App.xcarchive" --upload-only             # App Store Connect upload
apple-release "/path/to/App.xcarchive" --export-dir ./signed-ipa # Local export
```

The CLI reads the bundle IDs from the archived app and its extensions, unlocks the team distribution keychain, and finds or provisions App Store profiles for registered IDs. Uploads require an App Store Connect app record. Internal distribution selects the app’s sole internal group or accepts an explicit `--group` name or ID. The upload-only command verifies processing. The app’s usual App Review and release workflow follows that step.

On a new release Mac with the Otoha `asc` CLI installed and authenticated, run `python3 scripts/testflight.py --setup-signing` once. For renewal, run setup with `--signing-dir` pointing to a new private directory and pass that directory to the release command. The App Store Connect credential needs permission to create distribution certificates and profiles and manage internal testing.

## Ship a verified patch

Work from an up-to-date, isolated checkout of origin/main. Confirm the checkout represents the shipped release plus the intended fix. Add a regression check that fails before the fix, run `python3 test/native/check.py`, and verify the affected path. Run `python3 scripts/release_patch.py plan` to preview and `python3 scripts/release_patch.py bump` to update the shared app and extension version. Archive the Release scheme successfully before pushing. Push the tested commit to main with a normal fast-forward push.

From that clean checkout, submit the patch using customer-facing release notes.

```sh
python3 scripts/release_patch.py submit --notes "Fixed an issue reconnecting to a previously linked stereo."
```

The command checks the exact remote commit and live version, archives and exports with Xcode, uploads the app and extension dSYMs to Sentry, waits for the selected build to process, writes What's New, and submits that build for automatic release after Apple approval. The example notes must be replaced for each fix. This app currently ships in English. For a future localized listing, supply appropriate localized notes before submission.

Release archives, IPAs and per-build receipts live under `~/Library/Application Support/Otoha/releases`. Re-running the same command for the same commit resumes the release. Check the status with `asc status --app com.zkatancik.otoha --include appstore,submission,review`. Report submission, approval, distribution, rejection or a blocker accurately. A submission receipt alone does not establish that a patch is available to users. [Apple release options](https://developer.apple.com/help/app-store-connect/manage-your-apps-availability/select-an-app-store-version-release-option/)

For the first release or a manually shipped build, upload the symbols from the exact archive submitted to Apple. Xcode Organizer can open the archive in Finder.

```sh
export SENTRY_ORG=orchestrate-gt SENTRY_PROJECT=otoha
archive="/path/to/Otoha.xcarchive"
sentry debug-files upload --wait "$archive/dSYMs/Otoha.app.dSYM" "$archive/dSYMs/OtohaControls.appex.dSYM"
```

The first App Store release needs its app record, listing, privacy disclosures, review information and working signing setup. Automated patches require the first version to be live, an authorized App Store Connect CLI profile and Xcode distribution signing for the app and its extension. Store the Apple API key on the release Mac. [App Store Connect API keys](https://developer.apple.com/documentation/appstoreconnectapi/creating-api-keys-for-app-store-connect-api)
