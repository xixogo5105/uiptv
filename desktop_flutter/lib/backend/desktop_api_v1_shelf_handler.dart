import 'package:shelf/shelf.dart';

import 'desktop_api_account_shelf_handler.dart';
import 'desktop_api_settings_shelf_handler.dart';
import 'sqlite_desktop_api_account_store.dart';
import 'sqlite_desktop_api_settings_store.dart';

/// Composes the SQLite-backed Desktop API operations with the remaining API
/// gateway, keeping the currently implemented routes on persistent services.
class DesktopApiV1ShelfHandler {
  DesktopApiV1ShelfHandler({
    required SqliteDesktopApiAccountStore accounts,
    required SqliteDesktopApiSettingsStore settings,
    required Handler fallback,
  }) : _fallback = fallback,
       _accounts = DesktopApiAccountShelfHandler(
         accounts: accounts,
         fallback: fallback,
       ),
       _settings = DesktopApiSettingsShelfHandler(settings: settings);

  final Handler _fallback;
  final DesktopApiAccountShelfHandler _accounts;
  final DesktopApiSettingsShelfHandler _settings;

  Future<Response> call(Request request) {
    final path = request.requestedUri.path;
    if (path == '/api/v1/settings') return _settings.call(request);
    if (path == '/api/v1/accounts' || path.startsWith('/api/v1/accounts/')) {
      return _accounts.call(request);
    }
    return Future.sync(() => _fallback(request));
  }
}
