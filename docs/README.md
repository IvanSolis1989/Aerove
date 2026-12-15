# Documentation

[Project home](../README.md) / Documentation

Start with product usage, development status or engineering references. The repository maintains three independent products: Standard and Lite share client specifications, while AEROVE Concord is a standalone Rust/Concord edition. All maintain separate implementations and release identities.

## Products and usage

- **[AEROVE Standard](aerove/README.md)**: application behavior, defaults, background operation and release history.
- **[AEROVE Lite](aerove-lite/README.md)**: shared Flutter UI, native Android integration, pinned Meow migration and first-release requirements.
- **[AEROVE Concord](aerove-concord/README.md)**: standalone Rust/Concord edition aligned with FlClash v0.9.6-pre.4, its fixed sources, identity and verification status.

## Engineering references

| Topic | Entry point | Authority |
|---|---|---|
| Shared UI, functionality and performance requirements | [Shared specifications](shared/README.md) | Current specification |
| Development, builds and upstream maintenance | [Development](development/README.md) | Current engineering rules |
| Selection evidence and unresolved technical findings | [Research](research/README.md) | Research evidence, not acceptance |
| Superseded material and upstream release history | [Archive](archive/README.md) | Historical reference |

Read the [repository layout policy](development/REPOSITORY_LAYOUT.md) before adding files. Temporary logs and candidate artifacts belong outside this documentation directory.

Language rollout is staged: these entry pages and the project README default to English. Some linked detailed specifications, audits and historical release records still contain Chinese; they have not been represented as fully translated. Their technical requirements and evidence remain in force. See [language coverage](development/LANGUAGE_COVERAGE.md).

<details>
<summary>简体中文</summary>

# 文档导航

[项目首页](../README.md) / 文档

从日常使用、产品进展或参与开发开始，进入对应主题。仓库维护三款独立产品：标准版与 Lite 共享客户端规格，AEROVE Concord 为独立 Rust/Concord 版本；各自维护实现与发行身份。

## 使用与产品

- **[AEROVE 标准版](aerove/README.md)**：使用行为、默认设置、后台行为与发行记录。
- **[AEROVE Lite](aerove-lite/README.md)**：原生 Android 产品说明、Meow 迁移进展与首发边界。
- **[AEROVE Concord](aerove-concord/README.md)**：独立 Rust/Concord 版本，对齐 FlClash v0.9.6-pre.4，记录固定来源、身份边界与验证状态。

## 开发与参考

| 需要了解什么 | 入口 | 文档性质 |
|---|---|---|
| 两版必须一致的界面、功能和性能约束 | [共享契约](shared/README.md) | 有效规格 |
| 如何开发、构建和维护上游 | [开发维护](development/README.md) | 有效开发规则 |
| 选型依据与尚未闭环的技术审计 | [调研](research/README.md) | 研究证据 |
| 被替代资料和原项目发行历史 | [历史归档](archive/README.md) | 历史参考 |

新增文件前先阅读[归档规则](development/REPOSITORY_LAYOUT.md)。临时日志和候选产物不进入本目录。

</details>
