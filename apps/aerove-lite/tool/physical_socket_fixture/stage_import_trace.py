"""Stage a non-distributable import trace over an exact disposable checkout."""
from argparse import ArgumentParser
from hashlib import sha256
from pathlib import Path

MODEL = Path("packages/aerove_client/lib/models/profile.dart")
ACTION = Path("packages/aerove_client/lib/providers/actions/profiles.dart")
CONTROLLER = Path("packages/aerove_client/lib/core/controller.dart")
MEOW = Path("packages/aerove_client/lib/core/meow.dart")
PINS = {
    CONTROLLER: "7c795555047eff376d7d22efc85dc6281bafa05887fd670cb099b32a15e9ac1d",
    MEOW: "b9821f72747b926ed78604bc17ec7d377d9115b594e4de1058d69852d05858e4",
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
            _core.validateProfile(path, key, (value) => report = value,
                fixture == null ? null : (marker) { phase = marker; }),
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
            CoreMethodException(code: 'path_error') => 'core-path',
            CoreMethodException(code: 'invalid_encoding') => 'core-encoding',
            CoreMethodException(code: 'input_too_large') => 'core-size',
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
            TimeoutException() => 'timeout',
            PlatformException() => 'platform',
            MissingPluginException() => 'plugin-missing',
            TypeError() => 'type',
            UnsupportedError() => 'unsupported',
            UnimplementedError() => 'unimplemented',
            ArgumentError() => 'argument',
            Error() => 'dart-error',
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
    c = inputs[CONTROLLER]
    start = c.index("  Future<String> validateProfile(")
    stop = c.index("  Future<List<String>> validateProxies", start)
    method = c[start:stop]
    method = once(method, "    void Function(SubscriptionCompatibilityReport)? onCompatibility,", """    void Function(SubscriptionCompatibilityReport)? onCompatibility,
    void Function(String)? traceImport,""")
    method = once(method, "    final file = File(path);", "    traceImport?.call('age-check');\n    final file = File(path);")
    method = once(method, "      final projection = await", "      traceImport?.call('projection');\n      final projection = await")
    method = once(method, "      final candidate = File", "      traceImport?.call('candidate-path');\n      final candidate = File")
    method = once(method, """        await candidate.safeWriteAsString(
          await encodeYamlTask(projection.config),
        );
        final message = await validateConfig(candidate.path);
        if (message.isEmpty) onCompatibility?.call(projection.report);""", """        traceImport?.call('candidate-encode');
        final encoded = await encodeYamlTask(projection.config);
        traceImport?.call('candidate-write');
        await candidate.safeWriteAsString(encoded);
        traceImport?.call('validator-call');
        final message = await (traceImport == null
            ? validateConfig(candidate.path)
            : runZoned(() => validateConfig(candidate.path),
                zoneValues: {#aeroveQaImportTrace: traceImport}));
        traceImport?.call('validator-result');
        if (message.isEmpty) onCompatibility?.call(projection.report);""")
    method = once(method, "        await candidate.safeDelete();", """        try {
          await candidate.safeDelete();
        } catch (_) {
          traceImport?.call('candidate-cleanup');
          rethrow;
        }""")
    method = once(method, "      final proxies = await _interface.convertProxies(path);",
                  "      traceImport?.call('share-link-conversion');\n      final proxies = await _interface.convertProxies(path);")
    c = c[:start] + method + c[stop:]
    m = once(inputs[MEOW], """      await Future.any([connection, call.response.future.then<void>((_) {})])
          .timeout(connectionTimeout);""", """      final traceImport = call.method == CoreMethod.validateConfig
          ? Zone.current[#aeroveQaImportTrace] as void Function(String)?
          : null;
      traceImport?.call('validator-connection');
      await Future.any([connection, call.response.future.then<void>((_) {})])
          .timeout(connectionTimeout);""")
    m = once(m, """      var response = await _service.invokeMethod(""", """      traceImport?.call('validator-dispatch');
      var response = await _service.invokeMethod(""")
    m = once(m, """      response = await resolveSpilledResponse(response, method: call.method);""", """      traceImport?.call('validator-reply');
      response = await resolveSpilledResponse(response, method: call.method);""")
    return {MODEL: p, ACTION: a, CONTROLLER: c, MEOW: m}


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
