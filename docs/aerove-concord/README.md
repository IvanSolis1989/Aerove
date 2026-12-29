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

AEROVE has no public release for this application. Build and signing evidence, genuine device rendering, end-to-end behavior and release acceptance apply to the exact candidate under review. See the [acceptance requirements](../shared/ACCEPTANCE.md) and [version policy](../development/VERSIONING.md).

The internal build root is `apps/aerove-concord/`. The Dart package remains `aerove_concord`, the Android application ID is `dev.aerove.concord`, and the core bundle ID is `dev.aerove.concord.core`. The Android Java/Kotlin namespace `com.follow.clash` preserves JNI and ProGuard compatibility. The development version `0.2.0-alpha.2+2026122901` is defined in [pubspec.yaml](../../apps/aerove-concord/pubspec.yaml).

## 简体中文

AEROVE 是基于 FlClash v0.9.7 客户端与 Rust Concord 内核的 Flutter 图形代理应用。固定提交、子模块和许可证见[开源来源与鸣谢](../development/upstreams.md#开源来源与鸣谢)。

### 配置与使用

1. 在已验收的构建中打开配置页，导入本地文件或订阅。配置须符合随包 Concord 内核的能力。发现不兼容字段时，界面应指出字段及原因。
2. 选择已导入的配置和对应的代理或策略组。从仪表盘选择运行模式并启动，按已选模式授予平台所需权限。
3. 核对实际连接、出口和流量。排查问题时可查看请求、DNS 或日志。

内置的 Smart-Config-Kit Concord Smart 脚本由用户自行启用。配置包含内联代理或纯内联 provider 数据时，可在配置编辑的**扩展 → 脚本**中选择它。完整 YAML 或远程 provider 配置保持**无**，需要脚本处理远程 provider 时先导出内联节点。脚本通过现有列表操作更新，新旧配置各自保留原来的选择。

界面、交互及生命周期的目标以[产品规格](../shared/README.md)为准。

### 验证与发行状态

当前应用尚未公开发行。签名、真实设备渲染、端到端行为及发布验收均以同一候选包的证据为准。参见[验收边界](../shared/ACCEPTANCE.md)、[版本与发行规范](../development/VERSIONING.md)和[源码构建](../../apps/aerove-concord/README_zh_CN.md)。
