# AEROVE version and release policy

[Development](README.md) · [Product documentation](../aerove-concord/README.md) · [Acceptance](../shared/ACCEPTANCE.md)

## Product version

The current stable release is `0.2.0+2026122902`. The tag is [`concord-v0.2.0`](https://github.com/IvanSolis1989/Aerove/releases/tag/concord-v0.2.0) and the release target is Android ARM64. The assets are `AEROVE-Concord-0.2.0-android-arm64.apk` and `AEROVE-Concord-0.2.0-SHA256SUMS`. The prior development candidate retains its original version `0.2.0-alpha.2+2026122901`.

The planned next release is `0.2.1+2026123007`. The current branch version is recorded in [pubspec.yaml](../../apps/aerove-concord/pubspec.yaml); builds and acceptance are still in progress. Until the new release is published, the stable Android ARM64 release above remains the download entry point.

Use a major version for a breaking product change, a minor version for backward-compatible functionality, and a patch version for a backward-compatible fix. Use a prerelease suffix for a development or preview build. The Android install number must increase beyond the highest published number for the same application ID and signing identity.

FlClash, Concord and Prism references identify dependency and source provenance. The [source register](upstreams.md#开源来源与鸣谢) tracks them separately from the AEROVE version.

## Installation and update identity

- Preserve the Android production application ID `dev.aerove.concord`, the production signing identity and data migration for upgrades within that installation. Trusted previews are planned to use the same production application ID and signing identity, with increasing version codes so they can upgrade the same installation. Existing temporarily signed `.dev` builds remain separate; export configurations and import them into the production-ID app. The `.dev` identity is reserved for internal development and diagnostics. Android also installs the app separately from earlier editions with other application IDs. Users [import configurations manually](../aerove-concord/README.md#verification-and-release).
- The stable update protocol uses `concord-v<version>` tags and matching `AEROVE-Concord-` asset and checksum prefixes. The Android build number is recorded in the app metadata and APK `versionCode`. A preview rebuild may use a `+<build>` tag suffix. The public product name is AEROVE.
- Android production signing configuration uses `AEROVE_CONCORD_KEYSTORE`, `AEROVE_CONCORD_STORE_PASSWORD`, `AEROVE_CONCORD_KEY_ALIAS` and `AEROVE_CONCORD_KEY_PASSWORD`. Keep credentials in the approved secret store.

## Build, acceptance and publication

Build the exact source for a candidate and retain its commit, dependency pins, toolchain, artifact SHA-256, version, package identity and signer. Run the [acceptance checks](../shared/ACCEPTANCE.md) on the relevant package and target platforms.

Promotion uses the original validated artifact and build identity. Verify the downloaded assets, checksums, signing, upgrade path, update channel and release notes against that artifact. Preview participation is opt-in; the stable channel does not automatically install previews. The planned update flow automatically checks for and downloads an applicable update, then asks the user to confirm installation. This flow still requires end-to-end verification. For `0.2.0+2026122902`, physical-device tests and the complete Android visual review remain pending under the authorization for this Android ARM64 release. Publish only when authorized. A documentation or workflow-only change can reuse unchanged application evidence where it still applies.

## Telegram release announcements

Publish the verified Android packages, checksums and build information first. Add verified desktop packages to the same release page as they become available. Keep the Android download links and checksums valid when adding desktop assets.

The [notification workflow](../../.github/workflows/telegram-release.yml) must be present on the default branch. On publication of a stable `concord-v<version>` release, it sends the [official Telegram channel](https://t.me/IvanSolis89) one plain-text message with `AEROVE v<version>` on the first line and the GitHub Release URL on the second. Telegram controls the preview card. All downloads stay on GitHub. Adding desktop files to the published release does not send a second message. Branch builds, drafts and prereleases do not send announcements.

Use the read-only preview with the exact release tag to inspect the announcement. If GitHub did not deliver a publication event, check the receipt before authorizing a manual send. In particular, [events created using the repository token](https://docs.github.com/en/actions/how-tos/write-workflows/choose-when-workflows-run/trigger-a-workflow) generally do not start another workflow. If delivery is uncertain, check the channel for the existing message before any retry.
