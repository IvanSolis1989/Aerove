<!-- xclash-owned-readme -->
<!-- xclash-repository: IvanSolis1989/Aerove -->
# AEROVE

English · [简体中文](README.zh-CN.md)

An independently maintained proxy client with three products in one repository.

## <a name="download"></a>AEROVE Standard

Flutter + Mihomo; Android, Windows, macOS and Linux.

**Source:** [apps/aerove](../../apps/aerove/) · **Release:** [Stable APK](https://github.com/IvanSolis1989/Aerove/releases/latest/download/Aerove-android-arm64.apk)

<!-- aerove:releases:start -->
- **Stable** · [0.13.0](https://github.com/IvanSolis1989/Aerove/releases/tag/v0.13.0%2B2026102340) · Build `2026102340` · [Android ARM64 APK](https://github.com/IvanSolis1989/Aerove/releases/download/v0.13.0%2B2026102340/Aerove-android-arm64.apk)
- **Public preview** · [0.13.0-beta.4](https://github.com/IvanSolis1989/Aerove/releases/tag/v0.13.0-beta.4%2B2026102336) · Build `2026102336` · [Android ARM64 APK](https://github.com/IvanSolis1989/Aerove/releases/download/v0.13.0-beta.4%2B2026102336/Aerove-android-arm64.apk)
<!-- aerove:releases:end -->

## AEROVE Lite

Shared Flutter UI + native Android integration + meow-rs (in development); Android 13 / API 33+.

**Source:** [apps/aerove-lite](../../apps/aerove-lite/) · **Release:** No first public release yet. Test candidates are not release or device acceptance.

## AEROVE Concord

Standalone Rust/Concord edition aligned with FlClash `v0.9.6-pre.4` (`8cd5c451...`); Android package `dev.aerove.concord`.

**Source:** [apps/aerove-concord](../../apps/aerove-concord/) · **Release:** No public release yet. Initial baseline `0.1.0-alpha.1+2026121501`; Rust core and APK acceptance remain pending. See [AEROVE Concord documentation](../aerove-concord/README.md).

For Standard and Lite, shared UI, interactions and client features must remain identical in both directions. Only capabilities proven unsupported
by the pinned Rust engine may be deferred. Keep product versions, packages, signing identities and update feeds separate. AEROVE Concord keeps its own standalone Flutter tree with pinned `concord` and `prism_ui` submodules.

- [Standard preview releases](https://github.com/IvanSolis1989/Aerove/releases) (separate from stable latest)
- [Telegram channel](https://t.me/IvanSolis89) · [Community group](https://t.me/Olympus_Habitue)
- [Documentation](../../docs/README.md)
- [UI, function and performance contract](../../docs/shared/UI_CONTRACT.md)
- [AEROVE changelog](../../docs/aerove/CHANGELOG.md)
- [Workspace and document policy](../../docs/development/REPOSITORY_LAYOUT.md)
- [Development commands](../../.agents/commands.md)

## <a name="appearance"></a>Interface preview

<!-- aerove:showcase:start -->
Twelve combinations of the Standard development interface. Click an image for full size. Actual Flutter widgets rendered offline with no profile or connection; not Android device or Lite acceptance.

### Solid

**Classic monochrome**

<a href="../../docs/assets/screenshots/showcase-en/solid-classic-light.png"><img src="../../docs/assets/screenshots/showcase-en/solid-classic-light.png" width="300" alt="Solid · Classic monochrome · Light"></a> <a href="../../docs/assets/screenshots/showcase-en/solid-classic-dark.png"><img src="../../docs/assets/screenshots/showcase-en/solid-classic-dark.png" width="300" alt="Solid · Classic monochrome · Dark"></a>

**Aurora**

<a href="../../docs/assets/screenshots/showcase-en/solid-aurora-light.png"><img src="../../docs/assets/screenshots/showcase-en/solid-aurora-light.png" width="300" alt="Solid · Aurora · Light"></a> <a href="../../docs/assets/screenshots/showcase-en/solid-aurora-dark.png"><img src="../../docs/assets/screenshots/showcase-en/solid-aurora-dark.png" width="300" alt="Solid · Aurora · Dark"></a>

### Soft frost

**Classic monochrome**

<a href="../../docs/assets/screenshots/showcase-en/frost-classic-light.png"><img src="../../docs/assets/screenshots/showcase-en/frost-classic-light.png" width="300" alt="Soft frost · Classic monochrome · Light"></a> <a href="../../docs/assets/screenshots/showcase-en/frost-classic-dark.png"><img src="../../docs/assets/screenshots/showcase-en/frost-classic-dark.png" width="300" alt="Soft frost · Classic monochrome · Dark"></a>

**Aurora**

<a href="../../docs/assets/screenshots/showcase-en/frost-aurora-light.png"><img src="../../docs/assets/screenshots/showcase-en/frost-aurora-light.png" width="300" alt="Soft frost · Aurora · Light"></a> <a href="../../docs/assets/screenshots/showcase-en/frost-aurora-dark.png"><img src="../../docs/assets/screenshots/showcase-en/frost-aurora-dark.png" width="300" alt="Soft frost · Aurora · Dark"></a>

### Liquid clear

**Classic monochrome**

<a href="../../docs/assets/screenshots/showcase-en/clear-classic-light.png"><img src="../../docs/assets/screenshots/showcase-en/clear-classic-light.png" width="300" alt="Liquid clear · Classic monochrome · Light"></a> <a href="../../docs/assets/screenshots/showcase-en/clear-classic-dark.png"><img src="../../docs/assets/screenshots/showcase-en/clear-classic-dark.png" width="300" alt="Liquid clear · Classic monochrome · Dark"></a>

**Aurora**

<a href="../../docs/assets/screenshots/showcase-en/clear-aurora-light.png"><img src="../../docs/assets/screenshots/showcase-en/clear-aurora-light.png" width="300" alt="Liquid clear · Aurora · Light"></a> <a href="../../docs/assets/screenshots/showcase-en/clear-aurora-dark.png"><img src="../../docs/assets/screenshots/showcase-en/clear-aurora-dark.png" width="300" alt="Liquid clear · Aurora · Dark"></a>

Source: [`c2c06239555b51605a90f107ea4dc99c0845095f`](https://github.com/IvanSolis1989/Aerove/commit/c2c06239555b51605a90f107ea4dc99c0845095f) · [Render provenance](../../docs/assets/screenshots/showcase-en/render-info.json)
<!-- aerove:showcase:end -->

The historical codebase comes from [FlClash](https://github.com/chen08209/FlClash); original attribution and licenses are
preserved. AEROVE now owns its architecture and release process. Mihomo, meow-rs, Concord and prism_ui are independently pinned upstreams. Lite and AEROVE Concord have no public release yet.
This repository uses [GPL-3.0](../../LICENSE); dependencies retain their original notices.

---

Next: [Documentation](../../docs/README.md) · [Changelog](../../docs/aerove/CHANGELOG.md)

## <a name="start"></a>Get started

1. Select a published Standard build and read its release notes. Back up your data before switching builds.
2. Import a configuration or subscription that you are authorized to use. AEROVE does not supply proxy nodes or subscription services.
3. Select an outbound and routing mode, then connect. Android asks for VPN permission on first use.

Routing, DNS, application rules and regional rule sets are configurable technical features. Their presence is not a promise that a service is reachable in any country or network. Review [network behavior](../../docs/aerove/network-defaults.md) and [defaults](../../docs/aerove/defaults.md) before changing them.

## Responsible use and warranty

Use AEROVE only where you have authorization and in accordance with applicable law and service terms. You are responsible for the configurations, endpoints and third-party services you choose. Availability, performance, anonymity and suitability for a particular purpose are not guaranteed. No statement here promises that all data stays on-device or that third-party services collect no data.

The software is provided under [GPL-3.0](../../LICENSE), including its warranty disclaimer. This notice does not restrict rights granted by that license or replace applicable upstream license/NOTICE and source-distribution obligations. See [sources and acknowledgements](../../docs/development/upstreams.md#开源来源与鸣谢).
