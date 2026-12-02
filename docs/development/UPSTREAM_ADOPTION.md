# 双版本上游采纳表

[开发维护](README.md) · [上游来源与鸣谢](upstreams.md) · [交付验收](../shared/ACCEPTANCE.md)

本表记录 Standard 与 Lite 的采纳方向、当期基线和验收进度。两版通过独立候选和证据交付，能复用的客户端能力进入共享 Flutter 包。

## 2026-12-02 核对

- [FlClash 正式版 v0.9.5](https://github.com/concord-net/FlClash/releases/tag/v0.9.5) 固定为 [deba70d8](https://github.com/concord-net/FlClash/commit/deba70d80d2af509171f9c6465de9d14719f0399)。截图里的 [v0.9.5-pre.2+2 标签](https://github.com/concord-net/FlClash/tree/v0.9.5-pre.2%2B2) 固定为 d7e0cb5c。正式版作为这批功能的核对基准。
- Standard 当前固定 Mihomo v1.19.33。已核对 [v1.19.34](https://github.com/MetaCubeX/mihomo/releases/tag/v1.19.34) 的发布标识及 [0455d0d2](https://github.com/MetaCubeX/mihomo/commit/0455d0d28c4526937380505153e65a843d8612e8) 对应提交，升级候选待验证兼容补丁。
- Lite 当前固定 Meow v0.26.1。已核对 [v0.30.0](https://github.com/meow-rs/meow-rs/releases/tag/v0.30.0) 的发布标识及 [8e4e9484](https://github.com/meow-rs/meow-rs/commit/8e4e948464656380f46f3a98cb168fc35d7708db) 对应提交。首启门禁优先使用现有锁定核心。
- AEROVE 基线为 [a54b843c](https://github.com/IvanSolis1989/Aerove/commit/a54b843cf09c5c3e062ea235b9b42b9bafeef3e4)。[草稿 PR #6](https://github.com/IvanSolis1989/Aerove/pull/6) 在 dbcbbd0d，涉及访问控制和页面滚动，继续按原草稿审查。

## 历史承接

- 已复核此前的双版本恢复记录。已有错误保真设计继续保留，原生错误细节通过受控字段传递。
- [Native43](https://github.com/IvanSolis1989/Aerove/actions/runs/42349821128) 的 74059ec4 主机与核心检查通过。[Fresh45](https://github.com/IvanSolis1989/Aerove/actions/runs/42355187912) 的 a1cb6fd9 恢复生产输入导出失败，Android 被跳过。
- 旧订阅事务候选仍有 13 个未提交文件。将源身份、raw 快照和 SQL 元数据的原子提交作为后续恢复模块的约束，逐块核对旧改动和当前源码。
- 本轮继续以 Flutter 实施共享客户端。平台能力、包体与性能的收益分别按实际候选测量。

## 功能方向

| 功能 | 方向 | 当前决定 |
| --- | --- | --- |
| 日志页筛选 | 共用，Standard 先验 | 适配 FlClash v0.9.5 的筛选入口，复用当前列表和搜索，Windows 日志页回归通过 |
| 日志页设置核心等级 | Standard 优先 | 观察现有设置入口。Lite 的运行时应用和读回需要单独接线 |
| 默认代理绕过范围 | 共用 | 采用候选。先比对两版默认值与保存过的自定义配置，再验证 172.16.0.0/12 边界 |
| 请求时间线与 DNS 查询 | Standard 优先 | 观察。逐项核对 Mihomo 和 Meow 的事件、规则命中和失败字段 |
| Meow 首启与配置恢复 | Lite 优先 | 修复门禁。验证有效能力、可用配置和连接恢复后再选择核心升级批次 |
| 新版整套导航和布局 | 不采纳 | 保留 AEROVE 的共享 Flutter UI。单独评估可复用的交互与性能改进 |

## 独立候选

**Standard 日志页筛选**以 0.13.0+2026102201 为基线，发行版本在候选验收后冻结。采用 [FlClash 0db670d4](https://github.com/concord-net/FlClash/commit/0db670d42205d774b95fa4f0e2f438301f05d330) 的入口布局，沿用本项目的选择器、列表和空状态。测试覆盖选择、清除、与搜索组合及设置读回。Windows 主机用原基线执行既有 6 项通过。新增用例在基线失败 3 项，应用候选后 9 项全部通过。含搜索、工具栏和选择浮层的相关回归通过 48 项，Standard 与共享包静态分析均通过。Android 整包、性能和真实设备实测待候选阶段。需要回退时，撤回独立候选提交。

**Lite 首启门禁**以独立验收分支的 0.2.0-beta.8+40 候选推进。[17874744 的诊断](https://github.com/IvanSolis1989/Aerove/actions/runs/46828207759) 使用 API 35 x86_64 模拟器执行 ARM64 APK，复验推进到配置导入及选中后的 Rule 模式阶段，ADB 随后非零退出。代理组、分流、连接、停止、重连和进程重启待设备结果。历史订阅事务与 schema22 迁移证据按各自的源码和执行范围继续核对。

设备、语言切换、折叠屏、性能与 APK 体积在候选构建后分别登记。主机、模拟器和真机各列实际环境及测量口径。
