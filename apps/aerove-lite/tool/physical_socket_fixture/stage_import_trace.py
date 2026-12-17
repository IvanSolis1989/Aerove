"""Stage a non-distributable import trace over an exact disposable checkout."""
from argparse import ArgumentParser
from hashlib import sha256
from pathlib import Path

MODEL = Path("packages/aerove_client/lib/models/profile.dart")
ACTION = Path("packages/aerove_client/lib/providers/actions/profiles.dart")
CONTROLLER = Path("packages/aerove_client/lib/core/controller.dart")
MEOW = Path("packages/aerove_client/lib/core/meow.dart")
BOOT = Path("packages/aerove_client/lib/bootstrap.dart")
ACTION_LIBRARY = Path("packages/aerove_client/lib/providers/action.dart")
CORE_ACTION = Path("packages/aerove_client/lib/providers/actions/core.dart")
SETUP = Path("packages/aerove_client/lib/providers/actions/setup.dart")
HOST = Path("apps/aerove-lite/app/src/main/java/dev/aerove/lite/flutter/MeowFlutterHost.kt")
CAPABILITIES = Path("apps/aerove-lite/app/src/main/java/dev/aerove/lite/core/MeowNativeCore.kt")
PINS = {
    CAPABILITIES: "e0532a248065061be25a3f93c42149a0815845a9458cefec1af4cfccaad95d81",
    ACTION_LIBRARY: "edb62acef9f2eed8df26f757e634a3944273ce0dc35a0629764a7305ebd714df",
    BOOT: "98db1da3e66c437865fd7f91ab9bac4d42e11793d0058c1c14b740199f7b8b43",
    CORE_ACTION: "5df330df1e7fbc57a198f7639b28afa53f6b73b53f5c0d1a83125b36fa59332c",
    SETUP: "795a414d7058d54f886d5ba05a77d58121ddd8ae7d5b6843c8f52b019e8601a0",
    HOST: "d91186d18dc99e90acd68482c9671b8a422c13c4edf1e16d0f0f6fb4963f0727",
    CONTROLLER: "7c795555047eff376d7d22efc85dc6281bafa05887fd670cb099b32a15e9ac1d",
    MEOW: "cbd30fc824d088e2060044f60de7f16e668f9df7bbd4e6b21c193194695e3046",
    MODEL: "afe0f7c95d960337476b8f9a35e982186e453f23013d7f083bf49ab42c4da5d3",
    ACTION: "16cafd48a07ffc62ed3456e1bee17c60f74f33558235e03d9f957b69935a996e",
}
VPN_HOST_MARKS = (
    "authorize-entry", "system-prepare-enter", "system-prepare-required", "system-prepare-not-required",
    "permission-prepare-enter", "permission-prepare-ready", "permission-prepare-empty",
    "request-launch-enter", "request-launch-return", "callback-result-ok", "callback-result-not-ok",
    "callback-granted", "callback-not-granted",
)
SETUP_FAULT_STAGES = ("setup-state-threw", "get-profile-threw", "setup-digest-threw")
SETUP_FAULT_KINDS = (
    ("CoreMethodException(code: 'path_error')", "core-path"),
    ("CoreMethodException(code: 'method_failed')", "core-method-failed"),
    ("CoreMethodException(code: 'spill_error')", "core-spill"),
    ("CoreMethodException(code: 'empty_result')", "core-empty"),
    ("CoreMethodException(isCoreUnavailable: true)", "core-transport"),
    ("CoreMethodException()", "core-other"),
    ("FileSystemException()", "filesystem"),
    ("FormatException()", "format"),
    ("StateError()", "state"),
    ("MessageException()", "message"),
    ("PlatformException()", "platform"),
    ("MissingPluginException()", "plugin-missing"),
    ("TypeError()", "type"),
    ("_", "other"),
)
VPN_DISPATCH_MARKS = (
    "setup-start-request", "setup-start-initializing", "setup-init-gate-ignored",
    "setup-apply-enter", "setup-apply-return-true", "setup-apply-return-false", "setup-apply-threw",
    "setup-preload-enter", "setup-preload-return", "meow-listener-enter", "meow-listener-superseded",
    "service-start-invoke", "service-start-return-true", "service-start-return-false", "host-start-received",
    "setup-state-enter", "setup-state-return", "get-profile-return", "setup-build-null",
    "meow-source-enter", "meow-source-return", "make-real-profile-enter", "make-real-profile-return",
    "setup-record-no-inputs", "setup-record-no-digest",
    *(f"{stage}-{kind}" for stage in SETUP_FAULT_STAGES for _, kind in SETUP_FAULT_KINDS),
)


