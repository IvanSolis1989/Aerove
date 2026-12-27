# Aerove 独立维护与来源参考

文档 → 开发 → 开源来源与鸣谢

Aerove 独立管理产品需求、版本和发布。FlClash 是保留版权与历史记录的来源项目，也可以作为功能参考；其新标签、分支推进或版本号不会自动改写本产品，也不再阻止本产品发版。

## 本页导航

- [开源来源与鸣谢](#开源来源与鸣谢)：来源条目、许可证和登记范围。
- [多个来源，独立交付](#多个来源独立交付) 与 [选择性参考](#选择性参考)：历史来源与整合边界。
- [产品版本和血缘证据分离](#产品版本和血缘证据分离)：版本、构建及发版约束。

## 开源来源与鸣谢

本项目在功能开发前先检索可复用的 GitHub 实现；实际采用的依赖、复制适配代码、只读参照和仅评估未采用的候选分别记录。固定 commit 的来源以 commit 为准；只有 tag/版本和锁文件校验值时，明确记录现有证据，不推测完整 commit。该表覆盖已登记的实际来源，不是完整传递依赖许可证清单，也不代表所有历史调研均已穷尽。

以下按仓库归并重复来源，保留每项固定版本、用途、采用方式和许可证证据。清单包括实际采用和只读参照；候选计划不会表述为已执行实现。

### 来源条目

#### [JetBrains/kotlin](https://github.com/JetBrains/kotlin)

**固定版本 / revision：** Flutter Gradle 编译路径请求的 `kotlin-compiler-embeddable:2.3.21`，官方 release asset `598615460`。

**用途与采用方式：** CI 通过官方资产 API 或 Maven Central 有界预取同一 JAR，按固定 SHA-256 及 Maven SHA-1 双校验后保留缓存，并强校验原官方 POM，建立本任务 Gradle 用户目录内的本地 Maven 仓库。通过 `exclusiveContent` 仅绑定该模块的该版本，阻止其远端 HEAD 再次命中 504；保留原 POM 传递依赖，其他坐标仍走原仓库。初始化脚本再次校验两文件，不替换全局镜像、不更改 Kotlin 版本、不跳过编译。

**许可证、署名与证据：** Apache-2.0；[官方发布与资产](https://github.com/JetBrains/kotlin/releases/tag/v2.3.21)、[许可证](https://github.com/JetBrains/kotlin/blob/v2.3.21/license/LICENSE.txt)。未复制上游代码，保留依赖版权与许可。

#### [simolus3/sqlite3.dart](https://github.com/simolus3/sqlite3.dart)

**固定版本 / revision：** 锁定包与官方 release tag `sqlite3-3.7.0`。

**用途与采用方式：** CI 优先通过官方 GitHub API 的固定资产 ID `600688886`、`600688868`、`600688808` 分别预取 Linux x64、Android x64、Android arm64 SQLite 动态库，官方 release 下载地址作为传输失败备用；两条路径都有界重试，避开 GitHub 504 错误响应；沿用包内原 SHA-256，原子写入该版本的内容寻址 hook 缓存，原 hook 使用前再次校验。不替换系统 SQLite、不修改依赖锁、不跳过原生资源构建或完整性校验。升级依赖时须重验缓存契约。

**许可证、署名与证据：** MIT，保留现有依赖许可；[官方 hook 与哈希](https://github.com/simolus3/sqlite3.dart/tree/sqlite3-3.7.0/sqlite3/lib/src/hook)、[官方资产](https://github.com/simolus3/sqlite3.dart/releases/tag/sqlite3-3.7.0)。未复制上游代码，仅读取并核对版本、官方资产哈希与缓存路径约定。

#### [notofonts/noto-cjk](https://github.com/notofonts/noto-cjk)

**固定版本 / revision：** `f8d157532fbfaeda587e826d4cd5b21a49186f7c`

**用途与采用方式：** README 十二图的离线 Flutter 渲染使用 `Sans/OTF/SimplifiedChinese/NotoSansCJKsc-Regular.otf`，CI 按固定地址下载并校验 SHA-256；不安装系统字体，不加入 App 依赖或安装包。字体 Git blob 为 `dc15562470b4f842321894787a0d066879ccff8b`，16,437,364 字节；SHA-256 由 `tooling/readme_preview_inputs.json` 固定。

**许可证、署名与证据：** SIL Open Font License 1.1；[固定字体](https://github.com/notofonts/noto-cjk/blob/f8d157532fbfaeda587e826d4cd5b21a49186f7c/Sans/OTF/SimplifiedChinese/NotoSansCJKsc-Regular.otf)、[原许可证](https://github.com/notofonts/noto-cjk/blob/f8d157532fbfaeda587e826d4cd5b21a49186f7c/Sans/LICENSE)，许可证 Git blob `d952d62c065f3f35fb83a173496e90b21525aef3`；原字体与许可证保持原样，公开图片保留渲染来源记录。

#### [cfug/dio](https://github.com/cfug/dio)

**固定版本 / revision：** 现有锁定依赖 `5.11.1`，官方 tag `dio_v5.11.1`；不推测未记录的提交 SHA。

**用途与采用方式：** 共享订阅更新取消复用 `CancelToken` 与 `IOHttpClientAdapter`，只读参照官方取消、请求中止和响应流释放路径。调用方取消 Future 的完成不等于底层请求已经结束；本项目在现有下载入口持有该请求专用 adapter，并等待 fetch 与响应流清理。未复制上游实现、未新增依赖；发布信息等普通请求继续复用原路径。订阅和脚本下载同时复用固定版本 IO adapter 的响应流，在聚合字节前检查声明长度与实际流量预算；只读核对 `transformers/fused_transformer.dart` 的 `ResponseType.bytes` / `plain` 聚合行为。

**许可证、署名与证据：** MIT，保留现有依赖许可与版权；[固定取消实现](https://github.com/cfug/dio/blob/dio_v5.11.1/dio/lib/src/cancel_token.dart)、[固定 IO adapter](https://github.com/cfug/dio/blob/dio_v5.11.1/dio/lib/src/adapters/io_adapter.dart)、[固定请求分发](https://github.com/cfug/dio/blob/dio_v5.11.1/dio/lib/src/dio_mixin.dart)、[原许可证](https://github.com/cfug/dio/blob/dio_v5.11.1/dio/LICENSE)。本项目 socket、文件及 SQL 取消验证不代替 Android 实际验收。

#### [chen08209/FlClash](https://github.com/chen08209/FlClash)

**固定版本 / revision：** 历史整合 `v0.9.2-pre.1` / `7220961f7c5e494df831ca196ab53ef08a17e926`；2026-10-25 按用户授权选择性整合 `v0.9.2` / `7fd417fb9a9a277c6a9339a8ac87f907df7c25f7`（以第二父提交保留血缘，合并树不整套采用）；只读参照 `8d4f9744948751f1273fe871e1d05276fac09b0e`

2026-11-15 依据用户指定的 `v0.9.4-rs.1+3` / `5b6a6d38d4fb4449bfa3cf0ca03315baf1b58021` 核对新版，选择性移植其历史提交 [`63aaf6d8cfc501f57b0da53603a35a7f85a990ec`](https://github.com/chen08209/FlClash/commit/63aaf6d8cfc501f57b0da53603a35a7f85a990ec) 的访问控制修复：保存保留隐藏选择、智能选择失败不改列表、仅重选可见应用、计数不随搜索过滤、缓存应用列表仍提示权限。适配共享 `packages/aerove_client` 的现有导航与玻璃样式，Standard 与 Lite 共用同一实现；未整套覆盖上游页面，未替换 Mihomo 或 meow-rs，未移植剪贴板解析部分。检索词为 `FlClash access hidden selection`，实际依据为固定提交差异及相邻测试。保留 GPL-3.0 许可与历史版权。同时选择性移植 [`e750293088633b33a536d4eb20b43ee238ae45ca`](https://github.com/chen08209/FlClash/commit/e750293088633b33a536d4eb20b43ee238ae45ca) 的配置页首帧选中项定位，保留本项目页面与滚动所有权，并移植对应回归测试。另适配 [`1a0ab61df1936a691c57f09fcbf806353e3ee7e2`](https://github.com/chen08209/FlClash/commit/1a0ab61df1936a691c57f09fcbf806353e3ee7e2) 的首页与工具页独立滚动控制器，保留 AEROVE 自有仪表盘融合布局及工具页设置顺序。固定候选 `55546a87f97a540948168ff92fb479429810da3a` 的 [CI 验证](https://github.com/IvanSolis1989/Aerove/actions/runs/43775110668) 已完成共享包与宿主分析及 4 个测试文件的 74 项回归测试；必要 provider hash 从实际生成产物回填。验证范围仅上述三项客户端移植，不构成全量特性同步、APK 或真机验收。

**用途与采用方式：** 标准版历史源码选择性整合；另只读核对 `lib/common/request.dart` 的 `latestRelease` / `checkForUpdate` 现有检查路径，未复制新算法或新增依赖。v0.9.2 实际采用：路由命中复核（`8176ccef`，仅核心与数据层）、规则集原地重载与新配置排序插入（`eaaf3e3b`）、全局规则变化后重新应用与规则页闭包（`5d6552dc`）、拖动返回门槛与焦点恢复（`0d98a9da`，保留 `pageResult`）、编辑器与动画释放修复（`7035edda`、`ae902edd`）。未采用：iOS 27 视觉、仪表盘简化、通用覆写可选化、测试地址强制应用、自适应防抖、编辑页保存语义、添加配置菜单、玻璃截取改动、上游图标、文案增删与版本号

**许可证、署名与证据：** 保留历史版权与对应文件许可；`apps/aerove/core/mihomo-upstream.json` 中保留的双父与补丁来源记录；[固定源码 `lib/common/request.dart`](https://github.com/chen08209/FlClash/blob/8d4f9744948751f1273fe871e1d05276fac09b0e/lib/common/request.dart)、[GitHub Releases List API 文档](https://docs.github.com/en/rest/releases/releases#list-releases)

局域网启用反馈另核对同固定提交的 [`intranet_ip.dart`](https://github.com/chen08209/FlClash/blob/8d4f9744948751f1273fe871e1d05276fac09b0e/lib/views/dashboard/widgets/intranet_ip.dart)，复用本仓库已保留的地址与混合端口格式、剪贴板及通知入口；本次仅增加显式开启的提交回执与消费接线，不引入新的复制或网络依赖。

Lite 初始化前状态同步另只读核对同一 `8d4f9744948751f1273fe871e1d05276fac09b0e` 的 [`ServicePlugin.syncState`](https://github.com/chen08209/FlClash/blob/8d4f9744948751f1273fe871e1d05276fac09b0e/android/app/src/main/kotlin/com/follow/clash/plugins/ServicePlugin.kt) 与 [`ServiceState`](https://github.com/chen08209/FlClash/blob/8d4f9744948751f1273fe871e1d05276fac09b0e/android/app/src/main/kotlin/com/follow/clash/ServiceState.kt)。复用本项目标准版已保留的离线同步合同，在 Lite 原 owner 与严格解码器中适配；未复制上游整段实现或引入依赖，保留既有版权和许可。

代理组读取失败与导航修复检索 `updateGroups`，只读核对 FlClash `be84736605527034689c95bf27828ff27d912c5e` 的 [`providers/actions/proxies.dart`](https://github.com/chen08209/FlClash/blob/be84736605527034689c95bf27828ff27d912c5e/lib/providers/actions/proxies.dart)。该实现同样将读取错误转为空列表，没有可直接复用的修复；本项目在已有共享状态与重试入口区分失败、成功空结果和过期请求，未复制新上游代码或引入依赖。

2026-12-15 核对官方最新稳定版 `v0.9.5` / `deba70d80d2af509171f9c6465de9d14719f0399` 与预览版 `v0.9.6-pre.4` / `8cd5c451af22fc4293e435b0b262262211f93486`（官方仓库现为 [concord-net/FlClash](https://github.com/concord-net/FlClash)），并按单个提交适配预览客户端改动：[`3aa9739e`](https://github.com/concord-net/FlClash/commit/3aa9739efeba8777dcfc268547909ff9abd125f7) 的订阅文件名 `filename*` 非法转义回退与 URL 凭据原样发送、[`2753b313`](https://github.com/concord-net/FlClash/commit/2753b313c3af24626d8a6cfd5d77ff6d8661ceb3) 的设置/密钥/链接字段键盘不纠错不学习、[`0fd5a454`](https://github.com/concord-net/FlClash/commit/0fd5a454067107174fbf95ebf8cbb793b53eb709) 的 AppGlyphs 新图标、GlyphTone 色调/徽标、`filledPrefixIcons` 列表图标设置、导航页面顺序与工具/关于/主题设置项布局、[`c7b27778`](https://github.com/concord-net/FlClash/commit/c7b27778) 的内存历史采样与图表、[`7e648b0c`](https://github.com/concord-net/FlClash/commit/7e648b0c) 的未保存配置退出确认，以及正式版 `v0.9.5` 的 [`0db670d4`](https://github.com/concord-net/FlClash/commit/0db670d42205d774b95fa4f0e2f438301f05d330) 日志等级筛选。图标与色调由 AEROVE 自有 `material_ui`/自定义 painter 实现，不引入 `prism_ui` 子模块，不替换品牌图标与产品能力；用量页另按 [`58bf395f`](https://github.com/concord-net/FlClash/commit/58bf395f2ee34bb9876c8e5fb2e2ecc8940a8b08) 单独适配，见下段；未合并 Concord 核心、MITM、Tailscale 或其他预览 UI。检索、采用与阻断见[双版本上游采纳表](UPSTREAM_ADOPTION.md)。保留 GPL-3.0 许可证与历史版权。

当前来源状态：PR #7 [`d54e6cded9a87db4ce51ebac3682c8c9a69f8808`](https://github.com/IvanSolis1989/Aerove/commit/d54e6cded9a87db4ce51ebac3682c8c9a69f8808) 已将 FlClash `v0.9.7` / [`d488ab617865816df06690b39a98f5a14c9b7f46`](https://github.com/concord-net/FlClash/commit/d488ab617865816df06690b39a98f5a14c9b7f46) 的客户端变更三方移植到 Concord，并配套独立核心；`v0.9.6-pre.4` 是历史导入基线。`v0.9.7-pre.2` / [`6f229a237c25623a1506c007821f255639ebe1c6`](https://github.com/concord-net/FlClash/commit/6f229a237c25623a1506c007821f255639ebe1c6) 和 `v0.9.6` / [`dc3f620159197a3bfeb99f6d70185266d314de42`](https://github.com/concord-net/FlClash/commit/dc3f620159197a3bfeb99f6d70185266d314de42) 保留为差异参照。d54e6cd 的独立复核覆盖 628 个变更路径；最新现场 CI [52029194798](https://github.com/IvanSolis1989/Aerove/actions/runs/52029194798) 失败在 Flutter tests， [52029215373](https://github.com/IvanSolis1989/Aerove/actions/runs/52029215373) 失败在 APK 私密交付核验步骤。公开摘要未提供可读错误日志，根因未核实；两项均未通过。细节见[三版本上游采纳表](UPSTREAM_ADOPTION.md#当前提交与验收pr-7)。

2026-12-15 按用户指定吸收 FlClash `v0.9.6-pre.4` 提交 [`58bf395f`](https://github.com/concord-net/FlClash/commit/58bf395f2ee34bb9876c8e5fb2e2ecc8940a8b08) 的 Usage 账本与排行页：以固定提交的 [`lib/database/usage.dart`](https://github.com/concord-net/FlClash/blob/58bf395f2ee34bb9876c8e5fb2e2ecc8940a8b08/lib/database/usage.dart)、[`lib/models/usage_period.dart`](https://github.com/concord-net/FlClash/blob/58bf395f2ee34bb9876c8e5fb2e2ecc8940a8b08/lib/models/usage_period.dart) 和 `lib/providers/{usage,actions/usage}.dart`、`lib/views/usage/*.dart` 为行为与数据结构参照，适配为共享 `packages/aerove_client` 的独立 `usage.sqlite` Drift 数据库、日/周/月区间、应用/域名/主机/节点四维排行、详情摘要、中文界面与工具入口。采集复用 AEROVE 现有 Core `request`/`requestTraffic` 事件与 `getConnections` 快照，按连接累计计数差值批量入库；未导入 FlClash Android `UsageCollector`/`UsageSpool` 后台采集链，应用不可见期间不记录，未提供的进程、域名或节点字段保持未知而不伪造。GPL-3.0 许可与历史版权保留；文件级改动、测试与设备缺口见[双版本上游采纳表](UPSTREAM_ADOPTION.md)。

2026-12-15 另按用户要求以 FlClash `v0.9.6-pre.4` / `8cd5c451af22fc4293e435b0b262262211f93486` 完整导入独立第三应用根 `apps/aerove-concord/`（AEROVE Concord）：保留其独立 Flutter 源码树、Concord 与 prism_ui 固定子模块、GPL-3.0 许可证与上游版权声明，与 Standard/Lite 的选择性移植和共享 `packages/aerove_client` 边界分开。身份、导入范围与验证缺口见 [AEROVE Concord 文档](../aerove-concord/README.md)和[上游采纳表](UPSTREAM_ADOPTION.md)。

#### [MetaCubeX/mihomo](https://github.com/MetaCubeX/mihomo)

**固定版本 / revision：** `v1.19.36` / `d3dadabf36a8bc9b957f3b023e2b41d47cc17cd0`

**用途与采用方式：** 标准版 Go 代理核心，来源代码及本项目适配。Lite MRS 读取另只读参照固定 [`component/cidr/ipcidr_set_bin.go`](https://github.com/MetaCubeX/mihomo/blob/3f27ef39f8c96bbfbc8b0b9bb10f5c9ef60149d8/component/cidr/ipcidr_set_bin.go)，核对闭区间端点编码；未复制 Go 实现或新增依赖

累计快照另在同一固定源码的 `tunnel/statistic/manager.go` 上追加可重放适配：只在真实 ResetStatistic 与新累计快照间互斥，保留 Push atomic 热路径；原生进程身份与 reset 周期独立于 Flutter/监听器重绑。来源为上述官方版本与本项目既有分类计数补丁，不宣称四个方向/范围是同一原子时刻。

**许可证、署名与证据：** GPL-3.0；`apps/aerove/core/mihomo-upstream.json`、`apps/aerove/core/Clash.Meta/LICENSE`、该目录源码及其原始版权头

2026-12-15 另核对官方稳定版 `v1.19.35` / `af0c8cd6fe314e01cad8bb6bfbe3df717262a1a0`；集成分支当时固定 `v1.19.34` / `0455d0d28c4526937380505153e65a843d8612e8` 并保留旧补丁链重放。新增官方版本候选 `v1.19.36` / [`d3dadabf36a8bc9b957f3b023e2b41d47cc17cd0`](https://github.com/MetaCubeX/mihomo/commit/d3dadabf36a8bc9b957f3b023e2b41d47cc17cd0)：上游补全 Trojan WebSocket 分享链接 host 参数转换及测试；本轮标准版在该提交上重放四个适配补丁并验证 Go 包，Android 真机验收另行记录。

#### [go4org/netipx](https://github.com/go4org/netipx)

**固定版本 / revision：** `3075585bcbeb7a9f042662e543b03efe900018be`

**用途与采用方式：** Lite MRS 严格读取只读参照 [`netipx.go`](https://github.com/go4org/netipx/blob/3075585bcbeb7a9f042662e543b03efe900018be/netipx.go) 的 `IPRangeFrom`、`IsValid` 和 `AppendPrefixes`，确认倒置范围没有合法哨兵语义；未复制实现或新增产品依赖。原有字节入口兼容行为与新增严格 Read 入口分别验证

**许可证、署名与证据：** BSD-3-Clause，保留 `Copyright (c) 2020 The Inet.af AUTHORS`；[固定 LICENSE](https://github.com/go4org/netipx/blob/3075585bcbeb7a9f042662e543b03efe900018be/LICENSE)。实际参考源码及许可证已随 Core03 来源证据保存，不据此宣称 Native 大规则或 Android 验收通过

#### [MetaCubeX/http](https://github.com/MetaCubeX/http)

**固定版本 / revision：** `v0.1.8` / `3ffb994bb87614dd9f1fc40e036613b04b4a8ffd`

**用途与采用方式：** 标准版现有Go依赖；只读调查HTTP请求取消与拨号/连接清理链，未采用新的transport桥，不能据源码审查声称问题已修复

**许可证、署名与证据：** BSD-3-Clause；`apps/aerove/core/Clash.Meta/go.mod`、[固定源码](https://github.com/MetaCubeX/http/tree/3ffb994bb87614dd9f1fc40e036613b04b4a8ffd)、[LICENSE](https://github.com/MetaCubeX/http/blob/3ffb994bb87614dd9f1fc40e036613b04b4a8ffd/LICENSE)

#### [MetaCubeX/tls](https://github.com/MetaCubeX/tls)

**固定版本 / revision：** `v0.1.9`（由现有Go模块锁定）

**用途与采用方式：** 标准版现有Go依赖；只读调查TLS握手取消和底层连接关闭路径，未引入新的TLS桥或更改现有请求行为

**许可证、署名与证据：** BSD-3-Clause；`apps/aerove/core/Clash.Meta/go.mod`、[v0.1.9 LICENSE](https://github.com/MetaCubeX/tls/blob/v0.1.9/LICENSE)

#### [ibigbug/clash-rs](https://github.com/ibigbug/clash-rs)

**固定版本 / revision：** `v0.10.10` / `36eec77463d1243ede287bf6b7197e38237948d5`

**用途与采用方式：** Lite 历史 Rust 核心检查点复制适配（用户已选 Meow，原源码和许可保留）；socket保护、移动端嵌入、日志路由、生命周期、provider校验等适配；Lite 路由/provider 本轮复用的 `http_probe.rs`、`service_check.rs`、`service_rules.rs` 与 `outbound.rs` 属 Aerove 既有探测算法针对 Meow 的适配，不复用 legacy `clash_lib` 运行时。

**许可证、署名与证据：** 上游固定源码含 Apache-2.0 LICENSE；启用 `tuic` 时按固定源码 NOTICE 为 GPL-3.0；Aerove 整仓 GPL 许可保持不变；`apps/aerove-lite/native/NOTICE.md`、`native/licenses/clash-rs-NOTICE.md`、`native/upstream.patch`、`native/dependency-protect/manifest.json`；保留上游版权与NOTICE

#### [Watfaq-legacy/clash-rs](https://github.com/Watfaq-legacy/clash-rs)

**固定版本 / revision：** 固定源码提交 `36eec77463d1243ede287bf6b7197e38237948d5`（与上行核心提交相同；独立 fork 仓库）

**用途与采用方式：** Native Direct/WS 源码只读参照；未采用为第二代理核心

**许可证、署名与证据：** 固定源码 LICENSE 为 Apache-2.0；[固定提交 LICENSE](https://github.com/Watfaq-legacy/clash-rs/blob/36eec77463d1243ede287bf6b7197e38237948d5/LICENSE)；GitHub 仓库身份及 fork parent 由仓库元数据核实

#### [material-components/material-components-android](https://github.com/material-components/material-components-android)

**固定版本 / revision：** `1.13.0` / `84c0e6d6d493fcf176d2099683245b78afbeb78d`

**用途与采用方式：** Lite Material Color Utilities：20个Java类复制，包名迁移并按来源记录移除源码级Error Prone注解

**许可证、署名与证据：** Apache-2.0；`apps/aerove-lite/third_party/material-color-utilities/LICENSE`、`SOURCES.json`

#### [dlclark/regexp2](https://github.com/dlclark/regexp2)

**固定版本 / revision：** 生产依赖 `v1.12.0`（`apps/aerove-lite/regexp2/dependencies.json`）；时钟退出检索另核固定提交 `936b3813c162928c10e57cb04c9e3e7620bb7daf`

**用途与采用方式：** Lite regexp2 Go辅助代码纳入/适配；后者仅作退出逻辑参考，未直接采用其代码。上游仍以 sleep 等待退出，本项目增加按代唤醒与 join 及保留原门槛的回归，不宣称为上游修复

**许可证、署名与证据：** MIT；`apps/aerove-lite/regexp2/licenses/github.com_dlclark_regexp2/LICENSE`；本项目改动与检索记录见 `regexp2/patches/fastclock.go.patch`、`clock-stop-source.json`

#### [androidx/androidx](https://github.com/androidx/androidx)

**固定版本 / revision：** `851a99e20723278101bfa110cc209021ba676748`

**用途与采用方式：** Lite资源库 Compose 状态订阅只读参考 `StateFlow.collectAsStateWithLifecycle` 默认 STARTED 和 `repeatOnLifecycle` 行为；仪表盘状态卡另参考 `AlignmentLine` 的父级继承与子项位置偏移，在同次测量中判断紧凑指标与真实前景是否碰撞。复用既有 Compose / lifecycle-runtime-compose 依赖，未复制实现、未新增依赖；实际 Android 布局仍须验收

Lite DashboardStreams / RequestsScreen 的生命周期采样另只读参考同提交 [`FlowExt.kt`](https://github.com/androidx/androidx/blob/851a99e20723278101bfa110cc209021ba676748/lifecycle/lifecycle-runtime-compose/src/commonMain/kotlin/androidx/lifecycle/compose/FlowExt.kt) 与 [`ProduceState.kt`](https://github.com/androidx/androidx/blob/851a99e20723278101bfa110cc209021ba676748/compose/runtime/runtime/src/commonMain/kotlin/androidx/compose/runtime/ProduceState.kt) 的记忆状态和 keyed effect 组合，并核对 [`ComposableStateFlowValueDetector.kt`](https://github.com/androidx/androidx/blob/851a99e20723278101bfa110cc209021ba676748/compose/runtime/runtime-lint/src/main/java/androidx/compose/runtime/lint/ComposableStateFlowValueDetector.kt) 的 StateFlow 检测边界；仅调用既有 Compose / lifecycle API，无新增依赖或源码复制。实际发布依赖仍为 Compose 1.12.0 / lifecycle-runtime-compose 2.10.0；上述 Git 提交是只读参考身份，不代表发布依赖版本。窗口、页面及前后台需求门禁沿用项目既有所有者。

同一固定提交另只读核对 `GraphicsLayer.kt`、`LayoutNodeDrawScope.kt` 与 `AndroidRenderEffect.android.kt` 的离屏记录、`DstIn` 隔离及 RenderEffect 输入桥接，用于 Lite 极光前景蒙版修正；未复制上游实现或增加依赖。

网络控制与启停图标另只读参照同提交 [`Box.kt`](https://github.com/androidx/androidx/blob/851a99e20723278101bfa110cc209021ba676748/compose/foundation/foundation-layout/src/commonMain/kotlin/androidx/compose/foundation/layout/Box.kt) 默认不传播最小约束的测量行为，局部复用既有居中布局 API；未复制实现或新增依赖。参考 Git 身份与实际 Compose 发布依赖分别保留。

紧凑速度指标的单行行高另核对原 #94 APK 实际使用的 **Compose ui-text 1.12.0** 与[同版发布源码](https://dl.google.com/dl/android/maven2/androidx/compose/ui/ui-text-android/1.12.0/ui-text-android-1.12.0-sources.jar)：源码包 SHA256 `f40f267cc1bbf7315e37916d6baf818dd7791b42db6dc238303a8b48471aa292`，`LineHeightStyleSpan.android.kt` SHA256 `7b2860fed655511174fcbedf2e9cca5d88f405384e48dd360561226bb62b74be`。只读参考单行 `Trim.Both` 与指定 leading 的处理，局部使用既有 `LineHeightStyle`、`PlatformTextStyle` API；未复制实现或新增依赖。上述 Git 参考提交不是该发布版本身份；实际字形和布局仍须 Android 验收。

Lite 当前源码将 AndroidX Compose UI 固定到稳定版 `1.12.1` 作为 RectList 回归候选。官方 Google Maven 的 [`ui-android-1.12.1-sources.jar`](https://dl.google.com/dl/android/maven2/androidx/compose/ui/ui-android/1.12.1/ui-android-1.12.1-sources.jar)（1,026,746 B，SHA256 `8ddde80690da97cd840c6f8f59c608701f9e42c245f12f0eabc1434db57e0273`）、[AAR](https://dl.google.com/dl/android/maven2/androidx/compose/ui/ui-android/1.12.1/ui-android-1.12.1.aar)（4,048,262 B，SHA256 `3f1ae17e237d9dc0a2a0f42cb04b85b8de6e12f67adc5f5c12173fe31e501cb2`）、[`ui-android` module](https://dl.google.com/dl/android/maven2/androidx/compose/ui/ui-android/1.12.1/ui-android-1.12.1.module)（SHA256 `6429157dac41f36f6562878c54094b4f565f32b16dea36b2d901517d3695f994`）、[POM](https://dl.google.com/dl/android/maven2/androidx/compose/ui/ui-android/1.12.1/ui-android-1.12.1.pom)（SHA256 `8cb01b7d4c70e2492012d1d212ea6d7701485dc79c199edcb560eafa4375dde7`）与 [`ui` common module metadata](https://dl.google.com/dl/android/maven2/androidx/compose/ui/ui/1.12.1/ui-1.12.1.module)（SHA256 `522b7fe3ad5c6f5e60319ac66c67fdff2dc47a0c78317f0efa3f87b105c8dc35`）均按官方校验值核验；源码含 [`c3a39444000b75d511a5b8a17f55ffe6bf92f125`](https://github.com/androidx/androidx/commit/c3a39444000b75d511a5b8a17f55ffe6bf92f125) 的 RectList 放置标志修正。另只读比较 [`fd550bed793b66378c83091532e29c18fdef44cc`](https://github.com/androidx/androidx/commit/fd550bed793b66378c83091532e29c18fdef44cc) 的递归 alignment 标志传播；该修补不在 1.12.1 固定源码中，也未回补或采用。固定 `851a99e20723278101bfa110cc209021ba676748` 仍是既有只读 Git 身份，不代表发布版本。1.12.1 是当前源码候选 pin，不等于已验证解析结果：`releaseRuntimeClasspath` 与 `releaseAndroidTestRuntimeClasspath` 的真实 Gradle 依赖图及 Android 重测仍未通过，本项目 RectList 问题不能据此称已修复。

另有受控 client 预检候选固定官方 AndroidX Compose UI `1.13.0-beta01` 与 Android SDK metadata `platforms;android-37.1`。官方发布的 [`ui-android` sources.jar](https://dl.google.com/dl/android/maven2/androidx/compose/ui/ui-android/1.13.0-beta01/ui-android-1.13.0-beta01-sources.jar)（1,060,587 B，SHA256 `dc792b09830252c0c9f285933172ed63a1e7c67c4ec7e1588a962e04c525241e`）与 [AAR](https://dl.google.com/dl/android/maven2/androidx/compose/ui/ui-android/1.13.0-beta01/ui-android-1.13.0-beta01.aar)（4,152,481 B，SHA256 `65e12f1406d3f9196716509c5a892e6c05f7b82a640a16ebb8db218a2fc05bb5`），以及对应 ui/ui-android 的 POM 与 module metadata，均已匹配 Google Maven 官方 `.sha512`；`LayoutNodeAlignmentLines.recalculate` 源码实现含递归 alignment-placement 标志传播。固定 [`fd550bed793b66378c83091532e29c18fdef44cc`](https://github.com/androidx/androidx/commit/fd550bed793b66378c83091532e29c18fdef44cc) 是修正来源身份，不是 `1.13.0-beta01` 发布版本的完整源码 revision；已发布的 beta01 源码/AAR 是独立固定身份。官方 SDK repository metadata 记录 stable `platforms;android-37.1` revision 1（platform ZIP 67,500,655 B，SHA-1 `62aeba1ec09c2b1fdf888e79549daf678fa0d75f`）；只核对 metadata，未下载或安装 SDK 平台。此项仅供受控 client 预检候选作来源与工具目标参考；不声明与现有 API/混合依赖组合兼容，不表示 Lite 原 `ProductionFeatureFlow` 或 Android/App 验收已通过。未复制上游代码；沿用 AndroidX Apache-2.0 许可与版权。

本轮 Dock 的 Box / Size / wrap-content 与 FlowLayout overflow 行为另依据实际使用的 Compose 1.12.0 官方发布 sources 核对：[ui-android sources](https://dl.google.com/dl/android/maven2/androidx/compose/ui/ui-android/1.12.0/ui-android-1.12.0-sources.jar) SHA256 `f54c3721df3a0b066cc3c010db0e8d5ba4d57894fe7c4c9bbf71505d982e31be`；[foundation-layout-android sources](https://dl.google.com/dl/android/maven2/androidx/compose/foundation/foundation-layout-android/1.12.0/foundation-layout-android-1.12.0-sources.jar) SHA256 `479c11250bf673510788d95e40b971134cdba19599f9d5775d8f14780cfe1b44`。两个 ZIP 成员 CRC 均通过；`Box.kt` SHA256 `b82a52e046622231f4dd5d2c0de41681410649397fc5ec3309cb69eeca022297`、`Size.kt`（含 `WrapContentNode`）SHA256 `a49e02712a0ed36c452caa62e2dddccc57b5618c59aafe3f2fdf6cf1924d94e8`、`FlowLayoutOverflow.kt` SHA256 `1885683935861ed6d58ee268cff65e08983854e4b0ae3cb76fb1b17f39008bfe`。这是对应实际发布依赖的源码身份；不把 Git main 当成 1.12.0 发布身份。只读核对源码与实际 Compose 节点证据，不复制实现、未新增该项依赖。

Lite143 网络胶囊布局诊断另只读核对实际解析的 Google Maven 发行源码：`androidx.compose.foundation:foundation-android:1.12.0`、`androidx.compose.ui:ui-text-android:1.13.0-beta01` 和 `androidx.compose.material3:material3-android:1.4.0`；各 sources JAR 按官方 SHA512 校验。只读参考文本布局缓存与溢出定义作 API 诊断，未复制源码或升级依赖。上述 Git 参考提交不是这些发行包的身份。

Lite 仪表盘组织单行适配另只读参考同固定提交的 `TextAutoSize.kt` 与 `MultiParagraphLayoutCache.kt`：复用既有 Compose `BasicText`、`TextAutoSize.StepBased`、`TextOverflow.Ellipsis` API，范围为 15sp 至 11sp、步长 0.5sp，保留 20sp 行高及字体、透色角色。省略号避碰另只读参考同提交的 `TextLayoutResult.kt`、`AndroidParagraph.android.kt` 和 `TextLayout.android.kt`，使用公开行边界、段落方向、拟合后文字样式和段落绘制 API，纳入合成尾省略号的实际墨迹边界；测试以独立原生段落栅格检查省略号。未复制源码或新增依赖；参考源码为 Apache-2.0。

出口 IP 适配另复用既有 `TextMeasurer`、`Layout` 与 graphics layer，按标准版已采用的 11 逻辑字号底线连续缩放；确实不足时仅在点或冒号后断行，保留完整原地址语义。组织墨迹 oracle 与省略段落保护核对上述实际 `ui-text-android:1.13.0-beta01` 的 `TextLayoutInput.defaultLocaleList`、`MultiParagraph.paint`；官方 sources JAR SHA256 为 `2fb4e4bc1be2d87e4e3fdbf2566e17a82ba47c80c01b46a089a0fa8795d8bea2`，已匹配官方 SHA512 并检查成员 CRC。仅调用既有 API，不复制实现或新增依赖；真实布局、栅格成本及 Android 验收分别核实。

极光减少动态效果另只读核对同固定提交的 `Composables.kt` keyed `remember` 与 `Effects.kt` keyed `LaunchedEffect`：仅在减少动态设置改变时隔离已有时钟状态，复用原 ticker、节拍与前后台门。未复制实现、增加依赖或新增周期源；固定参考提交不冒充实际发布依赖版本。

**许可证、署名与证据：** Apache-2.0；保留 Android Open Source Project 署名；[固定 `FlowExt.kt`](https://github.com/androidx/androidx/blob/851a99e20723278101bfa110cc209021ba676748/lifecycle/lifecycle-runtime-compose/src/commonMain/kotlin/androidx/lifecycle/compose/FlowExt.kt)、[固定 `AlignmentLine.kt`](https://github.com/androidx/androidx/blob/851a99e20723278101bfa110cc209021ba676748/compose/ui/ui/src/commonMain/kotlin/androidx/compose/ui/layout/AlignmentLine.kt)；本项目入口为 `GlobalResourceLibraryScreen.kt` 和 `OverviewScreen.kt`

Lite 局域网反馈另只读核对固定 AndroidX 提交 `a6dd05ae754a1c807f9212fdba3a92c813d88c8b` 的 [`LifecycleEffect.kt`](https://android.googlesource.com/platform/frameworks/support/+/a6dd05ae754a1c807f9212fdba3a92c813d88c8b/lifecycle/lifecycle-runtime-compose/src/commonMain/kotlin/androidx/lifecycle/compose/LifecycleEffect.kt)，SHA256 `037bcfd89499ba68ff3520f5180b8c2b054486f293b02983dfe20fb619422e15`。复用项目已有 `LifecycleEventObserver`、`DisposableEffect`、Compose 剪贴板及通知能力，仅编写本项目设置回执与页面消费接线，未复制上游实现或新增依赖。保留 AOSP 2023 / Apache-2.0 原版权与许可头；参考源码身份不冒充实际发布依赖版本。

Lite Flutter Android 黑盒 API 候选 QA93 另只读核对 AndroidX 固定 `c86a3f34a76126c6f4d97af6771032faa5e97cec` 的 [`UiObject.java`](https://github.com/androidx/androidx/blob/c86a3f34a76126c6f4d97af6771032faa5e97cec/test/uiautomator/uiautomator/src/main/java/androidx/test/uiautomator/UiObject.java)，blob `451f4931bbf8327967ff29567311bbbe130893e7` / SHA-256 `3fd4ace41b8f1bdd5e3a7d491c980004daa331fcced53fc45ff7bcb38bc09a08`。参考其通过 `Bundle` 参数调用 `AccessibilityNodeInfo.ACTION_SET_TEXT` 的公开动作模式；QA93只使用 Android/AndroidX 公共API，没有复制 `UiObject` 实现或增加 UIAutomator 依赖。固定文件头为 Android Open Source Project 2012 / Apache-2.0；此 API 参考不代表设备执行或视觉验收。

#### [AOSP / owned-start 取消与条件服务停止](https://github.com/aosp-mirror/platform_frameworks_base)

**固定版本 / revision：** Android 13 `android-13.0.0_r1`；tag object `a4cd7977df1c42b7c215acc47a34227fff06a7a2`；`CancellationSignal.java` blob `260f7ade8ab713b68d11d45850c59d15c2107b16`，`Service.java` blob `7635138f6cdded8a4fe7f2bbc9597d23b36d139a`。

**用途 / 采用方式：** Lite 的 owned-start 句柄只读参考一次性取消 latch、取消先到时向后来绑定的接收方传递取消，以及 startId 条件停止的原则。复用项目原 Service intent generation、native admission 与 Coordinator 资源回执；仅补调用方发送前的请求身份及精确取消接线。AOSP 隐藏 Binder transport 不适合公开客户端直接使用，startId 也不能在 Service 接纳前取得；未复制实现或增加运行依赖。

**许可证、署名与证据：** AOSP 2012 / 2006，Apache-2.0；[固定 CancellationSignal 源码](https://github.com/aosp-mirror/platform_frameworks_base/blob/android-13.0.0_r1/core/java/android/os/CancellationSignal.java)、[固定 Service 源码](https://github.com/aosp-mirror/platform_frameworks_base/blob/android-13.0.0_r1/core/java/android/app/Service.java) 保留原许可头；[stopSelfResult 官方 API](https://developer.android.com/reference/android/app/Service#stopSelfResult(int))。归档镜像仅作为固定 API33 来源；源码参考不代表本项目 Kotlin、Android 或实际资源取消验收通过。

#### [AOSP / CTS 跨 UID socket 夹具](https://android.googlesource.com/platform/cts/)

**固定版本 / revision：** `433e5a80509184bd3ae159f05515cc29b3f33bc0`；`VpnTest.java` blob `48f0afb61e687dba5413938fa9d542465d57b30e`，`RemoteSocketFactoryClient.java` blob `80f99b6605b3867e002875cc9e1d3b5ed8ce7d0c`。

**用途 / 采用方式：** Lite 的连接归属设备测试只读参考 CTS 的显式跨包 Service 绑定、独立 UID socket 持有、真实端点读取及解绑清理模式。CTS helper 使用其内部 AIDL / Soong 且只提供 TCP，不能直接作为本项目测试依赖；本项目用公开 Messenger 和 Java socket API 实现最小 TCP / UDP nonce 往返夹具，复用现有 Lite 控制器启动真实 TUN。夹具为 CI 独立测试 APK，不进入产品资产或发布列表；未复制 CTS 实现或增加主 App 依赖。

**许可证、署名与证据：** AOSP 2014 / 2016，Apache-2.0；[固定 VPN 测试源码](https://android.googlesource.com/platform/cts/+/433e5a80509184bd3ae159f05515cc29b3f33bc0/hostsidetests/net/app/src/com/android/cts/net/hostside/VpnTest.java)、[固定跨包客户端源码](https://android.googlesource.com/platform/cts/+/433e5a80509184bd3ae159f05515cc29b3f33bc0/hostsidetests/net/app/src/com/android/cts/net/hostside/RemoteSocketFactoryClient.java) 均保留原许可头。此来源记录不代表本项目夹具已通过 APK 编译或实际 Android 验收。

#### [AOSP / APK 签名工具](https://android.googlesource.com/platform/tools/apksig/)

**固定版本 / revision：** `4db55337435819b56e6e863feef7f1d6e7372826`；源码 blob `33ae6565382f32705ef42c0e6e703ee99d065cca`

**用途 / 采用方式：** 只读参考 `ApkSignerTool.java` 的证书声明输出：编号标签与 API 范围标签；用于标准版原包复验的输出读取兼容。真实密码学验证仍由 Android SDK 的 `apksigner verify` 执行，固定证书、单记录及原包身份校验保持；未引入新运行依赖。

**许可证、署名与证据：** AOSP 2016 / Apache-2.0；[固定工具源码](https://android.googlesource.com/platform/tools/apksig/+/4db55337435819b56e6e863feef7f1d6e7372826/src/apksigner/java/com/android/apksigner/ApkSignerTool.java)；本项目入口为 `apps/aerove/tool/aerove_artifact.py`

#### [AOSP / 发行签名检查](https://android.googlesource.com/platform/build/)

**固定版本 / revision：** `19ef59596a4d6e36030af18b665963f070447682`；源码 blob `d935607e433b07d68f96e617a81abf7b771c361f`

**用途 / 采用方式：** 参考官方 `check_target_files_signatures.py` 同时读取两种 signer 标签的设计，按本项目的固定证书和单记录约束实现严格子集；未复制完整检查程序，不更换签名或降低原包验收条件。

**许可证、署名与证据：** AOSP 2009 / Apache-2.0；[固定发行检查源码](https://android.googlesource.com/platform/build/+/19ef59596a4d6e36030af18b665963f070447682/tools/releasetools/check_target_files_signatures.py)；本项目入口为 `apps/aerove/tool/aerove_artifact.py`

#### [aosp-mirror/platform_external_skia](https://github.com/aosp-mirror/platform_external_skia)

**固定版本 / revision：** `android-13.0.0_r1`，Gitiles tag peeled commit `8b4ab703efb1097702eef9f6a73814221cf08200`；另固定 `SkMaskGamma.cpp` 参照提交 `31dc48138c144f9c868eac242afc3d1bd5451ba0`

**用途与采用方式：** Lite 133 光学诊断只读核对 [`SkScalerContext.cpp`](https://android.googlesource.com/platform/external/skia/+/refs/tags/android-13.0.0_r1/src/core/SkScalerContext.cpp) 的 A8 mask、paint luminance 与 gamma / contrast 相关处理，以及同 tag [`SkMaskGamma.h`](https://android.googlesource.com/platform/external/skia/+/refs/tags/android-13.0.0_r1/src/core/SkMaskGamma.h) 和固定提交 [`SkMaskGamma.cpp`](https://android.googlesource.com/platform/external/skia/+/31dc48138c144f9c868eac242afc3d1bd5451ba0/src/core/SkMaskGamma.cpp) 的 LUT 输入机制，用来界定字形 mask 诊断的可迁移性。仅作源码机制参考；没有复制 Skia 代码或校准曲线，没有改变生产 threshold。该 AOSP tag / commit 不证明 Lite 133 模拟器实际加载的 Skia 二进制或 flags，也不单独确定本轮诊断的唯一根因。

**许可证、署名与证据：** BSD-3-Clause；保留原 Skia 版权与 AOSP [`LICENSE`](https://android.googlesource.com/platform/external/skia/+/refs/tags/android-13.0.0_r1/LICENSE) 条款（LICENSE SHA256 `5f787c1dee3c56547f09ccc2906ab5f5293c4d8dd6c8654e573216c38e908dbd`），并核对空标记 [`MODULE_LICENSE_BSD`](https://android.googlesource.com/platform/external/skia/+/refs/tags/android-13.0.0_r1/MODULE_LICENSE_BSD) 与源文件原版权头。固定源码 SHA256：`SkScalerContext.cpp` `c7ac44a0dd3b4e2f5c9012d598266d0c7d809f73d5a61b978d4667651d1af0b5`，`SkMaskGamma.h` `9f983267c955bf2370261d8daff87c6bb7f48793a214aa8ec055db73e3dccd34`，`SkMaskGamma.cpp` `db025ae9a776fe34cbc9b956159d4347992c96364ce4e5c3fb32c28e7a517e4a`。

#### [google/skia](https://github.com/google/skia)

**固定版本 / revision：** `chrome/m106` / `4100191c5888bfcdf3f48d6ec04e4adef458f34c`

**用途与采用方式：** 只读研究 `SkRuntimeImageFilter.cpp` 和 `SkSpecialImage.cpp` 的 desired-output、输入子集及 shader 采样契约，用于定位 Lite 双高图集跨区读取字形 alpha 的风险。采用同坐标取色与独立字形蒙版；未复制 Skia 实现、未新增依赖。该参考 revision 不作为实际 Android 设备 Skia 版本或已逐层实测裁剪机制的证明。

**许可证、署名与证据：** BSD-3-Clause，保留原 Skia 版权；[固定 RuntimeImageFilter 源码](https://github.com/google/skia/blob/4100191c5888bfcdf3f48d6ec04e4adef458f34c/src/effects/imagefilters/SkRuntimeImageFilter.cpp)、[固定 SpecialImage 源码](https://github.com/google/skia/blob/4100191c5888bfcdf3f48d6ec04e4adef458f34c/src/core/SkSpecialImage.cpp)。修正后的像素结果由本项目实际 Android 验收确认。

#### [MetaCubeX/age](https://github.com/MetaCubeX/age)

**固定版本 / revision：** `v0.0.0-20260603010618-28d156b4ea78`（伪版本后缀仅证明短修订，不补写完整SHA）

**用途与采用方式：** regexp2客户端辅助包中的Age解密bridge；实际调用Go age实现

**许可证、署名与证据：** 以随包许可文本为准；`apps/aerove-lite/regexp2/dependencies.json`、`regexp2/licenses/github.com_metacubex_age/LICENSE`、本轮 `apps/aerove-lite/regexp2/agebridge/`、`regexp2/dependencies.json`

#### [MetaCubeX/hkdf](https://github.com/MetaCubeX/hkdf)

**固定版本 / revision：** `v0.1.0`（依赖清单版本）

**用途与采用方式：** Age加密辅助依赖，作为现成依赖随辅助包使用；未登记为复制其源码

**许可证、署名与证据：** 以 `regexp2/licenses/github.com_metacubex_hkdf/LICENSE` 为准；`regexp2/dependencies.json`

#### [MetaCubeX/hpke](https://github.com/MetaCubeX/hpke)

**固定版本 / revision：** `v0.1.0`（依赖清单版本）

**用途与采用方式：** Age加密辅助依赖，作为现成依赖随辅助包使用

**许可证、署名与证据：** 以 `regexp2/licenses/github.com_metacubex_hpke/LICENSE` 为准；`regexp2/dependencies.json`

#### [MetaCubeX/mlkem](https://github.com/MetaCubeX/mlkem)

**固定版本 / revision：** `v0.1.0`（依赖清单版本）

**用途与采用方式：** Age加密辅助依赖，作为现成依赖随辅助包使用

**许可证、署名与证据：** 以 `regexp2/licenses/github.com_metacubex_mlkem/LICENSE` 为准；`regexp2/dependencies.json`

#### [golang/crypto](https://github.com/golang/crypto)

**固定版本 / revision：** `v0.57.0`（依赖清单版本）

**用途与采用方式：** regexp2/Age辅助包所用Go密码学支持依赖

**许可证、署名与证据：** BSD-3-Clause；`regexp2/licenses/golang.org_x_crypto/LICENSE`、`PATENTS`、`dependencies.json`

#### [golang/sys](https://github.com/golang/sys)

**固定版本 / revision：** `v0.48.0`（依赖清单版本）

**用途与采用方式：** regexp2/Age辅助包所用Go系统接口依赖

**许可证、署名与证据：** BSD-3-Clause；`regexp2/licenses/golang.org_x_sys/LICENSE`、`PATENTS`、`dependencies.json`

#### [Kyant0/AndroidLiquidGlass](https://github.com/Kyant0/AndroidLiquidGlass)

**固定版本 / revision：** `io.github.kyant0:backdrop:2.0.1` / `65ab177e90e5c1d8c62e70cf7755841982da65f6`

**用途与采用方式：** Lite材质/背景呈现所用Backdrop实现，直接依赖

**许可证、署名与证据：** Apache-2.0；`apps/aerove-lite/app/build.gradle.kts`、`docs/research/rendering/backdrop.md`、`app/src/main/assets/optics/NOTICE.md`

#### [Kotlin/kotlinx.coroutines](https://github.com/Kotlin/kotlinx.coroutines)

**固定版本 / revision：** `1.10.2`，release/tag短commit `5f89004`

**用途与采用方式：** 读取 `CoroutineScope.kt`、`Job.kt`、`Builders.common.kt`，复用结构化并发取消语义，并确认 `withContext` 的prompt cancellation可能在IO提交后丢失返回值；导入/文件写入沿用项目既有 `onCommitted` 回执处理；未复制实现代码、未新增依赖

取消诊断核对同版 [`StackTraceRecovery.kt`](https://github.com/Kotlin/kotlinx.coroutines/blob/1.10.2/kotlinx-coroutines-core/jvm/src/internal/StackTraceRecovery.kt)、`ExceptionsConstructor.kt` 与 `JobSupport.kt` 的异常副本、原始 cause 及子协程失败聚合关系。生产使用公开 `ensureActive()` 取得当前 Job 的权威取消原因；启动收尾参考 `unwrapImpl` 的同实际类 cause 与人工恢复栈标记识别规则，将 cleanup suppressed 附到原始失败对象，避免 scope 选回原异常时丢失附加诊断。该小范围适配保留源文件版权与 Apache-2.0 说明，不调用内部恢复 API、不新增依赖。真实 async/await、withContext、普通同类 cause 与外部取消测试保留原对象身份断言；源码复核、JVM 执行及 Android 验收分别记录。

**许可证、署名与证据：** Apache-2.0；`apps/aerove-lite/app/build.gradle.kts`、[CoroutineScope.kt](https://github.com/Kotlin/kotlinx.coroutines/blob/1.10.2/kotlinx-coroutines-core/common/src/CoroutineScope.kt)、[Job.kt](https://github.com/Kotlin/kotlinx.coroutines/blob/1.10.2/kotlinx-coroutines-core/common/src/Job.kt)、[Builders.common.kt](https://github.com/Kotlin/kotlinx.coroutines/blob/1.10.2/kotlinx-coroutines-core/common/src/Builders.common.kt)

#### [BigBadaboom/androidsvg](https://github.com/BigBadaboom/androidsvg)

**固定版本 / revision：** Maven `com.caverock:androidsvg-aar:1.4`；AAR SHA256 `02a5b08a2b35d2d58eb2eaca9d84ac00fb341da725fdbd653ea3ed130437e95a`，无源码commit记录

**用途与采用方式：** Lite代理组图标SVG渲染，直接依赖；AAR源包核验

**许可证、署名与证据：** Apache-2.0；`apps/aerove-lite/app/build.gradle.kts`

#### [stleary/JSON-java](https://github.com/stleary/JSON-java)

**固定版本 / revision：** `20250517`

**用途与采用方式：** Lite现有JSON依赖API只读参考：核对 `JSONObject` 键与类型访问语义，沿用项目现有SDK/解析路径；未复制代码或新增依赖

**许可证、署名与证据：** Public Domain；[固定版本 LICENSE](https://github.com/stleary/JSON-java/blob/20250517/LICENSE)、[JSONObject.java](https://github.com/stleary/JSON-java/blob/20250517/src/main/java/org/json/JSONObject.java)、`apps/aerove-lite/app/build.gradle.kts`

#### [square/okhttp](https://github.com/square/okhttp)

**固定版本 / revision：** `4.12.0`

**用途与采用方式：** Lite HTTP请求与MockWebServer测试现存依赖；本轮结构化并发变更没有参照Dispatcher实现，也未改客户端池/并发策略

**许可证、署名与证据：** Apache-2.0；`apps/aerove-lite/app/build.gradle.kts`。本轮尝试打开tagged Dispatcher源码时工具重定向到未确认owner页面，该页面未作依据且未取用代码

#### [snakeyaml/snakeyaml](https://github.com/snakeyaml/snakeyaml)

**固定版本 / revision：** `2.4`

**用途与采用方式：** Lite配置YAML解析，直接依赖

**许可证、署名与证据：** Apache-2.0；`apps/aerove-lite/app/build.gradle.kts`

#### [zxing/zxing](https://github.com/zxing/zxing)

**固定版本 / revision：** `3.5.3`

**用途与采用方式：** Lite二维码读写，直接依赖

**许可证、署名与证据：** Apache-2.0；`apps/aerove-lite/app/build.gradle.kts`

#### [Flutter](https://github.com/flutter/flutter)

**固定版本 / revision：** SDK `3.47.6` / framework `5fc346839b5d0eef006ed8404392afb4dfae428d`

共享工具页的单动作导航参考 [Flutter #193778](https://github.com/flutter/flutter/issues/193778)、同版本 [语义更新](https://github.com/flutter/flutter/blob/5fc346839b5d0eef006ed8404392afb4dfae428d/packages/flutter/lib/src/rendering/object.dart) 和 [Android 语义桥](https://github.com/flutter/flutter/blob/5fc346839b5d0eef006ed8404392afb4dfae428d/engine/src/flutter/shell/platform/android/io/flutter/view/AccessibilityBridge.java)。检索 `Flutter 3.47 hidden semantics after scroll` 后，沿用应用导航栏的公开 `Semantics` 用法，让标签、按钮角色和路由动作由同一节点提供。仅参考上游缺陷和接口，保留 BSD-3-Clause 许可及 Flutter Authors 署名。

原 Lite265 的首帧诊断只读参考同固定版本的 [`FlutterView`](https://github.com/flutter/flutter/blob/5fc346839b5d0eef006ed8404392afb4dfae428d/engine/src/flutter/shell/platform/android/io/flutter/embedding/android/FlutterView.java) 公开首帧状态及监听接口，以及 [`FlutterJNI.onFirstFrame`](https://github.com/flutter/flutter/blob/5fc346839b5d0eef006ed8404392afb4dfae428d/engine/src/flutter/shell/platform/android/io/flutter/embedding/engine/FlutterJNI.java) 的原生通知来源。独立测试宿主仅在原 R8 产物公开接口可访问时观察，缺失如实记录；不访问私有成员、不修改原 APK，不把通知当作像素或材质验收。仅调用公开 API、未复制实现或新增依赖，原 BSD-3-Clause 与 Flutter Authors 署名保持。

固定原 Lite290 APK 的分层诊断另按同包封存 R8 映射，只读观察实际 renderSurface、viewport 与首帧状态；并参考同版本 [`FlutterJNI.getBitmap`](https://github.com/flutter/flutter/blob/5fc346839b5d0eef006ed8404392afb4dfae428d/engine/src/flutter/shell/platform/android/io/flutter/embedding/engine/FlutterJNI.java) 与 [`Rasterizer::ScreenshotLastLayerTree`](https://github.com/flutter/flutter/blob/5fc346839b5d0eef006ed8404392afb4dfae428d/engine/src/flutter/shell/common/rasterizer.cc)，在原 Surface／Window／显示截图后单次读取最后 layer tree 的离屏位图。该路径仍共用 Impeller，会改变调度且不是原显示同帧；只调用已保留 API，不复制 Flutter 实现、不引入依赖或修改原 App。位图、语义与字段观察仍须实际运行和像素核对，不作为十二图、性能或应用验收；原许可与 Flutter Authors 署名保持。

两版内存清理另复用同固定版本的 [ImageCache.clear](https://github.com/flutter/flutter/blob/5fc346839b5d0eef006ed8404392afb4dfae428d/packages/flutter/lib/src/painting/image_cache.dart#L162)，移除 pending／keepAlive 图片缓存引用，保留仍被使用的 live 引用；未采用不能减轻内存压力的 clearLiveImages，也不把清缓存等同于已降低 RSS。只使用现成 API，未复制框架实现或新增依赖，原 BSD-3-Clause 与 Flutter Authors 署名保持。

首次内存采样前的布局复用同版本 [`Visibility`](https://github.com/flutter/flutter/blob/5fc346839b5d0eef006ed8404392afb4dfae428d/packages/flutter/lib/src/widgets/indexed_stack.dart) 的保尺寸模式，并用现有 `TickerMode` 停止隐藏动画；未取得的指标不绘制、不播报、不接收交互。固定原 Lite257 的单次渲染诊断另参考 [`FlutterEngineFlags`](https://github.com/flutter/flutter/blob/5fc346839b5d0eef006ed8404392afb4dfae428d/engine/src/flutter/shell/platform/android/io/flutter/embedding/engine/FlutterEngineFlags.java) 和 [`FlutterShellArgs`](https://github.com/flutter/flutter/blob/5fc346839b5d0eef006ed8404392afb4dfae428d/engine/src/flutter/shell/platform/android/io/flutter/embedding/engine/FlutterShellArgs.java)，通过官方 release 允许的 `enable-impeller=false` Launcher extra 请求 GPU Skia 对照，明确区分请求与实际后端确认；该诊断不改变正式材质、生产默认或验收门。仅调用公开接口、只读参考源码，无复制或新增依赖，原许可与署名保持。

**用途与采用方式：** 标准版Flutter框架；Lite optics几何与AGSL shader适配源自Flutter Impeller superellipse；字体测试fixture保留Roboto许可，生产不新增捆绑字体；字体策略只读参考SDK Android默认字体行为。网络控制与启停比例另只读参考同固定 SDK 的 [`RenderPositionedBox`](https://github.com/flutter/flutter/blob/5fc346839b5d0eef006ed8404392afb4dfae428d/packages/flutter/lib/src/rendering/shifted_box.dart) 松约束居中行为，采用既有 Center、InkWell、Semantics 和 AppShape，未复制实现或新增依赖。读屏顺序另只读参考同 SDK [`semantics.dart`](https://github.com/flutter/flutter/blob/5fc346839b5d0eef006ed8404392afb4dfae428d/packages/flutter/lib/src/semantics/semantics.dart) 的 `_childrenInTraversalOrder`（只有同类排序键互相排序，无键兄弟保持几何顺序）与 `flutter_test` 的 `simulatedAccessibilityTraversal`，采用既有 `Semantics` 与 `OrdinalSortKey`，未复制实现或新增依赖。读屏顺序开发前检索（2026-10-25）：关键词 `flutter OrdinalSortKey semantics traversal order test`、`jetpack compose isTraversalGroup traversalIndex screen reader order test`；候选为 Flutter 官方 [`traversal_order_test.dart`](https://flutter.googlesource.com/mirrors/flutter.git/+/HEAD/packages/flutter/test/semantics/traversal_order_test.dart) 与 [`OrdinalSortKey`](https://api.flutter.dev/flutter/semantics/OrdinalSortKey-class.html) API、Android 官方[读屏顺序指南](https://developer.android.com/develop/ui/compose/accessibility/traversal)；结论为复用两框架公开 API，未找到需要引入的第三方实现 另为核对极光背景模糊的降采样与sigma缩放，只读参考同一固定 Flutter SDK 的 [`gaussian_blur_filter_contents.cc`](https://github.com/flutter/flutter/blob/5fc346839b5d0eef006ed8404392afb4dfae428d/engine/src/flutter/impeller/entity/contents/filters/gaussian_blur_filter_contents.cc) 中 `CalculateDownsamplePassArgs`、`CalculateScale` 与 `ScaleSigma`；项目复用既有 `ImageFilter.blur` 与截图密度，未复制引擎实现或新增依赖。固定源码本地 Git blob `a2de219377a8b37b2638d68b0f772dc88e776bf7` / SHA-256 `5e67e0784ea12086c64e4917595887a0de2fd3476debf9260027ecc90a9adc14`，BSD-3-Clause 与 Flutter Authors 署名保持。

仪表盘速度局部布局另只读参考同固定 SDK 的 `BuildScope`、`BuildOwner.buildScope`、`parentUsesSize` 与 `invokeLayoutCallback`；继承环境在当前帧 build 阶段变化时，由卡片布局入口同步刷新局部构建作用域，正常采样保留布局前合并。复用公开 API，未复制框架实现或新增依赖。

Lite Android 复制验收驱动另只读参考同固定 SDK 的 [`AccessibilityBridge.performAction`](https://github.com/flutter/flutter/blob/5fc346839b5d0eef006ed8404392afb4dfae428d/engine/src/flutter/shell/platform/android/io/flutter/view/AccessibilityBridge.java)、`SemanticsOwner.performAction`、`RenderEditable` 与 `SelectableText`：只执行节点实际声明的焦点、选择和复制动作，等待读回真实选择或菜单，保留完整剪贴板等值验收。未复制框架实现、改变生产控件或新增依赖。

同一固定 SDK 的 [`BaseRoleConfigurator.configureLabelAndValue`](https://github.com/flutter/flutter/blob/5fc346839b5d0eef006ed8404392afb4dfae428d/engine/src/flutter/shell/platform/android/io/flutter/view/BaseRoleConfigurator.java) 另用于核对普通文字的 Android 语义：文本框与普通节点分别使用 text 和 contentDescription。Lite 光学锚点复用驱动既有两者匹配口径，保留可见性、唯一性、区域、几何及像素断言；仅修正测试定位，不把语义存在视为像素或材质验收通过。未复制框架实现或新增依赖。

组织名单行适配复用公开 `TextPainter`、`TextScaler`、`GlassText` 和项目既有 `DashboardFitText` 测量方式；连续圆角背景裁剪另只读参考同固定 SDK 的 [`RenderClipPath.paint`](https://github.com/flutter/flutter/blob/5fc346839b5d0eef006ed8404392afb4dfae428d/packages/flutter/lib/src/rendering/proxy_box.dart) 与 `PaintingContext.pushClipPath` 的图层复用行为，采用现有 `AppShape.getOuterPath`。未复制框架实现或新增依赖，BSD-3-Clause 与 Flutter Authors 署名保持。

两版关于页品牌图标复用同固定 SDK 的 [`ClipRSuperellipse`](https://github.com/flutter/flutter/blob/5fc346839b5d0eef006ed8404392afb4dfae428d/packages/flutter/lib/src/widgets/basic.dart)、`ColoredBox` 与现有 `AppRadius`，直接呈现连续圆角矩形，去掉外层表面及内缩边框。标准版复用现有透明裸飘带与固定品牌底色，避免旧图片自身烘焙的外沿；Lite 复用现有已归一化前景，保持两版飘带占比一致。未重画或重导出品牌素材、复制框架实现或增加依赖；BSD-3-Clause 与 Flutter Authors 署名保持。

Lite 桌面飘带校正复用本仓 `generate_xclash_icon.ps1` 的 System.Drawing 导出链和原 Lite 图，参考 [Android AdaptiveIconDrawable 层与 viewport 说明](https://developer.android.com/reference/android/graphics/drawable/AdaptiveIconDrawable)及 [.NET Bitmap 官方源码文档](https://github.com/dotnet/dotnet-api-docs/blob/main/xml/System.Drawing/Bitmap.xml)的像素读取/绘制 API。只适配现有素材的布局，不引入图标库、复制文档示例或重新绘制品牌；Android 文档为 API 参考，.NET 文档为持续维护的参考页，不推测固定提交。像素边界对齐不代表已通过手机桌面验收。

**许可证、署名与证据：** BSD-3-Clause（Flutter）；字体按原 `roboto_license.txt`；`apps/aerove-lite/app/src/main/assets/optics/NOTICE.md`、`FLUTTER_LICENSE`、`apps/aerove/test/fixtures/fonts/SOURCE.json`

滚动布局优化另只读核对同一固定 SDK 的 `LayoutBuilder` 与 `SliverLayoutBuilder`：仪表盘只依赖可用宽度时，使用既有 box 布局入口，避免将滚动偏移误作卡片配置变化；保留原 Column、卡片身份和编辑交互。未复制框架私有实现或新增依赖。

前台参数复用另只读核对同一 SDK 的 `FragmentShader.setFloat` 对 `Float32List` 的写入，以及 `setImageSampler` 的独立原生接口，沿用项目已有差量更新方式；后台字体预览复用现有 `AppStateManager`、`RouteMotionHoldMixin` 和 Flutter 的 `TickerMode`、调度器门禁。未复制引擎算法或新增依赖，操作计数与独立微基准不冒充手机帧率或功耗结论。

同轮玻璃来源几何复用另只读参考同一 SDK 的 `TransformLayer` 懒求逆方式，沿用本项目单次捕获的作用域；不跨帧保留来源矩阵，不改变逐面板的采样、稳定与边缘判定。仪表盘装饰绘制复用现有 painter，仅在所有绘图分支均无输出时提前返回，实际玻璃裁剪、聚焦和形变路径保持。未复制框架私有实现或引入新依赖。

#### [fluttercommunity/plus_plugins：device_info_plus](https://github.com/fluttercommunity/plus_plugins/tree/main/packages/device_info_plus/device_info_plus)

**固定版本 / 来源：** 沿用锁定的 `device_info_plus 13.3.0`，包 SHA-256 `ade1c36f8355d6284c98e4a47992ea263887ed3d1acb281e37635dd45f04c4aa`，不升级或新增依赖。

**用途与采用方式：** 首次安装外观复用现有 `System.init()` 的单次设备读取。已核实际锁定包 `AndroidDeviceInfo`、Android `MethodCallHandlerImpl.kt` 的 `totalMem / 1048576`、Windows 物理容量和 Mac `hw.memsize` 来源，分别按 MiB／字节处理；不用进程 RSS、空闲内存或 CPU 核数冒充 GPU 性能。关键词 `device_info_plus physicalRamSize isLowRamDevice`；没有重复实现 RAM 探测器。

Android 能力另复用公开 [`Build.VERSION.MEDIA_PERFORMANCE_CLASS`](https://developer.android.com/reference/android/os/Build.VERSION#MEDIA_PERFORMANCE_CLASS)（API31+，未声明为0），参考[官方性能级说明](https://developer.android.com/topic/performance/performance-class)。共享客户端插件只在首次决策时返回这一系统属性，不引入 GMS、设备名单或性能测试框架。项目的初始选档是保守推荐，不能把媒体性能级当成本应用帧率实测；材质实现与质量不变。

**许可证、署名与证据：** 锁定包 `LICENSE` 为 BSD-3-Clause，保留 2017 The Chromium Authors 署名；仅调用 Android SDK 公开 API，未复制平台或插件实现。

#### [rrousselGit/riverpod](https://github.com/rrousselGit/riverpod)

**固定版本 / revision：** 沿用锁定的 `riverpod` / `flutter_riverpod 3.4.3`；`riverpod` 包 SHA-256 `484dfc873ea4c4f4240e5635444fa066f87b07862b7279ebd004a2b71fba4b7a`，不升级或新增依赖。

**用途与采用方式：** 只读参考官方 [`select` 重建过滤说明](https://riverpod.dev/docs/how_to/select)，复用已有 `Consumer`、`child` 和 `ref.watch(...select(...))`。服务卡片与列表行按完整不可变 `ProbeEntry` 订阅，批量工具栏只订阅 loading；保留 phase、值及路由 stamp 的相等语义，未复制库实现。

**许可证、署名与证据：** MIT，Remi Rousselet；版本和包校验值来自共享客户端锁文件，许可证由已安装的锁定包 `LICENSE` 核验，保留既有依赖署名。

#### [flutter/core-packages：vector_math](https://github.com/flutter/core-packages/tree/a9e1d5880f83790c59a80e874b339779079f2571/packages/vector_math)

**固定版本 / revision：** `vector_math 2.4.3`，tag `vector_math-v2.4.3`，提交 `a9e1d5880f83790c59a80e874b339779079f2571`；沿用现有锁定依赖，不升级版本。

**用途与采用方式：** 只读核对 `lib/src/vector_math_64/matrix4.dart` 的 `Matrix4.inverted`、`tryInvert` 和奇异矩阵错误语义；玻璃遮挡处理中复用现有 API 缓存单次求逆结果，保留失败行为，未移植数值算法。历史实现另对照 [google/vector_math.dart](https://github.com/google/vector_math.dart/tree/cf3b5db7340d317dd3489e5a35434b408020a852)，固定提交 `cf3b5db7340d317dd3489e5a35434b408020a852`；该旧仓库已归档，实际依赖来源以上述 Flutter 包为准。

**许可证、署名与证据：** BSD-3-Clause；保留 Flutter Authors 及历史 Google 作者署名，现有依赖的 `LICENSE` 不变。采用依据为锁定包的 `pubspec.yaml`、`LICENSE` 与上述矩阵源码；没有新增第三方运行时依赖。

#### [fzyzcjy/flutter_rust_bridge](https://github.com/fzyzcjy/flutter_rust_bridge)

**固定版本 / revision：** `5463b190636ca9edf705be0b168471875e675ebf`

**用途与采用方式：** CI/Dart集成只读参考：核对 `RustLib.init()` 初始化方式；未复制代码、未新增依赖

**许可证、署名与证据：** MIT；[固定源码](https://github.com/fzyzcjy/flutter_rust_bridge/blob/5463b190636ca9edf705be0b168471875e675ebf/frb_example/flutter_via_integrate_native_assets/lib/main.dart)、[LICENSE](https://github.com/fzyzcjy/flutter_rust_bridge/blob/5463b190636ca9edf705be0b168471875e675ebf/LICENSE)；`.github/workflows/xclash-android.yaml`

#### [dart-lang/sdk](https://github.com/dart-lang/sdk)

**固定版本 / revision：** Dart `3.13.5` / `04bcd1036cdc799ac6564988f159ee454d42c822`

Lite 共享进程内存另复用既有 [ProcessInfo.currentRss](https://api.dart.dev/dart-io/ProcessInfo/currentRss.html) 常驻字节读取，不冒充 PSS、独立 Rust heap 或 Go 运行时字段。应用与嵌入 Core 的同一 RSS 只计一次，不新增 JNI、采样流或 allocator；沿原 SDK 与 BSD-3-Clause 许可。

**用途与采用方式：** TLS、字体、Socket API及 `Isolate.kill` 生命周期只读核验；kill不保证挂起socket立即EOF/FD清理，因此未以隔离区退出替代逐请求取消。另只读核对 DateTime 相等与 UTC/local 转换语义，用于数据库往返测试夹具，不改变生产时间存储。 I4 固定历史环形缓冲另只读参照同固定 SDK [`sdk/lib/collection/queue.dart`](https://github.com/dart-lang/sdk/blob/04bcd1036cdc799ac6564988f159ee454d42c822/sdk/lib/collection/queue.dart) 的 ListQueue 头偏移与环形索引思路；其 API 不支持按逻辑下标替换，未直接采用或复制实现、未新增依赖。Aerove 保留固定容量、共享代际、按实例缓存的不可变快照及冻结副本契约。

下载重定向另只读核对同固定 SDK `sdk/lib/_http/http.dart` 与 `http_impl.dart` 的跳转、敏感请求头和逐请求取消契约。采用本项目显式逐跳策略，拒绝 HTTPS 降级、跨 origin 剥离凭据，保留主动 HTTP 和合法 HTTPS 跳转；未复制 SDK 实现、未新增依赖。

**许可证、署名与证据：** BSD-3-Clause；[Isolate.kill API](https://api.dart.dev/dart-isolate/Isolate/kill.html)、固定Dart SDK版本/source

Lite 私有数据迁移另只读参考 Dart `3.10.0` 的 [`FileSystemEntity.resolveSymbolicLinks`](https://github.com/dart-lang/sdk/blob/3.10.0/sdk/lib/io/file_system_entity.dart)：只解析由平台提供的可信私有根，保留内部输入路径的链接拒绝与异常传播。使用现有 `dart:io` API，未复制实现或新增依赖；保留 Dart project authors 2013 署名及该版本根 [BSD-3-Clause LICENSE](https://github.com/dart-lang/sdk/blob/3.10.0/LICENSE) 的 2012 署名。此参考版本不代表实际运行时版本。 同一既有 API 也用于 Lite Android 共享 Flutter 启动的可信 support 根，供后续 home 与派生文件复用；标准版和外来文件路径保护保持。

#### [dart-lang/test · matcher](https://github.com/dart-lang/test/tree/master/pkgs/matcher)

**固定版本 / revision：** Pub `matcher 0.12.20`；锁定包 SHA256 `31bd099b47c10cd1aeb55146a2d46ce0277630ecef3f7dae54ad7873f36696cd`

**用途与采用方式：** 共享资源边界测试只读核对 `Throws.matchAsync` 对零参数函数、同步异常和返回 Future 的处理；沿用现有 `throwsA` 断言，传入真实资源加载函数，不复制 matcher 实现、不模拟资源或增加依赖。

**许可证、署名与证据：** BSD-3-Clause；保留 Dart project authors 署名、现有锁文件与安装包 `LICENSE`；[固定版本 API](https://pub.dev/documentation/matcher/0.12.20/matcher/throwsA.html)。

#### [simolus3/drift](https://github.com/simolus3/drift)

**固定版本 / revision：** `2.35.1` / tag `drift-2.35.1` / `f7e4c72bd10d92b9e1a8bfb768730ca1096b1341`；现有 Pub 锁定包 SHA256 `a21a6a7a9e6a0bcabdf47a9af4247c556d38dc9bfe9f05c4fdf72a488bb57eab`

**用途与采用方式：** 标准版已有数据库依赖。内置脚本旧 URL 迁移只读核对 [`connection_user.dart`](https://github.com/simolus3/drift/blob/f7e4c72bd10d92b9e1a8bfb768730ca1096b1341/drift/lib/src/runtime/api/connection_user.dart) 事务、[`insert.dart`](https://github.com/simolus3/drift/blob/f7e4c72bd10d92b9e1a8bfb768730ca1096b1341/drift/lib/src/runtime/query_builder/statements/insert.dart) 显式冲突目标的 `DoNothing`，以及 [`mapping.dart`](https://github.com/simolus3/drift/blob/f7e4c72bd10d92b9e1a8bfb768730ca1096b1341/drift/lib/src/runtime/types/mapping.dart) 的 INTEGER 时间映射；未复制实现或新增依赖。测试保留严格模型、并发编辑、正文与事务回滚断言。 I5 并发持久化回归只读核对 [`runtime/executor/interceptor.dart`](https://github.com/simolus3/drift/blob/f7e4c72bd10d92b9e1a8bfb768730ca1096b1341/drift/lib/src/runtime/executor/interceptor.dart) 的 `QueryInterceptor` 接口，用于真实内存 SQLite 写入的暂停、计数与拒绝测试；未复制实现或引入新依赖。

规则发布的连接门另核对同提交 `runtime/executor/helpers/engines.dart`、`runtime/executor/delegates.dart`、`runtime/api/db_base.dart` 的真实事务终止、rollback finally 释放与 beforeOpen 接线；使用公开 QueryExecutor/TransactionExecutor 包装，完整排空事务及 exclusive 单元，在终态未确认时拒绝后续 SQL。不将逻辑释放标志视为物理连接终止，未复制 Drift 内部实现或新增依赖。该基础不等于 durable journal 或进程崩溃恢复已经实现。

规则发布日志继续复用同版公共 transaction、custom SQL 与 schema migration API：持久数据库身份与条件 INSERT 仲裁、业务写入和终态 token 同事务提交、旧22/新23严格接纳及文件 CAS 恢复。仅参考已固定源码的事务与迁移行为，没有复制内部实现或新增数据库依赖；真实旧版本中断迁移、进程退休及各平台运行资格另行验证。

配置文件发布继续使用同版事务与公开执行器接口，复用仓库内现有文件／SQL 发布日志，不新增数据库依赖或复制上游实现。开发前 GitHub 检索 `transaction commit beforeOpen`（`simolus3/drift`），再核对锁定 `2.35.1` 的 `connection_user.dart`：提交完成后 Future 才成功，提交失败需等待 rollback。配置 YAML、原始输入与元数据通过同一终态 token 恢复，日志只保留文件标识与哈希，不复制订阅地址或解密密钥到元数据。

**许可证、署名与证据：** MIT，Copyright © 2021 Simon Binder；保留安装包原 `LICENSE` 与 Pub 锁。固定映射源码副本 SHA256 `25f2fdcf64585e763f32a07f6c1b6b67be69a902202ed3a9b78ef7db02f174eb`。

#### [rust-lang/cargo](https://github.com/rust-lang/cargo)

**固定版本 / revision：** `956fdaeb068d791a39dec140f2efc9ba48c59729`

**用途与采用方式：** 只读研究Cargo官方source/选包语义，不复制Cargo实现，不构成应用运行时依赖

Lite Host 容量修复另按 2026-11-05 读回的 [Cargo profiles](https://doc.rust-lang.org/cargo/reference/profiles.html#debug) 与[环境变量文档](https://doc.rust-lang.org/cargo/reference/environment-variables.html)使用既有 dev/test `line-tables-only` 配置，保留回溯文件与行号并减少类型/变量调试数据；实际工具链仍为 1.98.1，不改优化、断言、features 或测试目标。仅参考公开配置文档，未复制实现或新增依赖；磁盘收益以真实 CI 为准。

**许可证、署名与证据：** Apache-2.0 OR MIT；本轮来源检索记录

#### [spongebob888/shadowquic](https://github.com/spongebob888/shadowquic)

**固定版本 / revision：** `0.3.13`；源码crate在上游clash-rs仓库锁定版本；本次未另记完整commit

**用途与采用方式：** Lite核心的真实上游依赖及适配，另只读核对官方JLS/QUIC server、SQConnect API编写loopback peer；peer仍是测试验证

**许可证、署名与证据：** MIT；`apps/aerove-lite/native/Cargo.lock`、`native/upstream/shadowquic_peer_tests.rs`，核心锁源 `apps/aerove-lite/native/.upstream/shadowquic/Cargo.toml`

#### [spongebob888/rustls-jls](https://github.com/spongebob888/rustls-jls)

**固定版本 / revision：** `1.3.7`，crate SHA256 `e7b8b5e6fb5b6c65cc8b198609185aa0668d80df151ee4928cf978413bec0bed`；Cargo.toml.repository确认仓库，未声称此为上游Git commit

**用途与采用方式：** Lite核心JLS/TLS依赖与适配；只读检查loopback peer涉及的JLS认证/回退语义，未复制上游实现

**许可证、署名与证据：** Apache-2.0 OR ISC OR MIT；`apps/aerove-lite/native/Cargo.lock`及原crate许可证

#### [quinn-rs/quinn](https://github.com/quinn-rs/quinn)

**固定版本 / revision：** `quinn-proto-jls 0.3.8` SHA256 `cfff8bfe6190cc5e06e722680afbe1ec5cf3c6e8b62d026b1551bb68c63f0fb3`；`quinn-jls 0.3.8` SHA256 `06575428b476c2672be58db56c48d517c2b469b3083eeb9f51dc4f61de541be4`；Cargo.toml.repository字段确认仓库，不宣称精确Git commit

**用途与采用方式：** Lite核心QUIC依赖/适配；只读检查loopback peer所需的JLS认证与fallback API，未复制上游实现

**许可证、署名与证据：** MIT OR Apache-2.0；`apps/aerove-lite/native/Cargo.lock`及原crate许可证

#### [warp-tech/russh](https://github.com/warp-tech/russh)

**固定版本 / revision：** `0.61.1`，crate SHA256 `f67013f080c226e5a34db1c71f2567f44d95a6300005bb6cd4e2c8fe3c326d1b`

**用途与采用方式：** Lite核心的真实SSH依赖/适配；另只读读取SSH server API与官方loopback echo示例编写测试peer，未复制上游实现或示例

**许可证、署名与证据：** Apache-2.0；`apps/aerove-lite/native/Cargo.lock`、`native/upstream/ssh_peer_tests.rs`

#### [Watfaq/boring-noise](https://github.com/Watfaq/boring-noise)

**固定版本 / revision：** `9ddf1b54d0c9679e7bc50e9151f72d526190db1a`

**用途与采用方式：** Lite核心的WireGuard Noise实现依赖及适配；测试peer另读取 `Tunn` API，不复制上游实现

**许可证、署名与证据：** MIT；固定revision源码包原始LICENSE保留于受控依赖快照，`apps/aerove-lite/native/Cargo.lock`、`native/upstream/wireguard_peer_tests.rs`

#### [tailscale/tailscale-rs](https://github.com/tailscale/tailscale-rs)

**固定版本 / revision：** `0.6.1`；crate源码通过依赖保护快照固定，源码归档SHA见 `native/dependency-protect/manifest.json`

**用途与采用方式：** Lite Tailscale/DERP族Rust依赖来源；`tailscale`、`ts_control`、`ts_derp`等均来自同一仓库和固定版本。manifest列出原始crate、hash及本地补丁

**许可证、署名与证据：** BSD-3-Clause；`apps/aerove-lite/native/dependency-protect/manifest.json`、对应vendor包LICENSE

#### [DelSkayn/rquickjs](https://github.com/DelSkayn/rquickjs)

**固定版本 / revision：** `rquickjs 0.12.2`，Cargo.lock checksum `4e04e4eedfb060b503b5f0a2644abb890b0b3620d3fb674f9455f230014964e4`

**用途与采用方式：** 旧 Lite JS API 及 Meow 桥接的 QuickJS Runtime/Context/Function 直接依赖；Meow 保留原脚本模块与六项用例，成功 host 图已验证

**许可证、署名与证据：** MIT；`apps/aerove-lite/native/Cargo.toml`、`Cargo.lock`；新桥接 `apps/aerove-lite/meow-native/{Cargo.toml,Cargo.lock,src/script_engine.rs}`

#### [Itsusinn/tuic](https://github.com/Itsusinn/tuic)

**固定版本 / revision：** `v1.8.5`

**用途与采用方式：** Lite clash-rs审计中只读调查TUIC实现和协议行为；与clash-rs中实际启用的TUIC依赖区分，不复制该仓库代码

**许可证、署名与证据：** GPL-3.0；`docs/aerove-lite/core/clash-rs-audit.md`

#### [material-foundation/material-color-utilities](https://github.com/material-foundation/material-color-utilities)

**固定版本 / revision：** `0.13.0` / pub.lock SHA256 `9c337007e82b1889149c82ed242ed1cb24a66044e30979c44912381e9be4c48b`

**用途与采用方式：** Standard Flutter Material色彩依赖；保留pub锁定

**许可证、署名与证据：** Apache-2.0；`apps/aerove/pubspec.lock`

#### [dart-lang/http](https://github.com/dart-lang/http)

**固定版本 / revision：** 搜索结果commit `3b504cf09cb70ae4071d4c2549c903aad5cf4bc4`；Cronet `cronet_http 1.10.0`

**用途与采用方式：** 实际审查Cronet取消、代理、TLS与平台接口后排除为完整替换；只读检查源码和公开API，不构成采用或修复完成声明

**许可证、署名与证据：** BSD-3-Clause；[固定源码](https://github.com/dart-lang/http/tree/3b504cf09cb70ae4071d4c2549c903aad5cf4bc4)，SDK/API评估记录

#### [chen08209/Clash.Meta](https://github.com/chen08209/Clash.Meta)

**固定版本 / revision：** `8380d0e7462f061a964323e9bf3129a236fcc5d5`；`c5062921054902b25215a6a933e72ccd714c9bfa`

**用途与采用方式：** FlClash历史来源体系中的适配源码参照；审计 mihomo DNS配置行为及保留的API适配来源，不作为当前核心主线。`c5062921` 的 `tunnel/patch.go` `ResolveRoute` 经 `apps/aerove/core/patches/flclash-v0.9.2-route-api.patch` 在官方 Mihomo v1.19.33 上重放，补丁后文件与该提交逐字节一致（blob `d3ae861a61c780ffd1cec71d0fc536b6c514bf9f`），LICENSE blob `f288702d2fa16d3cdf0035b15a9fcbc552cd88e7`

**许可证、署名与证据：** GPL-3.0；`docs/aerove-lite/core/clash-rs-audit.md`、`apps/aerove/core/mihomo-upstream.json`

#### [Kyant0/Shapes](https://github.com/Kyant0/Shapes)

**固定版本 / revision：** `1.2.1` / `ad83e4ad9ca6219cb0091fdc75d9b349865bf12b`

**用途与采用方式：** Backdrop配套形状库，Lite直接依赖；此前登记的 `Kyant0/AndroidShapes` 使用相同版本和固定revision，按同一来源别名归并

**许可证、署名与证据：** Apache-2.0；Gradle依赖、`docs/research/rendering/backdrop.md`

#### [tokio-rs/tokio](https://github.com/tokio-rs/tokio)

**固定版本 / revision：** `1.53.1`（Cargo.lock固定registry crate校验值；tag `tokio-1.53.1`）；Meow 桥接成功锁另含 `tokio 1.54.0` / `a0c168a474b95bfecfe908a65d4bdffc523144b649a74c09c286afb35d53e0bc`、`tokio-util 0.7.20` / `e464cf451ba96ebfc6f9b6542f17ee8b8956e33f1e40d9690624e59d7a7f8a4b`

**用途与采用方式：** 旧 Lite 异步运行时及广播重入只读源码参照；新 `meow-native` 直接采用 runtime、取消和任务治理 API，未复制 Tokio 实现

**许可证、署名与证据：** MIT；`apps/aerove-lite/native/Cargo.toml`、`Cargo.lock`、[固定版本 LICENSE](https://github.com/tokio-rs/tokio/blob/tokio-1.53.1/LICENSE)、[broadcast.rs](https://docs.rs/tokio/1.53.1/src/tokio/sync/broadcast.rs.html)；新图原始包信息按 crates.io 精确版本 metadata 与桥接 Cargo.lock 核实（未取得 Tokio 新版源码包）

Lite 端口释放探针另只读核对 `1.54.0` / tag `tokio-1.54.0` / commit [`66d34e45c9c850ed72bc61f2ad107368217f040d`](https://github.com/tokio-rs/tokio/commit/66d34e45c9c850ed72bc61f2ad107368217f040d) 的 [`listener.rs`](https://github.com/tokio-rs/tokio/blob/66d34e45c9c850ed72bc61f2ad107368217f040d/tokio/src/net/tcp/listener.rs)，确认 `TcpListener::bind` 委托既有 Mio Unix 实现；只参考绑定语义，不复制实现或新增依赖。Copyright (c) Tokio Contributors；同提交 [LICENSE](https://github.com/tokio-rs/tokio/blob/66d34e45c9c850ed72bc61f2ad107368217f040d/LICENSE) 为 MIT，SHA256 `253cd04c6714889df2d32f3f64d669179a1c95c76ac43c40882c52eb06bc3552`。锁文件 checksum 是固定 crate 身份，本次未下载或重算 crate archive。

#### [tokio-rs/mio](https://github.com/tokio-rs/mio)

**固定版本 / revision：** `1.2.4` / tag `v1.2.4` / commit `79d1417c94e3a45c8bdd796e5422e22e8c488086`；桥接 `apps/aerove-lite/meow-native/Cargo.lock` checksum `1788edb87fdc09c7e26304471e2f5be8cdefb1b6930d6e3985fc02ff53bf86ee`

**用途与采用方式：** 既有 Tokio 传递依赖；只读参考固定 [`net/tcp/listener.rs`](https://github.com/tokio-rs/mio/blob/79d1417c94e3a45c8bdd796e5422e22e8c488086/src/net/tcp/listener.rs) 与 [`sys/unix/tcp.rs`](https://github.com/tokio-rs/mio/blob/79d1417c94e3a45c8bdd796e5422e22e8c488086/src/sys/unix/tcp.rs) 的 `SO_REUSEADDR` 设置，核对 Android 释放探针与生产绑定语义；不复制实现或新增依赖

**许可证、署名与证据：** MIT；Copyright (c) 2014 Carl Lerche and other MIO contributors；固定提交 [LICENSE](https://github.com/tokio-rs/mio/blob/79d1417c94e3a45c8bdd796e5422e22e8c488086/LICENSE) SHA256 `07919255c7e04793d8ea760d6c2ce32d19f9ff02bdbdde3ce90b1e1880929a9b`；上述源码及桥接锁文件。crate checksum 沿用固定锁记录，本次未下载 crate archive

#### [tokio-rs/axum](https://github.com/tokio-rs/axum)

**固定版本 / revision：** `axum-v0.8.9`；`axum 0.8.9` registry checksum `31b698c5f9a010f6573133b09e0de5408834d0c82f8d7475a89fc1867a71cd90`

**用途与采用方式：** 本轮只读核对 `ws.rs` 的 WebSocket upgrade/callback 顺序，以及 `routing/nest.md` 的末尾斜杠匹配语义，修正测试请求路径；未复制源码或新增依赖；Meow 桥接直接采用同版本路由/JSON/受控 HTTP API，旧参考信息保留

**许可证、署名与证据：** MIT；[`axum/Cargo.toml`](https://github.com/tokio-rs/axum/blob/axum-v0.8.9/axum/Cargo.toml) 声明许可，[固定版本 LICENSE](https://github.com/tokio-rs/axum/blob/axum-v0.8.9/axum/LICENSE)、[ws.rs](https://github.com/tokio-rs/axum/blob/axum-v0.8.9/axum/src/extract/ws.rs)、[nest.md](https://github.com/tokio-rs/axum/blob/axum-v0.8.9/axum/src/docs/routing/nest.md)

#### [rust-lang/rust](https://github.com/rust-lang/rust)

**固定版本 / revision：** `1.91.0`

**用途与采用方式：** 只读核验标准库 `RwLock::set` 在锁外析构旧值的行为；不复制标准库代码

**许可证、署名与证据：** MIT OR Apache-2.0；来源为固定版本 `library/std/src/sync/poison/rwlock.rs`，本轮native资源实现记录

#### [Smart-Config-Kit](https://github.com/IvanSolis1989/Smart-Config-Kit)

**本次候选固定来源。** 随包正文与离线回归固定到 Smart-Config-Kit `12044db5201fce989f6d23afa417ad50c20b6289`。标准版采用 [FlClash `v6.0.36-flclash.43`](https://github.com/IvanSolis1989/Smart-Config-Kit/blob/12044db5201fce989f6d23afa417ad50c20b6289/Mihomo%E5%86%85%E6%A0%B8%E7%B3%BB/FlClash/FlClash%28mihomo%29.js)，194227 字节，Git blob `5ae08717e295ba7710ee908d6006787bfba58fbb`，SHA-256 `fd3d0de2ce9d3aa334a26078fe7d84cb45406db8fbcece5ee8dcfa48c237cf21`。Lite 采用 [AEROVE Lite `v6.0.36-meow.24`](https://github.com/IvanSolis1989/Smart-Config-Kit/blob/12044db5201fce989f6d23afa417ad50c20b6289/Meow%E5%86%85%E6%A0%B8%E7%B3%BB/Aerove%20Lite/AeroveLite%28meow%29.js)，149783 字节，Git blob `c4a12912012ca78fa7b6b4d9ce1e7899f95bc564`，SHA-256 `dcd3357a446516713dd5d0b5625badaa3dad531b4e84ed4cfd84ae2299fa63da`。沿用主线更新入口与用户自行更新已保存脚本的方式。

旧版脚本的规则 URL 指向 `main`，`?scki=v6.0.21` 仅为查询参数。同一合成订阅生成两版旧配置后，逐路径核对新固定树，确认已移除七个旧 provider 路径：`scki-fused-018-direct-ipcidr-no-resolve`、`scki-fused-033-ai-ipcidr`、`scki-fused-035-ai-ipcidr`、`scki-fused-049-youtube-domain`、`scki-fused-057-stream-hk-ipcidr`、`scki-fused-065-microsoft-residual`、`scki-fused-069-gfw-ipcidr`。新版两版的全部规则资源路径在对应固定树存在。

标准版离线生成并读回两份 DNS fixtures。Lite 按同批 adapter 和固定 Geo 输入离线生成并读回 157 文件、27494300 字节，manifest SHA-256 为 `630e75f079706f4d9af2d44953dd9de50ff37b2b6fe1653481f3618680ee0110`。样本有 56 组（34 个 select、22 个 url-test）、171 条规则和 152 个 provider。全球自动组位于全球选择组后。六片资源与 adapter 记录的长度和 SHA-256 一致。历史固定 Rust 预算探针对本批 110 个 MRS 执行通过，最多 499999 个 dot-labels。新旧 Lite 脚本都在离线 Node 保留合成的 TUIC v5（native relay、UDP-over-stream v2）及顶层 `health-check-lazy`。实际 QuickJS/JNI、当前核心完整准入及 APK 另行验证。

本次随包采用与分发已获用户以权利人或获授权方身份确认。上游的[固定许可说明](https://github.com/IvanSolis1989/Smart-Config-Kit/blob/12044db5201fce989f6d23afa417ad50c20b6289/docs/disclaimer.zh-CN.md)记录无整仓许可证，第三方数据继续遵循原来源条款及署名声明。

**固定版本 / revision：** 上一候选两版脚本均固定Smart-Config-Kit 主线 `5e28b84fa5161c67222b1b12f71732a2e7b80fae`；标准版为 `v6.0.21-flclash.26`，Lite 为 `v6.0.21-meow.8`。两脚本引入提交均为 `8e0e736ac3057546fa5c90f1a9ba920b54a56477`。以下旧固定输入及执行结果保留历史身份，不改写旧产物。

上一候选原样采用同一固定提交的 Git LF 原始脚本：标准版 [FlClash 脚本](https://github.com/IvanSolis1989/Smart-Config-Kit/blob/5e28b84fa5161c67222b1b12f71732a2e7b80fae/Mihomo%E5%86%85%E6%A0%B8%E7%B3%BB/FlClash/FlClash%28mihomo%29.js)为158060字节、Git blob `038fa343693daa4519755e3e723d9ee0eeef291a`、SHA-256 `1c692381d0069d89edab73a31a43afa13e1d2079e2c58eb0852597e498df1e14`；Lite [AEROVE Lite 脚本](https://github.com/IvanSolis1989/Smart-Config-Kit/blob/5e28b84fa5161c67222b1b12f71732a2e7b80fae/Meow%E5%86%85%E6%A0%B8%E7%B3%BB/Aerove%20Lite/AeroveLite%28meow%29.js)为117854字节、Git blob `7a0e936689124fa27a918a042b440ae28841c4ee`、SHA-256 `e6e451d7f85bd7a7151e9048daa5294ebaea8b65dda73d38d6af1d150941c6fc`。标准版新增默认关闭的 Windows 浏览器 UDP 本地保护，Lite 不接入该运行常量及调用；两版默认分流预期保持；本轮离线生成与运行范围见下文，App 运行验证仍未完成。已有更新地址路径不变，不新增 URL 迁移，不覆盖用户已保存正文。上游资源正文与根 README 原字节未变，输入清单已刷新；不以旧 `.25` / `.7` Green 或资源缓存冒充新脚本的配置、QuickJS/JNI、Android 或 APK 验收。该批固定输入已实际完成离线 Node 生成：标准版两份 DNS 用例生成 exit0；Lite 新脚本与固定官方投影的 rules、provider 与组顺序核对、旧资源原字节复用及固定 Geo/ASN 校验后生成158文件，数据27365232字节，manifest SHA-256 为 `79b8d1807f6963600e1137d9ab032693b3659a1ac1248de1486834b858efcd72`，网络请求0。该执行不是 QuickJS/JNI、Meow 原生准入、Android 或 APK 验收；许可证及第三方规则声明继续沿用下述来源边界。

**固定版本 / revision：** 流程参考 `28b86e2e991cde8bc2fa71b874e807c622f2b096`；历史 README 参考 `18a676345de86af38f511b8137add605e0a59588`；标准版历史专版 `v6.0.21-flclash.25` 固定 `66a5eb6034bae4f2bda905669de788a418cacd9a`；Lite 历史专版 `v6.0.21-meow.7` 固定本次核实的主线 `c18c314d94206eb6724d235ca0d590c3e14e9121`（脚本引入提交 `b4180b0a3bd136b68376b9c26dbc5b5c0fd5dffd`）。Lite 旧联调基线 `89abb221a157acc98d6b52c85583e6b5a5b2742b`、旧专版 `70d4ddbe0b6d52af7acbd503ff1bf556a3bddacd` / `23a2c93b6cba799b83f51e56f95b7f378b425503` / `dba12215fe8f8d139a94fbd2d5b981282fbcf9c7` 及标准版旧快照 `6847cd225d70bc9eb6fdd9311d50ff53bc91981c` 保留历史身份，不改写旧产物。

**用途与采用方式：** 分类 Issue Forms、MiMo Flash 首轮与 Pro 追问、过滤 / 失败只读模式作为流程参考；未复制规则、提示词或自动 PR。另参考首页内容分层、下载导航与二级文档组织，按本产品事实重写，未复制 SVG、文案或 UI。Lite 兼容准入、provider / Geo 准备及脚本联调用固定 Meow 配置与测试向量；分流脚本仍由上游生成维护，本项目不另维护生产路由基线。

历史 Lite 内置专版为 `v6.0.21-meow.7`，按固定提交 `c18c314d94206eb6724d235ca0d590c3e14e9121` 原样采用；内置于 `apps/aerove-lite/app/src/main/assets/scripts/smart-config-kit-meow.js`，116534 字节，Git blob `c995576a11e06be1ed6ae386c34e17b886f96484`，SHA-256 `96b798d1d01129c0d8552a4a7a39b5108668d9007c6af996cb58b82d0d429586`。该历史批次以 Node VM 执行 `.7` 的 `main(config)`、核对同批官方投影并保存读回 153 个固定规则资源及 Geo 等共 158 个 fixture 文件；153 个规则资源与既有 `.6` fixture 逐字节相同，172 条规则及组顺序相同，FCM 继续使用 Google 服务出口。固定 fixture manifest SHA-256 为 `a0fcb5d55331bfb9621d6fdd06b19ea9a564c483c718206d2f0844d94953a1e6`，数据共 27363912 字节；adapter、rule-assets manifest 和 README 均绑定同一提交，运行时 main URL 实际返回与固定脚本相同字节。旧 `dba122` 包的广告4片与国内075两片已按固定 Rust reader 的 raw leaf dot-label 预算核对，并集 missing=0、added=0；其广告411634个 canonical predicates、1260199 canonical labels 与652813个 raw leaves、1835979 labels 仅为该历史输入证据。每片最多250000条、500000实际 dot labels、每条128 labels、2048 UTF-8 bytes，以及64 MiB输入/文本和256 MiB解压上限继续约束新输入。独立 host reader 使用 Rust1.93，App 锁定 Rust1.98.1；历史 reader、并集与该历史批次 Node 结果均不代替新包实际 allPinned QuickJS/JNI、Meow compiler、Android和APK验收。

**许可证、署名与证据：** 流程与 README 均为只读参考；[历史 README](https://github.com/IvanSolis1989/Smart-Config-Kit/blob/18a676345de86af38f511b8137add605e0a59588/README.md) 保留历史身份。上一版 Lite `v6.0.20-meow.3` 生产源码固定于 `70d4ddbe0b6d52af7acbd503ff1bf556a3bddacd`，112115 字节 / SHA-256 `217a4d7ecfb56d99cbb79148159ee636b882af5520c4ad7b6c6c870405f938cb`；较早 Lite 联调基线 `89abb221a157acc98d6b52c85583e6b5a5b2742b` 保留为独立历史来源，同 SHA，不再作为当前生产脚本身份。历史 Lite 固定脚本为 [`v6.0.21-meow.7`](https://github.com/IvanSolis1989/Smart-Config-Kit/blob/c18c314d94206eb6724d235ca0d590c3e14e9121/Meow%E5%86%85%E6%A0%B8%E7%B3%BB/Aerove%20Lite/AeroveLite%28meow%29.js)，来源 JSON 与[固定 README](https://github.com/IvanSolis1989/Smart-Config-Kit/blob/c18c314d94206eb6724d235ca0d590c3e14e9121/README.md) 同步；旧 `dba122` / `v6.0.20-meow.5` 为116534字节 / SHA-256 `c80118f8fad6f86ab17a6e2b2ecd9ed8dfe5e15ea27ab6f6d72e8a1b6b9a71a8`，旧 `v6.0.20-meow.4` / `23a2c93b6cba799b83f51e56f95b7f378b425503` 仍保留历史。README 声明 MIT，固定树未发现独立 LICENSE/COPYING/NOTICE 正文，不补造许可；第三方规则仍遵循各自来源声明，不重许可。运行时更新地址仍指向 `refs/heads/main`，与固定打包来源分开记录。

第三方规则与数据库继续保留各自来源和许可约束，不视为 SCK 原创或推定采用 MIT；实际聚合规则来源沿用固定历史树中的[来源账本](https://github.com/IvanSolis1989/Smart-Config-Kit/blob/89abb221a157acc98d6b52c85583e6b5a5b2742b/rulesets/generated/source-ledger.json)和[聚合清单](https://github.com/IvanSolis1989/Smart-Config-Kit/blob/89abb221a157acc98d6b52c85583e6b5a5b2742b/rulesets/generated/fused/manifest.json)，保留各数据源声明许可及未核状态，不推定重新授权。

历史标准版原样采用 `v6.0.21-flclash.25`，内置于 `apps/aerove/assets/data/smart-config-kit-flclash.js`；[固定上游文件](https://github.com/IvanSolis1989/Smart-Config-Kit/blob/66a5eb6034bae4f2bda905669de788a418cacd9a/Mihomo%E5%86%85%E6%A0%B8%E7%B3%BB/FlClash/FlClash%28mihomo%29.js)为156065字节、Git blob `02ac2030b0a190958ed590fc6475f83132aa1c4f`、SHA-256 `f33ea7ef24043899d734f3174000b87f4f620cd35c4328af484c32775ea062bc`。上一版 `v6.0.21-flclash.24` / `3971964b4089b38c6a1233537e1cf2e44bf2be4d` 的149434字节、blob `9dc3bb723779f835f94d0267aac401c735a2ac71`、SHA-256 `8bbbe11ca809c1c49e56919e4aef4d4480683a7c9d843bd8875947d6c4cd9d9e`保留历史。旧 `v6.0.20-flclash.23` / `70d4ddbe0b6d52af7acbd503ff1bf556a3bddacd` 的149441字节、blob `65beff76d400f51d21686b04b09ccc40df6e620e`、SHA-256 `0f8c6d3c6385e2a22b6435a5ade37c6236f376531749bf446642ce481977f6ec`保留历史。跟随主线的[更新地址](https://raw.githubusercontent.com/IvanSolis1989/Smart-Config-Kit/refs/heads/main/Mihomo%E5%86%85%E6%A0%B8%E7%B3%BB/FlClash/FlClash%28mihomo%29.js)与固定打包身份分开。已知旧官方地址仅迁移 URL 元数据，保留用户正文、关联、自定义来源和删除状态；客户端不手改上游生成脚本。该历史批次标准版两份 DNS 用例与完整配置均以固定输入实际执行66a5新脚本，保存读回结果与397前像相同；每份配置含38个实际非空组、168条规则、149个 provider，组、规则及 provider 引用闭合。固定上游融合 manifest 将 FCM 来源映射到 `scki-fused-031-google`，该历史批次该段三条规则均指向 Google 服务；Lite 复用前述既有独立证据。新版本增加显式 `hosts-only` 模式，随包默认仍为 `adaptive`；主线 Raw 与固定快照字节相同。这些离线结果不代替 QuickJS、完整 App 或真实网络验收。

#### [tun-rs/tun-rs](https://github.com/tun-rs/tun-rs)

**固定版本 / revision：** `d0f764c135a34ad92360462f89a40b59f373cc06`

**用途与采用方式：** Lite clash-rs核心能力审计中，只读核对Unix异步设备/已打开fd保护边界；未新增独立依赖

**许可证、署名与证据：** MIT；`docs/aerove-lite/core/clash-rs-audit.md`

#### [Arc-blroth/memory-stats](https://github.com/Arc-blroth/memory-stats)

**固定版本 / revision：** `431e74654c27ec38a6f7d19c186bec42c2a938b8`

**用途与采用方式：** Lite核心审计中只读核对内存统计实现；未新增依赖

**许可证、署名与证据：** MIT；`docs/aerove-lite/core/clash-rs-audit.md`

#### [meow-rs/meow-rs](https://github.com/meow-rs/meow-rs)

**固定版本 / revision：** Lite 当前固定官方 `Prerelease-Alpha` / [`965877fa7674d28e8d6c1ffee05103c20b54ca12`](https://github.com/meow-rs/meow-rs/commit/965877fa7674d28e8d6c1ffee05103c20b54ca12)，与 `apps/aerove-lite/meow-native/source.json` 一致；MIT，归档 SHA256 `ec440cc166cd40a9f828e650db3952982efe6587efc0bd3dfd902e8e7509b687`。上一稳定回滚锚为 `v0.33.3` / [`431797e00eb5118e5f69f3d3726cc41217fbaba5`](https://github.com/meow-rs/meow-rs/commit/431797e00eb5118e5f69f3d3726cc41217fbaba5)，归档 SHA256 `cbb1a552644fa83757985758f911cf1adf8ccc773d8cd0a767cf55cc0a1a5848`；此前 `v0.31.3` / `2bfa4e992b7a2d1910da3f0cb4eb62a63e19fb0a` 为更早历史版本。

**用途与采用方式：** Lite 当前以 Alpha 为固定核心源，并从其 33 个提交选择性整合到 native runtime；核心源码版本身份、AEROVE patch/metadata 与实际构建验收分开追踪。稳定回滚锚 `v0.33.3` / `431797e00eb5118e5f69f3d3726cc41217fbaba5` 及其配套源、补丁、metadata、lock 保留在 `d04499fe95579063f88bb7a293326a7095b0dbe3`；恢复时成套回退，不能只改 `source.json`。Alpha 的 TUIC v5（不含 v4）、fake-IP 持久化、`health-check-lazy`、Surge 规则源和 Linux TProxy 能力均须按本地 feature 与 CI 验证；完整 App CI 待验收，真机测试暂缓。

大规则元数据、独立资源验证与准备预检共用该固定 Core 的严格 MRS matcher 工厂；Lite 三个官方 MRS 宿主上下文现均接线按用户决定执行 250,000 条设备保护准入（USER-DECISIONS 4–9；handoff §83、§216），并执行单条 2,048 字节、每条 128 个逻辑标签、总逻辑标签 500,000 限制。host123（run 40320087571，源 `bd83a3f5`）的 Core 32 命令/179 命中全部 exit 0，Native 42 targets 全部通过；整次 run 唯一失败为两道 rustfmt 门，真实 formatter 输出的三文件修正已进入 pref9，host124原run/job仍因旧consumer表31/32不匹配失败；独立修复已在 `d1c0c47d` 整合，保留原31批准项并追加明确批准项。44项Python测试通过；原sealed receipt（SHA-256 `391719e99f0bd00632139990dc6d9d8779a984d834c8c938cecd28134000323c`）已在修复后consumer下只读重放并接受，receipt/source/run/attempt未修改，Core 32/179、format/compile/feature/source/lock证明与原receipt匹配。该原run回放不改写host124 job失败，也不是新source验收；新source完整App CI仍待运行。411,634 和 345,000 条旧样本现为 Core-only 阳性、App 四入口精确拒绝；另有 100,000 条长文本/300,000 标签 fixture 通过 Core strict matcher 后被 App 四入口按 64 MiB 拒绝。Core 官方 MRS 解压输出上限 256 MiB 是解码字节边界，不替代宿主准入，也不同于历史 `MRS!` 格式的 64 MiB 展开预算；Core 二进制表借用、两个采样索引合计最多 1,000,001 `usize`；这是解析器分配边界，不证明整 FD 逐条流式处理，也不证明 RSS 或 Android 设备内存行为。宿主回归另原样复用[固定 MRS 测试编码器](https://github.com/meow-rs/meow-rs/blob/727ddcd06f592e2f12c5222c4de6cce328df808c/crates/meow-rules/src/mrs_parser.rs)的六个 helper 至 `apps/aerove-lite/meow-native/tests/support/upstream_mrs.rs`，只调整模块导入与两个测试入口可见性；保留 Max Lv 的完整 MIT 通知。测试运行时生成受控 `.test` 域名数据，不把第三方聚合规则作为本仓二进制夹具。生产解析仍由真实 Core 完成；新增精确 zstd 依赖仅用于测试，实际锁解析和 Android 资源验收分别记录。 Lite 路由/provider 来源复核另只读核对同一固定 Core 的 Tunnel、NetworkContext、internal HTTP 与 TLS 接口契约（[固定源码树](https://github.com/meow-rs/meow-rs/tree/727ddcd06f592e2f12c5222c4de6cce328df808c)）；Aerove overlay 的 `dial_tcp_observed` 与所有权 hook 属本项目适配，不宣称为上游 API。

累计快照在同一固定 `727ddcd06f592e2f12c5222c4de6cce328df808c` / MIT 来源的 Statistics owner 增加一次性 counter UUID；通过现有 Native 私有控制端与共享 Core API 读取 all/proxy 两种持续累计 scope。没有复制未发布 Android ledger、没有新增轮询或把可变 coreEpoch 当计数周期；不承诺已退休 session 的最终尾值。

启动 DNS 适配继续维护在 `meow-native/patches/full-runtime.patch`：保留 `proxy-server-nameserver` 的 typed bootstrap cause；Android owned loader 在缺省 bootstrap 时使用捕获的物理 DNS（保留端口与 IPv6 scope ID），断网不查询系统或公共回退。显式默认解析器与 policy 的既有 IP 主解析器优先级不变；IP 字面量 DoH/DoT bootstrap 复用固定 Core 的协议客户端，不降级 UDP/53。离线验证沿用仅结构检查的不可路由占位，真实运行不使用该占位。Kotlin provider 依赖捕获按同版 `NameServerEntry::parse` 区分 plain `#proxy` 与加密 `#SNI`，并保留列表 policy 和完整代理名称。以上为 Aerove 宿主适配，不新增依赖或升级上游版本；宿主回归与完整 Android 验收分别记录。

**许可证、署名与证据：** MIT；[固定 LICENSE](https://github.com/meow-rs/meow-rs/blob/2bfa4e992b7a2d1910da3f0cb4eb62a63e19fb0a/LICENSE) 原始 SHA256 `b7a39018faacfd98597da373045fbacf2c3f134fd755e553894a6a9adad38db5`；[固定 Cargo.toml](https://github.com/meow-rs/meow-rs/blob/2bfa4e992b7a2d1910da3f0cb4eb62a63e19fb0a/Cargo.toml)。

固定核心订阅处理另核对 `crates/meow-config/src/subscription.rs` 的贡献追踪与移除语义。其同名远端覆盖及远端规则前插不适合保留合集主配置；本项目复用既有客户端命名与引用处理，不接入核心另一套定时刷新，也不使用 `strict=false` 跳过一般解析错误。

2026-12-15 历史记录：当时核对稳定版 `v0.31.3` / `2bfa4e992b7a2d1910da3f0cb4eb62a63e19fb0a` 与 rolling Alpha `e82adf4b195a90fce43a7742de7eb059953a9744`。独立分支曾将 Lite 固定核心升级到 v0.31.3；Host-only Linux CI 与真实 Android 验收各自记录。该历史合并不替代当前 Alpha 源的验证。

当前 `Prerelease-Alpha` 源的 33 个选择性整合提交包括 TUIC v5 解析与适配（[TUIC parser](https://github.com/meow-rs/meow-rs/blob/965877fa7674d28e8d6c1ffee05103c20b54ca12/crates/meow-config/src/proxy_parser/tuic.rs)，不支持 TUIC v4）、双栈 fake-IP 持久化（[fake-IP store](https://github.com/meow-rs/meow-rs/blob/965877fa7674d28e8d6c1ffee05103c20b54ca12/crates/meow-dns/src/fakeip.rs)）、`health-check-lazy`（[config source](https://github.com/meow-rs/meow-rs/blob/965877fa7674d28e8d6c1ffee05103c20b54ca12/crates/meow-config/src/lib.rs)，default true 并传递给组/provider）、Surge named rule sources（[spec](https://github.com/meow-rs/meow-rs/blob/965877fa7674d28e8d6c1ffee05103c20b54ca12/docs/specs/surge-modules.md)）和 Linux 的真实 TProxy TCP shorthand（[platform test](https://github.com/meow-rs/meow-rs/blob/965877fa7674d28e8d6c1ffee05103c20b54ca12/crates/meow-config/tests/config_test.rs)）。Alpha 的 Surge modules / HTTPS MITM 源码存在；`meow-http` 的 [JavaScriptCore gating](https://github.com/meow-rs/meow-rs/blob/965877fa7674d28e8d6c1ffee05103c20b54ca12/crates/meow-http/src/lib.rs) 只在 macOS/iOS 编译，因此 Android HTTPS session 脚本处理当前未启用，不能表述成上游全面缺少 HTTPS/MITM。

`source.json` 当前 tag/commit 为 `Prerelease-Alpha` / `965877fa7674d28e8d6c1ffee05103c20b54ca12`，归档 SHA256 `ec440cc166cd40a9f828e650db3952982efe6587efc0bd3dfd902e8e7509b687`，MIT。Lite 产品候选为 `0.4.0-beta.2+48`；CI 待验收，真机验证暂缓。Naive 与 Sudoku v2 的字段适配不等于协议已经进入 Lite 编译能力表。

#### [mihomo-party-org/clash-party](https://github.com/mihomo-party-org/clash-party)

**固定版本 / revision：** `v2.0.4` / `ac294fed972c0c25c641abe603c3a6fe709dfdb3`

**用途与采用方式：** 只读参照 `scripts/prepare.mjs` 与 `src/main/resolve/server.ts` 的 Sub-Store 集成。该版构建下载上游 latest，没有锁定实际捆绑的 Sub-Store；其 Node Worker 后端不直接引入 Android，未复制源码或新增依赖。

**许可证、署名与证据：** GPL-3.0；[固定 LICENSE](https://github.com/mihomo-party-org/clash-party/blob/ac294fed972c0c25c641abe603c3a6fe709dfdb3/LICENSE)。

#### [sub-store-org/Sub-Store](https://github.com/sub-store-org/Sub-Store)

**固定版本 / revision：** `2.44.4` / `ae85aa63b0c1699dafde0894a0a1c29d24d5af51`

**用途与采用方式：** 只读参照节点过滤、字段操作，以及 `scripts/demo.js` 的 `produceArtifact` / `includeRaw` 来源保留与合集流水线。其 Mihomo 能力表包含 Mieru，不能作为 Meow 能力表。未复制 AGPL 代码、执行外部脚本或引入 Node 服务；本项目沿用已有配置解析和引用重写。

**许可证、署名与证据：** AGPL-3.0；[固定 LICENSE](https://github.com/sub-store-org/Sub-Store/blob/ae85aa63b0c1699dafde0894a0a1c29d24d5af51/LICENSE)。

#### [MetaCubeX/ClashMetaForAndroid](https://github.com/MetaCubeX/ClashMetaForAndroid)

**固定版本 / revision：** `v2.11.36` / `043a6072225405b285a73e3d7b7e53431ccfc04`

**用途与采用方式：** 只读参照 `ProfileProcessor.kt` 的暂存、抓取校验与成功后提交顺序。其单配置更新不能替代静态节点清洗和多订阅合集；未复制源码或引入依赖。

**许可证、署名与证据：** GPL-3.0；[固定 LICENSE](https://github.com/MetaCubeX/ClashMetaForAndroid/blob/043a6072225405b285a73e3d7b7e53431ccfc04/LICENSE)。

#### [meow-rs/meow-android](https://github.com/meow-rs/meow-android)

**固定版本 / revision：** `4740012bf0efdb8bae8fbeeefaf4937dfa309f26`；该参考自身 Meow 依赖仍为 `v0.26.0`

**用途与采用方式：** 已逐 Git blob 核查 14 份原文件；Lite Android JNI、socket protect、TUN FD、配置装配、网络切换、订阅及 NDK/CMake 实现参照；不照搬删监听/sniffer、公共 DNS fallback 或未等待退出的路径，不作为已验收实现

订阅与计量另只读参照未发布主线 `6012d3a3bee2440c62a172c0cdc74c08081c5839` 的 `SubscriptionService.kt`、`DailyTrafficRecorder.kt` 和 `VpnStateRepository.kt`：下载校验后替换单条订阅，核心累计值经串行差分写入设备日账本。其没有多订阅合集或明确的核心 epoch，设备日累计不能当作机场账单或订阅归因。未复制源码、未引入 Room 或额外轮询。

**许可证、署名与证据：** MIT；[固定提交 LICENSE](https://github.com/meow-rs/meow-android/blob/4740012bf0efdb8bae8fbeeefaf4937dfa309f26/LICENSE)，SHA256 `9efa36b633149025223074bc471560d9aec5111d31a874d133cb1e1eec38f59e`；实际采用桥接另保原始署名与许可

#### [sunO2/GStore](https://github.com/sunO2/GStore)

**固定版本 / revision：** `0fed7b121b45f26df1f8e57a266295a5d5e9b31a`；实际 Meow `0.21.2` 固定 `0e718f587442caaac00b221efc91c84907aeb0e0`

**用途与采用方式：** 第三方完整 Android 产品源码参考：VpnService、JNI protect、TUN duplicate FD、停止与订阅抓取；未复制其动态模块宿主、缺 service 时放行或限时退出规则。发布包来源与检查 main 不同，不冒称已验证设备行为

**许可证、署名与证据：** GPL-3.0；[固定 LICENSE](https://github.com/sunO2/GStore/blob/0fed7b121b45f26df1f8e57a266295a5d5e9b31a/LICENSE)，保留原许可与版权；本次只读参照

#### [libnyanpasu/clash-nyanpasu](https://github.com/libnyanpasu/clash-nyanpasu)

**固定版本 / revision：** `730ad00c18c067b4b0fe7f1e749387cf57d1a8dc`；实际 Meow release 配置 `v0.26.1`

**用途与采用方式：** 真实桌面产品的核心资产选择、API 接入和生命周期参照；不改变标准版官方 Mihomo 约定，也不把外置进程接口当 Android JNI

**许可证、署名与证据：** GPL-3.0；保留固定来源与原许可，本次只读参照

#### [libnyanpasu/nyanpasu-runtime](https://github.com/libnyanpasu/nyanpasu-runtime)

**固定版本 / revision：** 客户端实际子模块 `4eccc555490a5edcf5d8db63c487dc82b2c19bf4`；core-manager `1.0.1`

**用途与采用方式：** 已核进程停止确认、PID 归属、转发任务 abort 后 await、DNS 恢复及 Meow API DTO；桌面实现参考，未引入依赖或迁移 Android owner

**许可证、署名与证据：** GPL-3.0；保留原许可及署名，本次只读参照

#### [richerfu/Paws](https://github.com/richerfu/Paws)

**固定版本 / revision：** `81c4a259a6d409e06fd8c17663d8dd7157a1506f`；Meow `0.22.0` 加六份 vendor patch；原 crate provenance `4a11f74fb8bc0feb3365bee7ee02dcf97452afa4`

**用途与采用方式：** HarmonyOS 嵌入客户端源码参考：TunSession stop/join、generation、公开 meow-api 路由及物理 DNS/protect；未复制平台 N-API、产品状态或整体 vendor fork

**许可证、署名与证据：** MIT；vendor 原 Max Lv MIT 署名保留，本次只读参照

#### [gucoi/S](https://github.com/gucoi/S)

**固定版本 / revision：** `4b9220bb88bc3c874e6f345946503084a1fd39a8`；Meow 依赖固定 `7c43cbbedc5c665ebeda1e55a50afcfdb373ccf0`

**用途与采用方式：** 已检查 Tauri/macOS 协议适配源码和 ADR；透明 DNS/UDP/QUIC 与许可证据不足，未复制或采用，保留排除依据

**许可证、署名与证据：** 本次未核得适用根许可证；不据此宣称上游无许可证，不复制源码

#### [meow-rs/meow-ios](https://github.com/meow-rs/meow-ios)

**固定版本 / revision：** `a32df0ba845d706659cb531aa9250e769011f651`

**用途与采用方式：** 官方客户端检索参考：核查仓库结构、平台和许可；未移植 iOS 网络扩展或称其为 Android SDK

订阅转换另核对 `v2.0.0` / `fe288b1eea60fb9a2da18a0749cce1ca0bd538f7` 的 `core/rust/meow-ios-ffi/src/subscription.rs`。其 URI 转 YAML 可作格式转换参考，Clash YAML 原样验证不能替代 Lite 的协议过滤与合集；未复制源码。

**许可证、署名与证据：** MIT，Max Lv；[固定 LICENSE](https://github.com/meow-rs/meow-ios/blob/a32df0ba845d706659cb531aa9250e769011f651/LICENSE)；未复制源码

#### [madeye/BaoLianDeng](https://github.com/madeye/BaoLianDeng)

**固定版本 / revision：** `10cffd10b15d485f2377607d055b01700b04c58b`

**用途与采用方式：** 检索候选的平台排除参考：Swift/macOS 产品，不能当第三方 Android 客户端；未复制源码

**许可证、署名与证据：** MIT，Max Lv；[固定 LICENSE](https://github.com/madeye/BaoLianDeng/blob/10cffd10b15d485f2377607d055b01700b04c58b/LICENSE)

#### [dalek-cryptography/subtle](https://github.com/dalek-cryptography/subtle)

**固定版本 / revision：** `subtle 2.6.1` / `13c2bddecc57b384dee18652358fb23172facb8a2c51ccc10d74c157bdea3292`

**用途与采用方式：** Meow-native API token 使用 constant-time equality；直接采用，已在成功 host 13 例图中验证。

**许可证、署名与证据：** BSD-3-Clause；成功桥接 Cargo.lock checksum 对应 固定 crates.io 源码包；crate `LICENSE` SHA-256 与成功 `meow-native/Cargo.lock` 核对；原始声明保留于 registry 源包。

#### [tokio-rs/tracing](https://github.com/tokio-rs/tracing)

**固定版本 / revision：** `tracing 0.1.44` / `63e71662fa4b2a2c3a26f570f037eb95bb1f85397f3cd8076caed2f026a6d100`；`tracing-subscriber 0.3.23` / `cb7f578e5945fb242538965c2d0b04418d38ec25c79d160cd279bf0731c8d319`

**用途与采用方式：** Meow-native API 请求日志层和 subscriber 配置；同仓库两个直接 crate 一行登记，已在成功 host 13 例图中验证。

**许可证、署名与证据：** MIT；各 固定 crates.io 源码包 Cargo.toml metadata 与 LICENSE hash 与成功 `meow-native/Cargo.lock` 核对；原始声明保留于 registry 源包。

#### [rust-lang/futures-rs](https://github.com/rust-lang/futures-rs)

**固定版本 / revision：** `futures 0.3.34` / `9a31d2a3fbaaeb2af2368bbdd904aa8e812d3c04a1ee10d3171f52d556e5d0a3`

**用途与采用方式：** 成功 [Run13](https://github.com/IvanSolis1989/Aerove/actions/runs/39985950525) 锁2510fedd中为普通直接依赖；Driver采用 FutureExt/SinkExt/StreamExt，原api_lifecycle测试用途保留。34项host通过，尚非该图Android验收。

**许可证、署名与证据：** MIT OR Apache-2.0；固定源码包 Cargo.toml metadata 与两份 LICENSE 文件 hash 与成功 `meow-native/Cargo.lock` 核对；原始声明保留于 registry 源包。

#### [snapview/tokio-tungstenite](https://github.com/snapview/tokio-tungstenite)

**固定版本 / revision：** `tokio-tungstenite 0.29.0` / `8f72a05e828585856dacd553fba484c242c46e391fb0e58917c942ee9202915c`

**用途与采用方式：** API lifecycle integration test 连接 WebSocket；dev-dependency，成功 host 13 例图使用。

**许可证、署名与证据：** MIT；固定源码包 Cargo.toml metadata 与 LICENSE hash 与成功 `meow-native/Cargo.lock` 核对；原始声明保留于 registry 源包。

#### [hyperium/hyper](https://github.com/hyperium/hyper)

**固定版本 / revision：** `hyper 1.12.0`；registry checksum `2c3e324da4c95177d6291d4c8730197c0d1822f8a9766814a4a44fa5ab797c9c`（Cargo.lock）

**用途与采用方式：** Meow-native 的本地 HTTP/1 server connection；直接依赖并复用既有 API，未复制其实现。

**许可证、署名与证据：** MIT；官方 crates.io 精确版本元数据仓库/许可字段，`apps/aerove-lite/meow-native/Cargo.lock` 的 registry checksum 对应原始源码包

#### [hyperium/hyper-util](https://github.com/hyperium/hyper-util)

**固定版本 / revision：** `hyper-util 0.1.21`；registry checksum `ddc03d96684f9226b8a787cdb71488417b53ab5ea8fdb1dac946cb9431cc8bff`（Cargo.lock）

**用途与采用方式：** Meow-native 将 Tokio listener/service 桥接到 Hyper；直接依赖并复用既有 API，未复制其实现。

**许可证、署名与证据：** MIT；官方 crates.io 精确版本元数据仓库/许可字段，`apps/aerove-lite/meow-native/Cargo.lock` 的 registry checksum 对应原始源码包

#### [jni-rs/jni-rs](https://github.com/jni-rs/jni-rs)

**固定版本 / revision：** `jni 0.22.4`；registry checksum `5efd9a482cf3a427f00d6b35f14332adc7902ce91efb778580e180ff90fa3498`

**用途与采用方式：** Meow 桥接直接依赖；[Run17](https://github.com/IvanSolis1989/Aerove/actions/runs/39994659739) 的 ARM64/x86_64 原 ELF 已定义 7 个 Runtime 与 4 个 Script JNI，56 项宿主测试通过。下一批 UA、能力与四类校验扩展仍待新图编译，不能借 11 符号证明完整 APP、ART 或新 18 符号。

**许可证、署名与证据：** MIT OR Apache-2.0；官方 crates.io 精确版本元数据及桥接 Cargo.lock 核实；该 crate 原包没有独立 LICENSE 文件的事实保留，不虚构文件哈希。

#### [Amanieu/parking_lot](https://github.com/Amanieu/parking_lot)

**固定版本 / revision：** `parking_lot 0.12.5`；registry checksum `93857453250e3077bd71ff98b6a65ea6621a19bb0f559a85248955ac12c45a1a`（Cargo.lock）

**用途与采用方式：** Meow-native runtime owner/session 的同步 Mutex；直接依赖并复用既有 API，未复制其实现。

**许可证、署名与证据：** MIT OR Apache-2.0；官方 crates.io 精确版本元数据仓库/许可字段，`apps/aerove-lite/meow-native/Cargo.lock` 的 registry checksum 对应原始源码包

#### [serde-rs/serde](https://github.com/serde-rs/serde)

**固定版本 / revision：** `serde 1.0.229`；registry checksum `4148590afebada386688f18773da617792bf2ef03ffc1e4cbd2b1d45b023e0ba`（Cargo.lock）

**用途与采用方式：** Meow-native runtime 响应结构使用 Serialize；直接依赖并复用既有 API，未复制其实现。

**许可证、署名与证据：** MIT OR Apache-2.0；官方 crates.io 精确版本元数据仓库/许可字段，`apps/aerove-lite/meow-native/Cargo.lock` 的 registry checksum 对应原始源码包

#### [serde-rs/json](https://github.com/serde-rs/json)

**固定版本 / revision：** `serde_json 1.0.154`；registry checksum `e7e9cc8b1b85264074fbcc02a88680c4096b1e47df8f739dceb03bf482f04bd6`（Cargo.lock）

**用途与采用方式：** 直接 JSON 依赖；代表链测试实际解码私有运行快照，响应由 Axum/Serde 序列化；未复制其实现。

**许可证、署名与证据：** MIT OR Apache-2.0；官方 crates.io 精确版本元数据仓库/许可字段，`apps/aerove-lite/meow-native/Cargo.lock` 的 registry checksum 对应原始源码包

#### [dtolnay/serde-yaml](https://github.com/dtolnay/serde-yaml)

**固定版本 / revision：** `serde_yaml 0.9.34+deprecated`；registry checksum `6a8b1a1a2ebf674015cc02edccce75287f1a0130d394307b36743c2f5d504b47`（Cargo.lock）

**用途与采用方式：** Meow-native runtime 解析 YAML 配置并检查字段；直接依赖并复用既有 API，版本原样记录其 +deprecated 后缀。

**许可证、署名与证据：** MIT OR Apache-2.0；官方 crates.io 精确版本元数据仓库/许可字段，`apps/aerove-lite/meow-native/Cargo.lock` 的 registry checksum 对应原始源码包

#### [MFSGA/AChimera](https://github.com/MFSGA/AChimera)

**固定版本 / revision：** 只读查阅公开项目；无产品依赖

**用途与采用方式：** Android Rust代理客户端形态与限制调查，未采用其实现

**许可证、署名与证据：** GPL-3.0；`docs/research/android-core-decision.md`

#### [chrisbanes/haze](https://github.com/chrisbanes/haze)

**固定版本 / revision：** `2.0.1` / `347c67a1f190b71f439f3b9ca7ffb326d0044629`

**用途与采用方式：** 液态玻璃库对比；检查Glass、形状和Shader API，未进入产品依赖或复制代码

**许可证、署名与证据：** Apache-2.0；`docs/research/rendering/haze.md`、`docs/research/rendering/library-selection.md`

#### [belinwu/cloudy](https://github.com/belinwu/cloudy)

**固定版本 / revision：** `0.7.1`；只读源码锚点 `e3ffd8e957b2a29832c287a95665ecc540e9c7eb`

**用途与采用方式：** 玻璃渲染与多层捕获路径比较，未进入产品依赖或复制代码

**许可证、署名与证据：** Apache-2.0；`docs/research/rendering/native-alternatives.md`、`library-selection.md`

#### [BuildItCode/LiquidGlass](https://github.com/BuildItCode/LiquidGlass)

**固定版本 / revision：** `v0.8.2`；只读源码锚点 `3e30a2300ce471f8b44497df87b93beb24fc6f5e`

**用途与采用方式：** Android玻璃捕获层级与GPU背景采样比较；未采用，完整AAR/许可证据在原评估中待核

**许可证、署名与证据：** 许可证尚未由该评估证实；`docs/research/rendering/library-selection.md`、`native-alternatives.md`

#### [Dimezis/BlurView](https://github.com/Dimezis/BlurView)

**固定版本 / revision：** 未固定release/commit

**用途与采用方式：** 仅作底层View模糊能力比较，未采用，也未据此复制代码

**许可证、署名与证据：** Apache-2.0（上游）；`docs/research/rendering/library-selection.md`

#### [skeeto/hash-prospector](https://github.com/skeeto/hash-prospector)

**固定版本 / revision：** `396dbe235c94dfc2e9b559fc965bcfda8b6a122c`

**用途与采用方式：** 两版灵动极光运动的旋转变速、块起始航向和块内游走抽取散列采用 README 公布的 `lowbias32`（移位 16/15/16，乘数 `0x7feb352d`、`0x846ca68b`），在 Dart 和 Kotlin 中按 32 位掩码改写；未新增依赖

**许可证、署名与证据：** Unlicense（公有领域）；[固定 README](https://github.com/skeeto/hash-prospector/blob/396dbe235c94dfc2e9b559fc965bcfda8b6a122c/README.md)、[UNLICENSE](https://github.com/skeeto/hash-prospector/blob/396dbe235c94dfc2e9b559fc965bcfda8b6a122c/UNLICENSE)

#### [Cyan4973/xxHash](https://github.com/Cyan4973/xxHash)

**固定版本 / revision：** `v0.8.4` / `c87183a77d67f7d37e3d2d1b7eaac5e7c695e4f0`

**用途与采用方式：** 灵动极光运动散列用 `XXH_PRIME32_1`（`0x9E3779B1`）与 `XXH_PRIME32_2`（`0x85EBCA77`）两个奇数乘数混合块、抽取或节点序号与盐值；只采用常量，未复制算法或新增依赖

**许可证、署名与证据：** BSD-2-Clause，`Copyright (c) 2012-2021 Yann Collet`；[固定 xxhash.h](https://github.com/Cyan4973/xxHash/blob/c87183a77d67f7d37e3d2d1b7eaac5e7c695e4f0/xxhash.h#L2922-L2923)、[LICENSE](https://github.com/Cyan4973/xxHash/blob/c87183a77d67f7d37e3d2d1b7eaac5e7c695e4f0/LICENSE)

#### [Lakr233/ColorfulX](https://github.com/Lakr233/ColorfulX)

**固定版本 / revision：** `025be056e59a62d06c6867ad65a7cb03fc63baf1`

**用途与采用方式：** 灵动极光平移只读参照 `Sources/ColorfulX/SpeckleAnimationRandomDirector.swift` 的随机目标点与方向持续思路；其逐帧 deltaTime 弹簧积分和无种子随机不满足两版同种子、按块确定性求值，未复制实现或新增依赖

**许可证、署名与证据：** MIT，`Copyright (c) 2025 GitHub@Lakr233`；[固定源码](https://github.com/Lakr233/ColorfulX/blob/025be056e59a62d06c6867ad65a7cb03fc63baf1/Sources/ColorfulX/SpeckleAnimationRandomDirector.swift)、[LICENSE](https://github.com/Lakr233/ColorfulX/blob/025be056e59a62d06c6867ad65a7cb03fc63baf1/LICENSE)

#### [Cindori/FluidGradient](https://github.com/Cindori/FluidGradient)

**固定版本 / revision：** `9ddda4cf23671ef0228e88681ec6210cb3e0d7f7`

**用途与采用方式：** 只读对照 `Sources/FluidGradient/BlobLayer.swift` 的随机点加弹簧动画与 `FluidGradientView.swift` 的定时换点节奏，作为随机航点模型参照；未复制实现或新增依赖

**许可证、署名与证据：** MIT，`Copyright (c) 2022 Cindori`；[固定源码](https://github.com/Cindori/FluidGradient/blob/9ddda4cf23671ef0228e88681ec6210cb3e0d7f7/Sources/FluidGradient/BlobLayer.swift)、[LICENSE](https://github.com/Cindori/FluidGradient/blob/9ddda4cf23671ef0228e88681ec6210cb3e0d7f7/LICENSE)

#### [paper-design/shaders](https://github.com/paper-design/shaders)

**固定版本 / revision：** `71be01576e8402c62ac76386bb4a7c59092e24c7`

**用途与采用方式：** 只读对照 `packages/shaders/src/shaders/mesh-gradient.ts` 中 `getPosition` 的大幅正余弦色点轨迹，作为位移幅度参照；其轨迹仍围绕中心往返，未采用，未复制代码

**许可证、署名与证据：** Apache-2.0；[固定源码](https://github.com/paper-design/shaders/blob/71be01576e8402c62ac76386bb4a7c59092e24c7/packages/shaders/src/shaders/mesh-gradient.ts)、[LICENSE](https://github.com/paper-design/shaders/blob/71be01576e8402c62ac76386bb4a7c59092e24c7/LICENSE)

#### [Nevodev/Pear-Wall](https://github.com/Nevodev/Pear-Wall)

**固定版本 / revision：** `b5dfe87ddf1b06dbab511985dc39310311b75963`

**用途与采用方式：** 只读对照 `app/src/main/assets/pearmesh/shaders/rotation.vert` 的 70/90/120 秒旋转周期与 `PearMeshGlRenderer.kt` 的两倍速模式，作为底图转速参照；多图层旋转未采用，未复制代码

**许可证、署名与证据：** Apache-2.0；[固定着色器](https://github.com/Nevodev/Pear-Wall/blob/b5dfe87ddf1b06dbab511985dc39310311b75963/app/src/main/assets/pearmesh/shaders/rotation.vert)、[LICENSE](https://github.com/Nevodev/Pear-Wall/blob/b5dfe87ddf1b06dbab511985dc39310311b75963/LICENSE)

#### [folksable/mesh_gradient](https://github.com/folksable/mesh_gradient)

**固定版本 / revision：** pub `mesh_gradient` `1.1.5` / `f8311efdd399b466356591949a1e70b9544cc181`（标准版注释最初参考时所用 revision 未留证据，不推定）

**用途与采用方式：** 两版极光冻结域扭曲沿用其流体场思路（`apps/aerove/lib/common/aurora.dart` 注释）；未复制着色器或其单独授权的噪声函数，未新增依赖。本条补登既有引用，非本次运动改动引入

**许可证、署名与证据：** MIT，`Copyright 2023 Ben Fornefeld`；着色器内嵌的 Inigo Quilez 噪声片段另标 CC BY-NC-SA 3.0，不得复制；[LICENSE](https://github.com/folksable/mesh_gradient/blob/f8311efdd399b466356591949a1e70b9544cc181/LICENSE)

#### [ben-fornefeld/mesh-gradient](https://github.com/ben-fornefeld/mesh-gradient)

**固定版本 / revision：** pub `mesh_gradient` `1.3.8` / `297b20f20587642516392bd7f08c73b8712e818f`

**用途与采用方式：** 极光运动调研只读核对 `lib/shaders/animated_mesh_gradient.frag` 的噪声驱动旋转与正弦扭曲模型（无平移）；未采用，未复制着色器或噪声函数

**许可证、署名与证据：** MIT，`Copyright 2024 Ben Fornefeld`；内嵌噪声片段另标 CC BY-NC-SA 3.0，不得复制；[固定着色器](https://github.com/ben-fornefeld/mesh-gradient/blob/297b20f20587642516392bd7f08c73b8712e818f/lib/shaders/animated_mesh_gradient.frag)、[LICENSE](https://github.com/ben-fornefeld/mesh-gradient/blob/297b20f20587642516392bd7f08c73b8712e818f/LICENSE)


#### [actions/checkout](https://github.com/actions/checkout)

**固定版本 / revision：** `11d5960a326750d5838078e36cf38b85af677262`

**用途与采用方式：** 两版 CI 拉取工作区源码。作为 GitHub Action 按固定 SHA 引用。

**许可证、署名与证据：** MIT；[固定提交 LICENSE](https://github.com/actions/checkout/blob/11d5960a326750d5838078e36cf38b85af677262/LICENSE)

#### [actions/cache](https://github.com/actions/cache)

**固定版本 / revision：** `0057852bfaa89a56745cba8c7296529d2fc39830`、`caa296126883cff596d87d8935842f9db880ef25`

**用途与采用方式：** 标准版构建及字体 fixture 缓存；本地 Flutter action 的 SDK/pub 缓存。两固定提交均由本轮 CI action `uses` 引用。

**许可证、署名与证据：** MIT；[0057852 LICENSE](https://github.com/actions/cache/blob/0057852bfaa89a56745cba8c7296529d2fc39830/LICENSE)、[caa2961 LICENSE](https://github.com/actions/cache/blob/caa296126883cff596d87d8935842f9db880ef25/LICENSE)

#### [actions/download-artifact](https://github.com/actions/download-artifact)

**固定版本 / revision：** `d3f86a106a0bac45b974a628896c90dbdf5c8093`

**用途与采用方式：** 标准版跨 job 取回同一运行的已验收构建产物。按固定 SHA 引用。

**许可证、署名与证据：** MIT；[固定提交 LICENSE](https://github.com/actions/download-artifact/blob/d3f86a106a0bac45b974a628896c90dbdf5c8093/LICENSE)

#### [actions/setup-go](https://github.com/actions/setup-go)

**固定版本 / revision：** `40f1582b2485089dde7abd97c1529aa768e1baff`

**用途与采用方式：** 两版构建 Go 辅助程序时安装 Go。按固定 SHA 引用。

**许可证、署名与证据：** MIT；[固定提交 LICENSE](https://github.com/actions/setup-go/blob/40f1582b2485089dde7abd97c1529aa768e1baff/LICENSE)

#### [actions/setup-java](https://github.com/actions/setup-java)

**固定版本 / revision：** `cf277c60eb25467037889841efdb72551f06f6c3`

**用途与采用方式：** 两版 Android 构建与验证环境安装 Java。按固定 SHA 引用。

**许可证、署名与证据：** MIT；[固定提交 LICENSE](https://github.com/actions/setup-java/blob/cf277c60eb25467037889841efdb72551f06f6c3/LICENSE)

#### [actions/upload-artifact](https://github.com/actions/upload-artifact)

**固定版本 / revision：** `ea165f8d65b6e75b540449e92b4886f43607fa02`

**用途与采用方式：** 两版 CI 上传构建收据、APK 和验证证据。按固定 SHA 引用。

**许可证、署名与证据：** MIT；[固定提交 LICENSE](https://github.com/actions/upload-artifact/blob/ea165f8d65b6e75b540449e92b4886f43607fa02/LICENSE)

#### [actions/configure-pages](https://github.com/actions/configure-pages)

**固定版本 / revision：** `983d7736d9b0ae728b81ab479565c72886d7745b`

**用途与采用方式：** 项目站点部署前启用并读取 GitHub Pages 配置。按固定 SHA 引用。

**许可证、署名与证据：** MIT；[固定提交 LICENSE](https://github.com/actions/configure-pages/blob/983d7736d9b0ae728b81ab479565c72886d7745b/LICENSE)

#### [actions/upload-pages-artifact](https://github.com/actions/upload-pages-artifact)

**固定版本 / revision：** `7b1f4a764d45c48632c6b24a0339c27f5614fb0b`

**用途与采用方式：** 把生成的项目站点打包为 Pages 产物。v4.0.0 已把内部的 `actions/upload-artifact` 固定为 `ea165f8d`，满足仓库“所有 action 固定完整 SHA”的要求；v3.0.1 仍引用 `@v4` 标签，会在作业准备阶段被拒绝。站点不含点开头文件，v4 排除这类文件不影响输出。按固定 SHA 引用。

**许可证、署名与证据：** MIT；[固定提交 LICENSE](https://github.com/actions/upload-pages-artifact/blob/7b1f4a764d45c48632c6b24a0339c27f5614fb0b/LICENSE)

#### [actions/deploy-pages](https://github.com/actions/deploy-pages)

**固定版本 / revision：** `d6db90164ac5ed86f2b6aed7e0febac5b3c0c03e`

**用途与采用方式：** 把已上传的站点产物部署到 GitHub Pages。按固定 SHA 引用。

**许可证、署名与证据：** MIT；[固定提交 LICENSE](https://github.com/actions/deploy-pages/blob/d6db90164ac5ed86f2b6aed7e0febac5b3c0c03e/LICENSE)

#### [actions/runner](https://github.com/actions/runner)

**固定版本 / revision：** `f4a774978d9562d6539be5055c17c0eb970d08df`（2026-10-23）

**用途与采用方式：** 只读核实 GitHub Actions 自定义 shell 命令模板与参数拆分；本工作流直接以 `nice` 作为首命令并传递 bash 参数，未复制或适配 runner 实现。另按 GitHub 官方 [workflow syntax](https://docs.github.com/en/actions/reference/workflows-and-actions/workflow-syntax) 核对 `command [options] {0}` 模板。

**许可证、署名与证据：** MIT；固定提交 [`LICENSE`](https://github.com/actions/runner/blob/f4a774978d9562d6539be5055c17c0eb970d08df/LICENSE)、[`ScriptHandler.cs`](https://github.com/actions/runner/blob/f4a774978d9562d6539be5055c17c0eb970d08df/src/Runner.Worker/Handlers/ScriptHandler.cs#L1303-L1317)、[`ScriptHandlerHelpers.cs`](https://github.com/actions/runner/blob/f4a774978d9562d6539be5055c17c0eb970d08df/src/Runner.Worker/Handlers/ScriptHandlerHelpers.cs#L386-L401)。

#### [actions/runner-images](https://github.com/actions/runner-images)

**固定版本 / revision：** `4f94a804ccf6254bfc5c7fd90a213db4b21794cd`（2026-10-25）；Lite AEMU 容量准备另参照 `a2d4955654f519bd5b559bffaea60d9f90156630`。

**用途与采用方式：** 只读核实 `ubuntu-24.04` 镜像说明及 Coreutils 9.4 包清单，用作 workflow `nice` 命令可用性的镜像依据；未复制、修改或依赖镜像代码。该镜像清单不证明未来某次 workflow 实际选择的镜像状态或 CPU 调度效果。

Lite225 临时 runner 磁盘耗尽后，容量准备仅参照固定安装脚本确认 .NET、GHCup、Swift、CodeQL 安装根，清理该专用 job 的四个无关预装目录；不引入第三方清理 action，不改变 Android SDK、JDK 或 AEMU 依赖。该次运行保存实际镜像、删除前后 `df/du` 与可用字节，不能以参考源码认定未来镜像版本或空间足够。来源为同一固定提交的 [dotnet](https://github.com/actions/runner-images/blob/a2d4955654f519bd5b559bffaea60d9f90156630/images/ubuntu/scripts/build/install-dotnetcore-sdk.sh)、[GHCup](https://github.com/actions/runner-images/blob/a2d4955654f519bd5b559bffaea60d9f90156630/images/ubuntu/scripts/build/install-haskell.sh)、[Swift](https://github.com/actions/runner-images/blob/a2d4955654f519bd5b559bffaea60d9f90156630/images/ubuntu/scripts/build/install-swift.sh)、[CodeQL](https://github.com/actions/runner-images/blob/a2d4955654f519bd5b559bffaea60d9f90156630/images/ubuntu/scripts/build/install-codeql-bundle.sh)；许可证仍为 MIT。

**许可证、署名与证据：** MIT；固定提交 [`LICENSE`](https://github.com/actions/runner-images/blob/4f94a804ccf6254bfc5c7fd90a213db4b21794cd/LICENSE)、[`Ubuntu2404-Readme.md` 镜像元数据](https://github.com/actions/runner-images/blob/4f94a804ccf6254bfc5c7fd90a213db4b21794cd/images/ubuntu/Ubuntu2404-Readme.md#L198-L204) 与 [Coreutils 清单](https://github.com/actions/runner-images/blob/4f94a804ccf6254bfc5c7fd90a213db4b21794cd/images/ubuntu/Ubuntu2404-Readme.md#L483-L494)。

#### [android-actions/setup-android](https://github.com/android-actions/setup-android)

**固定版本 / revision：** `9fc6c4e9069bf8d3d10b2204b1fb8f6ef7065407`

**用途与采用方式：** Lite CI 安装 Android SDK 环境。按固定 SHA 引用。

**许可证、署名与证据：** MIT；[固定提交 LICENSE](https://github.com/android-actions/setup-android/blob/9fc6c4e9069bf8d3d10b2204b1fb8f6ef7065407/LICENSE)

#### [dtolnay/rust-toolchain](https://github.com/dtolnay/rust-toolchain)

**固定版本 / revision：** `b725eda525362e7cf34af9a7243cac1e3f01a7ec`

**用途与采用方式：** 两版 CI 配置固定 Rust 工具链。按固定 SHA 引用。

**许可证、署名与证据：** MIT；[固定提交 LICENSE](https://github.com/dtolnay/rust-toolchain/blob/b725eda525362e7cf34af9a7243cac1e3f01a7ec/LICENSE)

#### [gradle/actions](https://github.com/gradle/actions)

**固定版本 / revision：** `ed408507eac070d1f99cc633dbcf757c94c7933a`

**用途与采用方式：** Lite Android CI 配置 Gradle 与缓存。按固定 SHA 引用。

**许可证、署名与证据：** MIT；[固定提交 LICENSE](https://github.com/gradle/actions/blob/ed408507eac070d1f99cc633dbcf757c94c7933a/LICENSE)

#### [nttld/setup-ndk](https://github.com/nttld/setup-ndk)

**固定版本 / revision：** `ed92fe6cadad69be94a966a7ee3271275e62f779`

**用途与采用方式：** 标准版 Android 构建安装 NDK。按固定 SHA 引用。

**许可证、署名与证据：** MIT；[固定提交 LICENSE](https://github.com/nttld/setup-ndk/blob/ed92fe6cadad69be94a966a7ee3271275e62f779/LICENSE)

#### [reactivecircus/android-emulator-runner](https://github.com/ReactiveCircus/android-emulator-runner)

**固定版本 / revision：** `a421e43855164a8197daf9d8d40fe71c6996bb0d`

**用途与采用方式：** Lite CI 在 Android emulator 上运行 API 33 应用/仪器验收。按固定 SHA 引用。

当前 Flutter Android 环境另参考该固定提交的 [SDK installer](https://github.com/ReactiveCircus/android-emulator-runner/blob/a421e43855164a8197daf9d8d40fe71c6996bb0d/src/sdk-installer.ts#L49-L69)，在其他 SDK 组件安装后整体安装固定 emulator build，保留现有 AVD 与 renderer。Google [官方历史归档](https://developer.android.com/studio/emulator_archive)的 37.2.13 Linux build `16740729` 为 `349658551` 字节、SHA256 `cbc7c3cfb83220b8a0f9c513fdab557712e74d339ec19ddffa43f23350ae9bdd`；[官方发行说明](https://developer.android.com/studio/releases/emulator)记录其 GLES 宿主资源释放修复。原 run208 使用的 37.2.12/build16428233 SIGILL 终态保留，补丁是否消除该退出仍须同一原包实际复验；不把发行说明当作本项目已修复证据。安装核验原 archive 与实际二进制版本，不改写 `package.xml`，不改变 API33、SwANGLE、分辨率或画质。仅参考该固定归档安装方法，不复制 action 的其他运行策略或引入新依赖。

**许可证、署名与证据：** Apache-2.0；[固定提交 LICENSE](https://github.com/ReactiveCircus/android-emulator-runner/blob/a421e43855164a8197daf9d8d40fe71c6996bb0d/LICENSE)

#### [subosito/flutter-action](https://github.com/subosito/flutter-action)

**固定版本 / revision：** `1a449444c387b1966244ae4d4f8c696479add0b2`

**用途与采用方式：** 标准版本地 Flutter setup action 由该固定上游源码适配而来；保留 setup.sh、适配 action.yaml 并 pin 其嵌套 cache。根据现有 SOURCES.json 及本轮对照记录来源。

**许可证、署名与证据：** MIT；[固定提交 LICENSE](https://github.com/subosito/flutter-action/blob/1a449444c387b1966244ae4d4f8c696479add0b2/LICENSE)，本地 `.github/actions/flutter/SOURCES.json` 记录来源 SHA256 `329009b59300a124af69c29c9ad19d38079207d9098c76fe0b51dc79a76a2e9a`

#### [Swatinem/rust-cache](https://github.com/Swatinem/rust-cache)

**固定版本 / revision：** `d1527c8f67ef9af357290475d4af4b0fab8f12e0`

**用途与采用方式：** Lite CI Rust 编译缓存。按固定 SHA 引用。 同固定版的 [`config.ts`](https://github.com/Swatinem/rust-cache/blob/d1527c8f67ef9af357290475d4af4b0fab8f12e0/src/config.ts#L63-L121) 与 [`restore.ts`](https://github.com/Swatinem/rust-cache/blob/d1527c8f67ef9af357290475d4af4b0fab8f12e0/src/restore.ts#L38) 用于核对 input key 和 Cargo 环境构成恢复前缀；Host 使用独立行表配置 key，保留旧缓存。只读参考，不复制 action 实现。

**许可证、署名与证据：** LGPL-3.0；[固定提交 LICENSE](https://github.com/Swatinem/rust-cache/blob/d1527c8f67ef9af357290475d4af4b0fab8f12e0/LICENSE)

#### [rust-lang/rust-bindgen](https://github.com/rust-lang/rust-bindgen)

**固定版本 / revision：** `bindgen 0.72.1` / Cargo.lock checksum `993776b509cfb49c750f11b8f07a46fa23e0a1386ffc01fb1e7d343efc387895`

**用途与采用方式：** QuickJS Android 绑定的官方 target-specific clang 参数与 shlex 行为只读参考；未复制实现，Android 实际生成仍须 CI 验证

**许可证、署名与证据：** BSD-3-Clause；已成功 host 图的 metadata/lock 核对版本、仓库与许可；[固定版本源码](https://github.com/rust-lang/rust-bindgen/blob/v0.72.1/bindgen/lib.rs)

#### [KyleMayes/clang-sys](https://github.com/KyleMayes/clang-sys)

**固定版本 / revision：** `clang-sys 1.9.1` / Cargo.lock checksum `157a8ba7b480713b56f4c09fd13fc3e0a22a5dfab8097ba61cbc5feef950788a`

**用途与采用方式：** 只读确认 `LIBCLANG_PATH` 可指向实际共享库文件；本项目探测代码不复制其实现，真实加载结果单独留证

**许可证、署名与证据：** Apache-2.0；已成功 host 图的 metadata/lock 核对版本、仓库与许可；[固定版本源码](https://github.com/KyleMayes/clang-sys/blob/v1.9.1/build/common.rs)

#### [madeye/lwip](https://github.com/madeye/lwip)

**固定版本 / revision：** Meow v0.26.1 vendoring 声明固定 `5f6f0dfe025c967157ff328d94efe488852d8755`，位于 Meow `727ddcd06f592e2f12c5222c4de6cce328df808c` 的 `crates/meow-lwip`

**用途与采用方式：** Lite 采用当前 Meow 内置单 owner LwipCore；对照官方 Android 所用 dab00c540cf0606fee14ddd99cfa6ec79d33681d 分支的三项锁、PCB 和 timer 修复，实际根因均已由现有 actor 覆盖；保留当前分支变化，不回贴旧 mutex；尚无本轮 TUN/APK 验收

**许可证、署名与证据：** Rust Cargo 声明 MIT/Apache-2.0；C `COPYING` 为 BSD-3-Clause，原始 Git 字节 SHA256 `ef4aac92e05e87cd1cdc140870ed52206ba03d4a7fe46c1e11d7ffa6c87d252b`；该 vendored 子树无单独 MIT/Apache 文本，不虚构文件哈希；保留原版权与 COPYING

#### [rust-lang/libc](https://github.com/rust-lang/libc)

**固定版本 / revision：** `libc 0.2.191` / `65cd87c9a6d60536580b316ad985726104730a5151c99845f2490428ef91240a`

**用途与采用方式：** 成功 [Run13](https://github.com/IvanSolis1989/Aerove/actions/runs/39985950525) 锁2510fedd确认 cfg(unix) 直接依赖，用于私有FD与物理网络socket；34项host证据，不沿用旧图间接依赖冒新图，也不宣称Android已验。

**许可证、署名与证据：** MIT OR Apache-2.0；旧 Run6 `Cargo.lock`、官方精确版 [crates.io metadata](https://crates.io/api/v1/crates/libc/0.2.191) 与官方源包 `Cargo.toml` / LICENSE 文件证据见 `proof.json`。

#### [dtolnay/async-trait](https://github.com/dtolnay/async-trait)

**固定版本 / revision：** `async-trait 0.1.92` / `82f6aeea286b8eb4dd3431a1be1b59d290ace00f5bfd8e2a159bc2a05e2c1667`

**用途与采用方式：** physical_dns.rs 使用macro的普通直接依赖；成功 [Run13](https://github.com/IvanSolis1989/Aerove/actions/runs/39985950525) 锁2510fedd/34项host核实，替代此前仅candidate及Run9间接锁证据。

**许可证、署名与证据：** Official crates.io metadata and exact `async-trait-0.1.92` source package Cargo.toml report `MIT OR Apache-2.0`; package/license hashes in sibling `proof.json`.

#### [hickory-dns/hickory-dns](https://github.com/hickory-dns/hickory-dns)

**固定版本 / revision：** `hickory-proto 0.26.3`；原包 registry checksum `12b92608f679a6fa515dd1d15c1ff89443026e391200a2c840c7afcba482893d`；`.cargo_vcs_info.json` 固定源码 `bd37cafbdd86112a6da32878f8c9bab22e14377e`

**用途与采用方式：** physical_dns 真实 DNS 报文的直接 dev 依赖，成功 [Run13](https://github.com/IvanSolis1989/Aerove/actions/runs/39985950525) 锁已核；另只读参考 Name 规范化比较及 HTTPS AliasMode/ServiceMode 的类型语义，核对 ECH 答案的名称、类别与别名绑定，复用既有 API，未复制其实现

**许可证、署名与证据：** MIT OR Apache-2.0；精确源码包 Cargo.toml/许可及锁校验保留；[name.rs](https://github.com/hickory-dns/hickory-dns/blob/bd37cafbdd86112a6da32878f8c9bab22e14377e/crates/proto/src/rr/domain/name.rs)、[svcb.rs](https://github.com/hickory-dns/hickory-dns/blob/bd37cafbdd86112a6da32878f8c9bab22e14377e/crates/proto/src/rr/rdata/svcb.rs)

#### [rust-lang/flate2-rs](https://github.com/rust-lang/flate2-rs)

**固定版本 / revision：** 候选精确依赖 `flate2 =1.1.10`；registry checksum `6e634e2e0ebac1ee034020da1ca582e17ffe4e0f5e985823721e168928136dcb`

**用途与采用方式：** Meow 离线资源校验候选采用有界 `MultiGzDecoder`，复用旧 Lite `native/upstream/resources.rs` 的多成员 gzip 解码经验；新候选 Cargo 明确 `default-features=false, features=[rust_backend]`。成功 [Run19](https://github.com/IvanSolis1989/Aerove/actions/runs/40002589911) 锁 `333699a8…` 已固定该依赖，配置与资源目标 16 项实际通过（含 gzip 与 FIFO 回归）；该阶段全图 103 主测试及 17 个 feature 边界测试通过，尚无 APK/ART 验收。

通用 Meow 探测另参照同一校验包内 `zio::Writer`、`write::GzDecoder` 的短写、缓冲 drain、finish 和 Drop 行为，修正解码截断前缀的写入计数。复用现有解码器，保留严格读取的 CRC/解码错误；修复后的 Rust 测试单独记录，不沿用历史 Run19 的通过结论。

**许可证、署名与证据：** MIT OR Apache-2.0；官方 1.1.10 原包 SHA 与锁校验值一致；`LICENSE-MIT` SHA256 `025436edff4cfcdde17a5811fdea78892d8482efd1abdec5a17872d07a4f2112`，`LICENSE-APACHE` SHA256 `a60eea817514531668d7e00765731449fe14d059d3249e0bc93b36de45f759f2`；[MultiGzDecoder 官方文档](https://docs.rs/flate2/1.1.10/flate2/read/struct.MultiGzDecoder.html)。

#### [android/gradle-recipes](https://github.com/android/gradle-recipes)

**固定版本 / revision：** `agp-9.0` 分支固定 `449b73601ba59ae751ff76f9869f2b8461e2b9c0`；另核对 `agp-9.4` 的 `addGeneratedSourceFolder/build-logic/plugins/src/main/kotlin/CustomPlugin.kt`，Git blob `d407292ef6d056e0f0acfed9c3d82d92ea286dc1`。

**用途与采用方式：** 修复客户端预检的资产 SourceSet Provider 配置错误时，只读参照官方 `addGeneratedSourceFolder` 的 README / CustomPlugin.kt，比较 Variant 生成目录方案，实际沿用固定输出目录及原 Sync / mergeAssets 依赖。另适配 `getScopedArtifacts` 示例的公开 `ScopedArtifact.CLASSES` / `Scope` / `toGet` 接线，在 R8 前读取真实 app、AndroidTest 和依赖 classfile，生成测试调用边的精确保留规则；不引入示例插件或私有任务名推断。

独立平台 runner 的同类 SourceSet 错误复用上述固定输出目录方式，保留 Sync 生产与 Kotlin/Java 编译依赖；未关闭 AGP 的 Provider 检查。官方 Variant 生成目录示例仅作方案核对，未引入额外任务抽象；实际 Android 编译仍单独验证。

**许可证、署名与证据：** Apache-2.0；资产示例保留 AOSP 2022，scoped-artifact 适配保留 AOSP 2023 署名与许可链接于 `apps/aerove-lite/app/build.gradle.kts`；[固定资产示例](https://github.com/android/gradle-recipes/tree/449b73601ba59ae751ff76f9869f2b8461e2b9c0/addGeneratedSourceFolder)、[固定 classfile 示例](https://github.com/android/gradle-recipes/tree/449b73601ba59ae751ff76f9869f2b8461e2b9c0/getScopedArtifacts)、[AGP 9.4 API](https://developer.android.com/reference/tools/gradle-api/9.4/com/android/build/api/dsl/AndroidSourceDirectorySet)。适配另对照本项目 AGP 9.4.1 固定源码；源码核对不代替实际构建图验收。

#### [aosp-mirror/platform_frameworks_base](https://github.com/aosp-mirror/platform_frameworks_base)

**固定版本 / revision：** 固定 `1cdfff555f4a21f71ccc978290e2e212e2f8b168`；Run83 只读源码固定提交 `0d3ff311e6e80dee7fe88a2a2cfa272ce231c3c6`

原包 Surface 像素诊断另参考固定 `android-13.0.0_r1` 的 [`PixelCopy.java`](https://github.com/aosp-mirror/platform_frameworks_base/blob/android-13.0.0_r1/graphics/java/android/view/PixelCopy.java)、[`Instrumentation.java`](https://github.com/aosp-mirror/platform_frameworks_base/blob/android-13.0.0_r1/core/java/android/app/Instrumentation.java) 和 [`Surface.java`](https://github.com/aosp-mirror/platform_frameworks_base/blob/android-13.0.0_r1/core/java/android/view/Surface.java)。采用公开 Activity/SurfaceView/PixelCopy/UiAutomation API，只在独立测试 APK 的工作线程读回原尺寸 Surface，再保存同次合成画面；不调用隐藏 generation API、不改生产渲染或增加产品依赖。源码参考保留 AOSP / Apache-2.0 许可与署名，未复制框架实现；诊断不构成视觉或手机验收。

独立诊断包另参考同一固定来源的 [`InstrumentationTestRunner.java`](https://github.com/aosp-mirror/platform_frameworks_base/blob/android-13.0.0_r1/test-runner/src/android/test/InstrumentationTestRunner.java)、[`AndroidTestRunner.java`](https://github.com/aosp-mirror/platform_frameworks_base/blob/android-13.0.0_r1/test-runner/src/android/test/AndroidTestRunner.java)、[`InstrumentationTestCase.java`](https://github.com/aosp-mirror/platform_frameworks_base/blob/android-13.0.0_r1/test-base/src/android/test/InstrumentationTestCase.java) 及 [`test-runner/Android.bp`](https://github.com/aosp-mirror/platform_frameworks_base/blob/android-13.0.0_r1/test-runner/Android.bp)，采用系统提供的 JUnit3 插桩、精确方法选择和 Instrumentation 注入。仅 Surface 诊断使用纯 Java 与 provided 系统测试库，避免另一套 Kotlin/协程类覆盖已混淆原包；不复制系统 runner、不改变正式验收 runner，原始 reporter 与失败终态仍严格核验。

**用途与采用方式：** SDK 37 客户端编译修复时只读参考 Android `ActivityManager.AppTask#getTaskInfo()`：任务不存在可返回 null，采用安全访问忽略失效任务；未复制实现、未新增产品依赖。；Run83 Android capture 诊断只读参照 `ViewTreeObserver.java`（blob `5a99ab2f5bdb2ef688b398ba904147b8b2cfb96c`，范围752–779）和 `ViewRootImpl.java`（blob `a13872eef6b80ccbadb09e785dbeb14b20e493b8`，范围4209–4236、4263–4280）；未复制实现或新增依赖；同固定提交另参照 `Instrumentation.java`（blob `8984c4292023bbe21633b0aa7739c67ff10040f2`）与 `Process.java`（blob `e06e7326a8603a58c8f49397f5fa0a681a10cab2`）的受控测试退出及本进程 PID 信号路径，未复制实现

同一固定提交还只读参照 `InputShellCommand.java`、`WindowManagerShellCommand.java`、`KeyguardServiceDelegate.java`、`PhoneWindowManager.java` 和 `cmds/wm/wm`，用于 #84 Android 取图启动修正：比较同步输入注入与 WindowManager 解锁，按真实 Keyguard 状态读回确认可交互；未复制 Java 实现或新增产品依赖。

同一 `0d3ff311e6e80dee7fe88a2a2cfa272ce231c3c6` 提交另只读核对 [`libs/hwui/jni/RenderEffect.cpp`](https://github.com/aosp-mirror/platform_frameworks_base/blob/0d3ff311e6e80dee7fe88a2a2cfa272ce231c3c6/libs/hwui/jni/RenderEffect.cpp) 的 RuntimeShader 单输入绑定，用于极光前景蒙版修正；未复制实现。

Lite API 33 VPN Service stop/revoke 语义另只读参考同一固定 revision：`VpnService.java` 的 Binder `onRevoke` 默认无参 `stopSelf()` 路径、`Service.java` 的无参到 `stopSelf(-1)` 转发，以及 `ActiveServices.java` 的 `lastStartId` 门；`Vpn.java` 的 `prepare` 权限与副作用语义用于界定该入口。

固定源码身份：[VpnService.java](https://github.com/aosp-mirror/platform_frameworks_base/blob/0d3ff311e6e80dee7fe88a2a2cfa272ce231c3c6/core/java/android/net/VpnService.java) blob `1ae1b050d32fb9de385add62e2969a63f8132428` / SHA-256 `15a45a3cba6c6d339b6f1dd6d004a62e36d50149236f30e4830935cc965eb7ec`；[Service.java](https://github.com/aosp-mirror/platform_frameworks_base/blob/0d3ff311e6e80dee7fe88a2a2cfa272ce231c3c6/core/java/android/app/Service.java) blob `7635138f6cdded8a4fe7f2bbc9597d23b36d139a` / SHA-256 `0020bce4870ee209292670367260c460ce7b35b16de0d5f5f5292d5396878a4b`；[ActiveServices.java](https://github.com/aosp-mirror/platform_frameworks_base/blob/0d3ff311e6e80dee7fe88a2a2cfa272ce231c3c6/services/core/java/com/android/server/am/ActiveServices.java) blob `8368b4dfe070394c5c4e0159944d06cb6e1176e8` / SHA-256 `5ced826fdf9c89bd1c3e9f653b611f5ab951dd3ffbedc58da0fa7b36f3cea38a`；[Vpn.java](https://github.com/aosp-mirror/platform_frameworks_base/blob/0d3ff311e6e80dee7fe88a2a2cfa272ce231c3c6/services/core/java/com/android/server/connectivity/Vpn.java) blob `77d3392da99319d9b3681030b1a4afafd4fc2cb0` / SHA-256 `1125e66e495fca81d869676f3d62162efad4fad8430cdf0dd39fbaf7ffcb97c6`。

仅作 framework API / 行为参考，未复制 Java 源码或新增依赖；来源登记不表示 Lite Service、Android Binder 或 VPN 验收通过。

另只读参考 frameworks/base 固定 `428aef405975f5e07e8e47afaf91823ea3c338a4` 的 [UiAutomationConnection.java](https://android.googlesource.com/platform/frameworks/base/+/428aef405975f5e07e8e47afaf91823ea3c338a4/core/java/android/app/UiAutomationConnection.java)，blob `d4bad39a974494e88fd7359ce5c2ee3f543aa299`，核对 shell 身份边界；该版本不代表实际 API33 系统实现。只作接口行为参考，未复制实现；Apache-2.0，保留 Android Open Source Project 2013 署名。

**许可证、署名与证据：** Apache-2.0，原 AOSP 源文件许可头；[固定 ActivityManager.java](https://github.com/aosp-mirror/platform_frameworks_base/blob/1cdfff555f4a21f71ccc978290e2e212e2f8b168/core/java/android/app/ActivityManager.java)、[官方 API](https://developer.android.com/reference/android/app/ActivityManager.AppTask#getTaskInfo())。；run83 固定来源中的两份 AOSP 源文件许可为 Apache-2.0，证据见 `SOURCES.json`

Lite Flutter test-only packaging 候选 94 另只读核对 AOSP [`ActivityManagerService.java`](https://github.com/aosp-mirror/platform_frameworks_base/blob/0debc9aff4c0cbc28e083a948081d91b0f171319/services/core/java/com/android/server/am/ActivityManagerService.java)，固定 commit `0debc9aff4c0cbc28e083a948081d91b0f171319`，blob `cfbadb46fb54dbb4058209e730766429a910a714` / SHA-256 `9aa17f86f27521dcbaa4ccf11b35680766e1d78b88500f23da78eef58488c619`。只读确认 instrumentation target 与 runner package 签名匹配门槛；该 AOSP 固定源码为 2014 历史机制参考，不能冒称 Android API 33 的实现。未复制实现或增加运行依赖；原文件头为 AOSP 2006–2008 / Apache-2.0。

#### [torvalds/linux](https://github.com/torvalds/linux)

**固定版本 / revision：** [`v6.8`](https://github.com/torvalds/linux/tree/v6.8) / `net/ipv4/tcp.c` blob `c82dc42f57c65df112f79080ff407cd98d11ce68`

**用途与采用方式：** Run31 取消夹具的只读诊断参考：核查 `tcp_close()` 对 unread TCP data 的处理路径（关闭并发送 active reset）；未复制 Linux 实现，不声称 CI kernel 为 v6.8。

另只读参考固定 `v5.10` 的 [tcp_states.h](https://github.com/torvalds/linux/blob/v5.10/include/net/tcp_states.h)，仅核对 TCP 状态数值 `0A/LISTEN`、`06/TIME_WAIT`；未复制实现或新增依赖，不代表原 148 内核版本或 socket 状态。源文件声明 GPL-2.0-or-later。

**许可证、署名与证据：** 文件 SPDX `GPL-2.0-or-later`，见 [固定 `tcp.c`](https://github.com/torvalds/linux/blob/v6.8/net/ipv4/tcp.c)；GitHub 仓库 API 许可字段为 `NOASSERTION`；[Linux `LICENSES/preferred/GPL-2.0`](https://github.com/torvalds/linux/blob/v6.8/LICENSES/preferred/GPL-2.0)，blob `ff0812fd89cc41fc1b1ed6732a621057d30ed2ad`。

#### [flutter/packages](https://github.com/flutter/packages)

**固定版本 / revision：** `url_launcher 6.3.3` / `url_launcher-v6.3.3` / `1cbff9334a7dc8f286dbd3b00fe30fa04a7083e7`; `url_launcher_platform_interface 2.3.2` / `url_launcher_platform_interface-v2.3.2` / `ef349bec8ee9d5fa3f69d73aa78ab9bb84ae0aa7`

**用途与采用方式：** Standard URL launcher failure diagnosis only: read `launchUrl` result contract (`false` or `PlatformException`) and MethodChannel implementation (`null` becomes `false`, platform exception propagates); no source copied and no dependency added.

同一仓库另核对已锁定 `path_provider_android 2.3.1` / `path_provider_android-v2.3.1` / `f52df418da6ef2ba666112b4b9e87d9a1c43a0d0` 的 [实际实现](https://github.com/flutter/packages/blob/f52df418da6ef2ba666112b4b9e87d9a1c43a0d0/packages/path_provider/path_provider_android/lib/src/path_provider_android_real.dart)：`getTemporaryPath` 使用 Context cacheDir，support 使用 filesDir，两者不同。Lite 待校验文件复用现 AppPath 与已规范化 support 根，在私有 home 内创建临时子目录，保持原生 no-symlink/regular-file/私域校验；标准版沿用平台临时目录。不复制上游实现、不新增依赖。[该版本 LICENSE](https://github.com/flutter/packages/blob/f52df418da6ef2ba666112b4b9e87d9a1c43a0d0/packages/path_provider/path_provider_android/LICENSE) blob `29b709dac6c7a8ce696d35c375f603afd808d205`，保留 Flutter Authors 版权与 BSD-style 许可。

**许可证、署名与证据：** BSD-style text and Flutter Authors copyright in both fixed-tag package/root `LICENSE` files: [`url_launcher` LICENSE](https://github.com/flutter/packages/blob/url_launcher-v6.3.3/packages/url_launcher/url_launcher/LICENSE) blob `29b709dac6c7a8ce696d35c375f603afd808d205`; [`url_launcher_platform_interface` LICENSE](https://github.com/flutter/packages/blob/url_launcher_platform_interface-v2.3.2/packages/url_launcher/url_launcher_platform_interface/LICENSE) blob `c6823b81eb845db89cee59cbbc7ee0b0b63d86ec`. GitHub repo metadata response did not expose a repository-level license field; these fixed-file texts are the evidence.

本机用量账本另只读核对实际锁定包 `shared_preferences 2.5.6`、Android `2.4.28`、Windows/Linux `2.4.1`、Foundation `2.5.7` 的已安装源码及 pubspec.lock hosted SHA：legacy Android 的 commit Boolean不能抹去先更新缓存的边界，Windows/Linux `_writePreferences` 直接 writeAsStringSync、Foundation UserDefaults.set 也不提供本任务所需的跨 engine CAS/独立 fsync receipt。因此账本不复制这些写包装或借其 cache读回伪证落盘；Android走上面的专用 no_backup 原生 owner，桌面持久支持保持明确未资格，未复制代码/新增依赖。包来源与原 Flutter Authors BSD-style 许可不变。

#### [dart-lang/native](https://github.com/dart-lang/native)

**固定版本 / revision：** `0aa672fed0b26aff83440d939da14ee3bab13969`；native_toolchain_c `0.17.6`

**用途与采用方式：** Lite Android 静态 C++ 链接方式参考：`-Bstatic -lc++ -Bdynamic` 选用 NDK libc++.a 脚本，补齐 libc++abi；未引入 Dart 工具链或新运行依赖

**许可证、署名与证据：** BSD-3-Clause，Dart project authors；[固定实现](https://github.com/dart-lang/native/blob/0aa672fed0b26aff83440d939da14ee3bab13969/pkgs/native_toolchain_c/lib/src/cbuilder/run_cbuilder.dart#L350)、[LICENSE](https://github.com/dart-lang/native/blob/0aa672fed0b26aff83440d939da14ee3bab13969/LICENSE)

#### [Rosemoe/sora-editor](https://github.com/Rosemoe/sora-editor)

**固定版本 / revision：** `0.23.7` / `223e4febc8aa37f7d968ee0e8fcda95cec746342`；来源归档 SHA256 `0429f8853930a0ada2936bf6f8740cfaa22358009fd56f0f49111dff9709e7d8`

**用途与采用方式：** Lite 既有编辑器依赖；只读核验搜索发布事件与结果计数、文档布局完成时序，适配客户端单次延后发布与测试真实就绪；未复制或修改 Sora 源码，未新增依赖

另核对同版发布源码的 `LineBreakLayout`、`BlockIntList` 与 `CodeEditor.isEditable`，用于确认内容切换期间的异步布局边界；本项目复用已有就绪信号约束撤销和重做，未复制编辑器实现。实际 Android 往返与连续操作仍须验收。

**许可证、署名与证据：** LGPL-2.1-or-later，Rosemoe 及原贡献者；[固定 EditorSearcher](https://github.com/Rosemoe/sora-editor/blob/223e4febc8aa37f7d968ee0e8fcda95cec746342/editor/src/main/java/io/github/rosemoe/sora/widget/EditorSearcher.java)、[LICENSE](https://github.com/Rosemoe/sora-editor/blob/223e4febc8aa37f7d968ee0e8fcda95cec746342/LICENSE)；已有许可原文 SHA256 `7ffe1954587c77dfba1cf8eb9b2ea743671fa6e63f9e7a2f258119d42e14eefe`

#### [Android NDK 官方文档](https://android.googlesource.com/platform/ndk)

**固定版本 / revision：** r28 文档固定 `805836ef53231ef86dd5fcc5652a1c28d74f4bc4`

**用途与采用方式：** 只读核验本项目 NDK 28.2 的工具链、C++ runtime 和链接脚本行为；未复制工具链实现或新增运行依赖

**许可证、署名与证据：** 官方原文与署名保留；[固定 BuildSystemMaintainers.md](https://android.googlesource.com/platform/ndk/+/805836ef53231ef86dd5fcc5652a1c28d74f4bc4/docs/BuildSystemMaintainers.md)；实际适配来源与 BSD 许可见上列 dart-lang/native

#### [cloudflare/boring](https://github.com/cloudflare/boring)

**固定版本 / revision：** 实际锁定依赖 `boring 5.2.0` / registry checksum `47bf58283ad1560da95ab8dcbb6c71e18a89df30e6011e3582ddf755abe55c4a`；上游源码固定于 release tag `v5.2.0` / commit `6fdd0a54e81a1eecc76e587c685439d3f2ffdd09`

**用途与采用方式：** 早期 Android C++ 链接配置检索仅检查 `BORING_BSSL_RUST_CPPLIB` 且目标 `main.rs` 无法读取，未采用新实现。另，冻结 Geo92 候选复用固定 Meow Core 已有的 `meow_transport::tls::ResourceSha256`（窄公开别名至 Boring `Sha256`），只调用 `new/update/finish` 做流式 SHA-256，不复制源码、不新增或升级 Cargo 依赖；实际依赖身份由固定 Meow Core `Cargo.lock` 绑定。

**许可证、署名与证据：** 固定 Meow Core `Cargo.lock` SHA-256 `1a2daa4bca6871fdde99aeed6ec3e20dc2e9a9d357957ba02ae6ae6135bd7c4e` 将 `boring 5.2.0` 绑定 registry checksum `47bf58283ad1560da95ab8dcbb6c71e18a89df30e6011e3582ddf755abe55c4a`；与 crates.io 官方 [5.2.0 metadata](https://crates.io/api/v1/crates/boring/5.2.0) 一致，元数据标示 Apache-2.0。固定仓库来源为 [`boring/src/sha.rs`](https://github.com/cloudflare/boring/blob/6fdd0a54e81a1eecc76e587c685439d3f2ffdd09/boring/src/sha.rs)（blob `dd067185236de253088a268f8638d29d49aece32`，SHA-256 `2b5c9915ac165ce5828b5722b694b6598a0dbc72a69a8e822104e93f9df528d5`）及其 [`Cargo.toml`](https://github.com/cloudflare/boring/blob/6fdd0a54e81a1eecc76e587c685439d3f2ffdd09/boring/Cargo.toml)（blob `a2eac7c932b544c2375daa8c088ecc534a550ff6`，声明 `Apache-2.0`）。
#### [slackhq/keeper](https://github.com/slackhq/keeper)

**固定版本 / revision：** 只读评估时核定 HEAD `db4a0e7af12cb92e02e1efd613d94e6d5dee037d`

**用途与采用方式：** 参考项目说明评估 Android instrumentation 测试 ABI 推断方案；未读取或复制实现、未采用插件，其 AGP 9.4.1 兼容性未核定。本项目保留原同轮 DEX/R8 证据限定规则，并通过官方 classfile API 与 TraceReferences 生成补充规则，不采用该插件的私有 AGP 接缝

**许可证、署名与证据：** Apache-2.0，原作者署名保留；[固定项目](https://github.com/slackhq/keeper/tree/db4a0e7af12cb92e02e1efd613d94e6d5dee037d)、[LICENSE](https://github.com/slackhq/keeper/blob/db4a0e7af12cb92e02e1efd613d94e6d5dee037d/LICENSE)；本轮仅评估未采用

#### [R8 官方仓库](https://r8.googlesource.com/r8/)

**固定版本 / revision：** TraceReferences 命令源码 `d3a004e326742850d743833562cc2d6ca267d117`，parser blob `06cb8149b17ec95646b185a0ade00cac7dda240f`；生产公共 API 另核 R8 `9.4.24` 固定提交 `61dc59bf271ddb314b5e0953231bd22df0ffb17e`。本地最小用例使用现有 SDK36 R8 `8.10.9-dev`，生产使用本项目 AGP 实际已加载的 R8，不新增另一个版本依赖。

**用途与采用方式：** 核对官方 `--source`、`--target`、`--lib`、`--keep-rules`、`--allowobfuscation`，从预 R8 测试 classfile 推导 app 的精确保留规则并保留混淆。公共 `TraceReferencesCommand` 与类型化诊断 API 保留官方 keep/check consumer，以全部引用上下文区分应用调用边与第三方测试依赖内部引用：项目、目标成员、产品命名空间或未知上下文缺失仍失败；可延后的第三方问题完整记录为未验证，继续接受真实 test R8 / Android 检查。未复制工具实现、未用截断日志判断上下文；最小 classfile / R8 / JVM 用例不代替完整应用验收。

**许可证、署名与证据：** R8 project authors，源码所示 BSD-style license；[固定命令源码](https://r8.googlesource.com/r8/+/d3a004e326742850d743833562cc2d6ca267d117/src/main/java/com/android/tools/r8/tracereferences/TraceReferencesCommandParser.java)、[固定公共诊断 API](https://r8.googlesource.com/r8/+/61dc59bf271ddb314b5e0953231bd22df0ffb17e/src/main/java/com/android/tools/r8/DiagnosticsHandler.java)、[官方 LICENSE](https://r8.googlesource.com/r8/+/refs/heads/main/LICENSE)；本项目 `generate_android_test_keep_rules.py` 与 `AndroidTestAppAbiTrace.java`。

#### [GNU GDB](https://sourceware.org/gdb/)

**已核来源 / 版本边界：** GNU GDB 官方在线手册 Attach、Signals、Events In Python（2026-11-03 读取）。CI 复用 runner 已有 GDB，实际版本由同 job 的 `show version` 原始输出记录；不将手册或 Android SDK 版本当成 GDB 源码提交。

**用途与采用方式：** 仅对原 #208 APK 的 owned emulator 宿主 SIGILL 诊断。复用现有 native-preflight 的 GDB 准备能力，attach owner 的原 Popen PID，通过 SignalEvent 只读记录 PC、无参数栈和映射，再 continue 并传递原 SIGILL。首次 continue 事件后才发布 ready；取消时仅在 owner 请求身份及实际信号发送者均匹配时，以 `queue-signal 0` 清除本次控制 SIGINT，外部 SIGINT 与原 SIGILL 继续传递。按 [Linux ptrace](https://man7.org/linux/man-pages/man2/ptrace.2.html) 的实际解除跟踪状态等待 tracer 退出及本次目标恢复，再完成 sidecar 清理。未复制 GDB 实现，未新增 APP 依赖；取证会影响时序，不作为性能或应用验收证据。

**许可证、署名与证据：** GNU GDB / GPLv3+，官方手册 / GNU FDL；[Attach](https://sourceware.org/gdb/current/onlinedocs/gdb.html/Attach.html)、[Signals](https://sourceware.org/gdb/current/onlinedocs/gdb.html/Signals.html)、[Signaling](https://sourceware.org/gdb/current/onlinedocs/gdb.html/Signaling.html)、[Events In Python](https://sourceware.org/gdb/current/onlinedocs/gdb.html/Events-In-Python.html)。

固定原 #290 APK 的启动前宿主取证另参考 [Forks / exec](https://sourceware.org/gdb/current/onlinedocs/gdb.html/Forks.html)及 [GNU 维护者对内部 SIGTRAP 透传的说明](https://sourceware.org/pipermail/gdb/2007-March/029094.html)。同 job 已读回 Ubuntu GDB `15.1-1ubuntu1~24.04.1`；新增候选用专属 exec catchpoint 区分映像切换；另核对 GNU `gdb-15.1-release` 的 [py-stopevent.c](https://gnu.googlesource.com/binutils-gdb/+/refs/tags/gdb-15.1-release/gdb/python/py-stopevent.c) 与 [py-inferior.c](https://gnu.googlesource.com/binutils-gdb/+/refs/tags/gdb-15.1-release/gdb/python/py-inferior.c)：该版将 SIGTRAP 排除在 SignalEvent 外，候选对普通 StopEvent 读取当前 siginfo，仅精确认定本轮 SI_USER 外部 SIGTRAP，再用 `signal SIGTRAP` 转交；未知事件保留原始数值并失败，保留原有控制信号鉴权。只参考官方机制，不复制 GDB 源码；真实跨 exec、外部 SIGTRAP 及 Android 观察尚须分别验证，不能将调试器事件当作原宿主崩溃根因。

取消信号路由另核对 [GDB 15.1 `inflow.c`](https://gnu.googlesource.com/binutils-gdb/+/refs/tags/gdb-15.1-release/gdb/inflow.c) 与 [sudo 1.9.15p5 `exec_nopty.c`](https://github.com/sudo-project/sudo/blob/SUDO_1_9_15p5/src/exec_nopty.c)、[`exec.c`](https://github.com/sudo-project/sudo/blob/SUDO_1_9_15p5/src/exec.c)：包装层可能转发信号，向整个组发送 INT 存在重复命中 debugger 的路径。原 #229 只保存了一个已认证信号，未保存目标最终退出码，不能据此认定第二个信号已发生。取消命令复用现有 Python 的 [`os.pidfd_open`](https://docs.python.org/3.12/library/os.html#os.pidfd_open) 与 [`signal.pidfd_send_signal`](https://docs.python.org/3.12/library/signal.html#signal.pidfd_send_signal)，先绑定进程对象并核对记录的 starttime，再向实际 GDB 单次发送 INT；[Linux man-pages 6.19 的 pidfd 语义](https://man7.org/linux/man-pages/man2/pidfd_send_signal.2.html)用于核对 PID 复用边界。sudo 源码为 Todd C. Miller / ISC，Python 与文档为 PSF License 2；仅参考源码机制与标准库 API，未复制实现或新增 APP 依赖。真实 Linux 取消、外部信号、正常退出及 Android 验收仍须分别执行。

同一诊断复用 runner 的 GNU Binutils `readelf` 与 `objdump`，只读记录实际 gfxstream ELF 的程序头、section、build-id、动态符号及已证 ELF 地址的代码页；版本、字节数与 SHA256 由同 job 原始输出绑定。依据 [readelf 官方手册](https://sourceware.org/binutils/docs/binutils/readelf.html)与 [objdump 官方手册](https://sourceware.org/binutils/docs/binutils/objdump.html)，只保留文本，不上传完整 SDK 或 ELF，不将公共源码符号冒充实际 stripped 库。GNU Binutils 为 GPLv3+ 工具，未复制实现或增加 APP 依赖。

#### [google/perfetto](https://github.com/google/perfetto)

**固定版本 / revision：** `v25.0` / `7e8d6801dbf73936a916dbcd8ed06a758c8d989e`

**用途与采用方式：** Android 帧诊断只读参照固定 trace、时钟、服务事件、调度及 FrameTimeline proto 字段，核对原始 trace 的时间覆盖与丢包；另参照流式配置和 CLI 文件描述符传递链，为 `clear_frame_trace.py` 使用官方周期写盘参数。未复制采集器或引入解析依赖；设备实际版本、trace 完整性与线程结论须分别核验，采集启动和文件存在不代表有效性能证据。

**许可证、署名与证据：** Apache-2.0；proto 保留 Android Open Source Project 2017 版权，CLI 保留 2018 版权；[固定 TraceConfig](https://github.com/google/perfetto/blob/7e8d6801dbf73936a916dbcd8ed06a758c8d989e/protos/perfetto/config/trace_config.proto)、[固定 CLI](https://github.com/google/perfetto/blob/7e8d6801dbf73936a916dbcd8ed06a758c8d989e/src/perfetto_cmd/perfetto_cmd.cc)、[固定 TracePacket](https://github.com/google/perfetto/blob/7e8d6801dbf73936a916dbcd8ed06a758c8d989e/protos/perfetto/trace/trace_packet.proto)。

#### [google/gfxstream](https://github.com/google/gfxstream)

**固定版本 / revision：** `0884d2d224bfe2e46cbb13b71d68d7c66e2f7dc9`

**用途与采用方式：** SwANGLE 诊断只读参照：核对 `host/include/render-utils/renderer_enums.h` 中 SwiftShader indirect 与 ANGLE/SwANGLE renderer enum 的区分；未复制源码，不认定为当前打包的 37.2.12 源码身份。

原包黑屏的单因素同步诊断另只读参考 AOSP [qemu `595172be4b752e226bbc05f9e217bcdf7d8b3015` 的 feature 映射](https://android.googlesource.com/platform/external/qemu/+/595172be4b752e226bbc05f9e217bcdf7d8b3015/android/android-emu/android/opengles.cpp) 和 [vulkan-cereal `56e14d299dd4b1ae5ebe21dcdf2bcd5b81267eec` 的能力广告门控](https://fuchsia.googlesource.com/third_party/android/device/generic/vulkan-cereal/+/56e14d299dd4b1ae5ebe21dcdf2bcd5b81267eec/stream-servers/RenderControl.cpp)。仅使用官方 `-feature` 接口关闭 `VulkanQueueSubmitWithCommands`，要求实际 disabled 日志和原 App 能力读回，不改画质或绕过依赖检查；是否改善呈现须同原包实测。参考文件分别为 GPL-2.0 和 Apache-2.0，保留 AOSP 版权；未复制实现或加入 App 依赖，公开源码不冒称当前 SDK 完整构建身份。

固定 SDK 37.2.13 宿主 SIGILL 取证另参照同 revision 的 [gles_v30_imp.cpp](https://github.com/google/gfxstream/blob/0884d2d224bfe2e46cbb13b71d68d7c66e2f7dc9/host/gl/glestranslator/gles_v2/gles_v30_imp.cpp#L624)，将实际 ELF decoder/opcode/分支与零附件空 vector 访问闭合；合法空操作语义依据 [Khronos GLES 3.1 规范](https://registry.khronos.org/OpenGL/specs/es/3.1/es_spec_3.1.pdf)。公开源码不冒称 Google 完整构建身份，原故障未采到的寄存器值不冒称实测；曾验证下述官方 Guest ANGLE 路由；后续修复采用固定源码构建，不手改 SDK 二进制。

Guest ANGLE 单次实际验证在系统启动 600 秒边界失败，未进入 App，不能据此判定具体 API 不支持。后续固定源码适配只修两个 framebuffer invalidate 入口的合法零附件路径与参数错误，保留容器硬化；复用 `host/testlibs/support/` 的真实 GLES3 GLTest 与 `OpenglRender_unittests`。源码构建模块具有独立 SHA/build-id 与工具链记录，须完成真实编译、回归、原模拟器加载和 App 验证，不将其称为 Google 原库或已通过 Android 验收；原 App 与 GPU/画质参数保持原身份。

SDK219 的 host shader positive 回归另复用官方 AOSP [android-emulator-build/common](https://android.googlesource.com/platform/prebuilts/android-emulator-build/common/+/1ebd9720117e7e3c495a1e1c43e069f1727d60d5/) 固定 `1ebd9720117e7e3c495a1e1c43e069f1727d60d5` 的 `ANGLE/linux-x86_64/include/ShaderTranslator.h`（30117B/SHA256 `979138ea0b60d23ee604b065743ebd9a2a32fbe76bee4e68081e3c73975b673a`）及 `ANGLE/LICENSE`，逐字保留 2018 ANGLE Project Authors/BSD-3-Clause。SDK221 实读的原库 raw Git blob 为 `3b3174adf5d912a37780b69876f0de449bdc2be4`，SHA256 `a8832f3f2d8f900b77d2e894b659c71ef5093afd514543bba3b398baa450804e`；配对须另取同 tree 的公开 unstripped `bf6f43c6b36c4c4b2651ac9e74db4b58035af270` 作为隔离静态参考，对同名隔离副本按固定 qemu Linux x86_64 debug splitter 依次执行 LLVM objcopy only-keep-debug、strip-unneeded、add-gnu-debuglink，结果与原 SDK 完整 cmp、SHA256 和 raw Git blob 全相等才启用 parser。参考库不安装、执行或上传；工具仅在隔离 reference 目录运行，不替换 SDK。该字节见证不认定公开工具为 Google 原 SDK 的实际打包身份。安装 strip 路径参照固定 qemu `cf0f40a0aad1aa3fca68f2f89372525c8d28ca68` 的 [prebuilts.cmake](https://github.com/aosp-mirror/platform_external_qemu/blob/cf0f40a0aad1aa3fca68f2f89372525c8d28ca68/android/build/cmake/prebuilts.cmake#L139) 和 [android.cmake](https://github.com/aosp-mirror/platform_external_qemu/blob/cf0f40a0aad1aa3fca68f2f89372525c8d28ca68/android/build/cmake/android.cmake#L1790)，parser 配方另参照其 combined/CMakeLists、emu-angle-config.cmake 与 ANGLE 打包依赖；不宣称为 Google 原 SDK 完整构建 manifest。原 App、GPU、画质及真实九项回归、SDK 加载和 Android 验收门均保持。

beta14 原包独立采样诊断另只读参照官方 AOSP 镜像固定 [`6be02d3adef772c85eabf99c21654aefa43abece`](https://android.googlesource.com/platform/hardware/google/gfxstream/+/6be02d3adef772c85eabf99c21654aefa43abece/) 的 guest `GLESv2_enc/gl2_enc.cpp`、`iostream/include/libOpenglRender/IOStream.h`、`OpenglSystemCommon/HostConnection.cpp`/`QemuPipeStream.cpp` 与 `android-emu/aemu/base/Tracing.h`，确认 `glGenTextures encode` 包含同步协议 readback 的范围；未复制驱动、未将公共 lineage 冒认为运行 guest ELF 或 37.2.12 packaged source。现成 CI 工具的 host/native 采样仍须实际权限、时钟、窗口与符号核验，不据此宣称 App shader/GPU 根因或性能通过。

**许可证、署名与证据：** Apache-2.0，固定源码文件头；[固定 renderer_enums.h](https://github.com/google/gfxstream/blob/0884d2d224bfe2e46cbb13b71d68d7c66e2f7dc9/host/include/render-utils/renderer_enums.h)。

#### [GoogleTest](https://github.com/google/googletest)

**固定版本 / revision：** 1.14.0，`f8d7d77c06936315286eb55f8de22cd23c188571`。

**用途与采用方式：** 仅为上述 SDK host 源码回归使用相同 clang/libc++ 构建现有 GoogleTest，避免测试目标混用 libstdc++；不加入 App。保留 BSD-3-Clause 许可证与版权，随派生模块保存上游 notices。

LLVM/libc++ 的 ABI1 与容器硬化开关参照 [LLVM 18.1.8 __config](https://github.com/llvm/llvm-project/blob/llvmorg-18.1.8/libcxx/include/__config)及 [Hardening 文档](https://github.com/llvm/llvm-project/blob/llvmorg-18.1.8/libcxx/docs/Hardening.rst)，Apache-2.0 WITH LLVM-exception；实际 Ubuntu clang/libc++ 软件包版本和编译器 SHA 由构建记录，不冒称 Google 原库的编译器来源。

#### [AOSP Linux Clang/LLVM prebuilts](https://android.googlesource.com/platform/prebuilts/clang/host/linux-x86)

**固定来源 / revision：** `6599d0b82da42c78c5f30e73ba71aa3db907e5aa`；`clang-r596125`（AndroidVersion.txt：22.0.2/based on r596125）；`bin/llvm-objcopy` 为 mode100755、Git blob `e97fdf72793217f6114f85fbdeafd30c71e65463`。

**用途与采用方式：** 仅在 CI 的隔离 reference 目录取此固定官方工具，对固定 ANGLE unstripped 参考库复现 qemu `cf0f40a0aad1aa3fca68f2f89372525c8d28ca68` 的 [gen_dbg_splitter](https://github.com/aosp-mirror/platform_external_qemu/blob/cf0f40a0aad1aa3fca68f2f89372525c8d28ca68/android/scripts/unix/gen-android-sdk-toolchain.sh#L341) 三步变换；同名 `libshadertranslator.so` 与 `build/debug_info/libshadertranslator.so.debug` 保持源码配方。记录对象身份、ELF 依赖、实际版本及失败读回，仅完整 cmp/SHA256/raw Git blob 全等才允许后续原有源码构建与验收；不在 APP/SDK 中打包或替换工具，不下载近似工具回退，不形成版本/flags 矩阵。

**许可证、署名与证据：** [固定 NOTICE](https://android.googlesource.com/platform/prebuilts/clang/host/linux-x86/+/6599d0b82da42c78c5f30e73ba71aa3db907e5aa/clang-r596125/NOTICE)（blob `b051002f8a69f553700ee907ccd3c56d9a2c6c8e`），Apache-2.0 WITH LLVM-exception，并保留其中各 bundled notices；所参照 qemu wrapper 文件为 Apache-2.0。可执行文件与参考库不上传；未认定其为 Google SDK 完整私有构建来源，原失败证据及所有真实回归/Android 门保持。

#### [AOSP public emulator manifest and AEMU integrated host build](https://android.googlesource.com/platform/manifest)

**固定来源 / revision：** manifest `2692acc620f6563b21995540656674faeb536cdc`，QEMU `cf0f40a0aad1aa3fca68f2f89372525c8d28ca68`，AEMU `6f34f9788fd595e597f191bece8fdaceed00d20a`，gfxstream `49ee51f297118cd2e98c5f4867df556e8966562a`；其余关键公开项目见 `apps/aerove-lite/tool/fixtures/aemu-integration-sources.json`，实际checkout另保存resolved repo manifest。

**用途与采用方式：** 固定源码host诊断采用官方QEMU-root ConfigureTask与集成 `gfxstream_backend` 目标，复用真实android/opengles.cpp renderer/ASG adapter及AEMU host-common，而非standalone库或自研stub。将原两个零附件修复与既有RED/GREEN和3+6真实GLES回归迁至该公开组合；保留EXTENSIVE容器硬化、libc++ABI1、原parser字节配对、实际SDK导出/加载与Android门。此公开branch构建不冒称SDK build16740729精确manifest；未通过前不称修复或验收成功。

**许可证、署名与证据：** QEMU按其GPLv2及各文件许可证，所用opengles.cpp与AEMU/gfxstream构建代码按文件头Apache-2.0；ANGLE BSD-3-Clause及各第三方NOTICE不变。派生模块保留实际checkout中的许可证/版权归档与resolved来源；源码与prebuilt不随诊断归档上传。参照[官方Linux说明](https://github.com/aosp-mirror/platform_external_qemu/blob/cf0f40a0aad1aa3fca68f2f89372525c8d28ca68/android/docs/LINUX-DEV.md)、[AEMU集成build config](https://android.googlesource.com/platform/hardware/google/aemu/+/6f34f9788fd595e597f191bece8fdaceed00d20a/build-config/qemu-android/CMakeLists.txt)。

#### [Official git-repo source client](https://gerrit.googlesource.com/git-repo)

**固定版本 / revision：** `v2.59`，peeled commit `1afe96a7e997ce7748f066b206a85ac648f7a87c`。

**用途与采用方式：** CI隔离目录内通过固定官方源码launcher运行repo init/sync/manifest，按官方local-manifest extend-project固定关键revision，避免自写多repo下载框架；保留repo签名验证与checkout身份核验，无近似版本fallback。依照该版本 `project.py` 的首次worktree初始化路径，采用官方partial clone、network-only与local-only流程；参照Git官方 [read-tree稀疏检出](https://git-scm.com/docs/git-read-tree#_sparse_checkout)、[标准patterns](https://git-scm.com/docs/git-sparse-checkout#_internals_full_pattern_set)与[partial clone](https://git-scm.com/docs/partial-clone)文档，仅落地完整 `clang-r596125` 和根文件/许可证，保留全部manifest项目及真实解析来源。工具源码不加入APP/SDK或随诊断分发，实际容量与Android结果另行验收。

**许可证、署名与证据：** [固定LICENSE](https://gerrit.googlesource.com/git-repo/+/1afe96a7e997ce7748f066b206a85ac648f7a87c/LICENSE)，Apache-2.0；工具revision/版权与notice随来源记录保留。

#### [Android Emulator Guest ANGLE](https://android.googlesource.com/platform/external/qemu/)

固定原 Lite290 APK 的对照沿用同一 SDK 选择机制，以独立诊断 opt-in 仅改变 Host Vulkan 实现为 Lavapipe。保持同一原 App、Java 观察源、1080×2400、Impeller GLES、材质及原准入门；先记录 SDK 内实际 ICD、所指库摘要与依赖探测，再核对同次 host／guest 设备及完整 renderer 证明。该请求不能替代驱动现场可用性、像素或正式验收，失败不自动回退；不安装新驱动或更换原 App。

原258在App安装前因guest SurfaceFlinger/EGL失败及host SIGSEGV停止。固定257 Surface诊断只做一次官方SDK内置 Lavapipe 对照，依据[官方图形选项](https://developer.android.com/studio/run/emulator-acceleration#accel-graphics)与同下述QEMU提交的 [emugl_config.cpp](https://android.googlesource.com/platform/external/qemu/+/cf0f40a0aad1aa3fca68f2f89372525c8d28ca68/android/android-ui/modules/aemu-gl-init/src/android/opengl/emugl_config.cpp)选择逻辑：`-gpu lavapipe` 保持GLES为SwANGLE，Host Vulkan改为Mesa Lavapipe；必须由同次Host设备选择及SurfaceFlinger实际ANGLE/Vulkan同设备、GLES≥3.1读回验证。API33、官方37.2.13原archive、原APK、分辨率、刷新率、Impeller及材质均不改变，236与正式SwiftShader校验保持。此为未接受诊断，不代表真实启动、像素或性能已通过；不复制驱动源码、不新增依赖或自动回退，保留原QEMU GPL与SDK NOTICE。

原259已实际启动，Host与SurfaceFlinger的LLVM设备描述仅逗号排版不同，原完整字符串比较在安装App前拒绝。上述固定ANGLE的 [Context.cpp](https://android.googlesource.com/platform/external/angle/+/353815e0d958c63adc3425df35baf61f097d2da2/src/libANGLE/Context.cpp#3328) 会删除renderer描述中的逗号；诊断据此严格比较backend、完整LLVM版本和向量位宽，保留唯一Host设备、实际mode、API、GLES与原始日志门。该对应关系是同owner的软件驱动签名，不是物理UUID或硬件唯一性证明；未更换GPU或放宽其它断言。只参考既有BSD许可源码，不复制实现；App Surface及完整UI验收仍未完成。

**固定来源 / revision：** QEMU `cf0f40a0aad1aa3fca68f2f89372525c8d28ca68`；Android 13 Goldfish `7493b6b8d8aeed860ff2415e8327af2ed97324fe`；ANGLE `353815e0d958c63adc3425df35baf61f097d2da2`；Goldfish OpenGL `58990d35c7ace6cc89aea121378935d46d799d14`。

**用途与采用方式：** 固定原208代表诊断复用 SDK 已有 `GuestAngle,Vulkan`，保持 API33、`-gpu swangle`、Impeller GLES、分辨率和全部材质质量。参照 [QEMU boot 属性](https://android.googlesource.com/platform/external/qemu/+/cf0f40a0aad1aa3fca68f2f89372525c8d28ca68/android/android-emu/android/userspace-boot-properties.cpp#329)、[Goldfish ANGLE 打包与 Vulkan HAL](https://android.googlesource.com/device/generic/goldfish/+/7493b6b8d8aeed860ff2415e8327af2ed97324fe/vendor.mk#78)、[init EGL 属性](https://android.googlesource.com/device/generic/goldfish/+/7493b6b8d8aeed860ff2415e8327af2ed97324fe/init.ranchu.rc#85)、[ANGLE Vulkan framebuffer](https://android.googlesource.com/platform/external/angle/+/353815e0d958c63adc3425df35baf61f097d2da2/src/libANGLE/renderer/vulkan/FramebufferVk.cpp#358)及 [vulkan.ranchu](https://android.googlesource.com/device/generic/goldfish-opengl/+/58990d35c7ace6cc89aea121378935d46d799d14/system/vulkan/Android.mk)，将合法零附件调用交给现有 guest ANGLE Vulkan 后端，避开宿主 GLES translator 的空 vector 路径。未复制或侧载驱动；公开源码不是 Google SDK 37.2.13 的完整构建 manifest。必须读回同次 boot 的 EGL 属性、原镜像库、实际 ANGLE/Vulkan/SwiftShader renderer 和 App Impeller GLES；不能仅凭开关或宿主 ANGLE 字符串宣称路由生效、性能或验收通过。

原 215 已实际启用 GuestVulkanOnly、Vulkan native swapchain 和 Vulkan composition，但在 600 秒启动门内超时；不能靠再加同名开关推定修复。后续代表性诊断仅补同一启动预算内的首次 ADB 与失败前 guest logcat 快照，以读回 SurfaceFlinger/ANGLE 的原始错误；沿用完整官方 37.2.13 和原 App、API33、渲染及画质门，不宣称启动或产品验收已通过。

原 230/231 的 guest 日志确认 ANGLE `vkCreateDevice` 返回扩展不支持并引起 SurfaceFlinger 反复崩溃；231 的宿主 loader 日志生效但未给出具体拒绝项。诊断另参照 AOSP `frameworks/native` 的 Android13 `android-13.0.0_r83` / `d6b05b5758e82f399ed7baeec811e476c74e1a2f`：[设备扩展验证与内置 callback](https://android.googlesource.com/platform/frameworks/native/+/d6b05b5758e82f399ed7baeec811e476c74e1a2f/vulkan/libvulkan/api.cpp)、[默认 callback 分发](https://android.googlesource.com/platform/frameworks/native/+/d6b05b5758e82f399ed7baeec811e476c74e1a2f/vulkan/libvulkan/debug_report.cpp)。仅在原208诊断首个可用 ADB 后核验 `ro.debuggable`，一次设置并读回非持久属性 `debug.vulkan.enable_callback=true`，沿原预算等待系统自然重试；实际 `Installed debug report callback` 与具体缺扩展消息须从原日志确认，属性读回不冒称 callback 已安装。该诊断会改变实例调试配置，不作为性能或产品验收；上述公开参考不是镜像12342917完整源码身份。所引两文件保留 2016 The Android Open Source Project / Apache-2.0，仅复用现成属性与日志入口，未复制 loader 实现或侧载层、驱动。

原232已在同一 SurfaceFlinger 进程实际取得 callback 安装标记和 `VK_EXT_host_query_reset` 缺失拒绝。上述固定 ANGLE 的 [RendererVk.cpp](https://android.googlesource.com/platform/external/angle/+/353815e0d958c63adc3425df35baf61f097d2da2/src/libANGLE/renderer/vulkan/RendererVk.cpp#2448)存在按核心 Vulkan feature 启用后仍请求旧 EXT 名称的路径；[官方 feature 定义](https://android.googlesource.com/platform/external/angle/+/353815e0d958c63adc3425df35baf61f097d2da2/include/platform/FeaturesVk.h#498)及[属性读取](https://android.googlesource.com/platform/external/angle/+/353815e0d958c63adc3425df35baf61f097d2da2/src/libANGLE/renderer/renderer_utils.cpp#1065)支持 `debug.angle.feature_overrides_disabled=supportsHostQueryReset`。[既有 query reset 回退](https://android.googlesource.com/platform/external/angle/+/353815e0d958c63adc3425df35baf61f097d2da2/src/libANGLE/renderer/vulkan/vk_helpers.cpp#3511)完整使用 command buffer reset，保留 query 功能。固定 API33 Guest ANGLE 路线在原启动预算内一次设置并读回该非持久属性，boot 后再核验值，采用现成兼容路径；不修改 shader、材质、画质或刷新策略。该配置的实际采用、boot、渲染与原功能断言仍须真实执行，query 性能影响不由源码推定；未复制或重编 ANGLE，许可证及原 SDK NOTICE 不变。

原233已在47.3秒内真实完成启动并读回 guest ANGLE／Vulkan／SwiftShader／OpenGL ES3.1；随后原 host GLES 日志校验阻止了 App 执行，该失败保留。共用 owner 为 Guest 路线使用独立渲染标识，从同次 API33、EGL、兼容属性、原镜像库和 SurfaceFlinger 读回及宿主 Vulkan 选择行形成绑定的原始证据；原 host GLES 路线继续使用原严格校验。当前 Flutter preview、platform、full 三阶段接入同一路线并各自验证当前封存 APK，诊断 callback 仍只用于旧208；启动和渲染路线资格不替代当前两 ABI 构建、App、十二图、真机与用户验收。

原255完整UI已完成boot，但SurfaceFlinger的默认10秒服务dump超时，未进入App。只读参照[Android官方dumpsys参数](https://developer.android.com/tools/dumpsys)和AOSP `frameworks/native` 固定 `5549004ed039df3f9efc5bc7d203fa68806266c8` 的 [`cmds/dumpsys/dumpsys.cpp`](https://android.googlesource.com/platform/frameworks/native/+/5549004ed039df3f9efc5bc7d203fa68806266c8/cmds/dumpsys/dumpsys.cpp)（blob `32277499a6e0f2675929ce434186d9a274518883`），复用现成 `-t 30` 单次服务预算和35秒ADB截止；其他读数、boot预算、renderer及UI门保持。含内部dump超时的部分输出仍拒绝，不重试或把exit0当完整取证。该公开参考不冒称实际API33源码身份；文件头2009 The Android Open Source Project / Apache-2.0，未复制实现、增加APP依赖或改变画质。

**许可证、署名与证据：** 所引 QEMU 文件 GPLv2，Goldfish 配置与 OpenGL HAL Apache-2.0，ANGLE BSD-3-Clause；保留原 SDK 各组件 NOTICE，无新增 APP 依赖或第三方二进制分发。

#### [KhronosGroup/Vulkan-Loader](https://github.com/KhronosGroup/Vulkan-Loader)

**已核来源 / 版本边界：** 官方 `v1.3.290` 的 [`LoaderDebugging.md`](https://github.com/KhronosGroup/Vulkan-Loader/blob/v1.3.290/docs/LoaderDebugging.md)、[`loader.c`](https://github.com/KhronosGroup/Vulkan-Loader/blob/v1.3.290/loader/loader.c) 与 [`log.c`](https://github.com/KhronosGroup/Vulkan-Loader/blob/v1.3.290/loader/log.c)。该参考 tag 不冒称 SDK 37.2.13 内 loader 的实际版本，原日志中的 Vulkan driver API 版本也不是 loader 版本证明。

**用途与采用方式：** 原 230 的真实 API33 guest ANGLE 在 `vkCreateDevice` 返回扩展不支持，SurfaceFlinger 反复崩溃。后续原208诊断仅在既有运行分支设置 `VK_LOADER_DEBUG=error,warn,info`，沿 owned emulator 的原 stdout/stderr 保存宿主 SDK loader 自身日志；官方源码的设备扩展校验失败路径可打印具体扩展名，ICD 内部失败则可能只报告通用错误。该 desktop 环境变量不视为 guest Android 的日志开关；没有日志也不能证明请求未到宿主。未修改 loader、复制实现或新增 APP 依赖；具体拒绝项、修复及 Android 验收均须由实际结果确认。

**许可证、署名与证据：** 所引源码文件头 Apache-2.0，保留 Khronos Group、Valve 与 LunarG 版权；仅参考现成日志接口与错误路径。

#### [google/swiftshader](https://github.com/google/swiftshader)

**固定版本 / revision：** `cddb5c91b23ff70a1f607ea31610aa0d7f4b5ad5`

**用途与采用方式：** SwANGLE 诊断只读参照：核对 SwiftShader 官方 Vulkan driver 与 SwANGLE GLES 3.1 支持说明；未复制驱动源码。

**许可证、署名与证据：** Apache-2.0；固定提交 [README.md](https://github.com/google/swiftshader/blob/cddb5c91b23ff70a1f607ea31610aa0d7f4b5ad5/README.md)。

#### [chromium/crashpad](https://github.com/chromium/crashpad)

**固定版本 / revision：** `32fbcb2a47991daac5954319bcdf1cb804282db7`

**用途与采用方式：** SwANGLE QA81 崩溃诊断只读参照：核对 `client/crash_report_database_generic.cc` 的 crash database layout 与 minidump report capture；未新增依赖、未复制源码。

**许可证、署名与证据：** Apache-2.0，固定源码文件头；[固定 crash_report_database_generic.cc](https://github.com/chromium/crashpad/blob/32fbcb2a47991daac5954319bcdf1cb804282db7/client/crash_report_database_generic.cc)。

#### [AOSP platform/external/toybox](https://android.googlesource.com/platform/external/toybox)

**固定版本 / revision：** `android-13.0.0_r1`

**用途与采用方式：** Lite TUN 测试只读核对 [`timeout.c`](https://android.googlesource.com/platform/external/toybox/+/refs/tags/android-13.0.0_r1/toys/other/timeout.c) 的单调时钟、子进程限时与等待，以及 [`netcat.c`](https://android.googlesource.com/platform/external/toybox/+/refs/tags/android-13.0.0_r1/toys/net/netcat.c) 的连接超时边界；调用测试系统已有命令，未复制实现或新增运行时依赖。远端 nc 的独立限时不代表取消瞬间已回收全部远端进程。

另只读核对 [landley/toybox 0.8.7 的 head.c](https://github.com/landley/toybox/blob/0.8.7/toys/posix/head.c) 的 `-c` 字节上限与短读继续读取行为；未复制实现，不将该参考 tag 当成本次 API33 系统版本。保留 Timothy Elliott 2006 版权与上游许可。

**许可证、署名与证据：** 保留固定源码中 Rob Landley 2013 / 2007 版权头及上游许可声明；只作行为参考。两文件 SHA256 分别为 `985cc5300ece9af6c87c5797ff0b607c45f0dde79e9f347dc37a97b8e1bbe715`、`8397c2436b246e69b08d7c21c66daaecbc2f094b0d13718e4b5c4c6c0ff9cc3c`。

#### [AOSP platform/libcore](https://android.googlesource.com/platform/libcore)

**固定版本 / revision：** `android-13.0.0_r1`

**用途与采用方式：** Lite TUN 测试只读核对 [`android.system.Os`](https://android.googlesource.com/platform/libcore/+/refs/tags/android-13.0.0_r1/luni/src/main/java/android/system/Os.java) 的 pipe、非阻塞读写、poll 及 FD 关闭接口，复用系统 API；未复制实现或新增依赖。Host NIO 管道检查与真实 Android Os 执行分别记录。

**许可证、署名与证据：** Apache-2.0，保留 Android Open Source Project 2011 版权；固定文件 SHA256 `32a21f9c2efce8dbf2bdaf075339463795bbc57096121148104bb98502a56553`。

Lite 私有数据迁移另只读核对 `android-13.0.0_r75` 的 [`java.io.UnixFileSystem`](https://android.googlesource.com/platform/libcore/+/android-13.0.0_r75/ojluni/src/main/java/java/io/UnixFileSystem.java) canonicalize 路径解析边界。只使用平台既有 API，未复制实现或修改缓存；该文件为 GPL-2.0 with Classpath exception，保留 Oracle 1998、2010 版权。参考 tag 不作为当前 Android 镜像源码身份的证明。

Lite 私有文件权限另只读核对 `android-13.0.0_r1` 的固定提交 `7267082c39a25fb5afbc4eeb5752c1b276d29344`：[`UnixFileSystemProvider.java`](https://android.googlesource.com/platform/libcore/+/7267082c39a25fb5afbc4eeb5752c1b276d29344/ojluni/src/main/java/sun/nio/fs/UnixFileSystemProvider.java) 明确 `getFileStore(Path)` 始终抛出 `SecurityException`，[`UnixFileAttributeViews.java`](https://android.googlesource.com/platform/libcore/+/7267082c39a25fb5afbc4eeb5752c1b276d29344/ojluni/src/main/java/sun/nio/fs/UnixFileAttributeViews.java) 提供目标路径的 POSIX 属性视图。导出与响应文件复用系统属性视图设置、读回私有权限，未复制实现或新增依赖；两文件为 GPL-2.0 with Classpath exception，保留 Oracle 版权头。源码 SHA256 分别为 `73e7dd3cc40af013220fbfaa06a6e58ebef9999f85325925d02d115bd622a731`、`0964131a0d94eb3f75154081b1ac9465424b9bac65a512b4a27faa9780eea4d1`；参考提交不冒充实际系统镜像的源码身份。

#### [OpenJDK jdk17u](https://github.com/openjdk/jdk17u)

**固定版本 / revision：** `jdk-17.0.13+11`。

**用途与采用方式：** Lite 私有数据迁移只读参考 [`File.getCanonicalFile`](https://github.com/openjdk/jdk17u/blob/jdk-17.0.13%2B11/src/java.base/share/classes/java/io/File.java) 的可信根身份解析契约，复用项目已有 `PrivateStorage` 与迁移目标的 canonical 根策略；未复制实现、新增依赖或自建路径解析器。桌面 JDK 参考不作为 Android 实现或当前运行时身份的证明。

**许可证、署名与证据：** GPL-2.0-only with Classpath exception；保留固定文件中 Oracle 1994–2022 版权。

#### [platform/external/qemu](https://android.googlesource.com/platform/external/qemu)

**固定版本 / revision：** `ae9d18d2b6261179fbd57fffec720a04f7bfb053`（35.6.3 public lineage；不代表当前 37.2.12 packaged source）

**用途与采用方式：** SwANGLE 诊断只读参照：核对 `android/android-ui/modules/aemu-gl-init/src/android/opengl/emugl_config.cpp` 中 SwANGLE 到 ANGLE libraries 与 `ANGLE_DEFAULT_PLATFORM=swiftshader` 的映射；未复制源码。

**许可证、署名与证据：** GPL-2.0，固定源码文件头；[固定 emugl_config.cpp](https://android.googlesource.com/platform/external/qemu/+/ae9d18d2b6261179fbd57fffec720a04f7bfb053/android/android-ui/modules/aemu-gl-init/src/android/opengl/emugl_config.cpp)，blob `07c1a129a599927cc2aa0a7f674c0de835c4c5e5`。

#### [JetBrains/compose-multiplatform](https://github.com/JetBrains/compose-multiplatform)

**固定版本 / revision：** `v1.12.0` / `d67175a3766c51caa673b220c74a4fb68a61fd31`

**用途与采用方式：** Lite 两个 Android 构建入口只读参照 [`ComposePlugin.kt`](https://github.com/JetBrains/compose-multiplatform/blob/d67175a3766c51caa673b220c74a4fb68a61fd31/gradle-plugins/compose/src/main/kotlin/org/jetbrains/compose/ComposePlugin.kt) 的依赖扩展注册位置，在 `dependencies` 接收者中复用既有四项 Compose 依赖；未复制实现、升级版本或新增依赖。

**许可证、署名与证据：** Apache-2.0；固定版本官方源码与许可证，保留 JetBrains 署名。

#### [JetBrains/compose-multiplatform-core](https://github.com/JetBrains/compose-multiplatform-core)

**固定版本 / revision：** `v1.12.0` / `f29d2f99f3beafc60992c6a73dbbaa9f841c5d4c`

**用途与采用方式：** Run83 Compose Android capture 诊断只读参照 `ComposeUiTest.android.kt`（blob `9997a393337e420190ac6257a7e655cbca6da9a9`，范围712–739、843–860）和 `WindowCapture.android.kt`（blob `51521d8857d6927a3201e5aa97b80fbf04e79d4c`，范围41–54、118–168）；未复制源码或新增依赖

**许可证、署名与证据：** Apache-2.0；固定来源与许可证据见 run83 `SOURCES.json`

#### [android/android-test](https://github.com/android/android-test)

**固定版本 / revision：** `edea994e9ad118c4ac6869c7105dcd06d66da7df`

**用途与采用方式：** 另参照同固定提交的 `MonitoringInstrumentation.finish`（blob `c7814fee031f0c59f3294f61518d6762f23066ad`）确定有界测试诊断的退出路径；未复制实现或新增依赖。Run83 View capture 诊断只读参照 `core/java/androidx/test/core/view/ViewCapture.kt`（blob `7dba04134f52a02595d899dd3e6251a5feb6e852`，范围122–158）；未复制源码或新增依赖

分片验收另按实际解析依赖 `androidx.test:runner:1.6.2` 固定 `axt_08_14_2024` / `6de0b804ca086a6194a108ef2988fa6104eea96d`：[`TestRequestBuilder.java`](https://github.com/android/android-test/blob/6de0b804ca086a6194a108ef2988fa6104eea96d/runner/android_junit_runner/java/androidx/test/internal/runner/TestRequestBuilder.java) 与 Google Maven sources JAR 对应源码逐字节相同。该版使用 `abs(hash) % numShards`，不混用旧参考 revision 的 `floorMod`。只复用公开 `numShards`、`shardIndex` 和无测试执行的 `log=true` 参数；参考 `AndroidLogOnlyBuilder`、`NonExecutingRunner` 和结果协议，保留真实 APK discovery 与执行集合核验，未复制实现或新增依赖。

另核官方 Google Maven `androidx.test:runner:1.7.0` 发布产物：[sources JAR](https://dl.google.com/dl/android/maven2/androidx/test/runner/1.7.0/runner-1.7.0-sources.jar) SHA256 `22d99db01579e249e415802fb7926dfbb04bf8b89d5ea62cba1459ccb0ff0628`，AAR SHA256 `970311c47119928a2e406a88892a3d270387cc5a49a181a1c44511105b41b818`；两者均匹配 Google Maven 官方 `.sha512`。来源身份为发行版本与包哈希，无对应 Git commit。两版 AAR 的 `ShardingFilter` 对原 423 个描述项比对符合既有分片算法；仅作工具兼容/只读参考，不复制代码、不新增运行依赖，也不代表 APK 方法已执行。

同固定提交另只读核对 [`GrantPermissionRule.java`](https://github.com/android/android-test/blob/6de0b804ca086a6194a108ef2988fa6104eea96d/runner/rules/java/androidx/test/rule/GrantPermissionRule.java#L37-L45) 中“撤销已授予权限会使 Instrumentation 进程崩溃”的说明；[`AndroidJUnitRunner.java`](https://github.com/android/android-test/blob/6de0b804ca086a6194a108ef2988fa6104eea96d/runner/android_junit_runner/java/androidx/test/runner/AndroidJUnitRunner.java#L92-L107) 记录精确 `class#method` 和 `notClass` 选择接口；[`TestRequestBuilder.java`](https://github.com/android/android-test/blob/6de0b804ca086a6194a108ef2988fa6104eea96d/runner/android_junit_runner/java/androidx/test/internal/runner/TestRequestBuilder.java#L417-L508) 记录参数化方法名后缀与根方法名的过滤行为。仅作权限与测试选择 API 行为参考，未复制代码或新增依赖；既有主分片算法来源和说明保持不变。

Lite158 固定原包单样本诊断另只读核对同一 runner 1.7.0 的 `TestRequestBuilder.java`：完整参数化方法名优先精确匹配，数字后缀裁剪仅作方法根名回退。选择器来自原 App/Test 的 log-only discovery，执行前再验证恰好一条；无执行的发现不计通过。未复制实现或新增依赖；沿用 Android Open Source Project / Apache-2.0 署名。来源核对不代表原 APK 方法已执行或 Android 验收通过。

Lite 端口释放失败的证据采集另只读参考固定 `6de0b804ca086a6194a108ef2988fa6104eea96d` 的 [UiAutomationShellCommand.java](https://github.com/android/android-test/blob/6de0b804ca086a6194a108ef2988fa6104eea96d/runner/android_junit_runner/java/androidx/test/runner/permission/UiAutomationShellCommand.java) 的 shell 输出与 FD 关闭契约；复用项目 `NativeSmokeTest` 已有非阻塞 `Os.poll/read` 与 toybox timeout 模式，不采用上游阻塞 readLine 或计时循环，未复制代码或新增依赖。Apache-2.0，保留 Android Open Source Project 2016 署名。

**许可证、署名与证据：** Apache-2.0；固定来源与许可证据见 run83 `SOURCES.json`

Lite Flutter test-only packaging 候选 94 另核 Android 官方 [AndroidJUnitRunner 文档](https://developer.android.com/training/testing/instrumented-tests/androidx-test-libraries/runner) 与 [AOSP instrumentation test 文档](https://source.android.com/docs/core/tests/development/instrumentation)：显式 `<instrumentation>` manifest、runner 与 `targetPackage` 关系。候选复用本项目已有 AndroidX test runner 1.6.2 / core 1.6.1 / JUnit 4.13.2，不复制实现或增加测试框架；这是候选构建封装事实，不代表测试APK已构建或 instrumentation 已执行。

Lite 独立平台 runner 的 runtime 另与目标 App 对齐现有 Lifecycle 2.10.0：官方 Google Maven [core 1.6.1 POM](https://dl.google.com/dl/android/maven2/androidx/test/core/1.6.1/core-1.6.1.pom)（SHA256 `44d102e5879664a4a4e1006881f2e6d886af99db362d20cb9a659d997b32464b`）引入 lifecycle-common 2.3.1；[lifecycle-common 2.10.0 module](https://dl.google.com/dl/android/maven2/androidx/lifecycle/lifecycle-common/2.10.0/lifecycle-common-2.10.0.module)（SHA256 `5d1247b1edfbdc9ddedcbe525c9d2629567b1c538cb7a9c620cd044a124b5c73`）的 JVM runtime 指向 lifecycle-common-jvm 2.10.0。只声明该已确认冲突模块的 runtimeOnly 版本，避免旧 Lifecycling 内部类调用新 App 已不存在的方法，不强制全图或放宽 ABI 检查。两者沿用 AndroidX / Apache-2.0；另只读核对[官方传统测试库说明](https://developer.android.com/training/testing/instrumented-tests/androidx-test-libraries/test-setup#projects-using-deprecated-classes)，未据此新增 SDK 可选库或认定运行兼容通过。

同一官方 [core 1.6.1 AAR](https://dl.google.com/dl/android/maven2/androidx/test/core/1.6.1/core-1.6.1.aar)（SHA256 `7a7af31c21785ddb7c4319c838847e6d4d9b5bb531f3a951481ec3b98780bf51`）的 manifest 声明三个 `InstrumentationActivityInvoker` 辅助 Activity，均无 intent action。平台测试包封存仅允许这三个非启动界面，继续拒绝未知 Activity、MAIN action 和 Activity alias；未复制上游实现或增加依赖。

#### [Google Error Prone](https://github.com/google/error-prone)

**固定版本 / revision：** release tag `v2.38.0` / `com.google.errorprone:error_prone_annotations:2.38.0`，沿用本项目既有测试依赖版本。

**用途与采用方式：** Lite 独立 QA 的 compileOnly 注解定义，用于 AndroidX Test 的实际 R8 类型引用。目标 App 的编译依赖闭包不含这两项测试注解，因此单独保留其来源。只读核对固定 [CanIgnoreReturnValue.java](https://github.com/google/error-prone/blob/v2.38.0/annotations/src/main/java/com/google/errorprone/annotations/CanIgnoreReturnValue.java) 与 [MustBeClosed.java](https://github.com/google/error-prone/blob/v2.38.0/annotations/src/main/java/com/google/errorprone/annotations/MustBeClosed.java) 的 CLASS 保留语义；采用注解发布库，未复制源码。

**许可证、署名与证据：** Apache-2.0，保留 Error Prone Authors 署名与发布物许可；上述固定源码头及 [LICENSE](https://github.com/google/error-prone/blob/v2.38.0/LICENSE)。

#### [AOSP platform/packages/modules/Wifi](https://android.googlesource.com/platform/packages/modules/Wifi)

**固定版本 / revision：** `android13-release` / `0cc694bd8537a85f1dc7fd91852915227b7d673c`；固定 [`WifiShellCommand.java`](https://android.googlesource.com/platform/packages/modules/Wifi/+/0cc694bd8537a85f1dc7fd91852915227b7d673c/service/java/com/android/server/wifi/WifiShellCommand.java#L4-L13) blob `367979f3c07d0b9dd91e06d80f6fe1b95b46d276`

**用途与采用方式：** Lite SSID host setup 的设备端 Wi-Fi shell 命令行为只读参照；仓库实现入口为 [`ssid_device_setup.py`](../../apps/aerove-lite/tool/ssid_device_setup.py)。仅作 API / 命令行为参考，未复制源码或新增依赖。

**许可证、署名与证据：** Apache-2.0；保留 Android Open Source Project 署名。固定源码文件头声明 Apache License 2.0；blob SHA-1 `367979f3c07d0b9dd91e06d80f6fe1b95b46d276`，SHA-256 `ef4ee455bfcec04164d27620e2c495f3ecc1d2db2eeef929fa353d44e1dcb360`。

#### [gradle/gradle](https://github.com/gradle/gradle)

**固定版本 / revision：** `v9.6.0` / `3f750f03d77e42327c5f9fcb9992110088330a32`（tag ref 直接指向该 commit）

**用途与采用方式：** test-only CI graph parser 只读参照 [`DryRunBuildExecutionAction.java`](https://github.com/gradle/gradle/blob/3f750f03d77e42327c5f9fcb9992110088330a32/subprojects/core/src/main/java/org/gradle/execution/DryRunBuildExecutionAction.java#L45-L55) 输出的 plain `:task SKIPPED` 格式；仓库入口为 [test-only diagnostic workflow](../../.github/workflows/aerove-lite125-test-only-diagnostic.yaml) 与 [graph parser](../../.github/scripts/lite125_test_only_preflight.py)。只描述 dry-run 输出协议，不代表 App / APK 验收；未复制源码或新增产品依赖。

双构建入口另只读参照同一固定版本的 `CopySpec.from(Object, Action)`、`ScriptHandler.getSourceFile` 与 `Gradle.getParent/projectsEvaluated`；沿 `DefaultIncludedBuildRegistry`、`AbstractBuildState`、`DefaultGradle` 核验 included build 的 parent 链。采用现有 CopySpec API 和精确产品路径校验，保持产品的 Compose 依赖证明；未复制 Gradle 实现或增加产品依赖。

**许可证、署名与证据：** Apache-2.0；保留 Gradle 署名；固定 `LICENSE` 声明 Apache License 2.0。固定 `DryRunBuildExecutionAction.java` blob `e4203d3f0f136516f493786497729c0aa2d9128c`，SHA-256 `74a85c1931c554d991f35f36f3f054710b7cbba9780c2c6e82540790a7b5da5f`。


#### [junit-team/junit4](https://github.com/junit-team/junit4)

**固定版本 / revision：** `r4.13.2` / `05fe2a64f59127c02135be22f416e91260d6ede6`；Maven Central 官方 [sources JAR](https://repo.maven.apache.org/maven2/junit/junit/4.13.2/junit-4.13.2-sources.jar) SHA256 `34181df6482d40ea4c046b063cb53c7ffae94bdf1b1d62695bdf3adf9dea7e3a`、[JAR](https://repo.maven.apache.org/maven2/junit/junit/4.13.2/junit-4.13.2.jar) SHA256 `8e495b634469d64fb8acfa3495a065cbacc8a0fff55ce1e31007be4c16dc57d3`；均匹配官方 `.sha1`。

**用途与采用方式：** 只读参考 `Description.java`、`Parameterized.java`、`BlockJUnit4ClassRunner.java` 和 `BlockJUnit4ClassRunnerWithParameters.java`，核对真实参数化 case 的名称与 Description 身份，避免用源码名称代替 R8 后的 APK discovery；并以固定 JAR 只读核对分片工具所需的默认 Description 身份语义。未复制实现、未新增依赖；已使用的 JUnit 版本保持不变。

**许可证、署名与证据：** EPL-1.0，保留 JUnit 原署名；[固定 Description 源码](https://github.com/junit-team/junit4/blob/05fe2a64f59127c02135be22f416e91260d6ede6/src/main/java/org/junit/runner/Description.java)、[固定参数化 Runner](https://github.com/junit-team/junit4/blob/05fe2a64f59127c02135be22f416e91260d6ede6/src/main/java/org/junit/runners/parameterized/BlockJUnit4ClassRunnerWithParameters.java)。

#### [AOSP Android emulator system-images](https://android.googlesource.com/platform/prebuilts/android-emulator-build/system-images/)

**固定版本 / revision：** `fd510d08d1ee747159b42cc05a22d8e65eade830`；API33 / Google APIs / x86_64 镜像 revision 6。

**用途与采用方式：** 只读核对 ARM64 ABI、`libndk_translation.so` 和转译器版本配置，为标准版原 ARM64 APK 在现有 CI 镜像中直接取图寻找可验证路径。当前 SDK 安装的镜像仍须实际读取属性、检查库及验证强制 ARM64 安装和首帧；参考配置不冒充当前运行证明。未将系统镜像或转译器实现复制到仓库或 APK。

标准版原包诊断另固定使用 Google 官方 **API33 Extension4 / Google Play / x86_64 revision1**，SDK package为 `system-images;android-33-ext4;google_apis_playstore;x86_64`；[官方 schema3 清单](https://dl.google.com/android/repository/sys-img/google_apis_playstore/sys-img2-3.xml) 中的完整归档为 1,479,525,531 字节、SHA-1 `0db4201201a4b8ea1339fb5bd720d25455849100`。CI按固定URL与官方完整校验和安装，另记录实物SHA256；不改固件属性或拼接转译器。此前实际 r17 不含 ARM bridge；该固定镜像的真实能力、强制 ARM64 安装及首帧仍须运行验证，元数据不代替实际结果。

**许可证、署名与证据：** 保留官方 AOSP 来源与 SDK 镜像原有许可声明；[固定 build.prop](https://android.googlesource.com/platform/prebuilts/android-emulator-build/system-images/+/fd510d08d1ee747159b42cc05a22d8e65eade830/generic/system-images/android-33/google_apis/x86_64/build.prop)、[固定 source.properties](https://android.googlesource.com/platform/prebuilts/android-emulator-build/system-images/+/fd510d08d1ee747159b42cc05a22d8e65eade830/generic/system-images/android-33/google_apis/x86_64/source.properties)。仅作配置参考，不重签、不改写或重编标准版原包。

#### [Loyalsoldier/geoip](https://github.com/Loyalsoldier/geoip)

**固定版本 / revision：** 数据 commit `7ae41d7f3d4e7acc37acd1b02e554b7bb85f3a8d`；`Country.mmdb` Git blob `eb39fa51e8d4fb167f429a75cd1492f061962134`，7,649,827 B，SHA256 `ccec4d6fa69de3a79960a460c377ac9a23c1a90e5f9052dae3488921e56201df`。

**用途与采用方式：** Lite Android 内部联调使用固定 GeoIP 夹具。Git tree / blob 身份与既有官方 Meow 检查使用的真实数据库字节一致；CI 按固定 commit 获取并核对大小、SHA256 和 Git blob，不跟随 release / latest。数据不加入本仓库、APK 或发行资产；实际获取来源单独记录在测试收据中。

**许可证、署名与证据：** 源码仓库许可元数据为 CC-BY-SA-4.0，核对版本 `084eb113e458b82374919dabefbc49cd2c2dd079`、LICENSE blob `cc3e2459dc5c46f1936b6e3b54137099063818e0`；该信息不替代第三方数据库各自的条款。保留原署名和数据来源约束，不视为 SCK 的 MIT 数据；[固定数据树](https://github.com/Loyalsoldier/geoip/tree/7ae41d7f3d4e7acc37acd1b02e554b7bb85f3a8d)、[源码 LICENSE](https://github.com/Loyalsoldier/geoip/blob/084eb113e458b82374919dabefbc49cd2c2dd079/LICENSE)。

#### [MetaCubeX/meta-rules-dat](https://github.com/MetaCubeX/meta-rules-dat)

**固定版本 / revision：** 数据 commit `bfa68b978ec9c0494203d7c0d64e186640f7257b`；`geosite.dat` Git blob `453b6468c34adee2f428c569162c05471ce1d504`，4,311,865 B，SHA256 `610e2fa2b57b1232ba2220eeea45eb6e0bbf3675e19ac6ee2d29e8eb3e294b10`。

**用途与采用方式：** Lite Android 内部联调使用固定 GeoSite 夹具。固定 Git tree / blob 与既有官方 Meow 检查的真实字节一致；CI 有界获取、核验后供给显式本地资源入口，不修改原分流规则，也不冒充原 HTTP provider 下载。数据不进入本仓库、APK 或新上传的 seed。

**许可证、署名与证据：** 源码仓库许可元数据为 GPL-3.0，核对版本 `4178770badecb1b349fbcd62c737e0d7a2079729`、LICENSE blob `f288702d2fa16d3cdf0035b15a9fcbc552cd88e7`；固定数据树未含 LICENSE 文件，第三方数据仍保留各自来源、版权和许可约束，不推定新的再分发授权；[固定数据树](https://github.com/MetaCubeX/meta-rules-dat/tree/bfa68b978ec9c0494203d7c0d64e186640f7257b)、[源码 LICENSE](https://github.com/MetaCubeX/meta-rules-dat/blob/4178770badecb1b349fbcd62c737e0d7a2079729/LICENSE)。

#### [opencv/opencv](https://github.com/opencv/opencv)

**固定版本 / revision：** release `4.12.0`；官方 GitHub tag peel 至 commit `49486f61fb25722cbcf586b7f4320921d46fb38e`。

**用途与采用方式：** 只读比较 `findTransformECC` 的 ECC 几何配准准则、初始变换与收敛边界；不作为独立验收标准。未复制代码、未增加库依赖，不声称本项目校准已通过或据此建立阈值。

**许可证、署名与证据：** 固定 `tracking.hpp` 文件头保留 BSD-3-Clause 声明与版权；仓库根目录 [`LICENSE`](https://github.com/opencv/opencv/blob/49486f61fb25722cbcf586b7f4320921d46fb38e/LICENSE) 为 Apache-2.0，分别按文件声明与仓库许可范围记录，不将该文件头归为 Apache-2.0。[固定 `tracking.hpp`](https://github.com/opencv/opencv/blob/49486f61fb25722cbcf586b7f4320921d46fb38e/modules/video/include/opencv2/video/tracking.hpp)、[官方 release](https://github.com/opencv/opencv/releases/tag/4.12.0)。

#### [scikit-image/scikit-image](https://github.com/scikit-image/scikit-image)

**固定版本 / revision：** release `v0.26.0`；官方 GitHub tag peel 至 commit `ee0a7a3ebd9ac8c2602f40e55bc015a3c8a81ae8`。

**用途与采用方式：** 只读参考 `phase_cross_correlation` 的亚像素平移与残差语义，以及归一化、噪声对适用性的影响；不是已证实的色散分类器。未复制代码、未增加库依赖、未从该来源推导验收阈值，也不声称本项目校准通过。

**许可证、署名与证据：** BSD-3-Clause；保留 scikit-image 原署名；`LICENSE.txt` 还列有特定文件的其他许可说明。[固定实现](https://github.com/scikit-image/scikit-image/blob/ee0a7a3ebd9ac8c2602f40e55bc015a3c8a81ae8/src/skimage/registration/_phase_cross_correlation.py)、[0.26 API 文档](https://scikit-image.org/docs/0.26.x/api/skimage.registration.html)、[固定 `LICENSE.txt`](https://github.com/scikit-image/scikit-image/blob/ee0a7a3ebd9ac8c2602f40e55bc015a3c8a81ae8/LICENSE.txt)、[官方 release](https://github.com/scikit-image/scikit-image/releases/tag/v0.26.0)。

#### [android.googlesource.com/platform/tools/base](https://android.googlesource.com/platform/tools/base)

**固定版本 / revision：** Android Gradle Plugin `9.4.1` source artifact；Maven `gradle-9.4.1-sources.jar` SHA256 `08a69084ca47b2681671a611113ed919b986facb79dc24404fb7348d2c62a386`；同版本 `builder-9.4.1-sources.jar` SHA256 `384e5cfd3aa1292a85145c40f0b4b9f4af6f963c3c93d38ef8c19eff374b159a`（没有可核实的 Git commit，故不填写 commit）

**用途与采用方式：** 历史 QA83 testAPK-only task graph 只读调查 `ProguardConfigurableTask.kt`、`AndroidTestTaskManager.kt`、`R8Task.kt` 的 task/mapping 输入关系，该次 init 候选未执行或采用。后续正式接入公开 classfile API，并参考 `ClassFileProviderFactory.java` 与 `r8Tool.kt` 的有序 library provider 语义，修复重复库类误判：按 boot / compile classpath 顺序选首个定义，同时保留源码冲突和缺失接口的严格失败；未复制 provider 实现。真实 AGP 构建已在客户端 CI 执行，修正后的完整构建仍须验收

标准版原包诊断另只读核对[固定 `sdkmanager.sh`](https://android.googlesource.com/platform/tools/base/+/dcded801a4942d06805cc74b56dc2cecbece2f80/sdklib/wrappers/sdkmanager.sh)，提交为 `dcded801a4942d06805cc74b56dc2cecbece2f80`。该 wrapper 的 `--licenses` 警告并返回成功，用于解释 CI 新工具未生成旧 preview 许可记录的边界；参考源与运行二进制身份分别记录，不互相冒充。诊断流程改用环境中已存在且核版本为 12.0 的 Java SDKmanager 执行正式许可登记，保留实际退出码和原许可文件检查；未复制 wrapper 实现、未新增或伪造许可文件。原文件保留 AOSP 2026 的 Apache-2.0 版权头。

共享 Flutter Lite 的独立平台验收 runner 另只读核对同一 `9.4.1` source artifact 的 `TestApplicationTaskManager.kt`、`CheckTestedAppObfuscation.java`、`ProguardConfigurableTask.kt`、`R8Task.kt`、`PublishingSpecs.kt`、`BundleAllClasses.kt` 及 `TestVariantFactory.java`。独立测试启用官方 Test R8 并消费目标 App mapping，复用既有 typed TraceReferences 生成最小 App ABI keep；独立插件默认仅创建 debug，验收模块显式创建 release；Kotlin friend 关联目标实际发布的 compile Jar，保留生产 internal 可见性。不复制上游实现，不关闭生产混淆。源码接线与真实 Gradle/R8、Android 验收分别记录。

同源 `TaskManager.kt`、`LinkApplicationAndroidResourcesTask.kt`、`ArtifactsImpl.kt` 与 `InternalArtifactType.kt` 另用于核对资源类来源：AGP 将 `COMPILE_AND_RUNTIME_R_CLASS_JAR` 加入 PROJECT scoped classes，其中包含依赖的 R 类。ABI 推断通过该精确 provider 将测试资源 jar 归入依赖输入，保留项目代码重叠错误及测试自有资源引用；不按类名豁免冲突，也不修改生成文件。

同源 `ComponentImpl.kt` / `ComponentUtils.kt`、`ProvidedClasspath.kt` 与 `ProguardConfigurableTask.kt` 另用于独立平台 Test R8 的真实依赖闭包：通过目标 release variant 的公开 `compileClasspath` FileCollection 提供 compileOnly 类型，保留 pre-R8 producer 依赖，替代手写且已漏 Camera 类型的清单；不把目标 Kotlin/Javac 业务类或这些依赖打进 runner，不宣称文件依赖自动按 Maven 坐标对齐 runtime。已确认的 Lifecycle runtime 仍单独对齐。原生封包另按 [JniLibsPackaging.keepDebugSymbols](https://developer.android.com/reference/tools/gradle-api/9.4/com/android/build/api/dsl/JniLibsPackaging#keepDebugSymbols()) 将已绑定收据的 Meow 核心纳入现有保留列表，防止 AGP 再次 strip 改变字节；不放宽 native 哈希、ELF、JNI 或对齐验收。

同一 `9.4.1` source artifact 的 `VariantDependenciesBuilder.java`（791–798、823–838）、`VariantDependencies.kt`（205–207、258–270）、`FilteringSpec.kt`（65）与 `PackagedDependenciesWriterTask.kt`（178–215）另用于核对独立测试的共享 runtime 分类。平台 Test variant 通过公开 [`Component.runtimeConfiguration`](https://developer.android.com/reference/tools/gradle-api/9.4/com/android/build/api/variant/Component#runtimeConfiguration()) 和 Gradle `shouldResolveConsistentlyWith` 复用同项目 androidTest 的目标版本关联，再由 AGP 原有 PROVIDED / packaged-dependencies 过滤 App 已提供的组件；处理 tracing 从旧 Java module 转为 Android KMP variant 的真实分类差异，不逐类排除或关闭 R8。配置期仅建立关联，不解析 Configuration；实际解析组件/capability、PROVIDED 元数据、最终 DEX 与 App ABI keep 差异仍须由真实构建验证。

独立 driver 的取包另核对同源 `ApplicationVariantImpl`、`ProjectInfo`、`VariantPathHelper` 与 `BuiltArtifactsImpl`：根 module 默认 APK 名来自 archivesName，不是目录名。流程消费 AGP `output-metadata.json` 的唯一 release 输出，再沿原签名、包身份和 App 前后哈希校验；后续封存复用同一路径，避免猜测或改写构建身份。

另参考 Android tools/base 固定提交 [`44330ad8b855e38930c70ca44f65e781dd95d1ab`](https://android.googlesource.com/platform/tools/base/+/44330ad8b855e38930c70ca44f65e781dd95d1ab) 及其外部 Kotlin 构建脚本回归，定位 KT-89716 对已应用 KTS 的 FIR/UAST 分类问题。Lite 两入口在原有时点直接应用既有共同插件，移除多余脚本中转；未复制上游补丁、升级依赖或关闭 lint，实际 lint 结果仍由新源码 CI 核验。

**许可证、署名与证据：** Apache-2.0；sources jar 原版权头及 `NOTICE`，有序 provider 源文件保留 AOSP 2017 署名；`NOTICE` 解压后 SHA256 `4842d6b86dc14afab28106d484946e1f927974896772c4644030be8758405ae0`。固定 `ClassFileProviderFactory.java` SHA256 `d400669af2f4773736dd1b85b01060d5d7051ba681d9611c535498b6d3b8b412`，第 49、64–65 行为顺序选首个 descriptor 的来源依据；[官方 Gradle source artifact](https://dl.google.com/dl/android/maven2/com/android/tools/build/gradle/9.4.1/gradle-9.4.1-sources.jar)、[官方 Builder source artifact](https://dl.google.com/dl/android/maven2/com/android/tools/build/builder/9.4.1/builder-9.4.1-sources.jar)

#### [AOSP frameworks/base](https://github.com/aosp-mirror/platform_frameworks_base)

**固定来源：** Android 13/API 33 的 `android-13.0.0_r1`；[`PackageManagerServiceUtils.getNextCodePath`](https://github.com/aosp-mirror/platform_frameworks_base/blob/android-13.0.0_r1/services/core/java/com/android/server/pm/PackageManagerServiceUtils.java#L1111-L1139) 与 [`PackageManagerService.RANDOM_DIR_PREFIX`](https://github.com/aosp-mirror/platform_frameworks_base/blob/android-13.0.0_r1/services/core/java/com/android/server/pm/PackageManagerService.java#L512)。

**用途与采用方式：** 只读核对系统安装目录的 `~~` 前缀和随机路径。Lite Android 验收工具接纳实际 `pm path` 输出中的 `~` 字符，继续要求单一 `/data/app/…/base.apk`，并读取已安装 APK 比较封存哈希；未复制实现、引入依赖或更改应用包。

同一 API33 固定来源的 [`LoadedApk.makePaths`](https://github.com/aosp-mirror/platform_frameworks_base/blob/android-13.0.0_r1/core/java/android/app/LoadedApk.java#L470-L475) 另用于核对 instrumentation APK 在目标 APK 前的类加载路径顺序，解释原独立 driver 的同名协程类遮蔽；验收复用已封存且经 App R8 mapping 关联的 same-target 平台 runner，不复制或修改系统实现。

**许可证与署名：** Apache-2.0，保留上游文件的 AOSP 版权与许可头；仅作路径和类加载协议参考。

同一 `android-13.0.0_r1` 来源另只读核对 [`SQLiteSession.executeSpecial`](https://github.com/aosp-mirror/platform_frameworks_base/blob/android-13.0.0_r1/core/java/android/database/sqlite/SQLiteSession.java#L821-L831) 将 BEGIN 改为独占事务；[`SQLiteDatabaseConfiguration`](https://github.com/aosp-mirror/platform_frameworks_base/blob/android-13.0.0_r1/core/java/android/database/sqlite/SQLiteDatabaseConfiguration.java) 与 [`SQLiteConnectionPool`](https://github.com/aosp-mirror/platform_frameworks_base/blob/android-13.0.0_r1/core/java/android/database/sqlite/SQLiteConnectionPool.java) 的只读单连接配置，以及 [`SQLiteDatabase.OpenParams`](https://github.com/aosp-mirror/platform_frameworks_base/blob/android-13.0.0_r1/core/java/android/database/sqlite/SQLiteDatabase.java) 的显式无限 idle timeout。结合 [SQLite 官方 data_version 文档](https://www.sqlite.org/pragma.html#pragma_data_version)，迁移和业务来源核验复用系统只读连接并比较同一连接的读取前后版本，拒绝并发提交造成的混合读；不修改系统设置或使用隐藏 API。仅参考平台代码与公开接口，未复制实现或新增依赖；保留 AOSP 2006/2011 版权与 Apache-2.0 许可。参考 tag 不作为实际运行镜像的源码身份。

同一 API33 固定来源的 [`ContextImpl.getFilesDir`](https://github.com/aosp-mirror/platform_frameworks_base/blob/android-13.0.0_r1/core/java/android/app/ContextImpl.java#L731-L737) 另用于核对平台私有路径由 dataDir 构造、没有 canonical 保证。Lite 仅规范化可信 Context 根，复用现有私域门；不复制 AOSP 实现或将参考版本冒充手机系统来源。

原生只读 Flutter 偏好入口同样复用项目已验证的可信根规范化规则：先解析系统 dataDir，再对 shared_prefs 和 XML 保持普通目录／文件、无链接、规范路径与归属检查，并以 NOFOLLOW_LINKS 打开。系统用户零别名另只读参照固定 [`Zygote.cpp`（efa0fa985d6ee60ef00b3e14bca8c2a95ef8dc57）](https://android.googlesource.com/platform/frameworks/base/+/efa0fa985d6ee60ef00b3e14bca8c2a95ef8dc57/core/jni/com_android_internal_os_Zygote.cpp) 的数据目录链接建立逻辑；仅作平台行为参考，不复制实现、不放宽子路径边界，也不把参考提交当作实际设备源码。实际首次启动仍须由 Android 读回验证。

同一 Android 13 tag 的实际 peeled commit `0d3ff311e6e80dee7fe88a2a2cfa272ce231c3c6`（tag object `a4cd7977df1c42b7c215acc47a34227fff06a7a2`，只读 ls-remote 核对）另用于本机已记录用量存储边界：核对 [AtomicFile.java](https://github.com/aosp-mirror/platform_frameworks_base/blob/0d3ff311e6e80dee7fe88a2a2cfa272ce231c3c6/core/java/android/util/AtomicFile.java) 的显式调用者互斥及 finishWrite 部分失败仅日志行为，和 [BackupAgent.java](https://github.com/aosp-mirror/platform_frameworks_base/blob/0d3ff311e6e80dee7fe88a2a2cfa272ce231c3c6/core/java/android/app/backup/BackupAgent.java) 对 noBackupFilesDir 的强制排除。两版通过同一共享 Android 实现调用公开 AtomicFile/Os.fsync，在 app-private no_backup 内写专用账本，补显式 fd sync、目录 fsync、checksum/readback 和单 writer lease/CAS；未复制 AOSP 类、未改其它配置备份规则、未引入新库。此 tag 是设计来源，不冒充实际手机系统版本或已测物理落盘。保留 AOSP 2009 版权与 Apache-2.0 许可。

#### [AOSP libcore](https://android.googlesource.com/platform/libcore/)

**固定来源：** Android 13/API 33 的 `android-13.0.0_r1`，提交 `7267082c39a25fb5afbc4eeb5752c1b276d29344`；[JSONObject.java](https://android.googlesource.com/platform/libcore/+/7267082c39a25fb5afbc4eeb5752c1b276d29344/json/src/main/java/org/json/JSONObject.java) SHA256 `4d3ce46839c56c6b4ec650aa983ed40fbda9fdf07895372f6c27bcc8cf0cca85`。

**用途与采用方式：** 只读核对构造函数读取首个 JSON 值而不校验输入耗尽的边界；未复制实现或替换系统 JSON 库。Lite 对固定 Native 端口绑定错误线协议做完整匹配后才保留原响应，避免尾随内容、重复字段或非标准语法进入诊断；Rust 协议保持不变。

**许可证与署名：** Apache-2.0，原文件保留 AOSP 2010 版权及许可头；仅作实现参考，未引入运行依赖。

同一 Lite packaging 候选 94 另按 AGP 9.4 官方 [`AndroidComponentsExtension`](https://developer.android.com/reference/tools/gradle-api/9.4/com/android/build/api/variant/AndroidComponentsExtension) 与 [`ApplicationVariantBuilder`](https://developer.android.com/reference/tools/gradle-api/9.4/com/android/build/api/variant/ApplicationVariantBuilder) 公共 API 核对 `beforeVariants` 与 `enableAndroidTest` 生产 test variant 隔离。此处仅记 API 参考；不代表候选 Gradle task graph或 test APK生产已通过。

#### [cli/cli](https://github.com/cli/cli)

**固定版本 / revision：** `4f2cfe92e3499f8581bf39db77e0a1431fa7b55c`（2026-10-23）。

**用途与采用方式：** 只读核实 GitHub CLI 的分页输出与参数互斥规则；`gh api --paginate --slurp` 返回按页包装的数组，不能同时使用 `--jq` 或 `--template`。本仓库的站点脚本改为先收集原始分页数据，再用自有 Node helper 严格校验并有界合并；未复制或适配 CLI 实现。

**许可证、署名与证据：** MIT，保留固定版本 `LICENSE`；[参数互斥检查](https://github.com/cli/cli/blob/4f2cfe92e3499f8581bf39db77e0a1431fa7b55c/pkg/cmd/api/api.go#L2081-L2098)、[分页输出](https://github.com/cli/cli/blob/4f2cfe92e3499f8581bf39db77e0a1431fa7b55c/pkg/cmd/api/api.go#L2249-L2265)、[官方手册](https://cli.github.com/manual/gh_api)。

#### [sindresorhus/github-markdown-css](https://github.com/sindresorhus/github-markdown-css)

**固定版本 / revision：** `v5.9.0` / `265b22aa79815418195f453352456d5784bb7580`

**用途与采用方式：** 仅用于本外部任务目录的临时 GitHub GFM 文档预览；没有加入 Aerove 产品源码、依赖、构建或运行时，不用于产品页面。

**许可证、署名与证据：** MIT；固定提交中的小写 [`license`](https://github.com/sindresorhus/github-markdown-css/blob/265b22aa79815418195f453352456d5784bb7580/license) 文件。

#### [dtolnay/anyhow](https://github.com/dtolnay/anyhow)

- 固定版本：[`1.0.104`](https://github.com/dtolnay/anyhow/tree/1.0.104)，许可 `MIT OR Apache-2.0`（[该版本 Cargo 元数据](https://github.com/dtolnay/anyhow/blob/1.0.104/Cargo.toml)）。复用现有锁内版本为桥接层显式依赖，不替换 Core 版本或解析器。
- 用途与采用方式：CI312 ConfigLoad 私有诊断保留原 `anyhow::Error` 本体，按该版本公开 [`chain` / `as_ref` / `downcast_ref`](https://docs.rs/anyhow/1.0.104/anyhow/struct.Error.html) 借用真实 typed 根和 context/backtrace；不使用 `into_boxed_dyn_error` 冒充无损根 downcast。公共错误继续采用有限安全投影，私有原因不写公共日志。仅参照并调用 API，未复制上游实现；实际 Native 运行验证单独记录。

#### [concord-net/concord](https://github.com/concord-net/concord)

**固定版本 / revision：** `fcd534e14290150415c52bff02509ad330499105`（上游 `0.1.1+3`；作为 `apps/aerove-concord/concord` 子模块 gitlink）。配套 `75f4014f32e149732979cf167485820199263400` 早于此提交；本次差异在 VLESS 重启恢复互操作测试增加等待。

**用途与采用方式：** AEROVE Concord 第三版本的 Rust/Concord 核心与桌面/Android 嵌入源码；以根仓库子模块原样接入独立应用根，不复制进共享客户端，不修改上游许可证或源码。基线包含 MITM、Tailscale、smart 组、Requests/HTTP 捕获、Usage 等能力；实际核心构建与设备验收另记。

**许可证、署名与证据：** GPL-3.0-or-later；[固定提交](https://github.com/concord-net/concord/tree/fcd534e14290150415c52bff02509ad330499105)、[LICENSE](https://github.com/concord-net/concord/blob/fcd534e14290150415c52bff02509ad330499105/LICENSE)、[Cargo.toml](https://github.com/concord-net/concord/blob/fcd534e14290150415c52bff02509ad330499105/Cargo.toml)（`license = "GPL-3.0-or-later"`）、[README](https://github.com/concord-net/concord/blob/fcd534e14290150415c52bff02509ad330499105/README.md)。保留上游版权、`THIRD_PARTY_NOTICES.md` 与子模块原许可证；核心构建与设备验收仍单独记录。

#### [chen08209/prism_ui](https://github.com/chen08209/prism_ui)

**固定版本 / revision：** `c661c8040033daac613f12e8bedae0f4d061e69f`（作为 `apps/aerove-concord/plugins/prism_ui` 子模块 gitlink，pubspec 版本 `0.1.3`）；相较先前 `be311026e8951345a39a9152559aa924fd9dc021`，该提交调整 shader 中 contrast UV 与 fade 的打包，适配 Metal 缓冲区上限。

**用途与采用方式：** AEROVE Concord 第三版本的 Flutter 组件库与 shader，随独立 Flutter 源码树以子模块原样接入；Standard 与 Lite 不引入该子模块，继续使用 `packages/aerove_client` 的自有界面实现。保留原许可证、版权、`NOTICE` 及其中列明的第三方代码许可（包括 material_color_utilities 的 Apache-2.0、material_new_shapes / super_sliver_list / navigator_resizable 的 MIT、Flutter 的 BSD-3-Clause 等）。

**许可证、署名与证据：** GPL-3.0；[固定提交](https://github.com/chen08209/prism_ui/tree/c661c8040033daac613f12e8bedae0f4d061e69f)、[LICENSE](https://github.com/chen08209/prism_ui/blob/c661c8040033daac613f12e8bedae0f4d061e69f/LICENSE)、[NOTICE](https://github.com/chen08209/prism_ui/blob/c661c8040033daac613f12e8bedae0f4d061e69f/NOTICE)、[pubspec.yaml](https://github.com/chen08209/prism_ui/blob/c661c8040033daac613f12e8bedae0f4d061e69f/pubspec.yaml)。未在本仓库修改子模块源码。

### 来源登记边界

版本、commit、许可证分别按表中对应证据记录；缺失信息不从仓库名或最新上游状态推定。`Cargo.lock`/Maven/Pub锁定值标识依赖时，若未核实源码commit，版本列仅陈述已固定的发行版本与锁校验值。`russh`、`shadowquic`、`boring-noise`等peer测试读取上游API但未复制其实现；只读调查也与实际运行依赖分开。Cargo、Dart SDK和网络库的只读研究来源不代表被复制进产品。

本名单不展开所有Cargo/Pub/Maven传递依赖，也不扫描缓存、class或二进制。订阅数据、用户私密URL及query token不属于来源登记内容。若新功能开发实际打开并采用了额外GitHub实现，应在同一节增补仓库、已证revision、用途、采用方式、许可证与来源证据；只有搜索命中或未被采用的外部页面不应登记成已采用来源。
## 多个来源，独立交付

| 来源 | 职责 | 纳入规则 |
| --- | --- | --- |
| FlClash | Standard/Lite 选择性客户端参考；AEROVE Concord 历史导入基线 `v0.9.6-pre.4`，当前按需三方移植 `v0.9.7` | 已在 PR #7 提交；`v0.9.7-pre.2` 和 `v0.9.6` 保留为差异参照；CI 运行状态另记 |
| concord-net/concord | AEROVE Concord 第三版本 Rust/Concord 核心 | 固定 `fcd534e14290150415c52bff02509ad330499105`（`0.1.1+3`），以子模块原样接入，GPL-3.0-or-later；核心构建与设备验收独立记录 |
| chen08209/prism_ui | AEROVE Concord 第三版本 Flutter 界面组件库 | 固定 `c661c8040033daac613f12e8bedae0f4d061e69f`，以子模块原样接入，GPL-3.0；Standard/Lite 不引入 |
| MetaCubeX/mihomo | 标准版代理核心 | 新增固定候选 `v1.19.36` / `d3dadabf36a8bc9b957f3b023e2b41d47cc17cd0`；运行时升级与适配、构建和设备回归按独立证据验收 |
| meow-rs/meow-rs | Lite 固定代理核心 | 当前 `Prerelease-Alpha` / `965877fa7674d28e8d6c1ffee05103c20b54ca12`，按 `source.json` 固定；上一稳定回滚锚为 `v0.33.3`；CI 待验收，真机暂缓 |
| ibigbug/clash-rs | Lite 历史核心检查点 | 保留源码、许可、测试和实测证据，不继续扩展或复用成 Meow 的验收结论 |
| Android 图形库与 Flutter | 两版呈现基础 | 固定依赖并保持共同视觉、交互、功能和刷新策略；框架差异不构成删减理由 |

产品版本、签名、更新地址、验收和发版由 Aerove 决定。上游发布是评估依赖更新的输入，不是跳过兼容性验证或自动发版的授权。借鉴代码仍须保留原始版权与许可证；独立维护不意味着重写历史或宣称全部代码原创。

GitHub 的 fork 网络关系单独处理，不是上述开发治理的前提。当前保留 `IvanSolis1989/Aerove` 地址、发布资产和升级入口。根据 [GitHub 官方脱离 fork 文档](https://docs.github.com/en/pull-requests/how-tos/work-with-forks/detaching-a-fork)，脱离会丢失 Star、议题、PR、Wiki 等仓库记录，且不可恢复关联；Git 提交历史会保留。不能把移除标记描述成无损操作，也不能直接删除重建仓库。真正执行前应列出保存、恢复和无法恢复的记录，以及发行地址、Secrets、工作流和客户端更新入口的影响，取得针对该具体结果的授权。

## 选择性参考

`.github/workflows/sync-upstream.yaml` 现在是 **Review upstream reference**，只接受手动触发，不再定时合并、推送 main 或触发 Android 构建。输入明确的公开 Release 标签后，它以只读权限核对发布状态、可下载资产和 peeled commit，只输出参考摘要。

只有标签而没有公开发行证据不等于已发布。GitHub Release 页面之外的官方发行渠道也须核对实际安装包与构建源码，不能把只有源码的标签归档当作发行。
暂停的整合不能因定时任务或仅有新标签自动恢复；须有用户当前明确授权与相应来源核验。

2026-10-22 用户已明确授权参考 FlClash `v0.9.2-pre.1`：官方频道实际分发安装包并指向
[成功构建 39748575294](https://github.com/chen08209/FlClash/actions/runs/39748575294)，对应固定源码 `7220961f7c5e494df831ca196ab53ef08a17e926`。
本次独立分支基于该真实来源审查；旧 `43d6bd78` 冻结工作不能冒充新目标。此专项授权不恢复自动合并，也不要求 Aerove 采用上游版本号。

2026-10-25 用户明确要求并入 FlClash 上游的可取更新（以 0.9.2-pre.2 为例）。核验：`v0.9.2-pre.2`（`8baf8548a383be522114189a8e095d1e76fda116`）只有轻量标签，没有 GitHub Release；[`v0.9.2`](https://github.com/chen08209/FlClash/releases/tag/v0.9.2) 于 2026-10-24T06:18:34Z 公开发布（非预发布，16 个资产含 `SHA256SUMS`，资产摘要 `sha256:a3083cb0bb826e78f0ac84d39c6eda7a8c2dfc62e80021d8f30fdfe801cee04b`），由标签推送的[成功构建 40068002287](https://github.com/chen08209/FlClash/actions/runs/40068002287) 产出，指向 `7fd417fb9a9a277c6a9339a8ac87f907df7c25f7`，与上游 `main` 一致，并包含 pre.2 的全部内容。
上游重写了 pre.1、pre.2 与正式版的历史，三者互不为祖先，因此按正式版整合：先逐项移植已采用的改动，再以 `7fd417fb` 为第二父提交记录血缘，合并树只保留第一父内容和来源元数据。此专项授权不恢复自动合并，产品版本不采用上游编号；标准版采纳的共同功能已列入 Lite 对等计划。

本轮按裁定编号逐项采纳 U01–U10 与 U24，编号与上游提交的对照见血缘合并提交说明。U24 的 `.agents/architecture.md` 路由一致性一节是改编，其中数句沿用上游 `7fd417fb` 同名文件的原文表述（由 `8176ccef` 引入），按 GPL-3.0 保留来源。三个待定项结论如下：

- U12（`5d6552dc` 通用覆写可选化）不采纳，保持现有强制通用默认值。
- U26（Mihomo Alpha `6780eeeb`、`91e85eeb`）不提前回补，等下一个官方稳定版。
- U27（meow-rs `main` 上 `33ec533f` 等提交）不提前回补，等下一个正式 tag。

Lite 的对等计划与不适用依据见 [Meow 迁移记录](../aerove-lite/core/meow-migration.md)。

确需借鉴代码时，先说明解决的 Aerove 问题与来源提交，选择最小相关改动，保留许可证与署名，进入独立功能分支审查和验证。整套合并上游不是默认更新方式。库与代理核心的更新同样要固定来源，经过本产品功能、配置和平台契约验证。

## 产品版本和血缘证据分离

- `pubspec.yaml` 的语义版本属于 Aerove。`tool/aerove_version.py release-plan` 生成显示版本、通道、Android versionCode 和 Release tag，不给新版本自动添加 `-X`。
- 标准版 Android versionCode 为 `2026102200 + 原实际构建 GITHUB_RUN_NUMBER`。该基数在仓库重建时用于跨过历史 `2026101849`；当前已发布稳定编号为 `2026102340`，不能再把 `2026102201` 当作可发布的新编号。后续构建必须高于该产品已发布的最高编号，具体见[独立版本规范](VERSIONING.md)。旧 `-X` 资产继续按旧编号基数校验，不改写历史包，也不改变包名或签名来绕过升级检查。
- `tool/upstream-version.json` 保留已纳入历史的 FlClash 来源，不是产品更新开关。发布仍验证其 source/tag 的祖先关系、原始来源中的 pubspec 与记录一致，避免伪造血缘；不要求当前产品版本等于历史来源，也不要求网络上最高标签已经整合。
- `tool/xclash_version.py` 保留旧版本与来源记录的解析能力，历史 `0.9.1-X+...` 资产不重写，也不会因新的产品版本规则而失效。

两产品的主/次/修订升级、预发布阶段及当前候选按[独立版本规范](VERSIONING.md)维护。
含预发布标识的产品版本进入 preview 通道，否则进入 stable；版本选择对应实际变更，不由上游标签触发。

## 构建一次，推广原产物

分支执行完整 verify、APK 构建和 Android 单元测试。精确同一提交快进进入 main 后，发布工作流查找同仓库、同工作流、当前 attempt 的完整成功构建，按唯一且未过期的 artifact ID 下载；命中后跳过重复编译，没有合格产物才构建。查询错误或下载/校验失败明确停止。

推广继续核对空生成补丁、精确 verified tree、真实源提交、原工作流与编号、产品版本与历史来源、两份文件哈希、ZIP CRC、ARM64 主库、包信息和签名。第三方 JNI 可以含其他 ABI，Flutter/app/Go/Rust 主库只允许 ARM64。校验原旧包时不传 `--pubspec`；独立产品包必须传发布源中的 `--pubspec`，以产品版本验证，不把历史上游版本当作产品版本。

`BUILD_INFO.json`、APK 和 SHA256SUMS 不因推广而改变；显示版本和 workflow 保留第一次实际构建的信息，发布运行另外记录。stable 可更新 latest，preview 标记为 prerelease 且不替换稳定 latest。

固定测试签名和 `com.follow.clash.dev` 保持已有升级边界。密钥继续来自现有仓库 secret，不能删除重建或换成临时签名。正式包默认最低 Android 7.0；原生视觉研究的 API 门槛不会悄悄提高生产 minSdk。

## 发版和文档

更新说明从实际构建源码的 `docs/aerove/CHANGELOG.md` 精确版本段或本轮新待发布段生成，既支持旧 `-X` 格式，也支持独立产品 SemVer 与构建号；旧说明、空说明和不匹配来源阻止发布。

发布完成后，正式下载 APK、BUILD_INFO 和 SHA256SUMS，核对与被推广原产物逐字节相同，以及 source/version/run/signature/CRC/ARM64/Release 状态和正文。验收后才归档 CHANGELOG，记录日本时区日期、源提交、原构建与发布链接。纯文档归档不触发重复发版。

仅修改发布流程和工具、且应用输入未变时，复用已有应用验证并补做对应工具及工作流检查，不为流程上线重复编译同一应用。不能由此跳过真实应用变更的验证，也不能把工具检查通过描述为新 APK 已验收。

完整架构方向、前端渲染和后端替换的验收边界见[独立架构](INDEPENDENCE.md)。
