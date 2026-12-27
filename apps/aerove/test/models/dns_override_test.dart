import 'dart:convert';
import 'dart:io';

import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/features/editor/clash_schema.dart';
import 'package:fl_clash/models/models.dart';
import 'package:test/test.dart';

PatchClashConfig _decode(Map<String, Object?> json) {
  return PatchClashConfig.fromJson(
    jsonDecode(jsonEncode(json)) as Map<String, Object?>,
  );
}

void main() {
  test('DnsOverrideKey names every key of the core DNS section', () {
    final source = File('core/.mihomo/config/config.go').readAsStringSync();
    Iterable<String> yamlKeysOf(String struct) {
      final body = RegExp(
        'type $struct struct {([^}]*)}',
      ).firstMatch(source)!.group(1)!;
      return RegExp(
        r'yaml:"([^",]+)',
      ).allMatches(body).map((match) => match.group(1)!);
    }

    expect(DnsOverrideKey.values.map((key) => key.path).toSet(), {
      for (final key in yamlKeysOf('RawDNS'))
        if (key != DnsOverrideKey.fallbackFilterSection) key,
      for (final key in yamlKeysOf('RawFallbackFilter'))
        '${DnsOverrideKey.fallbackFilterSection}.$key',
    });
  });

  test('the model defaults match the core\'s, GeoIP code aside', () {
    final source = File('core/.mihomo/config/config.go').readAsStringSync();
    final body = RegExp(
      r'DNS: RawDNS\{([\s\S]*?)\n\t\t\},',
    ).firstMatch(source)!.group(1)!;
    String valueOf(String field) =>
        RegExp('\\b$field:\\s*(.+),').firstMatch(body)!.group(1)!.trim();
    String stringOf(String field) => jsonDecode(valueOf(field)) as String;
    List<String> stringsOf(String field) => [
      for (final match in RegExp(r'"([^"]*)"').allMatches(
        RegExp(
          '\\b$field:\\s*\\[\\]string\\{([^}]*)\\}',
        ).firstMatch(body)!.group(1)!,
      ))
        match.group(1)!,
    ];

    expect(valueOf('Enable'), '${defaultDns.enable}');
    expect(valueOf('IPv6'), '${defaultDns.ipv6}');
    expect(valueOf('UseHosts'), '${defaultDns.useHosts}');
    expect(valueOf('UseSystemHosts'), '${defaultDns.useSystemHosts}');
    expect(valueOf('IPv6Timeout'), '${defaultDns.ipv6Timeout}');
    expect(valueOf('FakeIPTTL'), '${defaultDns.fakeIpTtl}');
    expect(valueOf('GeoIP'), '${defaultDns.fallbackFilter.geoip}');
    expect(valueOf('EnhancedMode'), 'C.DNSMapping');
    expect(defaultDns.enhancedMode, DnsMode.redirHost);
    expect(valueOf('FakeIPFilterMode'), 'C.FilterBlackList');
    expect(defaultDns.fakeIpFilterMode, FakeIpFilterMode.blacklist);
    expect(
      RegExp(
            r'\bFakeIPDisableMapping:\s*(true|false),',
          ).firstMatch(body)?.group(1) ??
          'false',
      '${defaultDns.fakeIpDisableMapping}',
    );
    expect(stringOf('FakeIPRange'), defaultDns.fakeIpRange);
    expect(stringOf('GeoIPCode'), isNotEmpty);
    expect(stringsOf('FakeIPFilter'), defaultDns.fakeIpFilter);
    expect(stringsOf('DefaultNameserver'), defaultDns.defaultNameserver);
    expect(stringsOf('NameServer'), defaultDns.nameserver);
    expect(body, isNot(contains('Listen:')));
    expect(body, isNot(contains('FakeIPRange6:')));
    expect(
      defaultDns.overrideJson({
        DnsOverrideKey.listen,
        DnsOverrideKey.fakeIpRange6,
        DnsOverrideKey.fallbackFilterGeoipCode,
      }),
      isEmpty,
    );
  });

  test(
    'preserves a stored filter and round-trips an explicit mapping toggle',
    () {
      final legacy = Dns.fromJson({
        'fake-ip-filter': ['dns.msftnsci.com', 'workspace.example'],
      });
      expect(legacy.fakeIpFilter, ['dns.msftnsci.com', 'workspace.example']);
      expect(legacy.fakeIpDisableMapping, isFalse);
      expect(legacy.overrideJson({}), isEmpty);
      for (final enabled in [true, false]) {
        final edited = legacy.applyOverrideYaml(
          'fake-ip-disable-mapping: $enabled',
        );
        expect(edited.keys, {DnsOverrideKey.fakeIpDisableMapping});
        expect(edited.dns.overrideJson(edited.keys), {
          'fake-ip-disable-mapping': enabled,
        });
        final persisted =
            jsonDecode(jsonEncode(edited.dns)) as Map<String, Object?>;
        expect(Dns.fromJson(persisted).fakeIpDisableMapping, enabled);
        expect(edited.dns.fakeIpFilter, legacy.fakeIpFilter);
      }
    },
  );

  test('DNS completion suggests mapping control only for Mihomo overrides', () {
    const field = 'fake-ip-disable-mapping';
    expect(EditorSchema.dns.root.fields[field]?.values, ['true', 'false']);
    expect(EditorSchema.liteDns.root.fields.containsKey(field), isFalse);
  });

  group('Dns.overrideJson', () {
    test('emits only the selected keys in model order', () {
      const dns = Dns(listen: ':53', nameserver: ['1.1.1.1']);
      final json = dns.overrideJson({
        DnsOverrideKey.nameserver,
        DnsOverrideKey.listen,
      });

      expect(json.keys.toList(), ['listen', 'nameserver']);
      expect(json['nameserver'], ['1.1.1.1']);
      expect(json['listen'], ':53');
    });

    test('nests fallback filter keys and splits policy servers', () {
      const dns = Dns(
        nameserverPolicy: {'geosite:cn': 'a, b', 'x.com': '1.1.1.1'},
        fallbackFilter: FallbackFilter(geoipCode: 'US'),
      );
      final json = dns.overrideJson({
        DnsOverrideKey.nameserverPolicy,
        DnsOverrideKey.fallbackFilterGeoipCode,
      });

      expect(json['fallback-filter'], {'geoip-code': 'US'});
      expect(json['nameserver-policy'], {
        'geosite:cn': ['a', 'b'],
        'x.com': '1.1.1.1',
      });
    });

    test('is empty without keys', () {
      expect(const Dns().overrideJson({}), isEmpty);
    });
  });

  group('mergeDnsOverride', () {
    test('keeps the fallback filter keys the override does not name', () {
      final merged = mergeDnsOverride(
        {
          'enable': true,
          'fallback-filter': {
            'geoip': false,
            'domain': ['keep.me'],
          },
        },
        {
          'fallback-filter': {'geoip': true},
        },
      );

      expect(merged['enable'], true);
      expect(merged['fallback-filter'], {
        'geoip': true,
        'domain': ['keep.me'],
      });
    });

    test('replaces policy maps whole', () {
      final merged = mergeDnsOverride(
        {
          'nameserver-policy': {'a.com': '9.9.9.9', 'b.com': '8.8.8.8'},
        },
        {
          'nameserver-policy': {'a.com': '1.1.1.1'},
        },
      );

      expect(merged['nameserver-policy'], {'a.com': '1.1.1.1'});
    });

    test('replaces lists whole', () {
      final merged = mergeDnsOverride(
        {
          'nameserver': ['9.9.9.9', '8.8.8.8'],
        },
        {
          'nameserver': ['1.1.1.1'],
        },
      );

      expect(merged['nameserver'], ['1.1.1.1']);
    });
  });

  group('PatchClashConfig.dnsOverrideKeys', () {
    test('round-trips as key paths', () {
      const config = PatchClashConfig(
        dnsOverrideKeys: {
          DnsOverrideKey.fallbackFilterGeoip,
          DnsOverrideKey.nameserver,
        },
      );
      final json = config.toJson();

      expect(json['dns-override-keys'], [
        'fallback-filter.geoip',
        'nameserver',
      ]);
      expect(_decode(json).dnsOverrideKeys, config.dnsOverrideKeys);
    });

    test('fresh and missing settings select IPv6 and its virtual pool', () {
      expect(const PatchClashConfig().dnsOverrideKeys, {
        DnsOverrideKey.ipv6,
        DnsOverrideKey.fakeIpRange6,
      });
      expect(_decode({}).dnsOverrideKeys, xclashDefaultDnsOverrideKeys);
      expect(
        const ProfileOverrides().dnsOverrideKeys,
        xclashDefaultDnsOverrideKeys,
      );
      expect(
        ProfileOverrides.fromJson({}).dnsOverrideKeys,
        xclashDefaultDnsOverrideKeys,
      );
      expect(
        DnsOverrideKey.normalProfileKeys,
        contains(DnsOverrideKey.fakeIpRange6),
      );
    });

    test('safe saved DNS decoding seeds only missing IPv6 fields', () {
      final dns = Dns.safeDnsFromJson({
        'nameserver': ['9.9.9.9'],
      });
      expect(dns.ipv6, true);
      expect(dns.fakeIpRange6, xclashDefaultDns.fakeIpRange6);
      expect(dns.nameserver, ['9.9.9.9']);
      final explicit = Dns.safeDnsFromJson({
        'ipv6': false,
        'fake-ip-range6': '',
      });
      expect(explicit.ipv6, false);
      expect(explicit.fakeIpRange6, '');
      final repaired = Dns.safeDnsFromJson({'ipv6': 'invalid'});
      expect(repaired.ipv6, true);
      expect(repaired.fakeIpRange6, xclashDefaultDns.fakeIpRange6);
      expect(Dns.fromJson({}).ipv6, false);
      expect(Dns.fromJson({}).fakeIpRange6, '');
    });

    test('a reserved virtual pool requires both selected enabled fields', () {
      expect(
        xclashDefaultDns.reservedFakeIpRanges(xclashDefaultDnsOverrideKeys),
        [xclashDefaultDns.fakeIpRange6],
      );
      expect(xclashDefaultDns.reservedFakeIpRanges({}), isEmpty);
      expect(
        xclashDefaultDns.reservedFakeIpRanges({DnsOverrideKey.ipv6}),
        isEmpty,
      );
      for (final dns in [
        xclashDefaultDns.copyWith(ipv6: false),
        xclashDefaultDns.copyWith(fakeIpRange6: ''),
        xclashDefaultDns.copyWith(fakeIpRange6: 'invalid'),
        xclashDefaultDns.copyWith(fakeIpRange6: '198.18.0.1/16'),
        xclashDefaultDns.copyWith(fakeIpRange6: 'fdfe:dcba:9876::1/126'),
      ]) {
        expect(dns.reservedFakeIpRanges(xclashDefaultDnsOverrideKeys), isEmpty);
      }
    });

    test('the baseline a profile without DNS is given stays minimal', () {
      expect(baselineDns.overrideJson(baselineDnsOverrideKeys), {
        'enable': true,
        'enhanced-mode': 'fake-ip',
        'default-nameserver': [
          'https://223.5.5.5/dns-query',
          'https://223.6.6.6/dns-query',
          'https://8.8.8.8/dns-query',
          'https://1.1.1.1/dns-query',
        ],
        'nameserver': baselineDns.nameserver,
      });
    });

    test('a config saved before the key set keeps the keys it overrode', () {
      final json = const PatchClashConfig(dns: defaultDns).toJson()
        ..remove('dns-override-keys');
      json['dns'] = defaultDns.toJson()..remove('fake-ip-range6');
      final keys = _decode(json).dnsOverrideKeys;

      expect(keys, hasLength(20));
      expect(keys, contains(DnsOverrideKey.fallbackFilterDomain));
      expect(keys, isNot(contains(DnsOverrideKey.directNameserver)));
    });

    test('legacy missing IPv6 defaults select the pool together', () {
      final config = _decode({
        'dns': {
          'nameserver': ['https://dns.example/dns-query'],
        },
      });
      expect(config.dns.ipv6, true);
      expect(config.dns.fakeIpRange6, xclashDefaultDns.fakeIpRange6);
      expect(config.dnsOverrideKeys, containsAll(xclashDefaultDnsOverrideKeys));
      expect(config.dns.nameserver, ['https://dns.example/dns-query']);
      final repaired = _decode({
        'dns': {'ipv6': 'invalid'},
      });
      expect(repaired.dns.ipv6, true);
      expect(repaired.dnsOverrideKeys, contains(DnsOverrideKey.fakeIpRange6));
    });

    test('legacy explicit false and empty pools retain their values', () {
      final disabled = _decode({
        'dns': {'ipv6': false},
      });
      expect(disabled.dns.ipv6, false);
      expect(
        disabled.dnsOverrideKeys,
        isNot(contains(DnsOverrideKey.fakeIpRange6)),
      );
      final repairedDisabled = _decode({
        'dns': {'ipv6': false, 'nameserver': 42},
      });
      expect(repairedDisabled.dns.ipv6, false);
      expect(
        repairedDisabled.dnsOverrideKeys,
        isNot(contains(DnsOverrideKey.fakeIpRange6)),
      );
      for (final ipv6 in [true, false]) {
        final empty = _decode({
          'dns': {'ipv6': ipv6, 'fake-ip-range6': ''},
        });
        expect(empty.dns.ipv6, ipv6);
        expect(empty.dns.fakeIpRange6, '');
        expect(empty.dnsOverrideKeys, contains(DnsOverrideKey.fakeIpRange6));
      }
      final unselected = _decode({
        'dns': {'ipv6': false, 'fake-ip-range6': ''},
        'dns-override-keys': <String>[],
      });
      expect(unselected.dnsOverrideKeys, isEmpty);
      expect(unselected.dns.ipv6, false);
      expect(unselected.dns.fakeIpRange6, '');
    });

    test('a saved empty key set wins over edited values', () {
      final json = const PatchClashConfig(dns: Dns(ipv6: true)).toJson();
      json['dns-override-keys'] = <String>[];

      expect(_decode(json).dnsOverrideKeys, isEmpty);
    });

    test('a key this build does not know is dropped, not the config', () {
      final json = const PatchClashConfig(mixedPort: 7899).toJson();
      json['dns-override-keys'] = ['nameserver', 'key-from-a-newer-build'];
      final config = _decode(json);

      expect(config.dnsOverrideKeys, {DnsOverrideKey.nameserver});
      expect(config.mixedPort, 7899);
    });
  });

  group('Dns.applyOverrideYaml', () {
    const dns = Dns(
      ipv6: true,
      nameserverPolicy: {'geosite:cn': 'a, b'},
      fallbackFilter: FallbackFilter(geoipCode: 'US'),
    );
    const keys = {
      DnsOverrideKey.ipv6,
      DnsOverrideKey.nameserverPolicy,
      DnsOverrideKey.fallbackFilterGeoipCode,
    };

    test('round-trips the raw document', () {
      final result = dns.applyOverrideYaml(dns.overrideYaml(keys));

      expect(result.keys, keys);
      expect(result.dns, dns);
    });

    test('names the keys the document lists and keeps other values', () {
      final result = dns.applyOverrideYaml('''
nameserver:
  - 1.1.1.1
fallback-filter:
  geoip: false
''');

      expect(result.keys, {
        DnsOverrideKey.nameserver,
        DnsOverrideKey.fallbackFilterGeoip,
      });
      expect(result.dns.nameserver, ['1.1.1.1']);
      expect(result.dns.fallbackFilter.geoip, isFalse);
      expect(result.dns.fallbackFilter.geoipCode, 'US');
      expect(result.dns.ipv6, isTrue);
    });

    test('an empty document clears the key set', () {
      final result = dns.applyOverrideYaml('');

      expect(result.keys, isEmpty);
      expect(result.dns, dns);
    });

    test('reads the keys the core added and their enums', () {
      final result = dns.applyOverrideYaml('''
ipv6-timeout: 300
cache-algorithm: arc
fake-ip-filter-mode: whitelist
direct-nameserver-follow-policy: true
proxy-server-nameserver-policy:
  node.example: [1.1.1.1, 8.8.8.8]
''');

      expect(result.dns.ipv6Timeout, 300);
      expect(result.dns.cacheAlgorithm, DnsCacheAlgorithm.arc);
      expect(result.dns.fakeIpFilterMode, FakeIpFilterMode.whitelist);
      expect(result.dns.directNameserverFollowPolicy, isTrue);
      expect(result.dns.proxyServerNameserverPolicy, {
        'node.example': '1.1.1.1, 8.8.8.8',
      });
      expect(
        result.dns.overrideJson({DnsOverrideKey.proxyServerNameserverPolicy}),
        {
          'proxy-server-nameserver-policy': {
            'node.example': ['1.1.1.1', '8.8.8.8'],
          },
        },
      );
    });

    test('rejects unknown keys and values the model cannot hold', () {
      expect(
        () => dns.applyOverrideYaml('bogus-key: 1'),
        throwsFormatException,
      );
      expect(
        () => dns.applyOverrideYaml('fake-ip-filter-mode: sometimes'),
        throwsA(anything),
      );
      expect(
        () => dns.applyOverrideYaml('fallback-filter:\n  geo: true'),
        throwsFormatException,
      );
      expect(() => dns.applyOverrideYaml('ipv6: maybe'), throwsA(anything));
      expect(() => dns.applyOverrideYaml('- ipv6'), throwsFormatException);
    });
  });

  test('ProfileOverrides names the rule sets its picked policies match', () {
    const overrides = ProfileOverrides(
      dns: Dns(
        nameserverPolicy: {
          'rule-set:cn,private': '223.5.5.5',
          'geosite:gfw': '8.8.8.8',
        },
        proxyServerNameserverPolicy: {'RULE-SET:proxy': '1.1.1.1'},
      ),
      dnsOverrideKeys: {DnsOverrideKey.nameserverPolicy},
    );

    expect(overrides.ruleSets, {'cn', 'private'});
    expect(
      overrides
          .copyWith(
            dnsOverrideKeys: {
              DnsOverrideKey.nameserverPolicy,
              DnsOverrideKey.proxyServerNameserverPolicy,
            },
          )
          .ruleSets,
      {'cn', 'private', 'proxy'},
    );
    expect(overrides.copyWith(dnsOverrideKeys: {}).ruleSets, isEmpty);
  });

  test('a custom profile resolves unless it turns DNS off, and runs NTP and '
      'sniffing only once it turns them on', () {
    const fresh = ProfileOverrides();
    expect(fresh.customDnsEnabled, isTrue);
    expect(fresh.customNtpEnabled, isFalse);
    expect(fresh.customSnifferEnabled, isFalse);

    final picked = fresh.copyWith(
      dns: const Dns(enable: false),
      ntp: const Ntp(enable: true),
      sniffer: const Sniffer(enable: true),
    );
    expect(picked.customDnsEnabled, isTrue);
    expect(picked.customNtpEnabled, isFalse);
    expect(picked.customSnifferEnabled, isFalse);

    final on = picked.copyWith(
      dnsOverrideKeys: {DnsOverrideKey.enable},
      ntpOverrideKeys: {NtpOverrideKey.enable},
      snifferOverrideKeys: {SnifferOverrideKey.enable},
    );
    expect(on.customDnsEnabled, isFalse);
    expect(on.customNtpEnabled, isTrue);
    expect(on.customSnifferEnabled, isTrue);
  });

  group('ProxyProviderOptions', () {
    test('writes nothing until an option is set', () {
      expect(const ProxyProviderOptions().definition, isEmpty);
      expect(const ProxyProviderOptions(filter: 'HK').definition, {
        'filter': 'HK',
      });
    });

    test('a health check always names a url, so the core runs it', () {
      const options = ProxyProviderOptions(
        healthCheck: ProviderHealthCheck(timeout: 3000, lazy: false),
      );

      expect(options.definition, {
        'health-check': {
          'enable': true,
          'url': 'https://www.gstatic.com/generate_204',
          'timeout': 3000,
          'lazy': false,
        },
      });
    });

    test('text options left empty write nothing', () {
      const options = ProxyProviderOptions(
        healthCheck: ProviderHealthCheck(url: '', expectedStatus: ''),
        proxyOverride: ProviderOverride(
          additionalPrefix: '',
          additionalSuffix: '',
        ),
      );

      expect(options.definition, isEmpty);
      expect(options.copyWith.healthCheck(timeout: 3000).definition, {
        'health-check': {
          'enable': true,
          'url': 'https://www.gstatic.com/generate_204',
          'timeout': 3000,
        },
      });
    });

    test('writes only the overrides that are set, as the core names them', () {
      const options = ProxyProviderOptions(
        proxyOverride: ProviderOverride(
          additionalPrefix: 'HK-',
          udp: false,
          ipVersion: IpVersion.ipv4Prefer,
        ),
      );

      expect(options.definition, {
        'override': {
          'additional-prefix': 'HK-',
          'udp': false,
          'ip-version': 'ipv4-prefer',
        },
      });
    });

    test('survives a round trip through the profile overrides', () {
      const overrides = ProfileOverrides(
        proxyProviders: {
          'sub': ProxyProviderOptions(
            healthCheck: ProviderHealthCheck(url: 'https://example.com'),
            proxyOverride: ProviderOverride(
              skipCertVerify: true,
              ipVersion: IpVersion.ipv6Prefer,
            ),
          ),
        },
      );

      final decoded = ProfileOverrides.fromJson(
        jsonDecode(jsonEncode(overrides.toJson())) as Map<String, Object?>,
      );

      expect(decoded, overrides);
    });
  });
}
