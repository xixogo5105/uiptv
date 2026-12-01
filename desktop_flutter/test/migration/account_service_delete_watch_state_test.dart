import 'package:desktop_flutter/backend/account_watch_state_lifecycle.dart';
import 'package:test/test.dart';

void main() {
  test(
    'AccountServiceDeleteWatchStateTest delete_removesVodWatchStateForAccount',
    () {
      const lifecycle = AccountWatchStateLifecycle();
      const accountId = 'vod-delete-watch-state';
      lifecycle.createAccount(accountId: accountId, name: accountId);
      lifecycle.saveVodWatchState(
        accountId: accountId,
        categoryId: 'movies',
        channelId: 'vod-123',
        name: 'Movie 123',
        command: 'http://vod/123.mp4',
        logo: 'http://vod/123.png',
      );
      expect(lifecycle.getVodWatchStateByAccount(accountId), isNotEmpty);

      lifecycle.deleteAccount(accountId);

      expect(lifecycle.getVodWatchStateByAccount(accountId), isEmpty);
    },
  );
}
