# 开源来源与鸣谢

[文档](../README.md) · [开发维护](README.md) · [产品入口](../aerove-concord/README.md)

## 开源来源与鸣谢

本页统一记录 AEROVE 采用、移植或参考的来源。许可证、作者和版权声明按固定来源及随源码保留的原文执行。

### FlClash

- **当前客户端基线。** 官方 [concord-net/FlClash](https://github.com/concord-net/FlClash) `v0.9.7`，固定提交 [`d488ab617865816df06690b39a98f5a14c9b7f46`](https://github.com/concord-net/FlClash/commit/d488ab617865816df06690b39a98f5a14c9b7f46)。应用源码树由 `v0.9.6-pre.4` / [`8cd5c451af22fc4293e435b0b262262211f93486`](https://github.com/concord-net/FlClash/commit/8cd5c451af22fc4293e435b0b262262211f93486) 初次导入，随后在 [`d54e6cded9a87db4ce51ebac3682c8c9a69f8808`](https://github.com/IvanSolis1989/Aerove/commit/d54e6cded9a87db4ce51ebac3682c8c9a69f8808) 按需三方移植 v0.9.7 客户端改动。本仓库亦从该 v0.9.7 固定版本适配 `.agents/` 的架构、项目、命令、技能和工程规则说明。
- **规则选择与配置语义。** 规则目标选择及写回引用 [`ed78bb82`](https://github.com/concord-net/FlClash/commit/ed78bb82ed21a937cf7aba152fd7827caba93c62) 与 [`c6364f27`](https://github.com/concord-net/FlClash/commit/c6364f27b0df1d883f079d999402e9c00f842389)。核心和 DNS 配置组合语义适配参考 [`16ffb0a3`](https://github.com/concord-net/FlClash/commit/16ffb0a3b707492f2a511ec75e94a6b1856feebf)、[`38c1140c`](https://github.com/concord-net/FlClash/commit/38c1140c1530fae685e37b57791e78562e8e1342) 和 [`f3cf8dc7`](https://github.com/concord-net/FlClash/commit/f3cf8dc7b9b32f6e27bdf010cd3dc21c244282c6)。
- **版权与许可。** 保留 chen08209 等上游作者及第三方版权、源码头和 [GPL-3.0 应用许可证](../../apps/aerove-concord/LICENSE)。应用目录中的 `CHANGELOG.md` 与 `changelog.json` 保存上游记录，发行事实按 AEROVE 自身的版本与验收记录识别。

### Concord

[concord-net/concord](https://github.com/concord-net/concord) `0.1.1+3`，固定提交 [`fcd534e14290150415c52bff02509ad330499105`](https://github.com/concord-net/concord/tree/fcd534e14290150415c52bff02509ad330499105)。作为 `apps/aerove-concord/concord` 子模块，为应用提供 Rust 核心及 Android、桌面嵌入实现。保留原版权、第三方声明及 [GPL-3.0-or-later 许可](https://github.com/concord-net/concord/blob/fcd534e14290150415c52bff02509ad330499105/LICENSE)。许可证标识可在[固定版本 Cargo.toml](https://github.com/concord-net/concord/blob/fcd534e14290150415c52bff02509ad330499105/Cargo.toml)复核。

### Prism UI

- 上游为 [chen08209/prism_ui](https://github.com/chen08209/prism_ui) `0.1.3`，固定提交 [`c661c8040033daac613f12e8bedae0f4d061e69f`](https://github.com/chen08209/prism_ui/tree/c661c8040033daac613f12e8bedae0f4d061e69f)，原树 `6a675e7b20a3c94cef3f456fcc92a234e3b50186`。复用其 Flutter 组件、玻璃合成和着色器。
- 根仓库提交 `a33480c991eea44fdced382ff3f028698bd9816d` 将源码直接纳入 [`apps/aerove-concord/plugins/prism_ui`](../../apps/aerove-concord/plugins/prism_ui)。初始导入树为 `0604662df3aafe14c936eccffc1255addbf4f6c9`，与原树相比仅精简 `lib/list_leading_space.dart` 的注释。后续界面适配记录在本仓库的提交中。
- 保留原版权、[GPL-3.0 许可证](../../apps/aerove-concord/plugins/prism_ui/LICENSE)与 [NOTICE](../../apps/aerove-concord/plugins/prism_ui/NOTICE)。其中列有 material_color_utilities 的 Apache-2.0、material_new_shapes、super_sliver_list、navigator_resizable 的 MIT，以及 Flutter 的 BSD-3-Clause。

### Smart-Config-Kit

[Smart-Config-Kit](https://github.com/IvanSolis1989/Smart-Config-Kit) 的 Concord Smart 覆写脚本 `v6.0.36-concord-js.2`。按用户授权，以原始字节内置，保留上游文件头和生成器署名，由用户主动选择启用。第三方材料仍遵循原许可。该版本没有全仓许可，适用范围以[上游固定提交的许可说明](https://github.com/IvanSolis1989/Smart-Config-Kit/blob/c6a2254f7f9329c8afc94168130ebe52f5ceef31/docs/disclaimer.md#licensing-and-third-party-materials)及既有授权为准。

- 固定提交 `c6a2254f7f9329c8afc94168130ebe52f5ceef31`，路径 `Concord内核系/FlClash/FlClash(concord).js`，[固定原文](https://github.com/IvanSolis1989/Smart-Config-Kit/blob/c6a2254f7f9329c8afc94168130ebe52f5ceef31/Concord%E5%86%85%E6%A0%B8%E7%B3%BB/FlClash/FlClash%28concord%29.js)。
- Git blob `a7b8ff0d99e485f5ae7b9e01ddc54c470bdc952b`，191243 字节。SHA-256 为 `796a1c7358cef7e48a1c15564f5e260572f2f1298728ccbe87496cac705e64f6`。
- 运行时手动更新从上游主线获取，与随包固定快照分别记录。[更新地址](https://raw.githubusercontent.com/IvanSolis1989/Smart-Config-Kit/refs/heads/main/Concord%E5%86%85%E6%A0%B8%E7%B3%BB/FlClash/FlClash%28concord%29.js)。


- **Concord YAML 的 Geo 推荐源。** 同一固定提交的 [Concord YAML](https://github.com/IvanSolis1989/Smart-Config-Kit/blob/c6a2254f7f9329c8afc94168130ebe52f5ceef31/Concord%E5%86%85%E6%A0%B8%E7%B3%BB/FlClash/FlClash%28concord%29.yaml) 推荐使用 [Country.mmdb 更新地址](https://fastly.jsdelivr.net/gh/Loyalsoldier/geoip@release/Country.mmdb)、[GeoLite2-ASN.mmdb 更新地址](https://fastly.jsdelivr.net/gh/Loyalsoldier/geoip@release/GeoLite2-ASN.mmdb)和 [geosite.dat 更新地址](https://fastly.jsdelivr.net/gh/MetaCubeX/meta-rules-dat@release/geosite.dat)。这些 `@release` 地址随上游变化，也可能返回缓存内容。Country 和 ASN 目前登记为运行时更新源及 CI 读取样本，不在此声明随包分发。
- **GeoIP 样本来源。** 采集的 Country 与 ASN 样本分别对应 [Loyalsoldier/geoip 的固定提交](https://github.com/Loyalsoldier/geoip/tree/59a496cc9dccc27246a0642106218d0defd6a7fe)中的 [Country.mmdb](https://raw.githubusercontent.com/Loyalsoldier/geoip/59a496cc9dccc27246a0642106218d0defd6a7fe/Country.mmdb) 与 [GeoLite2-ASN.mmdb](https://raw.githubusercontent.com/Loyalsoldier/geoip/59a496cc9dccc27246a0642106218d0defd6a7fe/GeoLite2-ASN.mmdb)。样本 SHA-256 分别为 `fded1433834a974a398e7c8f2841246df152badbbb69264e4c14b24b98a63a66` 和 `397f7c0549849a70463779c0710aa17c098ab705d98d0231f97e4cf4127a88c8`。Loyalsoldier 项目列有 [CC BY-SA 4.0 与 GPL-3.0](https://github.com/Loyalsoldier/geoip#license)，具体数据仍遵循其上游条款。
- **GeoLite 署名与条款。** GeoLite Data 由 [MaxMind](https://www.maxmind.com/) 创建；其[GeoLite EULA](https://www.maxmind.com/en/geolite/eula) 引用 [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0/) 并要求署名。具体使用、更新和再分发应遵循适用条款；本来源登记不代表已获得额外分发授权。
- **GeoSite 固定候选与更新地址。** 验证用固定样本为 [MetaCubeX/meta-rules-dat 的 geosite.dat](https://raw.githubusercontent.com/MetaCubeX/meta-rules-dat/7f362b4db618e9dc94229d68b685e116ca8da380/geosite.dat)，提交 `7f362b4db618e9dc94229d68b685e116ca8da380`，SHA-256 为 `bec00d6af03846c07318a7c362887d69d08530c4ea14979049138381d24c8ece`。采集时上述动态更新地址返回的 `geosite.dat` SHA-256 为 `7c52dd8f1085a863529743896badb8a034b37b28f66f783dd62215b1f5c514e8`，与固定样本不同，不能互换身份。MetaCubeX 项目的[仓库许可证](https://github.com/MetaCubeX/meta-rules-dat/blob/master/LICENSE)为 GPL-3.0；其[来源说明](https://github.com/MetaCubeX/meta-rules-dat#geosite-完整版geositedat--geositedb)列出 [v2fly/domain-list-community](https://github.com/v2fly/domain-list-community) 等数据来源，保留各自许可及版权；v2fly 的[许可](https://github.com/v2fly/domain-list-community/blob/master/LICENSE)为 MIT。

### AEROVE 自定义界面

- 本轮恢复以历史发布标签 [`v0.13.0+2026102340`](https://github.com/IvanSolis1989/Aerove/releases/tag/v0.13.0%2B2026102340) 的提交 [`6beb1dc1d2597a9b55c9264440b2307975a159ee`](https://github.com/IvanSolis1989/Aerove/commit/6beb1dc1d2597a9b55c9264440b2307975a159ee) 为界面基线。在该树的 `packages/aerove_client/lib/` 中检索 `LiquidGlassCapture`、`GlassInk`、`AuroraAppSurface`、`NavigationDock`、`initial_theme.dart` 和 `views/dashboard/widgets/traffic.dart`。采用仪表盘、采样层次、逐像素前景取色、磨砂和清透、导航状态与首次外观推荐的已发布行为，适配当前 Concord 客户端和 Prism UI。保留移植文件适用的版权与 GPL-3.0 许可证。
- 固定提交 `900b0c7450f2ef0d1055c63e9396275e3b17c79c` 是单版收敛时的在库实现来源。该提交中的 `docs/development/upstreams.md` 保留其原始登记。

### 界面依赖与参考

- [fluttercommunity/plus_plugins](https://github.com/fluttercommunity/plus_plugins) 的 [device_info_plus 13.3.0](https://pub.dev/packages/device_info_plus/versions/13.3.0)，BSD-3-Clause。该版本由旧版 `packages/aerove_client/pubspec.lock` 固定。当前仅参考旧首次外观推荐对 Android 低内存信号的处理，核对 `AndroidDeviceInfo.isLowRamDevice`。现行实现由 Android 宿主取得信号。
- [eitanliu/emoji_regex](https://github.com/eitanliu/emoji_regex) 的 [emoji_regex 0.0.5](https://pub.dev/packages/emoji_regex/versions/0.0.5)，MIT。Prism UI 使用该包辨识完整 emoji 序列，使局部前景取色保留彩色 emoji 的原有绘制。版本由应用的 `pubspec.lock` 固定。

### Android 后台服务

- **通知生命周期。** 以 [FlClash v0.9.7 的通知模块](https://github.com/concord-net/FlClash/blob/d488ab617865816df06690b39a98f5a14c9b7f46/android/service/src/main/java/com/follow/clash/service/modules/NotificationModule.kt)为基线，参考[本仓历史实现](https://github.com/IvanSolis1989/Aerove/blob/d54e6cded9a87db4ce51ebac3682c8c9a69f8808/apps/aerove/android/service/src/main/java/com/follow/clash/service/modules/NotificationModule.kt)对首条通知去重，协调通知更新和服务停止。
- **熄屏流量订阅。** 检索 `ServiceNotification`、`ACTION_SCREEN_OFF` 和 `bandwidth`，参考 [shadowsocks/shadowsocks-android](https://github.com/shadowsocks/shadowsocks-android) 的 [ServiceNotification.kt](https://github.com/shadowsocks/shadowsocks-android/blob/ae28fd91931fe4d2d5aab044de9ceaf9ed07ad56/core/src/main/java/com/github/shadowsocks/bg/ServiceNotification.kt)（`ae28fd91`，GPL-3.0-or-later）。仅借鉴关屏时取消带宽回调并保留前台通知的做法。AEROVE 使用自身的 Concord 流量订阅和服务状态，未移植该文件。
- **系统生命周期。** 对照 Android 的 [VPN 授权与撤销](https://developer.android.com/develop/connectivity/vpn)、[用户停止前台服务](https://developer.android.com/develop/background-work/services/fgs/handle-user-stopping)与 [Doze 和应用待机](https://developer.android.com/training/monitoring-device-state/doze-standby)说明。通知与界面停止采样时，用户已启用的代理仍由原生服务管理。


### Android 安装签名校验

- **安装前核验参考。** 参考 [ImranR98/Obtainium 固定提交的安装前签名核验](https://github.com/ImranR98/Obtainium/blob/6d104b8a485e03a9c6d9ef8b6986f55b5291cc2e/lib/providers/apps_provider_install.dart#L1626-L1641)思路，在安装会话前核对签名；未移植上游源码。Obtainium 的[固定版本许可证](https://github.com/ImranR98/Obtainium/blob/6d104b8a485e03a9c6d9ef8b6986f55b5291cc2e/LICENSE.txt)为 GPL-3.0。
- **平台接口参考。** 核对 Android Open Source Project `android-15.0.0_r1` 的 [PackageManager.java](https://android.googlesource.com/platform/frameworks/base/+/refs/tags/android-15.0.0_r1/core/java/android/content/pm/PackageManager.java)；该文件保留 Android Open Source Project 版权，采用 [Apache License 2.0](https://www.apache.org/licenses/LICENSE-2.0)。仅参考平台接口，未移植源码。

### Android 模拟器渲染

- 现行[视觉矩阵工作流](../../.github/workflows/aerove-visual-matrix.yaml)参考本仓诊断提交 `d78c055bb4f6667a3c7c97d83085ebee60ae5474` 中的 `.github/workflows/lite-4763-render-diagnostic.yml` 与 `.github/diagnostics/lite_4763_render_diagnostic.py`。运行环境采用 [Android Emulator](https://developer.android.com/studio/run/emulator-commandline) 37.3.10 build 16970787、Google APIs API 33 x86_64 r17 系统镜像、Ubuntu 24.04 的 [Xvfb](https://packages.ubuntu.com/noble/xvfb) 和 [Mesa LLVMpipe](https://docs.mesa3d.org/drivers/llvmpipe.html)。固定归档及哈希按工作流读回。
- Flutter 采用 [3.50.3 的 integration_test](https://github.com/flutter/flutter/blob/3.50.3/packages/integration_test/README.md)（BSD-3-Clause），复用其绑定和驱动，应用侧维护测试数据与产物核验。Android FlutterView 模拟器取帧用于视觉对照，真机行为、帧率和能耗需分别实测。

### 桌面打包工具

- [AppImage/appimagetool 1.9.1](https://github.com/AppImage/appimagetool/tree/8c8c91f762b412a19f4e8d2c4b35afb98f2d7c81)（[MIT](https://github.com/AppImage/appimagetool/blob/1.9.1/LICENSE)）只用于生成 AppImage。x86_64 与 AArch64 构建都使用[打包工具清单](../../apps/aerove-concord/tool/src/package/linux_appimage_tools.dart)固定的下载地址和 SHA-256。
- [AppImage/type2-runtime 20251108](https://github.com/AppImage/type2-runtime/tree/dd6cebedcbddde9c82f89b011e8e1d40b6e43868)提供两种架构的启动运行时。成品在 `/usr/share/licenses/appimage-runtime/LICENSE` 保留[上游许可证和静态依赖声明](../../apps/aerove-concord/linux/packaging/appimage/runtime-LICENSE)，包含运行时的 MIT 许可和所用组件各自的许可。
- [Inno Setup 6.7.4](https://github.com/jrsoftware/issrc/releases/tag/is-6_7_4) 用于编译 Windows 安装程序，遵守 [Inno Setup 许可](https://jrsoftware.org/files/is/license.txt)。[llvm-mingw 20261104](https://github.com/mstorsjo/llvm-mingw/releases/tag/20261104) 提供 Windows ARM64 构建工具，保留[上游的工具链许可说明](https://github.com/mstorsjo/llvm-mingw/tree/20261104)。两者由[候选工作流](../../.github/workflows/aerove-platform-candidates.yml)核验下载摘要。

- [node-appdmg 0.6.6](https://github.com/LinusU/node-appdmg/tree/bb0f693a74341fda7934b42fd0adcb37022f6e05)（[MIT](https://github.com/LinusU/node-appdmg/blob/v0.6.6/LICENSE)）用于制作 macOS 安装镜像。候选工作流校验 npm 归档的 SHA-512，在临时构建目录安装该工具。
- [actions/setup-node v7.2.0](https://github.com/actions/setup-node/tree/8fccf151e3ba8038c300f83b40c8fd1e94f9c5ce)（[MIT](https://github.com/actions/setup-node/blob/8fccf151e3ba8038c300f83b40c8fd1e94f9c5ce/LICENSE)）为 Apple Silicon 构建任务选择 ARM64 版 Node.js 22.24.0，使不同 macOS 运行器使用相同的 DMG 打包环境。

### Telegram 发行通知

沿用本仓[历史发布工作流](https://github.com/IvanSolis1989/Aerove/tree/900b0c7450f2ef0d1055c63e9396275e3b17c79c/.github/scripts)的官方频道和发送回执，参考 [FlClash v0.9.7 的公告入口](https://github.com/concord-net/FlClash/blob/d488ab617865816df06690b39a98f5a14c9b7f46/tool/src/publish/telegram.dart)。[通知工作流](../../.github/workflows/telegram-release.yml)通过 [Telegram Bot API](https://core.telegram.org/bots/api#sendmessage) 发送版本号与正式发行页链接，保留网页预览。安装包和校验文件存放在 GitHub Release。

## 登记维护

新增实际采用或参考的项目时，记录官方仓库、已证版本或 SHA、用途与采用方式、原许可证及证据。正式依赖、参考实现和纯研究分别说明，保持源文件、锁文件、子模块和声明内容可核对。源码构建及设备运行结果记录在对应的验收材料中。
