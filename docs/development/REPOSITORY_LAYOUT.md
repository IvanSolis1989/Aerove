# Repository layout

[Documentation](../README.md) · [Development](README.md) · [Repository instructions](../../AGENTS.md)

AEROVE has one application root. Run product commands in `apps/aerove-concord/`; run repository-wide checks from the root.

## Source and tooling

- `apps/aerove-concord/` contains the Flutter/Dart application, Android and desktop hosts, build configuration and license.
- `apps/aerove-concord/concord` is the pinned Concord core submodule.
- `apps/aerove-concord/plugins/prism_ui` contains the tracked Prism UI source and local Flutter package. See the [Prism UI source record](upstreams.md#prism-ui) for its import and licenses.
- `tooling/` and `.github/` hold workspace tools and active automation.
- `website/` contains the public website source.
- `.agents/` contains engineering and agent references.

## Documentation

- `docs/aerove-concord/` covers the product, configuration, and release status.
- `docs/shared/` contains the interface, appearance and acceptance specifications.
- `docs/development/` contains engineering policy, versioning and the source register.
- `docs/i18n/` contains localized entry points.

Use the applicable [source register](upstreams.md#开源来源与鸣谢), original notices and module declarations for attribution. Keep test logs, candidate screenshots and temporary verification files in the task's external evidence directory or CI artifacts. Keep documentation on its authoritative page and link from the relevant index.

After a path or entry point changes, run from the repository root:

```sh
python tooling/workspace.py check
```
