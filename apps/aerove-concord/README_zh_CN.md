[文档](../../docs/README.md) → [开发维护](../../docs/development/README.md)

# AEROVE Concord

AEROVE Concord 是 AEROVE 的第三款独立产品，即 Rust/Concord 版本：以独立工程根 `apps/aerove-concord/` 导入，基线完整对齐上游 FlClash `v0.9.6-pre.4`（`8cd5c451af22fc4293e435b0b262262211f93486`）。它不替换、也不与 AEROVE 标准版、AEROVE Lite 或 `packages/aerove_client` 共用 Flutter 界面源码。

## 固定来源与许可

- **上游基线：** FlClash `v0.9.6-pre.4` / `8cd5c451af22fc4293e435b0b262262211f93486`（保留原始版权与 GPL-3.0 许可证导入源码树）。
- **Concord 核心子模块：** `concord` → <https://github.com/concord-net/concord.git>，固定 `e101dffb2720249b6a16b13cc63cc4629a67289f`（GPL-3.0-or-later）。
- **界面子模块：** `plugins/prism_ui` → <https://github.com/chen08209/prism_ui.git>，固定 `be311026e8951345a39a9152559aa924fd9dc021`（GPL-3.0，第三方声明保留在子模块 `NOTICE`）。
- **许可证：** [GPL-3.0](LICENSE)。保留上游版权、源文件头与声明。`CHANGELOG.md` 和 `changelog.json` 为保留的上游历史，不是 AEROVE Concord 发行记录。

嵌套开发元数据与站点产物（`.github`、`.agents`、`.claude`、`.codex`、`.gemini`、`.zed`、`.run`、`.codegraph`、`.mcp.json`、`opencode.jsonc`、`.pre-commit-config.yaml`、`AGENTS.md`、`site`、`snapshots`、嵌套 `.gitmodules`）未导入；`concord` 与 `plugins/prism_ui` 以根仓库 gitlink 维护。

## 产品身份

- `pubspec.yaml`：Dart 包 `aerove_concord`，第三产品独立基线 `0.1.0-alpha.1+2026121501`（尚未公开发行）。
- `build_config.yaml`：`product_name: AEROVE Concord`、`core_bundle_id: dev.aerove.concord.core`。
- Android：`applicationId = "dev.aerove.concord"`，桌面标签 `AEROVE Concord`；内部 Kotlin/Java namespace、JNI 符号与 ProGuard 类名保留 `com.follow.clash`，避免破坏导入基线构建。
- Flutter 用户可见名称与 ARB 文案：`AEROVE Concord`，已重新生成 `lib/l10n`。
- 桌面可见标签、平台应用/包标识和数据目录在已配置处独立；内部可执行文件/助手名称（`FlClash`、`FlClashCore`、`FlClashHelperService`）、助手协议及 `clash`/`clashmeta`/`flclash` 外部协议 scheme 保持上游兼容。
- 发行资产命名、签名与更新通道元数据仍沿用上游 FlClash 基线，公开发行前必须改为 AEROVE Concord 独立配置。

本版本包含该基线已有的 Concord 能力：MITM、Tailscale、smart 代理组、Requests/HTTP 捕获、Usage、Prism UI 与可编辑模板导入等，均随独立 Flutter 源码树保留。

## 从源码构建

前置条件沿用上游基线：Flutter 3.50+（CI 使用 3.50.2）、通过 rustup 安装的 Concord 核心 Rust 工具链、Tailscale 构建所需 Go 1.27，以及对应平台工具链（Android SDK/NDK 或桌面构建依赖）。

在仓库根目录执行：

```sh
git submodule update --init --recursive -- apps/aerove-concord/concord apps/aerove-concord/plugins/prism_ui
cd apps/aerove-concord
flutter pub get
flutter gen-l10n
flutter analyze --no-fatal-infos
flutter test
dart run tool/package.dart android   # 或 windows、macos、linux
```

工作区检查与命令入口：

```sh
python tooling/workspace.py check
python tooling/workspace.py run aerove-concord -- flutter analyze --no-fatal-infos
```

## 验证边界

工作区布局、本地化生成与差异检查记录见 [AEROVE Concord 文档](../../docs/aerove-concord/README.md)。静态检查通过不代表 Rust 核心、Android/桌面构建、真机行为或发行验收已完成。当前主机缺少固定 Flutter 3.50、完整 Rust/Android 工具链及已初始化子模块内容；Concord 核心构建、APK、桌面打包、真机/模拟器测试与公开发行均未验证。

## 相关下一步

[AEROVE Concord 文档](../../docs/aerove-concord/README.md) · [独立版本规范](../../docs/development/VERSIONING.md) · [仓库与文档归档规则](../../docs/development/REPOSITORY_LAYOUT.md) · [开源来源与鸣谢](../../docs/development/upstreams.md#开源来源与鸣谢)
