import 'dart:convert';

typedef DesktopEpgConfiguration = ({
  bool enabled,
  String globalSource,
  String legacyMappingsJson,
});

typedef DesktopEpgHttpResponse = ({
  int statusCode,
  Map<String, String> headers,
  String body,
});

/// Web-safe configuration projection for the desktop EPG preference.
class DesktopEpgSettingsHttpHandler {
  const DesktopEpgSettingsHttpHandler({
    required this.readConfiguration,
    required this.writeEnabled,
  });

  final DesktopEpgConfiguration Function() readConfiguration;
  final void Function(bool enabled) writeEnabled;

  DesktopEpgHttpResponse handle({
    required String method,
    required String path,
    String body = '',
  }) {
    if (path.split('?').first != '/config') {
      return (
        statusCode: 404,
        headers: const {
          'Content-Type': 'application/json; charset=utf-8',
          'Cache-Control': 'no-store',
        },
        body: jsonEncode({'message': 'Not found'}),
      );
    }
    final configuration = readConfiguration();
    return (
      statusCode: 200,
      headers: const {
        'Content-Type': 'application/json; charset=utf-8',
        'Cache-Control': 'no-store',
      },
      body: jsonEncode({'epgEnabled': configuration.enabled}),
    );
  }
}

