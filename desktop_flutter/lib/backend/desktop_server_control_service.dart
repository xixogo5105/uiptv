import 'server_addressing.dart';

/// In-process server lifecycle used by Flutter and adapted to the legacy API.
class DesktopServerControlService {
  const DesktopServerControlService({
    required this.addressing,
    required this.isRunning,
    required this.start,
    required this.stop,
  });

  final ServerAddressing addressing;
  final bool Function() isRunning;
  final Future<void> Function() start;
  final Future<void> Function() stop;

  Map<String, Object?> status() => {
    'running': isRunning(),
    'httpUrl': addressing.loopbackUrl,
    'httpsUrl': addressing.httpsEnabled ? addressing.secureLoopbackUrl : '',
  };
}
