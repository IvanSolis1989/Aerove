# AEROVE commands

From the repository root, initialize the pinned submodules and check the layout.

```sh
git submodule update --init --recursive
python tooling/workspace.py check
cd apps/aerove-concord
```

Use the Flutter SDK pinned in [CI](../.github/workflows/aerove-concord.yaml) and the Rust toolchain in `concord/rust-toolchain.toml`. Run application commands from the app directory.

```sh
flutter pub get
flutter analyze
flutter test
```

The [application Makefile](../apps/aerove-concord/Makefile) documents additional platform, generation, testing and packaging targets. Use `make help` to list them. Use `make run` for a safe-mode launch. Release and signing operations need explicit authorization. For CI parity, follow the preparation and test steps of the verification workflow, including its native dependencies.
