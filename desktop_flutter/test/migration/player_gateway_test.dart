import 'package:desktop_flutter/backend/player_gateway.dart';
import 'package:test/test.dart';

void main() {
  group('HttpPlayerGatewayServerTest', () {
    test('handle_delegatesToPlayerHandler', () {
      final exchange = Object();
      Object? delegatedExchange;
      var delegateCalls = 0;
      final gateway = DesktopPlayerGateway(
        delegate: (receivedExchange) {
          delegateCalls++;
          delegatedExchange = receivedExchange;
        },
      );

      expect(() => gateway.handle(exchange), returnsNormally);
      expect(delegateCalls, 1);
      expect(identical(delegatedExchange, exchange), isTrue);
    });
  });
}
