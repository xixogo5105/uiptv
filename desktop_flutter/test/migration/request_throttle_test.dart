import 'package:desktop_flutter/backend/request_throttle.dart';
import 'package:test/test.dart';

void main() {
  group('ChannelServiceThrottleTest', () {
    test('onSuccessReturnsBaseDelayWhenNoJitter', () {
      final throttle = StalkerRequestThrottle(
        baseDelayMilliseconds: 800,
        maxDelayMilliseconds: 8000,
        jitterMilliseconds: 0,
      );
      expect(throttle.onSuccess(), 800);
    });

    test('onFailureBacksOffAndCapsAtMaxDelay', () {
      final throttle = StalkerRequestThrottle(
        baseDelayMilliseconds: 800,
        maxDelayMilliseconds: 3000,
        jitterMilliseconds: 0,
      );
      expect(throttle.onFailure(), 1600);
      expect(throttle.onFailure(), 3000);
      expect(throttle.onFailure(), 3000);
    });

    test('onSuccessResetsBackoff', () {
      final throttle = StalkerRequestThrottle(
        baseDelayMilliseconds: 800,
        maxDelayMilliseconds: 8000,
        jitterMilliseconds: 0,
      );
      expect(throttle.onFailure(), 1600);
      expect(throttle.onFailure(), 3200);
      expect(throttle.onSuccess(), 800);
    });

    test('jitterStaysWithinBounds', () {
      const baseDelay = 800;
      const jitter = 200;
      final throttle = StalkerRequestThrottle(
        baseDelayMilliseconds: baseDelay,
        maxDelayMilliseconds: 8000,
        jitterMilliseconds: jitter,
      );
      final delay = throttle.onSuccess();
      expect(delay, greaterThanOrEqualTo(baseDelay - jitter));
      expect(delay, lessThanOrEqualTo(baseDelay + jitter));
    });
  });
}
