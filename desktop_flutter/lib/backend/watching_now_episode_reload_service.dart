import 'account_media_context.dart';
import 'playback_selection_store.dart';

typedef WatchingNowAccountLookup = Account? Function(String accountDbId);
typedef WatchingNowEpisodeReload = void Function(
  Account account,
  String providerCategoryId,
  String providerSeriesId,
);

class WatchingNowEpisodeReloadService {
  const WatchingNowEpisodeReloadService({
    this.playbackStore = const DesktopWatchingNowPlaybackStore(),
  });

  final DesktopWatchingNowPlaybackStore playbackStore;

  bool reload({
    required String playbackId,
    required WatchingNowAccountLookup findAccountByDbId,
    required WatchingNowEpisodeReload reloadEpisodesFromProvider,
  }) {
    final selection = playbackStore.resolve(playbackId);
    if (selection == null ||
        selection.mode != 'series' ||
        selection.accountId.trim().isEmpty ||
        selection.categoryId.trim().isEmpty ||
        selection.seriesId.trim().isEmpty) {
      return false;
    }

    final account = findAccountByDbId(selection.accountId);
    if (account == null || account.dbId != selection.accountId) return false;

    final seriesAccount = AccountCopy.forReloadPhase(
      account,
      AccountAction.series,
    );
    reloadEpisodesFromProvider(
      seriesAccount,
      selection.categoryId,
      selection.seriesId,
    );
    return true;
  }
}
