# AEROVE version and release policy

[Development](README.md) · [Product documentation](../aerove-concord/README.md) · [Acceptance](../shared/ACCEPTANCE.md)

## Product version

The current development version is `0.2.0-alpha.2+2026122901`, maintained in [apps/aerove-concord/pubspec.yaml](../../apps/aerove-concord/pubspec.yaml). Use a major version for a breaking product change, a minor version for backward-compatible functionality, and a patch version for a backward-compatible fix. Use a prerelease suffix for a development or preview build. The Android install number must increase beyond the highest published number for the same application ID and signing identity.

FlClash, Concord and Prism references identify dependency and source provenance. The [source register](upstreams.md#开源来源与鸣谢) tracks them separately from the AEROVE version.

## Installation and update identity

- Preserve the Android production application ID `dev.aerove.concord`, the production signing identity and in-place data migration. The development application ID uses the `.dev` suffix.
- The existing update protocol uses `concord-v<version>+<build>` tags and matching `AEROVE-Concord-` asset and checksum prefixes. These are technical identifiers. The public product name is AEROVE.
- Android production signing configuration uses `AEROVE_CONCORD_KEYSTORE`, `AEROVE_CONCORD_STORE_PASSWORD`, `AEROVE_CONCORD_KEY_ALIAS` and `AEROVE_CONCORD_KEY_PASSWORD`. Keep credentials in the approved secret store.

## Build, acceptance and publication

Build the exact source for a candidate and retain its commit, dependency pins, toolchain, artifact SHA-256, version, package identity and signer. Run the [acceptance checks](../shared/ACCEPTANCE.md) on the relevant package and target platforms.

Promotion uses the original validated artifact and build identity. Verify the downloaded assets, checksums, signing, upgrade path, update channel and release notes against that artifact. Preview assets must stay outside stable updates. Publish only when authorized. A documentation or workflow-only change can reuse unchanged application evidence where it still applies.
