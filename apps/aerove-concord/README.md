# AEROVE source and build

[简体中文](README_zh_CN.md) · [Product documentation](../../docs/aerove-concord/README.md) · [Development](../../docs/development/README.md)

This directory is the application build root for AEROVE. It contains the FlClash v0.9.7-derived client with AEROVE's custom interface. The root repository pins the `concord` core as a submodule and tracks the Prism UI source in `plugins/prism_ui`. See [sources and acknowledgements](../../docs/development/upstreams.md#开源来源与鸣谢) and the [GPL-3.0 application license](LICENSE).

## Android ARM64 release

See the [fixed release page](https://github.com/IvanSolis1989/Aerove/releases/tag/concord-v0.2.0) for `0.2.0+2026122902` and the [installation, migration and verification details](../../docs/aerove-concord/README.md#verification-and-release). Physical-device testing and the complete Android visual review are still pending.

The planned next release is `0.2.1+2026123006`; builds and acceptance are still in progress. Until it is published, the stable Android ARM64 release above remains the download entry point. Trusted previews are planned to share the production app ID and signer for upgrades with increasing version codes. Existing temporarily signed `.dev` builds require configuration export and manual migration; the stable channel does not automatically install previews. See the [version and release policy](../../docs/development/VERSIONING.md).

## Build from source

Use the versions pinned by the [workspace validation workflow](../../.github/workflows/aerove-concord.yaml). The [application packaging reference](.github/workflows/build.yaml) also shows platform-specific setup.

From the repository root:

```sh
git submodule update --init --recursive -- apps/aerove-concord/concord
cd apps/aerove-concord
flutter pub get
flutter gen-l10n
flutter analyze --no-fatal-infos
flutter test
dart run tool/package.dart android
```

The workspace check runs from the repository root:

```sh
python tooling/workspace.py check
python tooling/workspace.py run aerove-concord -- flutter analyze --no-fatal-infos
```

The platform packaging entry is `tool/package.dart`. Use the applicable Android or desktop toolchain for the target under test. Android development builds can use the `dev.aerove.concord.dev` application ID. Production signing and publication are governed by the [version and release policy](../../docs/development/VERSIONING.md).

## Verify the result

Trace the source commit, actual toolchain and pins through the [acceptance requirements](../../docs/shared/ACCEPTANCE.md). Build, runtime, device rendering, performance and publication each require evidence from the corresponding check.
