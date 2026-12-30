# AEROVE

[Documentation](../README.md) · [Build from source](../../apps/aerove-concord/README.md) · [简体中文](#简体中文)

AEROVE is a Flutter proxy client with the Rust-based Concord core. The client baseline is FlClash v0.9.7. See [sources and acknowledgements](../development/upstreams.md#开源来源与鸣谢) for the integration commit, submodule revisions and license evidence.

## Configuration and use

1. In a verified build, open the configuration page and import a local file or subscription. Configuration must match the capabilities of the bundled Concord core. An incompatible configuration should report the affected field and reason.
2. Select the imported configuration and the appropriate proxy or strategy group. Choose the runtime mode and start from the dashboard. Grant any permission required for the selected platform mode.
3. Check the actual connection, egress and traffic. Use the requests, DNS or logs view when troubleshooting.

The bundled Smart-Config-Kit Concord Smart script is optional. For a compatible configuration with inline proxies or inline provider payloads, choose it in the configuration editor under **Extensions → Script**. Keep the script set to **None** for a complete YAML configuration or a remote provider. To use the script with a remote provider, export it to inline nodes first. Updating the bundled script uses the existing script list action. New and existing configurations keep their own script selection.

Concord supplies the core and the app tree includes requests, usage, rule editing and related configuration views. The [product specifications](../shared/README.md) describe the intended dashboard, navigation, appearance and lifecycle behavior.

## Verification and release

Version `0.2.0+2026122902` targets Android ARM64. Use the [fixed release page](https://github.com/IvanSolis1989/Aerove/releases/tag/concord-v0.2.0) for the `AEROVE-Concord-0.2.0-android-arm64.apk` installer, SHA-256 checksums and release notes. Physical-device testing and the complete Android visual review, including the twelve-combination dashboard matrix, are still pending. See the [acceptance requirements](../shared/ACCEPTANCE.md) and [version policy](../development/VERSIONING.md).

The Android application ID is `dev.aerove.concord`, which differs from earlier Mihomo- and Meow-based editions. Android installs AEROVE separately and each app has its own data. Save your profiles as local configuration files or retain the original subscription URLs, then manually import the profiles into AEROVE. Review imported settings and Concord compatibility before connecting.

The internal build root is `apps/aerove-concord/`. The Dart package remains `aerove_concord`, the Android application ID is `dev.aerove.concord`, and the core bundle ID is `dev.aerove.concord.core`. The Android Java/Kotlin namespace `com.follow.clash` preserves JNI and ProGuard compatibility.

The current branch version is recorded in [pubspec.yaml](../../apps/aerove-concord/pubspec.yaml). The published Android ARM64 release is `0.2.0+2026122902`; the planned next release is `0.2.1+2026123007`, with builds and acceptance in progress.

Trusted previews are planned to share the production app ID and signer for upgrades with increasing version codes. Existing temporarily signed `.dev` builds remain separate; export configurations and import them into the production-ID app. Preview participation is opt-in; the stable channel does not automatically install previews.

The planned update flow checks and downloads applicable updates automatically, then asks the user to confirm installation; end-to-end verification is pending.

The earlier development candidate was `0.2.0-alpha.2+2026122901`.

## 简体中文

AEROVE 是基于 FlClash v0.9.7 客户端与 Rust Concord 内核的 Flutter 图形代理应用。固定提交、子模块和许可证见[开源来源与鸣谢](../development/upstreams.md#开源来源与鸣谢)。

### 配置与使用

1. 在已验收的构建中打开配置页，导入本地文件或订阅。配置须符合随包 Concord 内核的能力。发现不兼容字段时，界面应指出字段及原因。
2. 选择已导入的配置和对应的代理或策略组。从仪表盘选择运行模式并启动，按已选模式授予平台所需权限。
3. 核对实际连接、出口和流量。排查问题时可查看请求、DNS 或日志。

内置的 Smart-Config-Kit Concord Smart 脚本由用户自行启用。配置包含内联代理或纯内联 provider 数据时，可在配置编辑的**扩展 → 脚本**中选择它。完整 YAML 或远程 provider 配置保持**无**，需要脚本处理远程 provider 时先导出内联节点。脚本通过现有列表操作更新，新旧配置各自保留原来的选择。

界面、交互及生命周期的目标以[产品规格](../shared/README.md)为准。

### 验证与发行状态

`0.2.0+2026122902` 仅发行 Android ARM64，`AEROVE-Concord-0.2.0-android-arm64.apk` 安装包、SHA-256 校验和及发行说明以[固定标签发行页](https://github.com/IvanSolis1989/Aerove/releases/tag/concord-v0.2.0)为准。真机测试和完整的 Android 视觉验收仍待完成，包括仪表盘十二宫格。参见[验收边界](../shared/ACCEPTANCE.md)、[版本与发行规范](../development/VERSIONING.md)和[源码构建](../../apps/aerove-concord/README_zh_CN.md)。

下一正式版本计划为 `0.2.1+2026123007`，构建和验收仍在进行；当前分支版本以 [pubspec.yaml](../../apps/aerove-concord/pubspec.yaml) 为准。

受信预览计划与正式应用共用包名和签名，以递增版本码覆盖升级。现有临时签名的 `.dev` 安装需先导出配置，再手动导入正式包名的应用。预览渠道由用户选择，稳定渠道不会自动安装预览版。

计划中的更新流程自动检查和下载适用更新，再由用户确认安装；端到端验证尚待完成。

本版 Android 包名为 `dev.aerove.concord`，与此前使用 Mihomo 或 Meow 的版本不同。Android 会独立安装本版，旧版数据不会自动迁移。请保留原订阅地址或将配置保存为本地文件，再在 AEROVE 中手动导入。连接前核对导入后的设置和 Concord 兼容性。
