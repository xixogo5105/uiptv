import 'dart:convert';

import 'package:desktop_flutter/api/uiptv_api_client.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:test/test.dart';

void main() {
  const currentVersion = '0.1.10';

  UiptvApiClient clientWithRelease(Map<String, String> release) {
    final client = MockClient((request) async {
      expect(
        request.url,
        Uri.https('api.github.com', '/repos/xixogo5105/uiptv/releases/latest'),
      );
      return http.Response(jsonEncode(release), 200);
    });
    addTearDown(client.close);
    return UiptvApiClient(
      baseUrl: 'http://127.0.0.1',
      bearerToken: '',
      httpClient: client,
    );
  }

  test('parseUpdateInfo_readsGithubReleasePayload', () async {
    final client = clientWithRelease({
      'tag_name': 'v0.1.11',
      'html_url': 'https://github.com/xixogo5105/uiptv/releases/tag/v0.1.11',
      'body': 'Release notes from GitHub.',
    });

    final info = await client.checkForUpdates(currentVersion: currentVersion);

    expect(info.version, '0.1.11');
    expect(
      info.url,
      'https://github.com/xixogo5105/uiptv/releases/tag/v0.1.11',
    );
    expect(info.description, 'Release notes from GitHub.');
  });

  test('normalizeVersionValue_stripsLeadingV', () async {
    for (final tag in ['v0.1.10', 'V0.1.10']) {
      final client = clientWithRelease({'tag_name': tag});

      final info = await client.checkForUpdates(currentVersion: currentVersion);

      expect(info.version, '0.1.10', reason: tag);
    }
  });

  test('isUpdateAvailable_comparesSemanticVersionParts', () {
    expect(UiptvApiClient.isUpdateAvailable(currentVersion, '0.1.11'), isTrue);
    expect(
      UiptvApiClient.isUpdateAvailable(currentVersion, currentVersion),
      isFalse,
    );
    expect(UiptvApiClient.isUpdateAvailable(currentVersion, '0.1.9'), isFalse);
  });

  test('isUpdateAvailable_detectsMajorReleaseUpgrade', () {
    expect(UiptvApiClient.isUpdateAvailable('0.1.10', '1.0.0'), isTrue);
    expect(UiptvApiClient.isUpdateAvailable('1.0.0', '0.1.10'), isFalse);
  });

  test('isUpdateAvailable_handlesDoubleDigitPatchAndMinorSegments', () {
    expect(UiptvApiClient.isUpdateAvailable('0.1.9', '0.1.10'), isTrue);
    expect(UiptvApiClient.isUpdateAvailable('0.9.11', '0.10.0'), isTrue);
    expect(UiptvApiClient.isUpdateAvailable('0.10.0', '0.9.11'), isFalse);
  });
}
