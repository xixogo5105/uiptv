import 'watch_state_repositories.dart';

class AccountWatchStateLifecycle {
  const AccountWatchStateLifecycle();

  static final Map<String, String> _accounts = {};

  void createAccount({required String accountId, required String name}) {
    final id = accountId.trim();
    if (id.isEmpty) return;
    _accounts[id] = name;
  }

  void saveVodWatchState({
    required String accountId,
    required String categoryId,
    required String channelId,
    required String name,
    required String command,
    String? logo,
  }) {
    final id = accountId.trim();
    if (!_accounts.containsKey(id)) return;
    VodWatchStateService().save(
      id,
      categoryId,
      WatchedVod(
        vodId: channelId,
        name: name,
        command: command,
        logo: logo,
      ),
    );
  }

  List<Object> getVodWatchStateByAccount(String accountId) =>
      VodWatchStateService().getByAccount(accountId).cast<Object>();

  void deleteAccount(String accountId) {
    final id = accountId.trim();
    _accounts.remove(id);
    VodWatchStateService().removeAccount(id);
  }
}
