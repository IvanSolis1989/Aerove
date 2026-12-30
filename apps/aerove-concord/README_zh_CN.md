# AEROVE 源码与构建

[English](README.md) · [产品文档](../../docs/aerove-concord/README.md) · [开发维护](../../docs/development/README.md)

本目录是 AEROVE 应用构建根。Flutter 客户端基于 FlClash v0.9.7 并采用 AEROVE 自定义界面。`concord` 内核使用固定子模块，`plugins/prism_ui` 源码由根仓库直接跟踪。参见[开源来源与鸣谢](../../docs/development/upstreams.md#开源来源与鸣谢)及[应用 GPL-3.0 许可证](LICENSE)。

## Android ARM64 发行

`0.2.0+2026122902` 见[固定标签发行页](https://github.com/IvanSolis1989/Aerove/releases/tag/concord-v0.2.0)。旧版配置需手动导入，真机测试和完整的 Android 视觉验收仍待完成。参见[安装迁移与验证](../../docs/aerove-concord/README.md#验证与发行状态)。

下一正式版本计划为 `0.2.1+2026123006`，构建和验收仍在进行。新版本发布前，正式 Android ARM64 安装包仍以上述固定标签发行页为下载入口。受信预览计划与正式应用使用相同包名和签名，以递增版本码覆盖升级。现有临时签名的 `.dev` 安装需先导出配置并手动迁移；稳定渠道不会自动安装预览版。参见[版本与发行规范](../../docs/development/VERSIONING.md)。

## 从源码构建

按[仓库验证工作流](../../.github/workflows/aerove-concord.yaml)固定工具链。各平台依赖见[应用打包参考](.github/workflows/build.yaml)。

从仓库根目录开始：

```sh
git submodule update --init --recursive -- apps/aerove-concord/concord
cd apps/aerove-concord
flutter pub get
flutter gen-l10n
flutter analyze --no-fatal-infos
flutter test
dart run tool/package.dart android
```

以下命令在仓库根目录运行：

```sh
python tooling/workspace.py check
python tooling/workspace.py run aerove-concord -- flutter analyze --no-fatal-infos
```

平台打包入口为 `tool/package.dart`。按实际目标使用对应的 Android 或桌面工具链。Android 开发包可以使用 `dev.aerove.concord.dev` 应用 ID。生产签名和公开发行遵循[版本与发行规范](../../docs/development/VERSIONING.md)。

## 验证结果

按[验收边界](../../docs/shared/ACCEPTANCE.md)核对源提交、工具链和固定依赖。构建、运行、设备渲染、性能和公开发行分别记录其实际验证证据。
