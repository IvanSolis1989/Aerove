# AEROVE Concord

[Documentation](../README.md) / Concord

**Status: development candidate; no public release yet.** AEROVE Concord is the third independent product in this repository: its initial application-tree import was based on upstream FlClash `v0.9.6-pre.4`, and PR #7 (`d54e6cded9a87db4ce51ebac3682c8c9a69f8808`) now carries a selective three-way port of FlClash `v0.9.7` client changes with the independent Concord core. The first v0.9.7 candidate CI runs failed; see the verification section. Product code lives in [apps/aerove-concord](../../apps/aerove-concord/).

## Alignment baseline and sources

- **Imported history and current port:** the initial application-tree import was FlClash `v0.9.6-pre.4` / `8cd5c451af22fc4293e435b0b262262211f93486`; PR #7 commit `d54e6cded9a87db4ce51ebac3682c8c9a69f8808` selectively ports client changes from FlClash `v0.9.7` / `d488ab617865816df06690b39a98f5a14c9b7f46` into this independent app tree. The port does not replace Concord with a FlClash runtime.
- **Concord core:** `apps/aerove-concord/concord` gitlink to [concord-net/concord](https://github.com/concord-net/concord) at `fcd534e14290150415c52bff02509ad330499105` (upstream `0.1.1+3`), licensed GPL-3.0-or-later. Compared with the paired `75f4014f32e149732979cf167485820199263400`, this newer core commit adds a wait in the VLESS restart-recovery interoperability test; it does not by itself establish a successful core or app build.
- **Prism UI:** `apps/aerove-concord/plugins/prism_ui` gitlink to [chen08209/prism_ui](https://github.com/chen08209/prism_ui) at `c661c8040033daac613f12e8bedae0f4d061e69f`, licensed GPL-3.0 with its original third-party `NOTICE`. This commit packs contrast UV and fade values within the Metal buffer limit.
- **Rule picker and configuration behavior:** rule-picker adaptations reference [`ed78bb82ed21a937cf7aba152fd7827caba93c62`](https://github.com/concord-net/FlClash/commit/ed78bb82ed21a937cf7aba152fd7827caba93c62) and [`c6364f27b0df1d883f079d999402e9c00f842389`](https://github.com/concord-net/FlClash/commit/c6364f27b0df1d883f079d999402e9c00f842389); core/configuration semantics reference [`16ffb0a3b707492f2a511ec75e94a6b1856feebf`](https://github.com/concord-net/FlClash/commit/16ffb0a3b707492f2a511ec75e94a6b1856feebf), [`38c1140c1530fae685e37b57791e78562e8e1342`](https://github.com/concord-net/FlClash/commit/38c1140c1530fae685e37b57791e78562e8e1342) and [`f3cf8dc7b9b32f6e27bdf010cd3dc21c244282c6`](https://github.com/concord-net/FlClash/commit/f3cf8dc7b9b32f6e27bdf010cd3dc21c244282c6). Adapted behavior and ownership boundaries are recorded in the adoption table.
- **License and attribution:** GPL-3.0 [`apps/aerove-concord/LICENSE`](../../apps/aerove-concord/LICENSE); upstream and third-party notices are retained. See [sources and acknowledgements](../development/upstreams.md#开源来源与鸣谢).

The initial pre.4 import retained its Rust/Concord capabilities, including MITM, Tailscale, smart proxy groups, Requests/HTTP capture, Usage, Prism UI and editable template import. The current client port retains the independent Concord core and app tree, and does not share `packages/aerove_client` or replace the Mihomo/meow-rs cores of the other products.

## Identity and boundaries

| Item | AEROVE Concord value |
| --- | --- |
| Product name | `AEROVE Concord` (`build_config.yaml` `product_name` and Flutter `appName`) |
| Core bundle id | `dev.aerove.concord.core` |
| Dart package | `aerove_concord` |
| Product version candidate | `0.2.0-alpha.1+2026122701` (development candidate; not a published release) |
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
- PR #7 commit `d54e6cded9a87db4ce51ebac3682c8c9a69f8808` has an independent review covering all 628 changed paths. CI [52029194798](https://github.com/IvanSolis1989/Aerove/actions/runs/52029194798) failed at `Run Flutter tests`; [52029215373](https://github.com/IvanSolis1989/Aerove/actions/runs/52029215373) failed at `Verify and encrypt the APK for private delivery`. The Android Rust/JNI tests passed. The Flutter run reported 34 failures. The first ARM64 candidate built successfully but was lost before upload.
- **Remaining gates:** resolve the two CI failures, then verify actual device/emulator rendering and interaction, production signing/update-channel validation and release acceptance; desktop packaging and local `flutter test` also need the required Flutter/native-asset toolchain. The failed runs do not establish a passed candidate or release. No public release exists for AEROVE Concord.

<details>
<summary>简体中文</summary>

# AEROVE Concord

[文档](../README.md) / Concord

**状态：开发候选，尚未公开发行。** AEROVE Concord 是本仓库第三款独立产品；应用源码树最初从 FlClash `v0.9.6-pre.4` 导入，PR #7（`d54e6cded9a87db4ce51ebac3682c8c9a69f8808`）已三方移植 FlClash `v0.9.7` 客户端改动并配合独立 Concord 核心。首轮 v0.9.7 候选 CI 失败，详见验证状态。本页记录固定来源、身份边界与验收状态；代码位于 [apps/aerove-concord](../../apps/aerove-concord/)。

## 对齐基线与来源

- **导入历史与当前移植：** 初始应用源码树基于 FlClash `v0.9.6-pre.4` / `8cd5c451af22fc4293e435b0b262262211f93486`；PR #7 提交 `d54e6cded9a87db4ce51ebac3682c8c9a69f8808` 已将 FlClash `v0.9.7` / `d488ab617865816df06690b39a98f5a14c9b7f46` 的客户端改动按需三方移植到独立应用源码树。它没有以 FlClash 运行时替代 Concord 核心。
- **Concord 核心：** `apps/aerove-concord/concord` gitlink 指向 [concord-net/concord](https://github.com/concord-net/concord) 的 `fcd534e14290150415c52bff02509ad330499105`（上游版本 `0.1.1+3`），许可证 GPL-3.0-or-later。相较配套的 `75f4014f32e149732979cf167485820199263400`，该较新提交在 VLESS 重启恢复互操作测试中增加等待；这不代表核心或应用构建已通过。
- **Prism UI：** `apps/aerove-concord/plugins/prism_ui` gitlink 指向 [chen08209/prism_ui](https://github.com/chen08209/prism_ui) 的 `c661c8040033daac613f12e8bedae0f4d061e69f`，许可证 GPL-3.0，保留原子模块 `NOTICE`。该提交将对比度 UV 与淡出值打包在 Metal 缓冲区限制内。
- **规则选择器与配置行为：** 规则选择器适配引用 [`ed78bb82ed21a937cf7aba152fd7827caba93c62`](https://github.com/concord-net/FlClash/commit/ed78bb82ed21a937cf7aba152fd7827caba93c62) 和 [`c6364f27b0df1d883f079d999402e9c00f842389`](https://github.com/concord-net/FlClash/commit/c6364f27b0df1d883f079d999402e9c00f842389)；核心/配置语义引用 [`16ffb0a3b707492f2a511ec75e94a6b1856feebf`](https://github.com/concord-net/FlClash/commit/16ffb0a3b707492f2a511ec75e94a6b1856feebf)、[`38c1140c1530fae685e37b57791e78562e8e1342`](https://github.com/concord-net/FlClash/commit/38c1140c1530fae685e37b57791e78562e8e1342) 与 [`f3cf8dc7b9b32f6e27bdf010cd3dc21c244282c6`](https://github.com/concord-net/FlClash/commit/f3cf8dc7b9b32f6e27bdf010cd3dc21c244282c6)。适配行为和职责边界见上游采纳表。
- **许可证与署名：** GPL-3.0 [`apps/aerove-concord/LICENSE`](../../apps/aerove-concord/LICENSE)；保留上游及第三方声明。详见[开源来源与鸣谢](../development/upstreams.md#开源来源与鸣谢)。

初始 pre.4 导入保留其 Rust/Concord 能力，包括 MITM、Tailscale、smart 代理组、Requests/HTTP 捕获、Usage、Prism UI 与可编辑模板导入。当前客户端移植仍使用独立 Concord 核心和应用源码树，不共用 `packages/aerove_client`，也不替换其他产品的 Mihomo 或 meow-rs 核心。

## 身份与边界

| 项目 | AEROVE Concord 取值 |
| --- | --- |
| 产品名称 | `AEROVE Concord`（`build_config.yaml` 的 `product_name` 与 Flutter `appName`） |
| 核心 bundle id | `dev.aerove.concord.core` |
| Dart 包名 | `aerove_concord` |
| 产品版本候选 | `0.2.0-alpha.1+2026122701`（开发候选，尚未公开发行） |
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
- PR #7 提交 `d54e6cded9a87db4ce51ebac3682c8c9a69f8808` 已由独立复核覆盖全部 628 个变更路径。CI [52029194798](https://github.com/IvanSolis1989/Aerove/actions/runs/52029194798) 在 `Run Flutter tests` 失败；[52029215373](https://github.com/IvanSolis1989/Aerove/actions/runs/52029215373) 在 `Verify and encrypt the APK for private delivery` 失败。Android Rust/JNI 测试已通过，Flutter 报告 34 项失败。首个 ARM64 候选包编译完成后未能上传。
- **剩余门禁：** 先解决两项 CI 失败，再验证真机/模拟器渲染与交互、生产签名及更新通道、发行验收；桌面打包与本机 `flutter test` 仍需正确 Flutter/native-asset 工具链。失败任务不构成候选包或发行通过证明；AEROVE Concord 尚无公开发行。

</details>
