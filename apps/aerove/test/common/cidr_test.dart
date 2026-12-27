import 'package:fl_clash/common/cidr.dart';
import 'package:fl_clash/common/task.dart';
import 'package:fl_clash/models/models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('only the active address family contributes a Fake IP pool', () {
    final dns = {
      'enable': true,
      'ipv6': true,
      'enhanced-mode': 'fake-ip',
      'fake-ip-range': '198.18.0.1/16',
      'fake-ip-range6': 'fd11::1/64',
    };
    expect(
      activeVpnFakeIpPool({'dns': dns}, ipv6: true, meow: false),
      'fd11::1/64',
    );
    expect(
      activeVpnFakeIpPool({'ipv6': false, 'dns': dns}, ipv6: true, meow: false),
      isNull,
    );
    expect(
      activeVpnFakeIpPool({'dns': dns}, ipv6: true, meow: true),
      'fd11::1/64',
    );
    final legacy = {
      'enable': true,
      'enhanced-mode': 'fake-ip',
      'fake-ip-range': 'fd10::1/64',
    };
    expect(
      activeVpnFakeIpPool({'dns': legacy}, ipv6: true, meow: true),
      'fd10::1/64',
    );
    expect(
      activeVpnFakeIpPool(
        {
          'dns': {...legacy, 'fake-ip-range6': 'fd11::1/64'},
        },
        ipv6: true,
        meow: true,
      ),
      'fd11::1/64',
    );
  });

  test(
    'materialized profile switch checks the current VPN without a preview',
    () async {
      const running = VpnOptions(
        enable: true,
        port: 7890,
        ipv6: false,
        dnsHijacking: false,
        inet4Address: '198.19.0.1/30',
        accessControlProps: AccessControlProps(),
        allowBypass: true,
        systemProxy: false,
        bypassDomain: [],
        stack: 'mixed',
      );
      const next = '''
dns:
  enable: true
  enhanced-mode: fake-ip
  fake-ip-range: 198.19.0.1/16
''';
      await expectLater(
        requireCompatibleVpnFakeIp(next, running, meow: false),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'invalid field',
            contains('vpnOptions.inet4Address'),
          ),
        ),
      );
      await requireCompatibleVpnFakeIp(
        next,
        running.copyWith(inet4Address: ''),
        meow: false,
      );
      await requireCompatibleVpnFakeIp(
        next,
        running.copyWith(enable: false),
        meow: false,
      );
      await requireCompatibleVpnFakeIp(
        next.replaceFirst('true', 'false'),
        running,
        meow: false,
      );
      await requireCompatibleVpnFakeIp(
        next.replaceFirst('198.19.0.1/16', '198.18.0.1/16'),
        running,
        meow: false,
      );
    },
  );

  test('a custom VPN address leaves room for its DNS address', () {
    expect(vpnAddressError('10.1.2.1/30', ipv6: false), isNull);
    expect(vpnAddressError('10.1.2.2/30', ipv6: false), VpnAddressError.noRoom);
    expect(vpnAddressError('10.1.2.0/30', ipv6: false), VpnAddressError.noRoom);
    expect(vpnAddressError('fd11::1/126', ipv6: true), isNull);
    expect(vpnAddressError('fd11::3/126', ipv6: true), VpnAddressError.noRoom);
    expect(
      vpnAddressError('::ffff:10.1.2.1/112', ipv6: true),
      VpnAddressError.invalid,
    );
    expect(
      vpnAddressError('127.0.0.1/24', ipv6: false),
      VpnAddressError.invalid,
    );
    expect(vpnAddressError('', ipv6: false), isNull);
  });

  test('fake-IP overlap uses the full subnet and matches address families', () {
    expect(cidrsOverlap('10.20.30.1/24', '10.20.30.201/25'), isTrue);
    expect(cidrsOverlap('10.20.31.1/24', '10.20.30.201/25'), isFalse);
    expect(cidrsOverlap('fd11::129/120', 'fd11::ffff/112'), isTrue);
    expect(cidrsOverlap('fd11::129/120', '10.20.30.201/25'), isFalse);
  });

  test('cuts a block out of a range as the fewest covering blocks', () {
    expect(subtractCidrs(['0.0.0.0/0'], ['10.0.0.0/8']), [
      '0.0.0.0/5',
      '8.0.0.0/7',
      '11.0.0.0/8',
      '12.0.0.0/6',
      '16.0.0.0/4',
      '32.0.0.0/3',
      '64.0.0.0/2',
      '128.0.0.0/1',
    ]);
  });

  test('a family without an included block counts as whole on request', () {
    expect(
      subtractCidrs(['10.0.0.0/8'], ['10.1.0.0/16']),
      isNot(contains('::/0')),
    );
    expect(subtractCidrs(['10.0.0.0/8'], const [], wholeWhenEmpty: true), [
      '10.0.0.0/8',
      '::/0',
    ]);
  });

  test('a CIDR is read as strictly as the core reads a prefix', () {
    for (final value in [
      '192.168.1.5/24',
      '0.0.0.0/0',
      'fd00::/8',
      '::ffff:1.2.3.4/96',
    ]) {
      expect(isCidr(value), isTrue, reason: value);
    }
    for (final value in [
      '192.168.1.5',
      '192.168.1.0/33',
      '192.168.01.0/24',
      '192.168.1.0/024',
      ' 10.0.0.0/8',
      '10.0.0.0/8 ',
      '10.0.0/8',
      'fe80::1%eth0/64',
      'fd00::/129',
    ]) {
      expect(isCidr(value), isFalse, reason: value);
    }
  });

  test('merges overlapping blocks and ignores what does not parse', () {
    expect(subtractCidrs(['10.0.0.0/8', 'bad', '10.1.0.0/16'], const []), [
      '10.0.0.0/8',
    ]);
  });

  test('bypassing private ranges covers exactly the rest of both families', () {
    final routes = subtractCidrs(
      const [],
      privateRouteAddress,
      wholeWhenEmpty: true,
    );

    expect(routes, hasLength(82));
    expect(subtractCidrs(privateRouteAddress, routes), privateRouteAddress);
    expect(
      subtractCidrs(
        const ['0.0.0.0/0', '::/0'],
        [...routes, ...privateRouteAddress],
      ),
      isEmpty,
    );
  });

  test('an include list wholly excluded leaves that family unrouted', () async {
    final routes = await const Tun(
      routeAddress: ['192.168.1.0/24'],
    ).vpnRouteAddress(bypassPrivateRoute: true);

    expect(routes, isNotEmpty);
    expect(routes.where((route) => !route.contains(':')), isEmpty);
    expect(
      await const Tun().vpnRouteAddress(bypassPrivateRoute: false),
      isEmpty,
    );
  });

  test('the task subtracts as the function does', () async {
    const include = ['10.0.0.0/8', '2001:db8::/32'];
    const exclude = ['10.1.0.0/16', '2001:db8:1::/48'];

    expect(
      await subtractCidrsTask(include, exclude, wholeWhenEmpty: true),
      subtractCidrs(include, exclude, wholeWhenEmpty: true),
    );
  });

  group('reserved IPv6 fake pool routes', () {
    const pool = ['fdfe:dcba:9876::1/64'];

    test('keeps the pool while bypassing other private ranges', () async {
      final original = await const Tun().vpnRouteAddress(
        bypassPrivateRoute: true,
      );
      final routes = await const Tun().vpnRouteAddress(
        bypassPrivateRoute: true,
        reservedFakeIpRanges: pool,
      );

      expect(subtractCidrs(pool, original), isNotEmpty);
      expect(subtractCidrs(pool, routes), isEmpty);
      expect(subtractCidrs(['fd12::/64'], routes), ['fd12::/64']);
      expect(
        routes.where((route) => !route.contains(':')),
        original.where((route) => !route.contains(':')),
      );
    });

    test('an explicit exclusion still wins over the reservation', () async {
      final routes = await const Tun(
        routeExcludeAddress: pool,
      ).vpnRouteAddress(bypassPrivateRoute: true, reservedFakeIpRanges: pool);

      expect(subtractCidrs(pool, routes), ['fdfe:dcba:9876::/64']);
    });

    test('a narrow include is not widened by a reserved pool', () async {
      final routes = await const Tun(
        routeAddress: ['2000::/3'],
      ).vpnRouteAddress(bypassPrivateRoute: true, reservedFakeIpRanges: pool);

      expect(subtractCidrs(pool, routes), ['fdfe:dcba:9876::/64']);
    });

    test(
      'without private bypass an empty list still means all routes',
      () async {
        expect(
          await const Tun().vpnRouteAddress(
            bypassPrivateRoute: false,
            reservedFakeIpRanges: pool,
          ),
          isEmpty,
        );
      },
    );
  });
}
