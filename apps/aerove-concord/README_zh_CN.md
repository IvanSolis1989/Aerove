[文档](../../docs/README.md) → [开发维护](../../docs/development/README.md)

# AEROVE Concord

AEROVE Concord 是 AEROVE 的第三款独立产品，即 Rust/Concord 版本：以独立工程根 `apps/aerove-concord/` 导入，基线完整对齐上游 FlClash `v0.9.7`（`d488ab617865816df06690b39a98f5a14c9b7f46`）。它不替换、也不与 AEROVE 标准版、AEROVE Lite 或 `packages/aerove_client` 共用 Flutter 界面源码。

## 固定来源与许可

- **上游基线：** FlClash `v0.9.7` / `d488ab617865816df06690b39a98f5a14c9b7f46`（保留原始版权与 GPL-3.0 许可证导入源码树）。
- **Concord 核心子模块：** `concord` → <https://github.com/concord-net/concord.git>，固定 `fcd534e14290150415c52bff02509ad330499105`（GPL-3.0-or-later）。
- **界面子模块：** `plugins/prism_ui` → <https://github.com/chen08209/prism_ui.git>，固定 `c661c8040033daac613f12e8bedae0f4d061e69f`（GPL-3.0，第三方声明保留在子模块 `NOTICE`）。
- **许可证：** [GPL-3.0](LICENSE)。保留上游版权、源文件头与声明。`CHANGELOG.md` 和 `changelog.json` 为保留的上游历史，不是 AEROVE Concord 发行记录。

`concord` 和 `plugins/prism_ui` 由根仓库固定子模块提交。[开源来源与鸣谢](../../docs/development/upstreams.md#开源来源与鸣谢)记录采用版本和许可证。

## 产品身份

- `pubspec.yaml`：Dart 包 `aerove_concord`，独立开发版本 `0.2.0-alpha.1+2026122701`（尚未公开发行）。
- `build_config.yaml`：`product_name: AEROVE Concord`、`core_bundle_id: dev.aerove.concord.core`。
- Android：`applicationId = "dev.aerove.concord"`，桌面标签 `AEROVE Concord`；内部 Kotlin/Java namespace、JNI 符号与 ProGuard 类名保留 `com.follow.clash`，避免破坏导入基线构建。
- Flutter 用户可见名称与 ARB 文案：`AEROVE Concord`，已重新生成 `lib/l10n`。
- 桌面可见标签、平台应用/包标识和数据目录在已配置处独立；Windows 助手注册为 `AEROVEConcordHelperService`，Linux 助手注册为 `aerove-concord-helper.service`。内部可执行文件 `FlClash`、`FlClashCore` 和 `clash`/`clashmeta`/`flclash` URL scheme 保留兼容名称。
- 发行资产和更新校验文件使用 `AEROVE-Concord-` 前缀，独立发布标签为 `concord-v<version>+<build>`。Android 正式签名读取 Concord 专用配置，未签名的开发候选使用 `dev.aerove.concord.dev`。

本版本包含该基线已有的 Concord 能力：MITM、Tailscale、smart 代理组、Requests/HTTP 捕获、Usage、Prism UI 与可编辑模板导入等，均随独立 Flutter 源码树保留。

## 从源码构建

上游构建使用 Flutter 3.50.3。Concord 核心使用 Rust 1.100.0，`plugins/native` 使用 Rust 1.99.0，Tailscale 使用 Go 1.27.3。Android 使用 SDK 37 和 NDK r28c。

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

工作区布局、本地化生成、当前源码构建与设备验收状态见 [AEROVE Concord 文档](../../docs/aerove-concord/README.md)。

## 相关下一步

[AEROVE Concord 文档](../../docs/aerove-concord/README.md) · [独立版本规范](../../docs/development/VERSIONING.md) · [仓库与文档归档规则](../../docs/development/REPOSITORY_LAYOUT.md) · [开源来源与鸣谢](../../docs/development/upstreams.md#开源来源与鸣谢)
