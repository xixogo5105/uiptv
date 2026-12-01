import 'dart:math';

/// Calculates the next delay between Stalker page requests.
///
/// Successful requests use the base delay and reset the failure counter.
/// Failed requests exponentially back off, capped at the configured maximum.
/// Both paths add inclusive, symmetric jitter and never return a negative delay.
class StalkerRequestThrottle {
  StalkerRequestThrottle({
    required int baseDelayMilliseconds,
    required int maxDelayMilliseconds,
    required int jitterMilliseconds,
  }) : _baseDelayMilliseconds = max(0, baseDelayMilliseconds),
       _maxDelayMilliseconds = max(
         max(0, baseDelayMilliseconds),
         maxDelayMilliseconds,
       ),
       _jitterMilliseconds = max(0, jitterMilliseconds);

  final int _baseDelayMilliseconds;
  final int _maxDelayMilliseconds;
  final int _jitterMilliseconds;
  final Random _random = Random();
  int _failures = 0;

  int onSuccess() {
    _failures = 0;
    return _schedule(_baseDelayMilliseconds);
  }

  int onFailure() {
    if (_failures < 6) _failures++;
    final multiplier = 1 << _failures;
    final backoff = _baseDelayMilliseconds > _maxDelayMilliseconds ~/ multiplier
        ? _maxDelayMilliseconds
        : _baseDelayMilliseconds * multiplier;
    return _schedule(min(backoff, _maxDelayMilliseconds));
  }

  int _schedule(int baseDelay) {
    if (_jitterMilliseconds == 0) return baseDelay;
    final spread = _jitterMilliseconds.toDouble();
    final jitter =
        (_random.nextDouble() * (2 * spread + 1)).floor() - _jitterMilliseconds;
    return max(0, baseDelay + jitter);
  }
}
