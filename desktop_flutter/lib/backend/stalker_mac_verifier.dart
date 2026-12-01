import 'account_media_context.dart';

typedef StalkerHandshake = void Function(Account account);
typedef StalkerCategoryFetch =
    List<Object?> Function(Map<String, String> parameters, Account account);

/// Verifies a candidate Stalker MAC without leaking it into the saved account.
class StalkerMacVerifier {
  const StalkerMacVerifier({
    required this.connect,
    required this.fetchCategories,
  });

  final StalkerHandshake connect;
  final StalkerCategoryFetch fetchCategories;

  bool verify(Account? account, String macAddress) {
    if (account == null ||
        account.providerSettings['type'] != 'STALKER_PORTAL') {
      return false;
    }
    final originalMac = account.providerSettings['macAddress'] as String?;
    final verificationAccount = AccountCopy.forMac(account, macAddress);
    try {
      connect(verificationAccount);
      if (verificationAccount.isNotConnected) return false;

      account.providerSettings['macAddress'] = macAddress;
      account.token = verificationAccount.token;
      if (account.portalUrl.trim().isEmpty) {
        account.portalUrl = verificationAccount.portalUrl;
      }
      final action = account.action == AccountAction.itv
          ? 'get_genres'
          : 'get_categories';
      final categories = fetchCategories(
        {
          'type': account.action.name,
          'action': action,
        },
        account,
      );
      return categories.isNotEmpty;
    } catch (_) {
      return false;
    } finally {
      account.providerSettings['macAddress'] = originalMac;
    }
  }
}
