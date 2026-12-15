import 'package:fl_clash/models/models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('UsageRange', () {
    test('a day offset moves exactly one calendar day', () {
      final today = DateTime(2026, 12, 15);
      final range = UsageRange(UsagePeriod.day, 2, today);
      expect(range.first, DateTime(2026, 12, 13));
      expect(range.last, DateTime(2026, 12, 13));
      expect(range.from, 20261213);
      expect(range.to, 20261213);
      expect(range.barCount, 24);
      expect(range.dateOfBar(0), DateTime(2026, 12, 13));
      expect(range.dateOfBar(23), DateTime(2026, 12, 13));
    });

    test('a week starts on Monday and includes Sunday', () {
      final tuesday = DateTime(2026, 12, 15);
      final current = UsageRange(UsagePeriod.week, 0, tuesday);
      expect(current.first, DateTime(2026, 12, 14));
      expect(current.last, DateTime(2026, 12, 20));
      expect(current.barCount, 7);
      expect(current.dateOfBar(6), DateTime(2026, 12, 20));

      final previous = UsageRange(UsagePeriod.week, 1, tuesday);
      expect(previous.first, DateTime(2026, 12, 7));
      expect(previous.last, DateTime(2026, 12, 13));

      final sunday = UsageRange(UsagePeriod.week, 0, DateTime(2026, 12, 20));
      expect(sunday.first, DateTime(2026, 12, 14));
      expect(sunday.last, DateTime(2026, 12, 20));
    });

    test('a month ends on its real last day, leap years included', () {
      final december = UsageRange(UsagePeriod.month, 0, DateTime(2026, 12, 15));
      expect(december.first, DateTime(2026, 12, 1));
      expect(december.last, DateTime(2026, 12, 31));
      expect(december.barCount, 31);
      expect(december.dateOfBar(30), DateTime(2026, 12, 31));

      final january = UsageRange(UsagePeriod.month, 11, DateTime(2026, 12, 15));
      expect(january.first, DateTime(2026, 1, 1));
      expect(january.last, DateTime(2026, 1, 31));

      final february = UsageRange(UsagePeriod.month, 1, DateTime(2028, 3, 15));
      expect(february.first, DateTime(2028, 2, 1));
      expect(february.last, DateTime(2028, 2, 29));
      expect(february.barCount, 29);
    });

    test('year boundaries do not disturb month arithmetic', () {
      final january = UsageRange(UsagePeriod.month, -1, DateTime(2026, 12, 1));
      expect(january.first, DateTime(2027, 1, 1));
      expect(january.last, DateTime(2027, 1, 31));
    });
  });

  group('UsageSum', () {
    test('keeps proxy and direct counters apart', () {
      const sum = UsageSum(
        proxyUp: 10,
        proxyDown: 20,
        directUp: 1,
        directDown: 2,
      );
      expect(sum.up, 11);
      expect(sum.down, 22);
      expect(sum.proxy, 30);
      expect(sum.direct, 3);
      expect(sum.total, 33);
      expect(sum.proxyPercent, 91);
    });

    test('an empty sum has no division by zero', () {
      const sum = UsageSum();
      expect(sum.proxyPercent, 0);
      expect(usageSumOf(const [sum, UsageSum(proxyDown: 2)]).total, 2);
    });
  });
}
