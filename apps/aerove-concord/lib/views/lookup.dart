import 'package:aerove_concord/common/common.dart';
import 'package:aerove_concord/common/lookup_target.dart';
import 'package:aerove_concord/core/api/core_api.dart';
import 'package:aerove_concord/core/api/dto.dart';
import 'package:aerove_concord/providers/providers.dart';
import 'package:aerove_concord/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class LookupView extends ConsumerStatefulWidget {
  const LookupView({super.key});

  @override
  ConsumerState<LookupView> createState() => _LookupViewState();
}

class _LookupViewState extends ConsumerState<LookupView> {
  final _input = TextEditingController();
  var _request = 0;
  var _invalid = false;
  var _pending = false;
  AsyncValue<RuleLookupMatch>? _route;
  AsyncValue<List<String>>? _addresses;

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  void _reset() => setState(() {
    _request++;
    _invalid = false;
    _pending = false;
    _route = null;
    _addresses = null;
  });

  Future<void> _submit() async {
    if (_pending || !ref.read(isStartProvider)) return;
    final target = lookupTargetOf(_input.text);
    _reset();
    if (target == null) {
      setState(() => _invalid = true);
      return;
    }
    final request = _request;
    setState(() => _pending = true);
    final api = ref.read(coreHandlerProvider).api;
    final route = AsyncValue.guard(
      () => api.matchRule(target.host, port: target.port),
    );
    final addresses = target.isAddress
        ? Future.value(AsyncData(<String>[target.host]))
        : AsyncValue.guard(() => _resolve(api, target.host));
    final matched = await route;
    final resolved = await addresses;
    if (!mounted || request != _request) return;
    setState(() {
      _route = matched;
      _addresses = resolved;
      _pending = false;
    });
  }

  Future<List<String>> _resolve(CoreApi api, String host) async {
    final results = await Future.wait([
      for (final type in ['A', 'AAAA'])
        AsyncValue.guard(() => api.queryDns(host, type: type)),
    ]);
    final addresses = {
      for (final result in results) ...?result.value?.addresses,
    };
    if (addresses.isNotEmpty) return addresses.toList();
    for (final result in results) {
      switch (result) {
        case AsyncError(:final error, :final stackTrace):
          Error.throwWithStackTrace(error, stackTrace);
        case AsyncData(value: DnsLookup(:final rcode)) when rcode != 'NOERROR':
          throw StateError(rcode);
        default:
          break;
      }
    }
    return const [];
  }

  @override
  Widget build(BuildContext context) {
    final labels = context.appLocalizations;
    final running = ref.watch(isStartProvider);
    final matched = _route?.value;
    final addresses = _addresses?.value;
    return BaseScaffold(
      title: labels.lookup,
      body: Builder(
        builder: (context) => ListView(
          padding: EdgeInsets.fromLTRB(
            16,
            context.contentTopPadding + 16,
            16,
            context.bottomInset + 16,
          ),
          children: [
            TextField(
              controller: _input,
              decoration: InputDecoration(hintText: labels.lookupHint),
              autocorrect: false,
              onChanged: (_) => _reset(),
              onSubmitted: (_) => _submit(),
            ),
            const SizedBox(height: 12),
            FilledButton(
              onPressed: running && !_pending ? _submit : null,
              child: Text(_pending ? labels.lookupPending : labels.lookup),
            ),
            const SizedBox(height: 16),
            if (!running) Text(labels.lookupStoppedTip),
            if (_invalid) Text(labels.lookupInvalid),
            if (_route case AsyncError(:final error))
              Text('${labels.lookupRuleFailed} · ${compactError(error)}'),
            if (matched != null)
              generateSection(
                title: labels.rule,
                items: [
                  ListItem(
                    title: Text(
                      matched.rule.isEmpty ? labels.lookupNoRule : matched.rule,
                    ),
                    subtitle: matched.chains.isEmpty
                        ? null
                        : Text(matched.chains.reversed.join(' → ')),
                  ),
                  if (matched.ip case final ip?)
                    ListItem(
                      title: Text(labels.lookupJudgedBy),
                      subtitle: Text(ip),
                    ),
                  if (matched.unknown.isNotEmpty)
                    ListItem(
                      title: Text(labels.lookupUnknownRules),
                      subtitle: Text(
                        [
                          labels.lookupUnknownTip,
                          ...matched.unknown,
                        ].join('\n'),
                      ),
                    ),
                ],
              ),
            if (_addresses case AsyncError(:final error))
              Text('${labels.failureDns} · ${compactError(error)}'),
            if (addresses != null)
              generateSection(
                title: 'DNS',
                items: [
                  if (addresses.isEmpty)
                    ListItem(title: Text(labels.lookupNoAddress)),
                  for (final address in addresses)
                    ListItem(title: Text(address)),
                ],
              ),
          ],
        ),
      ),
    );
  }
}