def once(source, old, new):
    if source.count(old) != 1:
        raise ValueError("Pinned Dart selector did not match exactly once")
    return source.replace(old, new, 1)


def trace_vpn_host(source):
    selector = "    private val activityResult = PluginRegistry.ActivityResultListener { code, resultCode, _ ->"
    source = once(source, selector, '''    private fun traceQaVpnHost(stage: String) {
        runCatching { android.util.Log.i("MeowFlutter", "AEROVE-QA vpn-host $stage") }
    }

''' + selector)
    selector = '''        if (resolved.cancelled || permission !== resolved.entry) return@ActivityResultListener true
        val waiting = resolved.entry.value'''
    source = once(source, selector, '''        if (resolved.cancelled || permission !== resolved.entry) return@ActivityResultListener true
        traceQaVpnHost(if (resultCode == Activity.RESULT_OK) "callback-result-ok" else "callback-result-not-ok")
        val waiting = resolved.entry.value''')
    selector = '                val sent = commands.completePermissionConnect(waiting.attempt, granted) is MeowFlutterPermissionResult.Sent'
    source = once(source, selector, '''                traceQaVpnHost(if (granted) "callback-granted" else "callback-not-granted")
''' + selector)
    selector = '''    private suspend fun authorizeStart(owner: MeowEngineAttachment, requested: MeowRuntimeSnapshot,
        revision: Long, dispatched: AtomicBoolean): Boolean {'''
    source = once(source, selector, selector + '\n        traceQaVpnHost("authorize-entry")')
    source = once(source, '                VpnService.prepare(host)', '''                traceQaVpnHost("system-prepare-enter")
                VpnService.prepare(host)''')
    source = once(source, '        if (prepare == null) {', '''        traceQaVpnHost(if (prepare == null) "system-prepare-not-required" else "system-prepare-required")
        if (prepare == null) {''')
    selector = '''            else commands.preparePermissionConnect(binding)
        } ?: return false'''
    source = once(source, selector, '''            else {
                traceQaVpnHost("permission-prepare-enter")
                commands.preparePermissionConnect(binding)
            }
        }.also {
            traceQaVpnHost(if (it == null) "permission-prepare-empty" else "permission-prepare-ready")
        } ?: return false''')
    selector = '''                checkNotNull(activity?.activity) { "VPN Activity detached before authorization" }
                    .startActivityForResult(prepare, issued.requestCode)
                launched = true'''
    return once(source, selector, '''                checkNotNull(activity?.activity) { "VPN Activity detached before authorization" }
                    .also { traceQaVpnHost("request-launch-enter") }
                    .startActivityForResult(prepare, issued.requestCode)
                launched = true
                traceQaVpnHost("request-launch-return")''')


