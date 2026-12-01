import 'catalogue_models.dart';

class AccountChannelRow {
  const AccountChannelRow({required this.accountId, required this.channel});

  final String accountId;
  final CatalogueChannel channel;
}

/// Queries cached provider channels without crossing local account identity.
class AccountScopedChannelLookup {
  const AccountScopedChannelLookup();

  List<CatalogueChannel> findAllForAccount({
    required List<AccountChannelRow> rows,
    required String? accountId,
  }) {
    final account = accountId?.trim() ?? '';
    if (account.isEmpty) return const [];
    final found = <String, CatalogueChannel>{};
    for (final row in rows) {
      if (row.accountId != account) continue;
      found.putIfAbsent(row.channel.channelId, () => row.channel);
    }
    return List.unmodifiable(found.values);
  }

  List<CatalogueChannel> findByChannelIds({
    required List<AccountChannelRow> rows,
    required List<String?>? channelIds,
    required String? accountId,
  }) {
    final account = accountId?.trim() ?? '';
    if (account.isEmpty || channelIds == null || channelIds.isEmpty) {
      return const [];
    }
    final requested = channelIds
        .map((id) => id?.trim() ?? '')
        .where((id) => id.isNotEmpty)
        .toSet();
    if (requested.isEmpty) return const [];

    final found = <String, CatalogueChannel>{};
    for (final row in rows) {
      if (row.accountId != account) continue;
      final channelId = row.channel.channelId.trim();
      if (requested.contains(channelId)) {
        found.putIfAbsent(channelId, () => row.channel);
      }
    }
    return List.unmodifiable(found.values);
  }

  CatalogueChannel? findLiveByIdOrName({
    required List<AccountChannelRow> rows,
    required String? accountId,
    required String? channelId,
    required String? channelName,
  }) {
    final account = accountId?.trim() ?? '';
    if (account.isEmpty) return null;
    final requestedId = channelId?.trim() ?? '';
    if (requestedId.isNotEmpty) {
      for (final row in rows) {
        if (row.accountId == account &&
            row.channel.channelId.trim() == requestedId) {
          return row.channel;
        }
      }
    }
    final requestedName = _normalizeName(channelName);
    if (requestedName.isEmpty) return null;
    for (final row in rows) {
      if (row.accountId == account &&
          _normalizeName(row.channel.name) == requestedName) {
        return row.channel;
      }
    }
    return null;
  }

  String _normalizeName(String? value) =>
      value?.trim().replaceAll(RegExp(r'\s+'), ' ').toLowerCase() ?? '';
}
