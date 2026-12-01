import 'package:desktop_flutter/backend/reload_budget.dart';
import 'package:test/test.dart';

void main() {
  group('ReloadBudgetTest', () {
    test('start_givesAFreshBudgetThatIsNotImmediatelyExpired', () {
      var now = 1000;
      final budget = ReloadBudget.fromSeconds(10, nowMilliseconds: () => now);

      expect(budget.expired(), isFalse);
      expect(budget.remainingSeconds(), greaterThan(0));
      now += 1;
      expect(budget.expired(), isFalse);
    });

    test('start_isDisabledWhenBudgetSecondsIsNotPositive', () {
      var now = 1000;
      final zero = ReloadBudget.fromSeconds(0, nowMilliseconds: () => now);
      expect(zero.expired(), isFalse);

      now += 86400000;
      final negative = ReloadBudget.fromSeconds(-1, nowMilliseconds: () => now);
      expect(negative.expired(), isFalse);
    });

    test('expired_isTrueOnceTheDurationHasElapsed', () {
      var now = 5000;
      final budget = ReloadBudget.forDuration(
        const Duration(milliseconds: 20),
        nowMilliseconds: () => now,
      );

      expect(budget.expired(), isFalse);
      now += 19;
      expect(budget.expired(), isFalse);
      now += 1;
      expect(budget.expired(), isTrue);
    });

    test('start_treatsNonPositiveDurationsAsUnlimited', () {
      var now = 0;
      expect(
        ReloadBudget.forDuration(
          Duration.zero,
          nowMilliseconds: () => now,
        ).expired(),
        isFalse,
      );
      expect(
        ReloadBudget.forDuration(
          const Duration(seconds: -5),
          nowMilliseconds: () => now,
        ).expired(),
        isFalse,
      );
      now = 10000000;
      expect(
        ReloadBudget.forDuration(
          Duration.zero,
          nowMilliseconds: () => now,
        ).expired(),
        isFalse,
      );
    });
  });
}
