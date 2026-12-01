class FetchAccount {
  const FetchAccount({required this.serverPortalUrl});

  final String serverPortalUrl;
}

class FetchHttpResponse {
  const FetchHttpResponse({required this.statusCode, required this.body});

  final int statusCode;
  final String body;
}

class FetchResult {
  const FetchResult({
    required this.transportFailure,
    required this.body,
    required this.statusCode,
    required this.failureReason,
    required this.endpoint,
  });

  final bool transportFailure;
  final String body;
  final int statusCode;
  final String failureReason;
  final String endpoint;
}

typedef FetchTransport = Future<FetchHttpResponse> Function(
  Uri endpoint,
  Map<String, String> parameters,
);

/// Diagnostic and legacy response contracts for provider requests.
class FetchDiagnostics {
  const FetchDiagnostics._();

  static Future<FetchResult> fetchWithDiagnostics(
    Map<String, String> parameters,
    FetchAccount account, {
    required FetchTransport transport,
  }) async {
    final baseUrl = _resolveBaseUrl(account);
    if (baseUrl.isEmpty) {
      return const FetchResult(
        transportFailure: true,
        body: '',
        statusCode: -1,
        failureReason: 'Target host is not specified',
        endpoint: '',
      );
    }
    Uri endpoint;
    try {
      final base = Uri.parse(baseUrl);
      endpoint = parameters.isEmpty
          ? base
          : base.replace(queryParameters: parameters);
    } on FormatException catch (error) {
      return FetchResult(
        transportFailure: true,
        body: '',
        statusCode: -1,
        failureReason: error.message,
        endpoint: baseUrl,
      );
    }
    try {
      final response = await transport(endpoint, parameters);
      if (response.statusCode != 200) {
        return FetchResult(
          transportFailure: true,
          body: '',
          statusCode: response.statusCode,
          failureReason: 'Unexpected HTTP status ${response.statusCode}',
          endpoint: endpoint.toString(),
        );
      }
      if (response.body.trim().isEmpty) {
        return FetchResult(
          transportFailure: true,
          body: '',
          statusCode: 200,
          failureReason: 'Empty response body with HTTP 200',
          endpoint: endpoint.toString(),
        );
      }
      return FetchResult(
        transportFailure: false,
        body: response.body,
        statusCode: 200,
        failureReason: '',
        endpoint: endpoint.toString(),
      );
    } catch (error) {
      return FetchResult(
        transportFailure: true,
        body: '',
        statusCode: -1,
        failureReason: error.toString().replaceFirst('Exception: ', ''),
        endpoint: endpoint.toString(),
      );
    }
  }

  static Future<String> fetchLegacy(
    Map<String, String> parameters,
    FetchAccount account, {
    required FetchTransport transport,
  }) async {
    final result = await fetchWithDiagnostics(
      parameters,
      account,
      transport: transport,
    );
    return result.transportFailure ? '' : result.body;
  }

  static String _resolveBaseUrl(FetchAccount account) {
    var candidate = account.serverPortalUrl.trim();
    if (candidate.isEmpty) return '';
    if (!candidate.contains('://')) candidate = 'http://$candidate';
    try {
      final uri = Uri.parse(candidate);
      if (uri.host.trim().isEmpty) return '';
      final path = uri.path.toLowerCase();
      if (!path.endsWith('portal.php') && !path.endsWith('load.php')) {
        final normalizedPath = uri.path.endsWith('/')
            ? '${uri.path}portal.php'
            : '${uri.path}/portal.php';
        return uri.replace(path: normalizedPath).toString();
      }
      return uri.toString();
    } on FormatException {
      return '';
    }
  }
}
