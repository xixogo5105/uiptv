/// Per-account catalogue reload deadline contract.
class ReloadBudget {
  const ReloadBudget._({
    required this.deadlineMilliseconds,
    required this.limited,
    required this.nowMilliseconds,
  });

  final int deadlineMilliseconds;
  final bool limited;
  final int Function() nowMilliseconds;

  factory ReloadBudget.fromSeconds(
    int seconds, {
    required int Function() nowMilliseconds,
  }) {
    return ReloadBudget.forDuration(
      seconds > 0 ? Duration(seconds: seconds) : null,
      nowMilliseconds: nowMilliseconds,
    );
  }

  factory ReloadBudget.forDuration(
    Duration? duration, {
    required int Function() nowMilliseconds,
  }) {
    final limited = duration != null && duration > Duration.zero;
    final deadline = limited
        ? nowMilliseconds() + duration.inMilliseconds
        : 0x7fffffffffffffff;
    return ReloadBudget._(
      deadlineMilliseconds: deadline,
      limited: limited,
      nowMilliseconds: nowMilliseconds,
    );
  }

  bool expired() =>
      limited && nowMilliseconds() >= deadlineMilliseconds;

  int remainingSeconds() {
    if (!limited) return 0x7fffffffffffffff;
    final remaining = deadlineMilliseconds - nowMilliseconds();
    return remaining <= 0 ? 0 : remaining ~/ Duration.millisecondsPerSecond;
  }
}
