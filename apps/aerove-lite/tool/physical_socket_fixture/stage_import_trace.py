"""Stage a non-distributable import trace over an exact disposable checkout."""
from argparse import ArgumentParser
from hashlib import sha256
from pathlib import Path

MODEL = Path("packages/aerove_client/lib/models/profile.dart")
ACTION = Path("packages/aerove_client/lib/providers/actions/profiles.dart")
PINS = {
    MODEL: "afe0f7c95d960337476b8f9a35e982186e453f23013d7f083bf49ab42c4da5d3",
    ACTION: "16cafd48a07ffc62ed3456e1bee17c60f74f33558235e03d9f957b69935a996e",
}


def once(source, old, new):
    if source.count(old) != 1:
        raise ValueError("Pinned Dart selector did not match exactly once")
    return source.replace(old, new, 1)


def prepare(root):
    inputs = {}
    for relative, expected in PINS.items():
        path = root / relative
        if path.resolve() != path or sha256(path.read_bytes()).hexdigest() != expected:
            raise ValueError("Exact regular Dart source required")
        inputs[relative] = path.read_text(encoding="utf-8")
    p = inputs[MODEL]
    start = p.index("  Future<PreparedProfileUpdate> prepareUpdate({")
    stop = p.index("  Future<Profile> update({", start)
    method = p[start:stop]
    method = once(method, "    CancelToken? cancelToken,", "    CancelToken? cancelToken,\n    void Function(String)? traceImport,")
    method = once(method, "    final response = await", "    traceImport?.call('fetch');\n    final response = await")
    method = once(method, "    final disposition =", "    traceImport?.call('decode');\n    final disposition =")
    method = once(method, "      originalInputBytes: response.data,", "      originalInputBytes: response.data,\n      traceImport: traceImport,")
    p = p[:start] + method + p[stop:]
    start = p.index("  Future<PreparedProfileFile> prepareFile(")
    method = p[start:]
    method = once(method, """    bool Function()? isCurrent,
  }) async {
    checkUpdateCurrent(isCurrent);
    final tempFile""", """    bool Function()? isCurrent,
    void Function(String)? traceImport,
  }) async {
    traceImport?.call('temp-write');
    checkUpdateCurrent(isCurrent);
    final tempFile""")
    method = once(method, "      final message = await validate", "      traceImport?.call('core-validation');\n      final message = await validate")
    method = once(method, "      final target = File(await appPath.getProfilePath", "      traceImport?.call('file-staging');\n      final target = File(await appPath.getProfilePath")
    p = p[:start] + method
    a = once(inputs[ACTION], """    final pending = await profile.prepareUpdate(
      validate: (path, key) =>
          _core.validateProfile(path, key, (value) => report = value),
      isCurrent: () => ref.mounted,
    );
    return _commitPreparedImport(pending.profile, pending.file, report);""", r'''    final uri = Uri.tryParse(profile.url);
    final fixture = uri != null && uri.scheme == 'http' &&
        uri.host == '10.0.2.2' && uri.hasPort &&
        uri.userInfo.isEmpty && !uri.hasQuery && !uri.hasFragment
        ? RegExp(r'^/profile/([0-9a-f]{32})\.yaml$').firstMatch(uri.path)
        : null;
    var phase = 'prepare';
    try {
      final pending = await profile.prepareUpdate(
        validate: (path, key) =>
            _core.validateProfile(path, key, (value) => report = value),
        isCurrent: () => ref.mounted,
        traceImport: fixture == null ? null : (value) => phase = value,
      );
      phase = 'database-commit';
      return await _commitPreparedImport(pending.profile, pending.file, report);
    } catch (error) {
      if (fixture != null) {
        try {
          final kind = switch (error) {
            CoreMethodException(code: 'bad_argument') => 'core-bad-argument',
            CoreMethodException(code: 'method_failed') => 'core-method-failed',
            CoreMethodException() => 'core-other',
            MessageException() => 'validation-message',
            FileSystemException() => 'filesystem',
            FormatException() => 'format',
            StateError(message: 'Cannot infer an external SQLite backend owner from the UI process') =>
              'sqlite-physical-owner',
            StateError(message: 'Rule journal is not bound to this physical SQLite file') =>
              'sqlite-physical-path',
            StateError(message: 'rule_sql_process_restart_required') =>
              'sqlite-restart-required',
            StateError() => 'state',
            _ => 'other',
          };
          final home = await appPath.homeDirPath;
          final output = File(join(home, 'aerove-import-${fixture.group(1)}.diag'));
          await output.writeAsString('$phase:$kind', flush: true);
        } catch (_) {
          // A diagnostic failure must never replace or suppress the real error.
        }
      }
      rethrow;
    }''')
    return {MODEL: p, ACTION: a}


def main():
    parser = ArgumentParser()
    parser.add_argument("source", type=Path)
    args = parser.parse_args()
    root = args.source.resolve(strict=True)
    output = prepare(root)
    for path, content in output.items():
        (root / path).write_text(content, encoding="utf-8")
    print("Staged pinned test-only import trace; not a release build")


if __name__ == "__main__":
    main()
