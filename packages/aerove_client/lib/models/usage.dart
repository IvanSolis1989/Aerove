// Calendar range and ranking shapes follow FlClash v0.9.6-pre.4 58bf395f
// (`lib/models/usage_period.dart` and `lib/database/usage.dart`, GPL-3.0).
enum UsagePeriod { day, week, month }

int usageDay(DateTime time) => time.year * 10000 + time.month * 100 + time.day;

class UsageRange {
  factory UsageRange(UsagePeriod period, int offset, DateTime today) {
    final (year, month, day) = (today.year, today.month, today.day);
    final (first, last) = switch (period) {
      UsagePeriod.day => (
        DateTime(year, month, day - offset),
        DateTime(year, month, day - offset),
      ),
      UsagePeriod.week => (
        DateTime(year, month, day - today.weekday + 1 - 7 * offset),
        DateTime(year, month, day - today.weekday + 7 - 7 * offset),
      ),
      UsagePeriod.month => (
        DateTime(year, month - offset),
        DateTime(year, month - offset + 1, 0),
      ),
    };
    return UsageRange._(period, offset, first, last);
  }

  const UsageRange._(this.period, this.offset, this.first, this.last);

  final UsagePeriod period;
  final int offset;
  final DateTime first;
  final DateTime last;

  int get from => usageDay(first);
  int get to => usageDay(last);

  int get barCount => switch (period) {
    UsagePeriod.day => 24,
    UsagePeriod.week => 7,
    UsagePeriod.month => last.day,
  };

  DateTime dateOfBar(int index) => period == UsagePeriod.day
      ? first
      : DateTime(first.year, first.month, first.day + index);

  @override
  bool operator ==(Object other) =>
      other is UsageRange &&
      other.period == period &&
      other.offset == offset &&
      other.first == first;

  @override
  int get hashCode => Object.hash(period, offset, first);
}

/// Proxy and direct counters kept apart, because a direct byte never passes a
/// node and must not be presented as proxied traffic.
class UsageSum {
  const UsageSum({
    this.proxyUp = 0,
    this.proxyDown = 0,
    this.directUp = 0,
    this.directDown = 0,
  });

  final int proxyUp;
  final int proxyDown;
  final int directUp;
  final int directDown;

  int get up => proxyUp + directUp;
  int get down => proxyDown + directDown;
  int get proxy => proxyUp + proxyDown;
  int get direct => directUp + directDown;
  int get total => proxy + direct;

  /// Rounded half up in integers, so a float error never decides a half.
  int get proxyPercent => total == 0 ? 0 : (proxy * 200 + total) ~/ (total * 2);

  UsageSum operator +(UsageSum other) => UsageSum(
    proxyUp: proxyUp + other.proxyUp,
    proxyDown: proxyDown + other.proxyDown,
    directUp: directUp + other.directUp,
    directDown: directDown + other.directDown,
  );

  @override
  bool operator ==(Object other) =>
      other is UsageSum &&
      other.proxyUp == proxyUp &&
      other.proxyDown == proxyDown &&
      other.directUp == directUp &&
      other.directDown == directDown;

  @override
  int get hashCode => Object.hash(proxyUp, proxyDown, directUp, directDown);

  @override
  String toString() =>
      'UsageSum(proxy: $proxyUp/$proxyDown, direct: $directUp/$directDown)';
}

UsageSum usageSumOf(Iterable<UsageSum> sums) =>
    sums.fold(const UsageSum(), (total, sum) => total + sum);

enum UsageDimension { app, domain, host, node }

typedef UsageRank = ({String name, int up, int down});

typedef UsageItem = ({UsageDimension dimension, String name});

/// What one app moved to one destination through one node at one time.
/// An empty app, domain or host is a value the Core could not provide; it is
class UsageSample {
  const UsageSample({
    required this.slot,
    required this.app,
    required this.domain,
    required this.host,
    required this.node,
    required this.direct,
    required this.up,
    required this.down,
  });

  final DateTime slot;
  final String app;
  final String domain;
  final String host;
  final String node;
  final bool direct;
  final int up;
  final int down;
}

class UsageDimensions {
  const UsageDimensions({
    required this.app,
    required this.domain,
    required this.host,
    required this.node,
    required this.direct,
  });

  final String app;
  final String domain;
  final String host;
  final String node;
  final bool direct;

  static const unknown = UsageDimensions(
    app: '',
    domain: '',
    host: '',
    node: '',
    direct: false,
  );
}
