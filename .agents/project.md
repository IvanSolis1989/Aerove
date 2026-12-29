# AEROVE

[Architecture](architecture.md) · [Commands](commands.md) · [Rules](rules.md) · [Sources](../docs/development/upstreams.md)

AEROVE builds one Flutter app from `apps/aerove-concord/`. Its client follows FlClash v0.9.7, with AEROVE dashboard, navigation, appearance and accessibility changes. The Rust core lives in the pinned `concord/` submodule and the UI library in `plugins/prism_ui/`. Keep the application ID, signing keys and storage namespaces stable across UI changes.

The application owns subscription editing, script selection and user preferences. Concord owns routing, connections and policy groups. Preserve custom scripts and existing profile selections when adding a bundled extension. Test generated profiles against the actual pinned core.

Use the [UI contract](../docs/shared/UI_CONTRACT.md), [appearance](../docs/shared/appearance.md) and [acceptance](../docs/shared/ACCEPTANCE.md) documents to assess changes. Build and distribution identities follow [versioning](../docs/development/VERSIONING.md).
