typedef DesktopPlayerHandler = void Function(Object exchange);

/// Delegates the canonical player endpoint to the player JSON handler.
class DesktopPlayerGateway {
  const DesktopPlayerGateway({required this.delegate});

  final DesktopPlayerHandler delegate;

  void handle(Object exchange) => delegate(exchange);
}
