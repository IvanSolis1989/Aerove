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

[chen08209/prism_ui](https://github.com/chen08209/prism_ui) `0.1.3`，固定提交 [`c661c8040033daac613f12e8bedae0f4d061e69f`](https://github.com/chen08209/prism_ui/tree/c661c8040033daac613f12e8bedae0f4d061e69f)。作为 `apps/aerove-concord/plugins/prism_ui` 子模块，引入 Flutter 组件及着色器。保留 [GPL-3.0 许可证](https://github.com/chen08209/prism_ui/blob/c661c8040033daac613f12e8bedae0f4d061e69f/LICENSE)、原版权及 [NOTICE](https://github.com/chen08209/prism_ui/blob/c661c8040033daac613f12e8bedae0f4d061e69f/NOTICE)，其中列有 material_color_utilities 的 Apache-2.0、material_new_shapes / super_sliver_list / navigator_resizable 的 MIT、Flutter 的 BSD-3-Clause 等。

### Smart-Config-Kit

[Smart-Config-Kit](https://github.com/IvanSolis1989/Smart-Config-Kit) 的 Concord Smart 覆写脚本 `v6.0.36-concord-js.2`。按用户授权，以原始字节内置，保留上游文件头和生成器署名，由用户主动选择启用。第三方材料仍遵循原许可。该版本没有全仓许可，适用范围以[上游固定提交的许可说明](https://github.com/IvanSolis1989/Smart-Config-Kit/blob/c6a2254f7f9329c8afc94168130ebe52f5ceef31/docs/disclaimer.md#licensing-and-third-party-materials)及既有授权为准。

- 固定提交 `c6a2254f7f9329c8afc94168130ebe52f5ceef31`，路径 `Concord内核系/FlClash/FlClash(concord).js`，[固定原文](https://github.com/IvanSolis1989/Smart-Config-Kit/blob/c6a2254f7f9329c8afc94168130ebe52f5ceef31/Concord%E5%86%85%E6%A0%B8%E7%B3%BB/FlClash/FlClash%28concord%29.js)。
- Git blob `a7b8ff0d99e485f5ae7b9e01ddc54c470bdc952b`，191243 字节。SHA-256 为 `796a1c7358cef7e48a1c15564f5e260572f2f1298728ccbe87496cac705e64f6`。
- 运行时手动更新从上游主线获取，与随包固定快照分别记录。[更新地址](https://raw.githubusercontent.com/IvanSolis1989/Smart-Config-Kit/refs/heads/main/Concord%E5%86%85%E6%A0%B8%E7%B3%BB/FlClash/FlClash%28concord%29.js)。

### AEROVE 自定义界面

仪表盘、品牌、导航和外观沿用 AEROVE 在固定提交 `900b0c7450f2ef0d1055c63e9396275e3b17c79c` 的设计与实现依据，并按现有 Concord 客户端结构适配。借鉴库或移植文件的既有版权与许可证继续保留。该提交中的 `docs/development/upstreams.md` 用于追溯其原始来源登记。

## 登记维护

新增实际采用或参考的项目时，记录官方仓库、已证版本或 SHA、用途与采用方式、原许可证及证据。正式依赖、参考实现和纯研究分别说明，保持源文件、锁文件、子模块和声明内容可核对。源码构建及设备运行结果记录在对应的验收材料中。
