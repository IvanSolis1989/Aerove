# 三版本上游采纳表

[开发维护](README.md) · [上游来源与鸣谢](upstreams.md) · [交付验收](../shared/ACCEPTANCE.md)

本表记录 AEROVE Standard（Mihomo）、AEROVE Lite（Meow）与 AEROVE Concord（Rust/Concord）三版本的上游核对基线、采纳方向与验收进度。Standard 与 Lite 通过独立候选和共享 Flutter 客户端交付；Concord 应用树从 FlClash v0.9.6-pre.4 历史导入，当前 PR #7 已按需三方移植 FlClash v0.9.7 客户端变化并使用独立 Concord 核心。

## 当前提交与验收（PR #7）

- Concord 首轮集成提交：[`d54e6cded9a87db4ce51ebac3682c8c9a69f8808`](https://github.com/IvanSolis1989/Aerove/commit/d54e6cded9a87db4ce51ebac3682c8c9a69f8808)。Concord 已三方移植 FlClash `v0.9.7` 客户端与独立核心；`v0.9.6-pre.4` 是历史导入基线，不再表述为当前待移植候选。
- 独立复核覆盖 628 个变更路径。首轮验证中，Android Rust/JNI 测试通过，工作流 [52029194798](https://github.com/IvanSolis1989/Aerove/actions/runs/52029194798) 失败在 `Run Flutter tests`， [52029215373](https://github.com/IvanSolis1989/Aerove/actions/runs/52029215373) 失败在 `Verify and encrypt the APK for private delivery`。前者记录 34 项失败，后者在编译出 54.2 MB 的测试包后终止，未上传可取回文件。
- Lite 当前 `source.json` 固定官方 `Prerelease-Alpha` / `965877fa7674d28e8d6c1ffee05103c20b54ca12`（MIT）。本轮将 Alpha 中 33 个提交选择性整合到 Meow Native；`v0.33.3` / `431797e00eb5118e5f69f3d3726cc41217fbaba5` 是上一稳定源码与回滚锚点，不再是当前固定源。
- Standard Raw 配置：若未显式配置 `dns.enhanced-mode`，原 Mihomo 预填 `redir-host`；现由 Smart-Config-Kit 内置脚本按原始缺省值选择 `fake-ip`。显式 `redir-host` 保持原值，不覆盖用户明示配置。

### 当前固定来源与来源核对

以下为当前固定源与整合状态，旧历史日期和结论保留。固定源码与已整合内容不表示完整 App CI 或真机验收通过。

- **FlClash 客户端来源：** Concord 已在 PR #7（`d54e6cded9a87db4ce51ebac3682c8c9a69f8808`）按需三方移植 `v0.9.7` / `d488ab617865816df06690b39a98f5a14c9b7f46`；`v0.9.7-pre.2` / `6f229a237c25623a1506c007821f255639ebe1c6` 与 `v0.9.6` / `dc3f620159197a3bfeb99f6d70185266d314de42` 保留为差异比较基准。固定树比较：`v0.9.6..v0.9.7` 710 个文件，`pre.2..v0.9.7` 129 个文件，包含 UI、刷新、核心和发布记录变化；不将整树变化误称单一局部修复。回退保留原检查点和本地改动。
- **Concord 核心：** `apps/aerove-concord/concord` 当前 gitlink 为 `fcd534e14290150415c52bff02509ad330499105`，上游 release/build 标记 `0.1.1+3`（`Cargo.toml` 包版本与 `CHANGELOG.md` 为 `0.1.1`），相较配套 `75f4014f32e149732979cf167485820199263400` 更新了 VLESS 重启恢复互操作测试中的等待。源码仍按原 GPL-3.0-or-later 子模块复用；该测试改动不证明 Concord 构建、JNI 接入或产品验收完成。
- **Prism UI：** `apps/aerove-concord/plugins/prism_ui` 当前 gitlink 为 `c661c8040033daac613f12e8bedae0f4d061e69f`。该提交修改液态玻璃 shader 的缓冲值布局以适配 Metal 上限；继续保留 GPL-3.0、原 `NOTICE` 和第三方声明，只供 Concord 独立界面使用。
- **Mihomo：** 官方固定候选 `v1.19.36` / `d3dadabf36a8bc9b957f3b023e2b41d47cc17cd0`。上游提交补全 Trojan WebSocket 分享链接 `host` 参数的转换并增加覆盖测试；标准版已重放四个补丁，结果树为 `d59d83973822e37cb49e54e803441d211231ab39`。Go 测试和 Android ARM64 静态检查通过。
- **Meow Alpha 固定源：** Lite 的 `apps/aerove-lite/meow-native/source.json` 当前固定官方 `Prerelease-Alpha` / [`965877fa7674d28e8d6c1ffee05103c20b54ca12`](https://github.com/meow-rs/meow-rs/commit/965877fa7674d28e8d6c1ffee05103c20b54ca12)，MIT，归档 SHA256 `ec440cc166cd40a9f828e650db3952982efe6587efc0bd3dfd902e8e7509b687`。本轮选择性整合 33 个 Alpha 提交；上一稳定锚为 Meow `v0.33.3` / [`431797e00eb5118e5f69f3d3726cc41217fbaba5`](https://github.com/meow-rs/meow-rs/commit/431797e00eb5118e5f69f3d3726cc41217fbaba5)，在 `d04499fe95579063f88bb7a293326a7095b0dbe3` 固定的 source、补丁、metadata 与 lock 集中恢复，不单独回退 `source.json`。
- **已整合的核心能力：** TUIC v5（不含 TUIC v4）、双栈 fake-IP 持久化、`health-check-lazy`（未设时默认 true 并传播到组和 provider）、Surge 命名规则源，以及 Linux TProxy TCP。JavaScriptCore (`jsc`) 只为 macOS/iOS 编译；因此当前 Android 产物不启用 HTTPS session 脚本处理。上游 Alpha 有 Surge/HTTPS MITM 实现，不能笼统记为上游缺少；但不能据此宣称 Android 已支持或已验收。
- **Lite 产品候选与验收：** 产品版本为 `0.4.0-beta.1+47`。Alpha 集成后的完整 CI 待验收，真机测试暂缓；源码固定及单项适配不构成 App、APK 或设备通过结论。
- **Naive 与 Sudoku v2 字段：** 标准版对照 Mihomo `v1.19.36` 增加 Naive 配置与 Sudoku v2 字段补全；固定 Meow Alpha `965877fa7674d28e8d6c1ffee05103c20b54ca12` 的 proxy parser/runtime 未提供这两种实现，Lite 选择器继续按产品能力过滤。
- **Standard Raw DNS 默认语义：** 未显式配置 `dns.enhanced-mode` 时，原 Mihomo 预填 `redir-host`；现在 Smart-Config-Kit 内置 Raw 脚本根据原始缺省值选 `fake-ip`。显式写出的 `redir-host` 保持，不能当成用户未配置默认值覆盖。
- **产品版本：** Concord 产品版本候选为 `0.2.0-alpha.1+2026122701`；这是 AEROVE 自有产品版本，不复制 FlClash、Concord 核心、Prism 或 Mihomo 版本号。

### Dashboard 与共同客户端的选择性适配记录

按实际共同客户端实现逐项引用上游提交，不整套覆盖 AEROVE 的界面或生命周期；这些记录不能代替 Android 双版本构建和真实渲染验收。

| 主题 | 上游来源 | 本项目适配与边界 |
| --- | --- | --- |
| 出口国家旗帜球面动画 | [1f42f39379ee8c22899612fba0a4c20eb65ae9b7](https://github.com/concord-net/FlClash/commit/1f42f39379ee8c22899612fba0a4c20eb65ae9b7) | 复用球面采样与 GL 纹理方向处理，接入现有系统 `EmojiCover` 和仪表盘气泡；保留 AEROVE 现有出口状态入口与图标回退。 |
| 代理组标签及外侧统计布局 | [f00ba23206673ed22f54d9b6ae446bf20dda44e3](https://github.com/concord-net/FlClash/commit/f00ba23206673ed22f54d9b6ae446bf20dda44e3) | 适配短标签及卡片外侧靠边布局，保留 AEROVE 卡片结构与本地化。 |
| 状态卡键盘焦点与重试 | [3556939c972d8358c2f0b116bc0f3d76ef4ed1a3](https://github.com/concord-net/FlClash/commit/3556939c972d8358c2f0b116bc0f3d76ef4ed1a3)、[275544636f7ec729096eca8ebe8b0f748b098b3e](https://github.com/concord-net/FlClash/commit/275544636f7ec729096eca8ebe8b0f748b098b3e) | 适配键盘/D-pad 驱动及控件离场时焦点交接，并覆盖重试后持焦；仍由现有状态卡与平台 owner 管理。 |
| 出口地址探测复用 | [682a15d231b9133499257d8c3cae8d4cef65ed28](https://github.com/concord-net/FlClash/commit/682a15d231b9133499257d8c3cae8d4cef65ed28)、[aa3ad92c9f0b2be4705f628abde520e48a2d5a6c](https://github.com/concord-net/FlClash/commit/aa3ad92c9f0b2be4705f628abde520e48a2d5a6c) | 同参数并发 `checkRoutes` 请求合并；路由未变化时复用出口 IP，变化后重新探测，保留 AEROVE 现有请求 owner。 |
| 配置刷新交互 | [8fbbe3a9a71bea5e4879e2aebebafe91d58cf91d](https://github.com/concord-net/FlClash/commit/8fbbe3a9a71bea5e4879e2aebebafe91d58cf91d)、[2b751aaf83cc5fa0f5cf6e1c64876371961d6451](https://github.com/concord-net/FlClash/commit/2b751aaf83cc5fa0f5cf6e1c64876371961d6451) | 下拉刷新保持到任务完成，并沿用项目现有资源栏入口与生命周期。 |
| 主题预览 | [98b200b976db0b739bf234994463c2e9184afea8](https://github.com/concord-net/FlClash/commit/98b200b976db0b739bf234994463c2e9184afea8) | 展示当前排版和样式摘要，复用 AEROVE 主题预览结构，不引入 Prism 导航外壳。 |
| 用量图表和代理环 | [bf5610b181f15af90b7d234dfbd7099396899419](https://github.com/concord-net/FlClash/commit/bf5610b181f15af90b7d234dfbd7099396899419)、[be88ed1ddfaaba4667f00fdeedaab8576633e0ef](https://github.com/concord-net/FlClash/commit/be88ed1ddfaaba4667f00fdeedaab8576633e0ef) | 适配周期切换动画与用量条速度连续性；保留本项目图表数据来源和定时器门禁。 |
| VPN 地址与 Fake-IP 冲突 | [107e70bc6dbe28c96a90dab51985b6b7a85c5e41](https://github.com/concord-net/FlClash/commit/107e70bc6dbe28c96a90dab51985b6b7a85c5e41) | 复用地址配置与 Fake-IP 地址池冲突保护；实际双版本 Android 构建、VPN/TUN 行为仍需产品验收。 |
| Android VPN 授权请求 | [c982039edaf7a22a90a59e3563b6c28122b1144a](https://github.com/concord-net/FlClash/commit/c982039edaf7a22a90a59e3563b6c28122b1144a) | 将 VPN consent 对话框与请求收敛，并保持 Tile 可点；按各版本平台 owner 验证，不以源码移植代替设备授权流程验收。 |
| 网络观察器 | [b5842971e56a81ea4b0d5887364933b449ac05ac](https://github.com/concord-net/FlClash/commit/b5842971e56a81ea4b0d5887364933b449ac05ac) | Standard 优先跟随系统推荐的物理网络处理连接重置；Lite 保留全量本机 IP/SSID 监听职责，不将两版平台语义收敛成单一观察策略。 |
| GOST WebSocket YAML、规则表单与 Tools 分组 | PR #7 [`d54e6cded9a87db4ce51ebac3682c8c9a69f8808`](https://github.com/IvanSolis1989/Aerove/commit/d54e6cded9a87db4ce51ebac3682c8c9a69f8808) | 补全 GOST WebSocket YAML 字段，接通规则表单，并整理 Tools 分组；具体验收由同一提交的 CI 与产品入口回归提供。 |
| 规则 picker 与配置语义 | [ed78bb82ed21a937cf7aba152fd7827caba93c62](https://github.com/concord-net/FlClash/commit/ed78bb82ed21a937cf7aba152fd7827caba93c62)、[c6364f27b0df1d883f079d999402e9c00f842389](https://github.com/concord-net/FlClash/commit/c6364f27b0df1d883f079d999402e9c00f842389)、[16ffb0a3b707492f2a511ec75e94a6b1856feebf](https://github.com/concord-net/FlClash/commit/16ffb0a3b707492f2a511ec75e94a6b1856feebf)、[38c1140c1530fae685e37b57791e78562e8e1342](https://github.com/concord-net/FlClash/commit/38c1140c1530fae685e37b57791e78562e8e1342)、[f3cf8dc7b9b32f6e27bdf010cd3dc21c244282c6](https://github.com/concord-net/FlClash/commit/f3cf8dc7b9b32f6e27bdf010cd3dc21c244282c6) | 适配规则目标选择/写回及 nameserver override 与 system DNS 的缺省组合语义；集成与回归按 PR #7 的提交和 CI 证据追踪。 |
| TV 更新确认首焦与安装权限 | [c49d32f214ffb22fdd7b7f6a27287b902076afd4](https://github.com/concord-net/FlClash/commit/c49d32f214ffb22fdd7b7f6a27287b902076afd4)、[e95fa3b853a997552e5ceef522472748422fdb42](https://github.com/concord-net/FlClash/commit/e95fa3b853a997552e5ceef522472748422fdb42) | 适配 TV 遥控确认按钮焦点；安装权限来源独立记录，不把 Android 更新权限修复表述为 TV 焦点行为。 |

## 2026-12-15 核对

### 第三版本 AEROVE Concord（Rust/Concord）

- 按用户要求新增独立第三应用根 `apps/aerove-concord/`，源码树对齐 FlClash `v0.9.6-pre.4` / `8cd5c451af22fc4293e435b0b262262211f93486`；保留独立 Flutter 树，不并入 `packages/aerove_client`，也不改变 Standard/Lite 不引入 Concord 或 `prism_ui` 的既有处置。
- 固定子模块：`apps/aerove-concord/concord` → [concord-net/concord](https://github.com/concord-net/concord) `e101dffb2720249b6a16b13cc63cc4629a67289f`（GPL-3.0-or-later）；`apps/aerove-concord/plugins/prism_ui` → [chen08209/prism_ui](https://github.com/chen08209/prism_ui) `be311026e8951345a39a9152559aa924fd9dc021`（GPL-3.0，保留子模块 `NOTICE`）。
- 独立身份：Flutter/产品名 `AEROVE Concord`，Dart 包 `aerove_concord`，初始基线 `0.1.0-alpha.1+2026121501`（未公开发行），`core_bundle_id: dev.aerove.concord.core`，Android `applicationId = "dev.aerove.concord"`、显示标签 `AEROVE Concord`。Android 内部 Kotlin/Java/JNI/ProGuard namespace 保留 `com.follow.clash`。初次导入沿用上游桌面助手名称，后续的独立桌面安装身份见 [AEROVE Concord 文档](../aerove-concord/README.md#identity-and-boundaries)。
- 导入范围：保留上游 build/lib/android/plugins（除 `prism_ui` 子模块）、services/tool/test/assets/arb/pubspec/l10n 等。剔除嵌套开发元数据、`site`、`snapshots` 与嵌套 `.gitmodules`，子模块以根仓库 gitlink 维护。保留 GPL-3.0 许可证、上游版权与来源记录，`CHANGELOG.md` 与 `changelog.json` 保留为上游历史。发行资产命名 `AEROVE-Concord-*`、tag 前缀 `concord-v`、iOS/Android 独立签名配置与 `IvanSolis1989/Aerove` 更新筛选已配置，并补齐上游发行契约模板与站点脚本。初次导入时尚未配置生产签名密钥或构建签名 APK。
- 验证状态：`python tooling/workspace.py check` 与 `flutter gen-l10n` 通过；临时副本的依赖解析与静态分析受本机 Flutter 3.47.6（基线要求 `>=3.50.0`）及 Windows 插件符号链接限制，仅有 15 个 SDK 版本 API 错误；Rust/Concord 核心构建、Android/桌面打包、`flutter test`、设备测试与发行验收均未执行。详见 [AEROVE Concord 文档](../aerove-concord/README.md)。

### 版本基线

- **FlClash 正式版 v0.9.5**：`deba70d80d2af509171f9c6465de9d14719f0399`。官方仓库已迁至 [concord-net/FlClash](https://github.com/concord-net/FlClash)，旧 `chen08209/FlClash` 地址重定向到同一仓库。
- **FlClash 历史导入基线**：`v0.9.6-pre.4` / `8cd5c451af22fc4293e435b0b262262211f93486`（2026-12-14）；这不是当前 Concord 客户端基线。PR #7 已按需三方移植 FlClash `v0.9.7`，详情见当前提交段。
- **Meow v0.31.3**：`2bfa4e992b7a2d1910da3f0cb4eb62a63e19fb0a`（2026-12-15 最新稳定版）。集成分支将 Lite 固定核心从 v0.31.3（`2bfa4e992b7a2d1910da3f0cb4eb62a63e19fb0a`）升级到 v0.31.3，并吸收此前 Prerelease-Alpha 的 lwIP UDP/TCP 与磁盘配置保存 3 项修复；固定源清单/补丁/证明模式与宿主源身份已同步。此前预览对应 `main` 的 `e82adf4b195a90fce43a7742de7eb059953a9744`（2026-12-14），不再作为固定源。
- **Mihomo v1.19.35**：`af0c8cd6fe314e01cad8bb6bfbe3df717262a1a0`（2026-12-12 最新稳定版）。集成分支 `codex/three-edition-20261215` 已将 Standard 固定版本升级到 `v1.19.34` / `0455d0d28c4526937380505153e65a843d8612e8`（`result_tree` `51568d47547d718748552e2e51de9e4e303637d5`，沿用 v1.19.33 补丁链重放）；v1.19.35 尚未升级。
- **AEROVE 基线**：本工作树基于 `handoff/dot-aerove-r15-20261202`（`7cf99420`）。草稿 PR #6 `dbcbbd0d` 仍为独立草稿，未合入。

### 本轮已落地的 FlClash 预览/正式改动

| 上游改动 | 固定来源 | AEROVE 落地 | 验证 |
| --- | --- | --- | --- |
| 订阅文件名 `filename*` 非法转义回退 `filename`；URL 凭据无法解码时原样发送 | [3aa9739e](https://github.com/concord-net/FlClash/commit/3aa9739efeba8777dcfc268547909ff9abd125f7) | `packages/aerove_client/lib/common/request.dart`：`_tryDecodeComponent` 同时处理 `ArgumentError` 与 `FormatException`，解析失败不再中断导入 | `request_test.dart` 新增非法转义凭据用例；`helpers_test.dart` 新增 `%`、`%FF` 回退用例 |
| 设置/链接/密钥字段键盘不自动纠错、不个性化学习 | [2753b313](https://github.com/concord-net/FlClash/commit/2753b313c3af24626d8a6cfd5d77ff6d8661ceb3) | 共享表单 `FormRowTextField` 默认关闭纠错/建议/学习，并显式覆盖密钥框、映射编辑、批量导入、URL 表单、代理表单、十六进制输入、CodeForge 编辑器与通用输入组件 | `named_url_form_test.dart` 核对名称、URL 与批量输入 `EditableText` 标志 |
| 关于页/配置页其他预览 UI（Prism 外壳、图标、导航重排、橙红强调色、玻璃镜片控件） | `0fd5a454`、`a9569c18`、`bafff4e2` 等 | 部分适配：接入 `0fd5a454` 的 AppGlyphs 新图标与 `GlyphTone` 色调/`GlyphBadge`、`ListLeadingStyle` 和 `filledPrefixIcons` 设置；重排导航页面分组顺序，调整工具/关于/主题设置布局及仪表盘服务与代理组标题图标；玻璃镜片复用 AEROVE 既有材质、选中态与高对比度路径。由本地 `material_ui` 与自定义 painter 实现，不引入 `prism_ui` 子模块，也不替换 AEROVE 品牌图标、产品能力或橙红强调色 | 新增 `prism_shell_test.dart`、`glyph_tones_test.dart`；相关图标、主题、导航壳、设置/关于与仪表盘测试通过 |
| 仪表盘内存历史 | [c7b27778](https://github.com/concord-net/FlClash/commit/c7b27778) | `memory_info.dart` 增加有界内存采样历史（最多 60 点），卡片与详情轮询均记录，详情页以 `LineChart` 显示；出口质量/组织/国家已有 AEROVE 等价实现 | `memory_info_test.dart` 新增重复读取后显示图表用例；原有内存卡/详情测试通过 |
| 未保存配置退出保护 | [7e648b0c](https://github.com/concord-net/FlClash/commit/7e648b0c) | `views/profiles/edit.dart` 在名称、URL、age 密钥、自动更新或配置正文修改后退出时询问保存/放弃；未修改时不拦截 | 新增 `edit_profile_discard_test.dart`：已修改弹出确认、取消放弃并退出；未修改直接退出 |
| 日志页等级筛选 | [0db670d4](https://github.com/concord-net/FlClash/commit/0db670d42205d774b95fa4f0e2f438301f05d330)（正式版 v0.9.5） | 将上一阶段 Standard 独立候选已验证的共享 `logs.dart` 与 `logs_view_test.dart` 移植到本共享工作树，使 Lite 同样获得筛选入口 | `logs_view_test.dart` 与 `requests_test.dart` 全部通过 |
| Usage 流量账本与排行页 | [58bf395f](https://github.com/concord-net/FlClash/commit/58bf395f2ee34bb9876c8e5fb2e2ecc8940a8b08)（v0.9.6-pre.4） | 共享 `models/usage.dart`、`database/usage.dart`（独立 `usage.sqlite`，schemaVersion 1）、`common/usage_sampler.dart`、`common/usage_recorder.dart`、`providers/usage.dart`、`views/usage/*`；日/周/月、应用/域名/主机/节点排行、详情、空态、刷新、清除历史与工具入口。采集复用 Core `request`/`requestTraffic` 和 `getConnections`，未导入上游 Android 后台 spool/collector；不可见期间不记录，缺失维度显示未知 | 新增 `usage_range_test.dart`、`usage_l10n_test.dart`、`usage_sampler_test.dart`、`usage_recorder_test.dart`、`usage_test.dart`、`usage_view_test.dart`；另补 `app_data_test.dart` 的本地用量清除断言。共享与 Lite 分析无新增 error/warning；七个相关套件 40 项通过。Android 后台采集、真实设备与整包 APK 未验证 |

### FlClash v0.9.6-pre.4 / pre.3+1 其余新特性处置

| 特性 | 处置 | 依据 |
| --- | --- | --- |
| Concord 核心、智能代理组、规则加载加速、延迟超时核心修复 | 不适用（Standard/Lite） | Concord 版通过独立 Concord 核心保留相关能力，并在 PR #7 合入 v0.9.7 客户端移植；不将 Concord 核心或智能组混入 Standard/Lite。 |
| 出口质量/国家圆旗/组织/纯度评分、状态卡运行时间/模式、配置警告分组 | 已有等价或待核对 | `current_outbound.dart` 已有质量、组织、国家/地区旗标；配置警告分组待核心警告字段对齐 |
| 导航/图标/文字选择菜单/无障碍刷新 | 部分适配 | 导航顺序、AppGlyphs 与色调体系已按 `0fd5a454` 适配到共享客户端；文字选择菜单仍属于上游 `prism_ui` 依赖，AEROVE 保留自有交互与无障碍标签 |
| 可编辑模板导入、订阅保留 inbounds | 已适配共享客户端 | 新增 `models/custom_profile_import.dart` 与 `models/custom_profile_issues.dart`：按 Mihomo/Meow 能力集合筛选代理类型与选择字段、跳过不可消费段落、保留 DNS/NTP/Sniffer/TUN/提供者 override 与自定义 dialer，导入在 `ProfilesAction.importCustomProfile` 单事务写入并支持回滚；自定义资料编辑页导入入口保留并补充跳过/错误反馈。`Profile.trustInbounds` 经 schema v24（旧 v22/v23 自动迁移）持久化；`sanitizeSubscriptionConfig` 对非信任订阅关闭并计数入站、对信任订阅仅保留当前核心可消费的 `listeners`（Meow 过滤固定宿主白名单，Mihomo 保留 listeners/tunnels/legacy keys），同时始终剥离系统副作用并反馈 `ignoredInbounds`。备份快照与旧 schema 归档恢复、JSON 缺字段默认 false 已有回归 | `custom_import_test.dart`（能力门控、事务回滚与本地化错误）、`subscription_inbounds_test.dart`（Mihomo/Meow 入站门控、任务配置清洗、v23 迁移与旧备份恢复）、`edit_profile_trust_test.dart`；共享包与 Standard `flutter analyze` 通过，相关测试通过。Lite Android/Kotlin 宿主的 schema v24 证明常量与模拟器/真机未在本机执行 |
| 代理大组搜索、入场展开、延迟结果逐项到达 | 已在 AEROVE 实现 | `unfoldSetProvider`、`queryProvider(QueryTag.proxies)`、`delayDataSourceProvider` 已存在并有相关回归；本批不重复移植 |
| 流量用量页（按日周月、应用/域名/节点排行） | 已吸收共享客户端账本与页面 | 固定 `58bf395f` 的数据库/区间/页面结构已适配 `packages/aerove_client`，独立 `usage.sqlite`，采集复用 Core 事件与连接快照；四维含主机。FlClash 的 Android 后台 `UsageCollector`/`UsageSpool` 未导入，应用不可见期间不记录，真实设备与后台验收仍缺 |
| 请求页路线/时间线/HTTP 捕获、按分钟分组、筛选记忆 | 已适配共享客户端（HTTP 捕获按核心能力门控） | 新增 `models/connection_insight.dart`、`models/connection_query.dart`、`models/record_filter.dart`、`features/connection/connection_filters.dart`、`connection_filter_memory.dart`、`connection_filter_sheet.dart` 与 `widgets/record_minute_list.dart`；Requests 按分钟分组（最新在前，列排序时暂停），连接详情显示路线/DNS 关联/时间线/相关连接，Connections/Requests/DNS 三页筛选状态持久化与恢复。Mihomo 与 meow-rs 的 `CoreCapabilities.httpCapture` 均为 false，未放 HTTP 捕获占位；结束时间、失败原因、分阶段 timing 与 HTTP 交换内容仍需核心补字段 | 新增 5 个请求/时间线路由与筛选测试文件；与 Prism/模板/Usage 合并后 17 个特性套件 135 项全部通过，共享包与 Standard 静态分析 0 error/warning；真实 Android 设备未验证 |
| MITM / HTTPS session（Surge modules） | Standard 核心阻断；Lite Android 未启用 | Meow Alpha `965877fa7674d28e8d6c1ffee05103c20b54ca12` 含 Surge/HTTPS MITM 实现，但 JavaScriptCore 仅 Apple target；当前 Android session 脚本处理未启用。不得将 Android 未启用表述成上游全面缺失，也不得写成 Lite Android 已可用。Concord 保留独立实现。 |
| Tailscale 入网、每配置上游、状态页 | Standard 候选 / Lite 核心阻断 | Mihomo `v1.19.36` 为来源候选；Meow Alpha `965877fa7674d28e8d6c1ffee05103c20b54ca12` 的固定 parser/proxy 目录未发现 Tailscale 实现。未据该源增加 Lite 入口。 |
| 手工代理字段（NaiveProxy、Sudoku v2 等） | 字段适配已补，运行能力分层验收 | 当前客户端已适配 Naive 与 Sudoku v2 字段；Stable Meow 默认特性是否启用相应协议仍按编译 feature 与实际核心验收，不以表单存在证明能力。 |
| 规则集混合域名/IP、规则提供者省略 `behavior`/`format`、严格准入变更 | Lite 固定 Meow Alpha `965877fa7674d28e8d6c1ffee05103c20b54ca12`，宿主侧按当前能力表复核 | 属于核心/校验契约演进；Mihomo 与 Meow 行为按固定源码和实际 feature 分别核实，不能在共享 UI 单边放宽，需由宿主校验器和能力表分别约束 |
| 桌面 helper/托盘/服务启动、Android VPN 重启协同、Windows TUN/进程规则修复 | 不适用或后续 | Concord/FlClash 自有服务结构；本仓库 Standard/Lite 平台所有者不同，需按各自模块核对，不直接移植 |
| 订阅畸形 `filename*`、age 密钥大小写、备份校验、代理/规则提供者延迟完善等修复 | 逐项核对 | 已适配畸形文件名与凭据编码；其余属于核心版本或备份模块，后续随对应模块验证 |

### 集成分支验证

- 集成分支 `codex/three-edition-20261215` 合并了 Meow v0.31.3、FlClash Prism/模板/Requests/Usage 四条特性分支、Lite 原生脚本通道修复、Standard Mihomo v1.19.34 与日志观察器修复，以及独立 AEROVE Concord 第三版本；ARB/l10n、核心能力字段、导航图标与文档冲突已人工合并。
- 共享包与 Standard `flutter analyze --no-pub --no-fatal-infos`：0 error/warning；17 个特性测试套件合并运行 135 项全部通过；`python tooling/workspace.py check` 通过（checkedFiles 5118，layout valid）。`codex/lite-meow-v0312-20261215` 的 host-only CI 运行 49442137244 被取消，真实 Android/Kotlin/APK 与设备回归仍待执行；Concord 的静态/构建缺口见上文第三版本条目。

### 两条暂停验收门禁修复

- **Lite 首启 `get-profile-threw-other`**：根因是首启关联的 Smart-Config 脚本经共享 `handleEvaluate` → `rust_api.evaluateScript` 失败后被包装为未分类 `MessageException`，使 `setup.dart` 在 `meow-source-return` 与 `makeRealProfileTask` 之间抛错退出。独立分支 `codex/lite-script-native-20261215`（提交 `b0899952`）增加 `dev.aerove.lite/script` 原生通道，直接复用已打包的 `NativeScriptEngine`/`libaerove_meow_core.so` QuickJS 引擎并覆盖 Lite 的 `scriptEvaluator`，保留 Standard 默认行为；同时细分 setup trace 的 message/platform/plugin-missing 分类并补 Flutter 测试。真实模拟器首启仍需重新运行。
- **Standard 日志观察器 CI 失败**：根因是 `SnapshotInstrumentation.findLogcat()` 依赖 General 页滚动容器类名硬编码为 `android.widget.ScrollView` 与英文地标，真实设置页容器语义不匹配导致 `logs-ui` 阶段失败。独立分支 `codex/standard-logs-observer-fix-20261215`（提交 `eaf10c2e`）改为按 `enabled && scrollable && bounds 非空 && supports ACTION_SCROLL_FORWARD` 识别并增加有界整页 hierarchy 兜底，保留唯一容器/可见性/Logcat 语义核验；真实 API 33 模拟器复验仍需在 CI 执行。

### Meow v0.31.2 → v0.31.3 + Prerelease-Alpha 审计结论

- **新增能力范围**（按 v0.27.0–v0.31.3 及 alpha 发布说明核对）：
  - v0.27.0：`meow-cli`、链路健康检查、geodata 代理/`geox-url` 别名、加密 DNS 经代理、Hysteria2 Gecko 混淆、`serde-saphyr` YAML 解析、域名规则语义与 TUN/fake-IP 变更。
  - v0.28.0：`v2ray-plugin` 默认开启 mux、Shadowsocks 插件收敛、Android/Linux DIRECT splice、Hysteria2 下载加速、VLESS REALITY 改用 BoringSSL、shadow-tls v3 降低 CPU、HTTP/2 拒绝 server push、非主机名目的地拒绝。
  - v0.29.0：入站僵尸连接回收、流量账本、`dns.direct-nameserver`、AnyTLS TLS 选项、32 位 ARM musl 发布目标、路由日志节点名。
  - v0.30.0：WireGuard 出站/入站、Hysteria2 窗口选项、mimalloc、DNS 经代理与 `dns.nftset`、`support-x25519mlkem768`、`unified-delay`、`nameserver-policy-exclusive`、`RULE-SET` 逻辑规则、`tun.stack: system`、TUN QUIC 嗅探、AnyTLS `dialer-proxy`、未知配置键告警。
  - v0.31.0：`--pin-routing-mark`、`system`/`system://` DNS 上游、`strict` 默认严格准入（破坏性变更）、DoH HTTP/2、AnyTLS 去 SYNACK 等待、Hysteria2 UDP 负载修复、WireGuard 恢复等。
  - v0.31.1/0.31.2：`/connections` `sniffHost`、TLS/HTTP 重叠端口嗅探、AnyTLS 空闲会话回收与降噪日志、代理提供者刷新 `updatedAt`、`url-test` 容差、HTTP 健康检查错误、DNS policy 优先 fallback、Linux UDP 回包源地址、`route-exclude-address`、SOCKS5/HTTP 两跳数据面加速、依赖去重。
  - Prerelease-Alpha（`e82adf4`）：lwIP UDP 压力下等待完整回包、TUN 停止时回收 TCP 状态、保留磁盘配置外带编辑 3 项修复；非稳定发布，不直接作为产品固定源。
- **本轮已实施**：独立分支 `codex/lite-meow-v0312-20261215` 已把固定核心升级为 `v0.31.3` / `2bfa4e992b7a2d1910da3f0cb4eb62a63e19fb0a`（归档 SHA256 `611a821da46b824d9f866cf744d1c07728392cb6b74ae08551c8609da42c4052`）；`source.json`、`source-metadata/full-runtime.json`、`patches/full-runtime.patch`（140 个文件、1333 个适配文件）、`build-policy.json`、`Cargo.lock`、`core-tests.lock`、`build_policy.py` 与 `verify_apk.py` 证明常量、Kotlin 源身份检查均已同步并重新通过 `prepare.py` 校验。三方合并逐块重放了 all Anytls owned-shutdown、scoped_join 任务所有权、本地 provider 原子写入、ECH/离线校验、Tunnel observations、代理诊断与 API routes、listener UDP 规则归因等 AEROVE 覆盖层语义，同时吸收 v0.27–v0.31 的 AnyTLS 空闲回收、Hysteria2、Direct splice、DNS/DoH/DoQ、Geodata 别名、provider 刷新、sniffer/route-exclude 等上游改动。宿主代码已适配 `with_mtu_and_buffers`、listener route override/routing_mark、`update_routing` sub_rules、`ResolverSlot`/`ResolverGen`、`fetch_capped` direct_fallback 策略、selection/dns cell/tcp-idle/find-process-mode 注入。
- **验证与剩余门禁**：本地上游 crate 单元回归通过（config 873、proxy 1129、tunnel 312、rules 302、api 54、anytls 239 等）；`test_build.py`、`test_core_tests.py` 与工具链 Python 测试通过。Lite host-only Linux CI 与真实 Android APK/首启/取消/重连仍以实际运行结果为准；WireGuard/MASQUE/插件新特性能力表与 Kotlin 兼容验证、Prerelease-Alpha 3 项修复未在本次稳定升级中宣称完成。

## 2026-12-02 核对（历史）

- [FlClash 正式版 v0.9.5](https://github.com/concord-net/FlClash/releases/tag/v0.9.5) 固定为 [deba70d8](https://github.com/concord-net/FlClash/commit/deba70d80d2af509171f9c6465de9d14719f0399)。截图里的 [v0.9.5-pre.2+2 标签](https://github.com/concord-net/FlClash/tree/v0.9.5-pre.2%2B2) 固定为 `d7e0cb5c`。正式版作为这批功能的核对基准。
- Standard 当前固定 Mihomo v1.19.33。已核对 [v1.19.34](https://github.com/MetaCubeX/mihomo/releases/tag/v1.19.34) 的发布标识及 `0455d0d2` 对应提交，升级候选待验证兼容补丁。
- Lite 当前固定 Meow v0.26.1。已核对 [v0.30.0](https://github.com/meow-rs/meow-rs/releases/tag/v0.30.0) 的发布标识及 `8e4e9484` 对应提交。首启门禁优先使用现有锁定核心。
- AEROVE 基线为 `a54b843c`。草稿 [PR #6](https://github.com/IvanSolis1989/Aerove/pull/6) 在 `dbcbbd0d`，涉及访问控制和页面滚动，继续按原草稿审查。

### 历史承接

- 已复核此前的双版本恢复记录。已有错误保真设计继续保留，原生错误细节通过受控字段传递。
- [Native43](https://github.com/IvanSolis1989/Aerove/actions/runs/42349821128) 的 `74059ec4` 主机与核心检查通过。[Fresh45](https://github.com/IvanSolis1989/Aerove/actions/runs/42355187912) 的 `a1cb6fd9` 恢复生产输入导出失败，Android 被跳过。
- 旧订阅事务候选仍有 13 个未提交文件。将源身份、raw 快照和 SQL 元数据的原子提交作为后续恢复模块的约束，逐块核对旧改动和当前源码。
- 本轮继续以 Flutter 实施共享客户端。平台能力、包体与性能的收益分别按实际候选测量。

### 功能方向

| 功能 | 方向 | 当前决定 |
| --- | --- | --- |
| 日志页筛选 | 共用，已移植共享工作树 | 适配 FlClash v0.9.5 的筛选入口，沿用当前列表和搜索；Standard/Lite 共用同一实现 |
| 日志页设置核心等级 | Standard 优先 | 观察现有设置入口。Lite 的运行时应用和读回需要单独接线 |
| 默认代理绕过范围 | 共用 | 采用候选。先比对两版默认值与保存过的自定义配置，再验证 172.16.0.0/12 边界 |
| 请求时间线与 DNS 查询 | Standard 优先 | 观察。逐项核对 Mihomo 和 Meow 的事件、规则命中和失败字段 |
| Meow 首启与配置恢复 | Lite 优先 | 修复门禁。验证有效能力、可用配置和连接恢复后再选择核心升级批次 |
| 新版整套导航和布局 | 不采纳 | 保留 AEROVE 的共享 Flutter UI。单独评估可复用的交互与性能改进 |

## 独立候选（历史）

**Standard 日志页筛选**以 0.13.0+2026102201 为基线，发行版本在候选验收后冻结。采用 [FlClash 0db670d4](https://github.com/concord-net/FlClash/commit/0db670d42205d774b95fa4f0e2f438301f05d330) 的入口布局，沿用本项目的选择器、列表和空状态。测试覆盖选择、清除、与搜索组合及设置读回。Windows 主机用原基线执行既有 6 项通过。新增用例在基线失败 3 项，应用候选后 9 项全部通过。含搜索、工具栏和选择浮层的相关回归通过 48 项，Standard 与共享包静态分析均通过。Android 整包、性能和真实设备实测待候选阶段。需要回退时，撤回独立候选提交。

**Lite 首启门禁**以独立验收分支的 0.2.0-beta.8+40 候选推进。`17874744` 的诊断使用 API 35 x86_64 模拟器执行 ARM64 APK，复验推进到配置导入及选中后的 Rule 模式阶段，ADB 随后非零退出。代理组、分流、连接、停止、重连和进程重启待设备结果。历史订阅事务与 schema22 迁移证据按各自的源码和执行范围继续核对。

设备、语言切换、折叠屏、性能与 APK 体积在候选构建后分别登记。主机、模拟器和真机各列实际环境及测量口径。