def trace_vpn_dispatch(setup, meow, host):
    selector = '''  Future<bool> setRunning(bool running, {bool initialize = false}) {
    if (running && !initialize && !ref.read(initProvider)) {
      return Future.value(true);'''
    setup = once(setup, selector, '''  Future<bool> setRunning(bool running, {bool initialize = false}) {
    if (running) {
      startup_qa.debugPrint(initialize ? 'AEROVE-QA vpn-dispatch setup-start-initializing'
          : 'AEROVE-QA vpn-dispatch setup-start-request');
    }
    if (running && !initialize && !ref.read(initProvider)) {
      startup_qa.debugPrint('AEROVE-QA vpn-dispatch setup-init-gate-ignored');
      return Future.value(true);''')
    selector = '''    var applied = false;
    try {
      applied = await apply();
    } catch (error, stack) {'''
    setup = once(setup, selector, '''    var applied = false;
    try {
      if (!request.initialize) startup_qa.debugPrint('AEROVE-QA vpn-dispatch setup-apply-enter');
      applied = request.initialize
          ? await apply()
          : await runZoned(apply, zoneValues: {#aeroveQaVpnSetup: true});
      if (!request.initialize) {
        startup_qa.debugPrint(applied ? 'AEROVE-QA vpn-dispatch setup-apply-return-true'
            : 'AEROVE-QA vpn-dispatch setup-apply-return-false');
      }
    } catch (error, stack) {
      if (!request.initialize) startup_qa.debugPrint('AEROVE-QA vpn-dispatch setup-apply-threw');''')
    selector = '''    if (!await _setCoreRunning(request, adopt: adopt) && _isCurrent(request)) {
      throw _unanswered(CoreMethod.startListener);
    }'''
    setup = once(setup, selector, '''    if (!request.initialize) startup_qa.debugPrint('AEROVE-QA vpn-dispatch setup-preload-enter');
''' + selector + '''
    if (!request.initialize) startup_qa.debugPrint('AEROVE-QA vpn-dispatch setup-preload-return');''')
    selector = '''  Future<bool> startListener() async {
    _ensureOpen();
    final cancellations = _invalidate(detach: false);
    final epoch = _epoch;
    await cancellations;
    _requireDownloadsQuiescent();
    if (_closed || epoch != _epoch) return false;
    final accepted = await _service.start();
    return !_closed && epoch == _epoch && accepted;
  }'''
    meow = once(meow, selector, '''  Future<bool> startListener() async {
    debugPrint('AEROVE-QA vpn-dispatch meow-listener-enter');
    _ensureOpen();
    final cancellations = _invalidate(detach: false);
    final epoch = _epoch;
    await cancellations;
    _requireDownloadsQuiescent();
    if (_closed || epoch != _epoch) {
      debugPrint('AEROVE-QA vpn-dispatch meow-listener-superseded');
      return false;
    }
    debugPrint('AEROVE-QA vpn-dispatch service-start-invoke');
    final accepted = await _service.start();
    debugPrint(accepted ? 'AEROVE-QA vpn-dispatch service-start-return-true'
        : 'AEROVE-QA vpn-dispatch service-start-return-false');
    return !_closed && epoch == _epoch && accepted;
  }''')
    selector = '    private fun serviceCall(call: MethodCall, result: MethodChannel.Result) {'
    host = once(host, selector, selector + '''
        if (call.method == "start") {
            runCatching { android.util.Log.i("MeowFlutter", "AEROVE-QA vpn-dispatch host-start-received") }
        }''')
    return trace_setup_profile(setup), meow, host


