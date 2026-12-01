import 'package:desktop_flutter/backend/request_resource_limits.dart';
import 'package:test/test.dart';

void main() {
  group('HttpRequestResourceLimitsTest', () {
    test('eventStreamPermitsAreBoundedAndReleasedOnce', () {
      final permits = <DesktopRequestPermit>[];
      for (var i = 0; i < 4; i++) {
        permits.add(DesktopRequestResourceLimits.tryAcquireEventStream()!);
      }
      expect(DesktopRequestResourceLimits.tryAcquireEventStream(), isNull);

      permits.first.close();
      permits.first.close();
      final replacement = DesktopRequestResourceLimits.tryAcquireEventStream();
      expect(replacement, isNotNull);
      for (final permit in permits) {
        permit.close();
      }
      replacement!.close();
      final finalPermit = DesktopRequestResourceLimits.tryAcquireEventStream();
      expect(finalPermit, isNotNull);
      finalPermit!.close();
    });

    test('proxyStreamPermitsAreBounded', () {
      final permits = <DesktopRequestPermit>[];
      for (var i = 0; i < 12; i++) {
        permits.add(DesktopRequestResourceLimits.tryAcquireProxyStream()!);
      }
      expect(DesktopRequestResourceLimits.tryAcquireProxyStream(), isNull);
      for (final permit in permits) {
        permit.close();
      }
      final finalPermit = DesktopRequestResourceLimits.tryAcquireProxyStream();
      expect(finalPermit, isNotNull);
      finalPermit!.close();
    });
  });
}
