[Documentation](../docs/README.md) · [Development](../docs/development/README.md)

# Repository tools

- `workspace.py` checks the repository layout, documentation links and pinned Flutter installer. It runs application commands from `apps/aerove-concord/`.
- `hooks/` contains the repository quality checks. The commit message entry uses the application’s Conventional Commits and changelog rules.
- `website/build_site.sh` assembles the English and Chinese project site, using the application’s branding assets.
- `worktrees.sh` reports worktree ownership and pending changes.
- `editors/` contains editor support files.

## Run from the repository root

```sh
python tooling/workspace.py check
bash tooling/hooks/test.sh
bash tooling/website/build_site.sh _site
```

Use the [application Makefile](../apps/aerove-concord/Makefile) for platform builds and tests. [Build and verification commands](../.agents/commands.md) · [Repository layout](../docs/development/REPOSITORY_LAYOUT.md)
