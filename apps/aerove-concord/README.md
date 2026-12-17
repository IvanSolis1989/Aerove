[Documentation](../../docs/README.md) → [Development](../../docs/development/README.md)

# AEROVE Concord

AEROVE Concord is the third independent AEROVE product: the Rust/Concord edition imported as a standalone build root under `apps/aerove-concord/` and aligned with upstream FlClash `v0.9.6-pre.4` (`8cd5c451af22fc4293e435b0b262262211f93486`). It does not replace or share the Flutter UI sources of AEROVE Standard, AEROVE Lite or `packages/aerove_client`.

## Fixed sources and license

- **Upstream baseline:** FlClash `v0.9.6-pre.4` / `8cd5c451af22fc4293e435b0b262262211f93486` (source tree imported with original copyright and GPL-3.0 license).
- **Concord core submodule:** `concord` → <https://github.com/concord-net/concord.git> at `e101dffb2720249b6a16b13cc63cc4629a67289f` (GPL-3.0-or-later).
- **UI submodule:** `plugins/prism_ui` → <https://github.com/chen08209/prism_ui.git> at `be311026e8951345a39a9152559aa924fd9dc021` (GPL-3.0; third-party notices retained in the submodule `NOTICE`).
- **License:** [GPL-3.0](LICENSE). Upstream copyrights, source headers and notices are preserved. `CHANGELOG.md` and `changelog.json` are retained upstream history, not AEROVE Concord release records.

Nested development metadata and site artifacts (`.github`, `.agents`, `.claude`, `.codex`, `.gemini`, `.zed`, `.run`, `.codegraph`, `.mcp.json`, `opencode.jsonc`, `.pre-commit-config.yaml`, `AGENTS.md`, `site`, `snapshots`, nested `.gitmodules`) are omitted from the imported tree. The `concord` and `plugins/prism_ui` directories are root-repository gitlinks.

## Product identity

- `pubspec.yaml`: Dart package `aerove_concord`; initial independent baseline `0.1.0-alpha.1+2026121501` (no public release yet).
- `build_config.yaml`: `product_name: AEROVE Concord`, `core_bundle_id: dev.aerove.concord.core`.
- Android: `applicationId = "dev.aerove.concord"`, launcher label `AEROVE Concord`; the internal Kotlin/Java namespace, JNI symbols and ProGuard class names remain `com.follow.clash` to keep the imported baseline buildable.
- Flutter user-visible name and ARB strings: `AEROVE Concord`, with regenerated `lib/l10n`.
- Desktop visible labels, platform bundle/application IDs and data directories are separated where configured; internal executable/helper names (`FlClash`, `FlClashCore`, `FlClashHelperService`), the helper protocol and the `clash`/`clashmeta`/`flclash` URL schemes remain upstream-compatible.
- Release assets now use the independent `AEROVE-Concord-<version>-<os>-<arch>[-<form>].<ext>` naming, tags use the `concord-v<version>+<build>` prefix, and the in-app updater filters releases to `IvanSolis1989/Aerove` tags with matching `AEROVE-Concord-` checksums. Android release signing requires the independent `AEROVE_CONCORD_KEYSTORE`/`AEROVE_CONCORD_STORE_PASSWORD`/`AEROVE_CONCORD_KEY_ALIAS`/`AEROVE_CONCORD_KEY_PASSWORD` environment variables (or matching `aeroveConcord*` `local.properties` entries and `aerove-concord-release.jks`); no production signing key has been provisioned, so no public AEROVE Concord release can be published yet.

The edition includes the upstream Concord features of this baseline, including MITM, Tailscale, smart proxy groups, Requests/HTTP capture, Usage, Prism UI and editable template import, as part of the standalone Flutter tree.

## Build from source

Prerequisites follow the upstream baseline: Flutter 3.50+ (CI uses 3.50.2), Rust through rustup for the Concord core, Go 1.27 for the Tailscale build, plus the platform toolchain for the selected target (Android SDK/NDK, or the desktop prerequisites).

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

Workspace layout, localization generation and diff checks are recorded in [AEROVE Concord documentation](../../docs/aerove-concord/README.md). A successful static check does not establish a working Rust core, Android/desktop build, device behavior or release acceptance. The current host lacks the pinned Flutter 3.50 toolchain, full Rust/Android toolchain and initialized submodule contents; the Concord core build, APK, desktop packaging, device/emulator tests and public release remain unverified.

## Related next steps

[AEROVE Concord documentation](../../docs/aerove-concord/README.md) · [Independent version policy](../../docs/development/VERSIONING.md) · [Workspace layout](../../docs/development/REPOSITORY_LAYOUT.md) · [Upstream sources](../../docs/development/upstreams.md#开源来源与鸣谢)