def trace_setup_profile(setup):
    selector = "  Future<String?> _inputsDigest(_SetupInputs inputs) async {"
    fault_cases = "\n".join(
        f"      {pattern} => '{kind}'," for pattern, kind in SETUP_FAULT_KINDS
    )
    setup = once(setup, selector, '''  bool get _traceQaVpnSetup => Zone.current[#aeroveQaVpnSetup] == true;

  void _traceQaSetupFault(String stage, Object error) {
    final kind = switch (error) {
''' + fault_cases + '''
    };
    startup_qa.debugPrint('AEROVE-QA vpn-dispatch $stage-$kind');
  }

''' + selector)
    selector = '''    } catch (e, s) {
      commonPrint.log(
        'setup digest ===>'''
    setup = once(setup, selector, '''    } catch (e, s) {
      if (_traceQaVpnSetup) _traceQaSetupFault('setup-digest-threw', e);
      commonPrint.log(
        'setup digest ===>''')
    selector = "    final rawConfig = isCustom"
    setup = once(setup, selector, '''    final qaReadMeowSource =
        _traceQaVpnSetup && materializeMeow && profileId != null && !isCustom;
    if (qaReadMeowSource) startup_qa.debugPrint('AEROVE-QA vpn-dispatch meow-source-enter');
''' + selector)
    selector = '''                  : <String, dynamic>{});
    final proxyGroups = resolvedGroups;'''
    setup = once(setup, selector, '''                  : <String, dynamic>{});
    if (qaReadMeowSource) startup_qa.debugPrint('AEROVE-QA vpn-dispatch meow-source-return');
    final proxyGroups = resolvedGroups;''')
    selector = "    final res = await makeRealProfileTask("
    setup = once(setup, selector, '''    if (_traceQaVpnSetup) startup_qa.debugPrint('AEROVE-QA vpn-dispatch make-real-profile-enter');
''' + selector)
    selector = '''          : null,
    );
    if (profileBase == null) {'''
    setup = once(setup, selector, '''          : null,
    );
    if (_traceQaVpnSetup) startup_qa.debugPrint('AEROVE-QA vpn-dispatch make-real-profile-return');
    if (profileBase == null) {''')
    selector = '''    Future<BuiltProfile> buildProfile() async {
      final state = await ref.read(setupStateProvider(profile?.id).future);
      setupState = state;
      return getProfile(setupState: state, patchConfig: realPatchConfig);
    }

    final realProfile = rethrowFailures || setupIsCurrent != null
        ? await buildProfile()
        : await globalState.safeRun(buildProfile, title: 'build profile');
    if (!setupCurrent()) return _SetupTaskResult.failed;
    final profileFailed = realProfile == null;'''
    setup = once(setup, selector, '''    Future<BuiltProfile> buildProfile() async {
      if (_traceQaVpnSetup) startup_qa.debugPrint('AEROVE-QA vpn-dispatch setup-state-enter');
      final state = await ref.read(setupStateProvider(profile?.id).future);
      setupState = state;
      if (_traceQaVpnSetup) startup_qa.debugPrint('AEROVE-QA vpn-dispatch setup-state-return');
      return getProfile(setupState: state, patchConfig: realPatchConfig);
    }

    Future<BuiltProfile> observeProfileBuild() async {
      try {
        final result = await buildProfile();
        startup_qa.debugPrint('AEROVE-QA vpn-dispatch get-profile-return');
        return result;
      } catch (error) {
        _traceQaSetupFault(setupState == null ? 'setup-state-threw' : 'get-profile-threw', error);
        rethrow;
      }
    }

    final realProfile = rethrowFailures || setupIsCurrent != null
        ? await buildProfile()
        : await globalState.safeRun(
            _traceQaVpnSetup ? observeProfileBuild : buildProfile,
            title: 'build profile',
          );
    if (!setupCurrent()) return _SetupTaskResult.failed;
    final profileFailed = realProfile == null;
    if (_traceQaVpnSetup && profileFailed) {
      startup_qa.debugPrint('AEROVE-QA vpn-dispatch setup-build-null');
    }''')
    selector = '''        ? await _setupRecord(inputs, realProfile!)
        : null;
    if (!setupCurrent() || bindSharedSource && meowRecord == null)'''
    return once(setup, selector, '''        ? await _setupRecord(inputs, realProfile!)
        : null;
    if (_traceQaVpnSetup && bindSharedSource && meowRecord == null) {
      startup_qa.debugPrint(inputs == null
          ? 'AEROVE-QA vpn-dispatch setup-record-no-inputs'
          : 'AEROVE-QA vpn-dispatch setup-record-no-digest');
    }
    if (!setupCurrent() || bindSharedSource && meowRecord == null)''')


