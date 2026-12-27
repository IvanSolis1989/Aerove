[Documentation](../../docs/README.md) → [Development](../../docs/development/README.md)

# AEROVE Concord

AEROVE Concord is the third independent AEROVE product: the Rust/Concord edition imported as a standalone build root under `apps/aerove-concord/` and aligned with upstream FlClash `v0.9.7` (`d488ab617865816df06690b39a98f5a14c9b7f46`). It does not replace or share the Flutter UI sources of AEROVE Standard, AEROVE Lite or `packages/aerove_client`.

## Fixed sources and license

- **Upstream baseline:** FlClash `v0.9.7` / `d488ab617865816df06690b39a98f5a14c9b7f46` (source tree imported with original copyright and GPL-3.0 license).
- **Concord core submodule:** `concord` → <https://github.com/concord-net/concord.git> at `fcd534e14290150415c52bff02509ad330499105` (GPL-3.0-or-later).
- **UI submodule:** `plugins/prism_ui` → <https://github.com/chen08209/prism_ui.git> at `c661c8040033daac613f12e8bedae0f4d061e69f` (GPL-3.0; third-party notices retained in the submodule `NOTICE`).
- **License:** [GPL-3.0](LICENSE). Upstream copyrights, source headers and notices are preserved. `CHANGELOG.md` and `changelog.json` are retained upstream history, not AEROVE Concord release records.

The `concord` and `plugins/prism_ui` directories are root-repository gitlinks. [The upstream sources register](../../docs/development/upstreams.md#开源来源与鸣谢) records the imported versions and licenses.

## Product identity

- `pubspec.yaml`: Dart package `aerove_concord`; development version `0.2.0-alpha.1+2026122701` (no public release yet).
- `build_config.yaml`: `product_name: AEROVE Concord`, `core_bundle_id: dev.aerove.concord.core`.
- Android: `applicationId = "dev.aerove.concord"`, launcher label `AEROVE Concord`; the internal Kotlin/Java namespace, JNI symbols and ProGuard class names remain `com.follow.clash` to keep the imported baseline buildable.
- Flutter user-visible name and ARB strings: `AEROVE Concord`, with regenerated `lib/l10n`.
- Desktop visible labels, platform bundle/application IDs and data directories are separated where configured; the Helper is registered as `AEROVEConcordHelperService` on Windows and `aerove-concord-helper.service` on Linux. The internal `FlClash` and `FlClashCore` binaries and `clash`/`clashmeta`/`flclash` URL schemes keep their compatibility names.
- Release assets now use the independent `AEROVE-Concord-<version>-<os>-<arch>[-<form>].<ext>` naming, tags use the `concord-v<version>+<build>` prefix, and the in-app updater filters releases to `IvanSolis1989/Aerove` tags with matching `AEROVE-Concord-` checksums. Android release signing requires the independent `AEROVE_CONCORD_KEYSTORE`/`AEROVE_CONCORD_STORE_PASSWORD`/`AEROVE_CONCORD_KEY_ALIAS`/`AEROVE_CONCORD_KEY_PASSWORD` environment variables (or matching `aeroveConcord*` `local.properties` entries and `aerove-concord-release.jks`); no production signing key has been provisioned, so no public AEROVE Concord release can be published yet.

The edition includes the upstream Concord features of this baseline, including MITM, Tailscale, smart proxy groups, Requests/HTTP capture, Usage, Prism UI and editable template import, as part of the standalone Flutter tree.

## Build from source

The upstream build uses Flutter 3.50.3, Rust 1.100.0 for Concord, Rust 1.99.0 for `plugins/native`, and Go 1.27.3 for Tailscale. On Android, use SDK 37 and NDK r28c.

From the repository root:

```sh
git submodule update --init --recursive -- apps/aerove-concord/concord apps/aerove-concord/plugins/prism_ui
cd apps/aerove-concord
flutter pub get
flutter gen-l10n
flutter analyze --no-fatal-infos
flutter test
dart run tool/package.dart android   # or windows, macos, linux
```

Workspace-level check and command entry:

```sh
python tooling/workspace.py check
python tooling/workspace.py run aerove-concord -- flutter analyze --no-fatal-infos
```

## Verification boundary

Workspace layout, localization generation and diff checks are recorded in [AEROVE Concord documentation](../../docs/aerove-concord/README.md). A successful static check does not establish a working Rust core, Android/desktop build, device behavior or release acceptance. The product documentation records which current-source build, packaging and device checks have run.

## Related next steps

[AEROVE Concord documentation](../../docs/aerove-concord/README.md) · [Independent version policy](../../docs/development/VERSIONING.md) · [Workspace layout](../../docs/development/REPOSITORY_LAYOUT.md) · [Upstream sources](../../docs/development/upstreams.md#开源来源与鸣谢)
