import 'dart:convert';

import 'settings_contract.dart';

class AccountConfigHttpResponse {
  const AccountConfigHttpResponse({
    required this.statusCode,
    required this.headers,
    required this.body,
  });

  final int statusCode;
  final Map<String, String> headers;
  final String body;
}

class AccountJsonHttpHandler {
  const AccountJsonHttpHandler({required this.listAccounts});

  final List<Map<String, Object?>> Function() listAccounts;

  AccountConfigHttpResponse handle({required String method}) {
    if (method.toUpperCase() != 'GET') {
      return const AccountConfigHttpResponse(
        statusCode: 405,
        headers: {'Allow': 'GET'},
        body: '',
      );
    }
    return AccountConfigHttpResponse(
      statusCode: 200,
      headers: const {'Content-Type': 'application/json; charset=UTF-8'},
      body: jsonEncode(listAccounts()),
    );
  }
}

class ConfigJsonHttpHandler {
  const ConfigJsonHttpHandler({
    required this.readConfiguration,
    required this.saveConfiguration,
  });

  final Map<String, Object?> Function() readConfiguration;
  final void Function(Map<String, Object?> configuration) saveConfiguration;

  AccountConfigHttpResponse handle({required String method, String? body}) {
    const headers = {
      'Content-Type': 'application/json; charset=UTF-8',
      'Cache-Control': 'no-store',
    };
    if (method.toUpperCase() == 'GET') {
      final stored = readConfiguration();
      final theme = ThemePreference.fromPersisted(
        stored['themeMode']?.toString(),
      );
      final response = <String, Object?>{
        'enableThumbnails': stored['enableThumbnails'] is bool
            ? stored['enableThumbnails']
            : true,
        'webPlaybackProxyEnabled': stored['webPlaybackProxyEnabled'] is bool
            ? stored['webPlaybackProxyEnabled']
            : true,
        'epgEnabled': stored['epgEnabled'] == true,
        'wideView': stored['wideView'] == true,
        'languageLocale': stored['languageLocale']?.toString() ?? '',
        'themeMode': theme.persistedValue,
      };
      return AccountConfigHttpResponse(
        statusCode: 200,
        headers: headers,
        body: jsonEncode(response),
      );
    }

    if (method.toUpperCase() == 'POST' || method.toUpperCase() == 'PUT') {
      final request = _readObject(body);
      if (request.isNotEmpty) {
        final configuration = readConfiguration();
        if (request['wideView'] is bool) {
          configuration['wideView'] = request['wideView'];
        }
        if (request['enableThumbnails'] is bool) {
          configuration['enableThumbnails'] = request['enableThumbnails'];
        }
        saveConfiguration(configuration);
      }
    }
    return AccountConfigHttpResponse(
      statusCode: 405,
      headers: const {...headers, 'Allow': 'GET'},
      body: '',
    );
  }

  Map<String, Object?> _readObject(String? body) {
    if (body == null || body.trim().isEmpty) return const {};
    try {
      final decoded = jsonDecode(body);
      if (decoded is Map) return Map<String, Object?>.from(decoded);
    } on FormatException {
      return const {};
    } on TypeError {
      return const {};
    }
    return const {};
  }
}