def prepare(root, *, include_invalid_status_probe=True):
    inputs = {}
    for relative, expected in PINS.items():
        path = root / relative
        if path.resolve() != path or sha256(path.read_bytes()).hexdigest() != expected:
            raise ValueError("Exact regular application source required")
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
    m = once(inputs[MEOW], """      final ready = await Future.any([""", """      final traceImport = call.method == CoreMethod.validateConfig
          ? Zone.current[#aeroveQaImportTrace] as void Function(String)?
          : null;
      traceImport?.call('validator-connection');
      final ready = await Future.any([""")
    m = once(m, """      var response = await _service.invokeMethod(""", """      traceImport?.call('validator-dispatch');
      var response = await _service.invokeMethod(""")
    m = once(m, """      response = await resolveSpilledResponse(response, method: call.method);""", """      traceImport?.call('validator-reply');
      response = await resolveSpilledResponse(response, method: call.method);""")
    m = once(m, "show ValueListenable;", "show ValueListenable, debugPrint;")
    start = m.index("  Future<CoreLifecycleResult> start() async {")
    stop = m.index("  Future<void> _invalidate", start)
    method = m[start:stop]
    for anchor, before, after in [
        ("    _ensureOpen();", "queued", None),
        ("    return _queue(() async {", None, "entered"),
        ("        final error = await _service.init();", "init-enter", "init-return"),
        ("          final state = await _readSharedState();", "state-read-enter", "state-read-return"),
        ("          final syncError = await _service.syncState(state);", "sync-enter", "sync-return"),
        ("          connection.complete(true);", None, "connection-ready"),
        ("        } catch (_) {", None, "cleanup-enter"),
    ]:
        indent = anchor[:len(anchor) - len(anchor.lstrip())]
        lines = []
        if before:
            lines.append(f"{indent}debugPrint('AEROVE-QA startup {before}');")
        lines.append(anchor)
        if after:
            after_indent = indent + ("  " if anchor.endswith("{") else "")
            lines.append(f"{after_indent}debugPrint('AEROVE-QA startup {after}');")
        method = once(method, anchor, "\n".join(lines))
    m = m[:start] + method + m[stop:]
    qa_import = "import 'package:flutter/foundation.dart' as startup_qa show debugPrint;"
    action_library = once(inputs[ACTION_LIBRARY], "import 'package:flutter/services.dart';",
                          qa_import + "\nimport 'package:flutter/services.dart';")
    b = once(inputs[BOOT], "import 'package:flutter/services.dart';",
             qa_import + "\nimport 'package:flutter/services.dart';")
    b = once(b, "    await _handleFailedPreference();",
             "    startup_qa.debugPrint('AEROVE-QA startup preferences-enter');\n    await _handleFailedPreference();")
    b = once(b, "    if (!await _handlerDisclaimer()) {",
             "    startup_qa.debugPrint('AEROVE-QA startup consent-enter');\n    if (!await _handlerDisclaimer()) {")
    b = once(b, "    await _showCrashRecoveryTip();",
             "    startup_qa.debugPrint('AEROVE-QA startup consent-accepted');\n    await _showCrashRecoveryTip();")
    b = once(b, "    await _container.read(coreActionProvider.notifier).startCore();",
             "    startup_qa.debugPrint('AEROVE-QA startup action-enter');\n    await _container.read(coreActionProvider.notifier).startCore();")
    a_core = once(inputs[CORE_ACTION], "      await _applyLifecycleResult(result);",
                  """      await _applyLifecycleResult(result);
      startup_qa.debugPrint('AEROVE-QA startup action-return');""")
    a_core = once(a_core, """    } catch (error) {
      ref.read(coreStatusProvider.notifier).value = CoreStatus.disconnected;""",
                  """    } catch (error) {
      final qaKind = switch (error) {
        MissingPluginException() => 'plugin-missing',
        TimeoutException() => 'timeout',
        PlatformException(code: 'method_failed') => 'platform-method-failed',
        PlatformException(code: 'detached') => 'platform-detached',
        PlatformException(code: 'cancelled') => 'platform-cancelled',
        PlatformException() => 'platform-other',
        StateError() => 'state',
        ArgumentError() => 'argument',
        TypeError() => 'type',
        _ => 'other',
      };
      startup_qa.debugPrint('AEROVE-QA startup action-error:$qaKind');
      ref.read(coreStatusProvider.notifier).value = CoreStatus.disconnected;""")
    h = once(inputs[HOST], "                        MeowNativeCore.readCapabilities()",
             """                        android.util.Log.i("MeowFlutter", "AEROVE-QA startup native-capabilities-enter")
                        try {
                            MeowNativeCore.readCapabilities()
                        } catch (failure: Throwable) {
                            val bucket = when (failure) {
                                is LinkageError -> "linkage"
                                is IllegalArgumentException -> "invalid-capabilities"
                                is org.json.JSONException -> "invalid-json"
                                else -> {
                                    val detail = failure.message.orEmpty()
                                    val feature = listOf("ss", "trojan", "vless", "vless-vision",
                                        "vless-encryption", "ech-tls-tunnel", "vmess", "snell",
                                        "hysteria2", "mux", "kcptun", "anytls", "trusttunnel",
                                        "trusttunnel-h3", "direct", "http", "socks5")
                                        .firstOrNull { exactQaCapabilityError(detail, "capabilityFactoryRejected:$it") }
                                    when {
                                        exactQaCapabilityError(detail, "runtime unavailable") -> "executor-unavailable"
                                        exactQaCapabilityError(detail, "capabilitySourceIdentityInvalid") -> "source-identity"
                                        exactQaCapabilityError(detail, "JNI operation failed") -> "jni-operation"
                                        feature != null -> "factory-$feature"
                                        detail.startsWith("Rust panic: ") -> "rust-panic"
                                        else -> "other"
                                    }
                                }
                            }
                            android.util.Log.i("MeowFlutter", "AEROVE-QA startup native-capabilities-error:$bucket")
                            throw failure
                        }
                        android.util.Log.i("MeowFlutter", "AEROVE-QA startup native-capabilities-return")""")
    h = once(h, "private fun logMeowHostFailure(", """// jni 0.22.4 ThrowRuntimeExAndDefault uses this fixed display prefix.
private fun exactQaCapabilityError(message: String, expected: String): Boolean =
    message == expected || message == "Rust error: $expected"

private fun logMeowHostFailure(""")
    h = trace_vpn_host(h)
    cap = once(inputs[CAPABILITIES],
               "    fun readCapabilities() = MeowCapabilitiesCodec.decode(capabilities())",
               """    fun readCapabilities(): MeowCapabilities {
        android.util.Log.i("MeowFlutter", "AEROVE-QA startup capability-jni-enter")
        val encoded = try {
            // Observe JNI's raw return without changing the Kotlin declaration or its other callers.
            MeowNativeCore::class.java.getDeclaredMethod("capabilities").invoke(null) as String?
        } catch (failure: java.lang.reflect.InvocationTargetException) {
            val cause = failure.targetException
            reportQaCapabilityException("jni", cause)
            throw cause
        } catch (failure: Throwable) {
            reportQaCapabilityException("jni", failure)
            throw failure
        }
        android.util.Log.i("MeowFlutter", "AEROVE-QA startup capability-jni-return")
        val payloadShape = when {
            encoded == null -> "null"
            encoded.isEmpty() -> "empty"
            else -> "nonempty"
        }
        android.util.Log.i("MeowFlutter", "AEROVE-QA startup capability-jni-payload:$payloadShape")
        val decoded = try {
            MeowCapabilitiesCodec.decode(encoded ?: throw NullPointerException("No native capability result")).also {
                android.util.Log.i("MeowFlutter", "AEROVE-QA startup capability-decode-return")
            }
        } catch (failure: Throwable) {
            reportQaCapabilityException("decode", failure)
            throw failure
        }
        return decoded
    }

    private fun reportQaCapabilityException(phase: String, failure: Throwable) {
        fun kind(cause: Throwable?): String = when (cause) {
            null -> "none"
            is NullPointerException -> "null-pointer"
            is ClassCastException -> "class-cast"
            is org.json.JSONException -> "json"
            is IllegalArgumentException -> "illegal-argument"
            is IllegalStateException -> "illegal-state"
            is UnsupportedOperationException -> "unsupported-operation"
            is SecurityException -> "security"
            is LinkageError -> "linkage"
            is RuntimeException -> if (cause.javaClass == RuntimeException::class.java) "runtime" else "runtime-subclass"
            is Error -> "error"
            is Exception -> "exception"
            else -> "other"
        }
        val site = when {
            failure.stackTrace.any { it.isNativeMethod && it.methodName == "capabilities" } -> "jni-frame"
            failure.stackTrace.any { it.className == MeowCapabilitiesCodec::class.java.name } -> "codec-frame"
            else -> "other-frame"
        }
        val shape = when {
            failure.message.isNullOrEmpty() -> "missing-message"
            failure.message?.startsWith("Rust error: ") == true -> "rust-error"
            failure.message?.startsWith("Rust panic: ") == true -> "rust-panic"
            else -> "other-message"
        }
        android.util.Log.i("MeowFlutter", "AEROVE-QA startup capability-exception:$phase:${kind(failure)}:${kind(failure.cause)}:$site:$shape")
    }""")
    if include_invalid_status_probe:
        cap = once(cap, "    fun readCapabilities(): MeowCapabilities {",
                   """    private val qaPostDecodeProbeStarted = java.util.concurrent.atomic.AtomicBoolean()

    fun readCapabilities(): MeowCapabilities {""")
        cap = once(cap, "        val decoded = try {", """        if (encoded == null) {
            reportQaInvalidHandleProbe(afterDecode = false)
        }
        val decoded = try {""")
        cap = once(cap, "        return decoded", """        if (qaPostDecodeProbeStarted.compareAndSet(false, true)) {
            reportQaInvalidHandleProbe(afterDecode = true)
        }
        return decoded""")
        cap = once(cap, "    private fun reportQaCapabilityException(",
                   """    private fun reportQaInvalidHandleProbe(afterDecode: Boolean) {
        // Negative handles cannot be allocated; status cannot reach a live session or network.
        val errorPolicy = try {
            val result = MeowNativeCore::class.java.getDeclaredMethod("status", java.lang.Long.TYPE)
                .invoke(null, -1L)
            if (result == null) "null" else "unexpected-return"
        } catch (failure: java.lang.reflect.InvocationTargetException) {
            val cause = failure.targetException
            if (cause.javaClass == RuntimeException::class.java &&
                (cause.message == "invalid core handle" || cause.message == "Rust error: invalid core handle"))
                "expected-exception" else "other-exception"
        } catch (_: Throwable) {
            "bridge-error"
        }
        val marker = if (afterDecode) "capability-error-policy-after-decode" else "capability-error-policy"
        android.util.Log.i("MeowFlutter", "AEROVE-QA startup $marker:$errorPolicy")
    }

    private fun reportQaCapabilityException(""")
    for selector, stage in [
        ("        val row = JSONObject(json)\n        val baseFields=setOf(", "json-object"),
        ("        val baseFields=setOf(", "top-level"),
        ('        val raw = row.getJSONObject("source")', "source"),
        ('        val compiled = row.identifiers("compiledFeatures")', "features"),
    ]:
        cap = once(cap, selector,
                   f'        android.util.Log.i("MeowFlutter", "AEROVE-QA startup capability-decode-phase:{stage}")\n{selector}')
    setup, m, h = trace_vpn_dispatch(inputs[SETUP], m, h)
    return {MODEL: p, ACTION: a, CONTROLLER: c, MEOW: m, BOOT: b, ACTION_LIBRARY: action_library,
            CORE_ACTION: a_core, SETUP: setup, HOST: h, CAPABILITIES: cap}


def main():
    parser = ArgumentParser()
    parser.add_argument("source", type=Path)
    parser.add_argument("--omit-invalid-status-probe", action="store_true")
    args = parser.parse_args()
    root = args.source.resolve(strict=True)
    output = prepare(root, include_invalid_status_probe=not args.omit_invalid_status_probe)
    for path, content in output.items():
        (root / path).write_text(content, encoding="utf-8")
    print("Staged pinned test-only import and startup traces; not a release build")


if __name__ == "__main__":
    main()
