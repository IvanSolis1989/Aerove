part of 'dto.dart';

@immutable
class RuleLookupMatch {
  const RuleLookupMatch({
    required this.rule,
    required this.chains,
    this.ip,
    this.unknown = const [],
  });

  final String rule;
  final List<String> chains;
  final String? ip;
  final List<String> unknown;

  static String _ruleText(JsonMap json) {
    final rule = json['rule'] as String;
    final payload = json['payload'] as String?;
    return payload == null || payload.isEmpty ? rule : '$rule,$payload';
  }

  factory RuleLookupMatch.fromJson(JsonMap json) => RuleLookupMatch(
    rule: _ruleText(json),
    chains: _strings(json['chains']),
    ip: json['ip'] as String?,
    unknown: _list(json['unknown'], _ruleText),
  );
}

@immutable
class DnsLookup {
  const DnsLookup({required this.rcode, this.addresses = const []});

  final String rcode;
  final List<String> addresses;

  factory DnsLookup.fromJson(JsonMap json) => DnsLookup(
    rcode: json['rcodeName'] as String,
    addresses: [
      for (final record in _list(json['answers'], (value) => value))
        if (record['rtype'] case 1 || 28) record['data'] as String,
    ],
  );
}
