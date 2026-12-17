# AEROVE Concord

[Documentation](../README.md) / Concord

**Status: initial imported baseline; no public release yet.** AEROVE Concord is the third independent product in this repository: a standalone Rust/Concord edition aligned with upstream FlClash `v0.9.6-pre.4`. This page records its fixed sources, identity boundary and verification status; product code lives in [apps/aerove-concord](../../apps/aerove-concord/).

## Alignment baseline and sources

- **Upstream tree:** FlClash `v0.9.6-pre.4` / `8cd5c451af22fc4293e435b0b262262211f93486` ([concord-net/FlClash](https://github.com/concord-net/FlClash)). The application tree is imported under `apps/aerove-concord/` with original bytes except product-identity, localization, documentation and packaging-label edits; nested development metadata, site and snapshots are omitted.
- **Concord core:** `apps/aerove-concord/concord` gitlink to [concord-net/concord](https://github.com/concord-net/concord) at `e101dffb2720249b6a16b13cc63cc4629a67289f`, licensed GPL-3.0-or-later.
- **Prism UI:** `apps/aerove-concord/plugins/prism_ui` gitlink to [chen08209/prism_ui](https://github.com/chen08209/prism_ui) at `be311026e8951345a39a9152559aa924fd9dc021`, licensed GPL-3.0 with its original third-party `NOTICE`.
- **License and attribution:** GPL-3.0 [`apps/aerove-concord/LICENSE`](../../apps/aerove-concord/LICENSE); upstream and third-party notices are retained. See [sources and acknowledgements](../development/upstreams.md#开源来源与鸣谢).

The imported baseline retains the pre.4 Rust/Concord capabilities in this standalone app, including MITM, Tailscale, smart proxy groups, Requests/HTTP capture, Usage, Prism UI and editable template import. It does not replace the Mihomo or meow-rs cores of the other products and does not share `packages/aerove_client`.

## Identity and boundaries

| Item | AEROVE Concord value |
| --- | --- |
| Product name | `AEROVE Concord` (`build_config.yaml` `product_name` and Flutter `appName`) |
| Core bundle id | `dev.aerove.concord.core` |
| Dart package | `aerove_concord` |
| Initial version baseline | `0.1.0-alpha.1+2026121501` (pre-release candidate; not a published release) |
| Android application id | `dev.aerove.concord`; launcher label `AEROVE Concord` |
| Internal Android namespace | Retained upstream `com.follow.clash` for Kotlin/Java/JNI/ProGuard compatibility |

Standard, Lite and Concord maintain separate source roots, versions, packages, signing identities and update channels. Standard and Lite share the UI contract. Concord uses its own Flutter tree and Prism UI integration.

Concord uses `AEROVE Concord.app` and the `dev.aerove.concord` bundle ID on macOS, the `aerove-concord` executable and install paths on Linux, and the `AEROVEConcordHelperService` helper identity on Windows and Linux. The private `FlClashCore` executable and external `clash`/`clashmeta`/`flclash` URL schemes retain their upstream names.

Release assets use the independent `AEROVE-Concord-<version>-<os>-<arch>[-<form>].<ext>` naming, release tags use the `concord-v<version>+<build>` prefix, and the updater filters to `IvanSolis1989/Aerove` releases with matching `AEROVE-Concord-` checksum manifests. Android signing uses `AEROVE_CONCORD_KEYSTORE`, `AEROVE_CONCORD_STORE_PASSWORD`, `AEROVE_CONCORD_KEY_ALIAS` and `AEROVE_CONCORD_KEY_PASSWORD` (or `aeroveConcord*` `local.properties` properties with `aerove-concord-release.jks`). Production signing, device verification and release acceptance are pending.

## Build and verification status

Build commands and prerequisites are in [apps/aerove-concord/README.md](../../apps/aerove-concord/README.md). From the repository root, the workspace entry points are:

```sh
python tooling/workspace.py check
python tooling/workspace.py run aerove-concord -- flutter analyze --no-fatal-infos
```

Recorded for this baseline:

- `python tooling/workspace.py check`: passed (layout, registered product and document category, required entries and local links).
- `flutter gen-l10n`: passed with the local Flutter 3.47.6 toolchain. The checked-in `lib/l10n` retains the upstream Flutter 3.50 generator template and carries all updated ARB strings.
- A temporary validation copy (not committed) populated `concord` and `prism_ui` from local mirrors and lowered SDK/test constraints only in that copy because this host has Flutter 3.47.6 while the baseline declares Flutter `>=3.50.0`; `flutter pub get` resolved packages but exited non-zero on Windows plugin symlink/Developer Mode support. `flutter analyze --no-fatal-infos --no-pub` reported only 15 upstream API errors caused by Flutter 3.47.6 lacking `ScrollCacheExtent` / `useLogicalSize`; no errors remained from the AEROVE Concord package rename or identity edits.
- **Not executed / remaining gates:** Rust/Concord core build (the host lacks the pinned Rust toolchain), Android Gradle/APK build, desktop packaging, `flutter test` (blocked by native-asset hooks and the Flutter SDK mismatch), device/emulator tests, independent signing/update-channel validation and release acceptance. No APK, desktop artifact or public release exists for AEROVE Concord.

<details>
<summary>简体中文</summary>

# AEROVE Concord

[文档](../README.md) / Concord

**状态：已导入初始基线，尚未公开发行。** AEROVE Concord 是本仓库第三款独立产品，即以独立 Rust/Concord 版本对齐上游 FlClash `v0.9.6-pre.4`。本页记录固定来源、身份边界与验证状态；代码位于 [apps/aerove-concord](../../apps/aerove-concord/)。

## 对齐基线与来源

- **上游源码树：** FlClash `v0.9.6-pre.4` / `8cd5c451af22fc4293e435b0b262262211f93486`（[concord-net/FlClash](https://github.com/concord-net/FlClash)）。应用源码树导入 `apps/aerove-concord/`，除产品身份、本地化、文档与打包显示名调整外保留上游原始字节；未导入嵌套开发元数据、站点与截图。
- **Concord 核心：** `apps/aerove-concord/concord` gitlink 指向 [concord-net/concord](https://github.com/concord-net/concord) 的 `e101dffb2720249b6a16b13cc63cc4629a67289f`，许可证 GPL-3.0-or-later。
- **Prism UI：** `apps/aerove-concord/plugins/prism_ui` gitlink 指向 [chen08209/prism_ui](https://github.com/chen08209/prism_ui) 的 `be311026e8951345a39a9152559aa924fd9dc021`，许可证 GPL-3.0，保留原子模块 `NOTICE`。
- **许可证与署名：** GPL-3.0 [`apps/aerove-concord/LICENSE`](../../apps/aerove-concord/LICENSE)；保留上游及第三方声明。详见[开源来源与鸣谢](../development/upstreams.md#开源来源与鸣谢)。

导入基线在该独立应用中保留 pre.4 的 Rust/Concord 能力，包括 MITM、Tailscale、smart 代理组、Requests/HTTP 捕获、Usage、Prism UI 与可编辑模板导入。它不替换其他产品的 Mihomo 或 meow-rs 核心，也不共用 `packages/aerove_client`。

## 身份与边界

| 项目 | AEROVE Concord 取值 |
| --- | --- |
| 产品名称 | `AEROVE Concord`（`build_config.yaml` 的 `product_name` 与 Flutter `appName`） |
| 核心 bundle id | `dev.aerove.concord.core` |
| Dart 包名 | `aerove_concord` |
| 初始版本基线 | `0.1.0-alpha.1+2026121501`（预发布候选，尚未发行） |
| Android 应用 ID | `dev.aerove.concord`；启动器标签 `AEROVE Concord` |
| Android 内部 namespace | 保留上游 `com.follow.clash`，兼容 Kotlin/Java/JNI/ProGuard 类名 |

标准版、Lite 与 Concord 分别维护独立源码根、版本、包名、签名与更新通道。标准版与 Lite 共享界面契约。Concord 使用独立 Flutter 源码树与 Prism UI。

Concord 在 macOS 使用 `AEROVE Concord.app` 和 `dev.aerove.concord` bundle ID，在 Linux 使用 `aerove-concord` 可执行文件及安装路径，在 Windows 和 Linux 使用 `AEROVEConcordHelperService` 助手标识。内部核心 `FlClashCore` 和外部 `clash`/`clashmeta`/`flclash` URL 协议沿用上游名称。

发行资产采用 `AEROVE-Concord-<version>-<os>-<arch>[-<form>].<ext>` 命名，发行标签采用 `concord-v<version>+<build>`。更新器只选取 `IvanSolis1989/Aerove` 仓库中带匹配 `AEROVE-Concord-` 校验清单的版本。Android 签名使用 `AEROVE_CONCORD_KEYSTORE`、`AEROVE_CONCORD_STORE_PASSWORD`、`AEROVE_CONCORD_KEY_ALIAS`、`AEROVE_CONCORD_KEY_PASSWORD`（或 `aeroveConcord*` `local.properties` 与 `aerove-concord-release.jks`）。生产签名、真机验证和发行验收仍待完成。

## 构建与验证状态

构建命令与前置条件见 [apps/aerove-concord/README.md](../../apps/aerove-concord/README.md)。仓库根目录入口：

```sh
python tooling/workspace.py check
python tooling/workspace.py run aerove-concord -- flutter analyze --no-fatal-infos
```

本次基线已记录结果：

- `python tooling/workspace.py check`：通过（布局、产品与文档分类注册、必需入口及本地链接）。
- `flutter gen-l10n`：使用本机 Flutter 3.47.6 通过；提交的 `lib/l10n` 保留上游 Flutter 3.50 生成器模板，并已同步全部 ARB 文案改动。
- 临时验证副本（不提交）用本地镜像填充 `concord` 与 `prism_ui`，仅在该副本中降低 SDK/test 约束以适配本机 Flutter 3.47.6（基线声明 Flutter `>=3.50.0`）；`flutter pub get` 已解析依赖，但因 Windows 插件符号链接/开发人员模式退出非零。`flutter analyze --no-fatal-infos --no-pub` 仅报告 15 个由 Flutter 3.47.6 缺少 `ScrollCacheExtent` / `useLogicalSize` 导致的上游 API 错误，AEROVE Concord 包名替换与身份改动无剩余错误。
- **未执行/剩余门禁：** Rust/Concord 核心构建（主机缺少固定 Rust 工具链）、Android Gradle/APK 构建、桌面打包、`flutter test`（受原生资产 hook 与 Flutter SDK 版本错配阻断）、真机/模拟器测试、发行签名密钥配置验证与发行验收。当前没有 AEROVE Concord 的 APK、桌面产物或公开发行。

</details>
