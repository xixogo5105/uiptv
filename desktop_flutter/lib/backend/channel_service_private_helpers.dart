import 'dart:convert';

import 'account_media_context.dart';
import 'account_scoped_category_lookup.dart';
import 'channel_batch_pager.dart';
import 'catalogue_models.dart';
import 'request_throttle.dart';

class ChannelServicePrivateHelpers {
  const ChannelServicePrivateHelpers();

  String resolveCategoryDbId({
    required List<AccountCategoryRow> rows,
    required Account account,
    required String? categoryKey,
  }) {
    return const AccountScopedCategoryLookup()
            .resolve(
              rows: rows,
              accountId: account.dbId,
              action: account.action.name,
              categoryKey: categoryKey,
            )
            ?.databaseId ??
        '';
  }

  String preferredVodLogo(Map<String, Object?>? json) {
    if (json == null) return '';
    for (final key in const [
      'screenshot_uri',
      'stream_icon',
      'cover',
      'movie_image',
    ]) {
      final value = json[key]?.toString().trim() ?? '';
      if (value.isNotEmpty) return value;
    }
    return '';
  }

  String extractLogoFromExtraJson(String? extraJson) {
    if (extraJson == null || extraJson.trim().isEmpty) return '';
    try {
      final value = jsonDecode(extraJson);
      if (value is! Map) return '';
      return preferredVodLogo(Map<String, Object?>.from(value));
    } on FormatException {
      return '';
    } on TypeError {
      return '';
    }
  }

  String normalizeLogoUrl(Account? account, String? logo) {
    if (logo == null || logo.trim().isEmpty) return '';
    final value = trimWrappedLogo(logo);
    if (value.isEmpty) return '';
    if (RegExp(r'^[a-zA-Z][a-zA-Z0-9+.-]*://').hasMatch(value)) return value;

    final address = _portalAddress(
      account?.providerSettings['serverPortalUrl']?.toString(),
    );
    if (value.startsWith('//')) return '${address.scheme}:$value';
    if (value.startsWith('/') && address.host.isNotEmpty) {
      final port = address.port > 0 ? ':${address.port}' : '';
      return '${address.scheme}://${address.host}$port$value';
    }
    return value;
  }

  String trimWrappedLogo(String? logo) {
    var value = (logo ?? '').trim().replaceAll(r'\/', '/');
    if ((value.startsWith('"') && value.endsWith('"')) ||
        (value.startsWith("'") && value.endsWith("'"))) {
      value = value.substring(1, value.length - 1).trim();
    }
    return value;
  }

  List<CatalogueChannel> dedupeChannels(List<CatalogueChannel?>? channels) {
    if (channels == null || channels.isEmpty) return const [];
    final unique = <String, CatalogueChannel>{};
    for (final channel in channels) {
      if (channel == null) continue;
      final key = [
        channel.channelId.trim(),
        channel.command?.trim() ?? '',
        channel.name.trim().toLowerCase(),
      ].join('|');
      unique.putIfAbsent(key, () => channel);
    }
    return List.unmodifiable(unique.values);
  }

  List<CatalogueChannel> resolveAllCategoryChannels({
    required List<CatalogueChannel?> allCategoryChannels,
    required Iterable<List<CatalogueChannel?>> otherCategoryChannels,
  }) {
    final directAll = dedupeChannels(allCategoryChannels);
    if (directAll.isNotEmpty) return directAll;
    return dedupeChannels(otherCategoryChannels.expand((rows) => rows).toList());
  }

  StalkerRequestThrottle createThrottle({
    required int baseDelayMilliseconds,
    required int maxDelayMilliseconds,
    required int jitterMilliseconds,
  }) => StalkerRequestThrottle(
    baseDelayMilliseconds: baseDelayMilliseconds,
    maxDelayMilliseconds: maxDelayMilliseconds,
    jitterMilliseconds: jitterMilliseconds,
  );

  List<T> maybeFilterChannels<T>({
    required List<T> channels,
    required bool applyFilter,
    required bool? parentalLock,
    required List<T> Function(List<T>) filter,
  }) {
    if (parentalLock == false) return channels;
    return applyFilter ? filter(channels) : channels;
  }

  bool isPageFetchCancelled(bool Function()? isCancelled) =>
      isCancelled?.call() ?? false;

  bool isLogoResolutionCancelled(bool Function()? isCancelled) =>
      isCancelled?.call() ?? false;

  bool isEmptyChannelPage<T>(List<T>? channels) =>
      channels == null || channels.isEmpty;

  int resolveMaxAdditionalPages({required int? pageCount}) {
    if (pageCount == null) return 200;
    return pageCount + 1 < 2 ? 2 : pageCount + 1;
  }

  void emitProgress({
    required void Function(ChannelPageProgress progress)? onProgress,
    required int fetchedItems,
    required int totalItems,
    required int pageNumber,
    required int pageCount,
  }) {
    onProgress?.call((
      fetchedItems: fetchedItems < 0 ? 0 : fetchedItems,
      totalItems: totalItems < 0 ? 0 : totalItems,
      pageNumber: pageNumber < 1 ? 1 : pageNumber,
      pageCount: pageCount < 0 ? 0 : pageCount,
    ));
  }

  String portalOrigin(String? portalUrl) {
    final address = _portalAddress(portalUrl);
    final port = address.port > 0 ? ':${address.port}' : '';
    return '${address.scheme}://${address.host}$port';
  }

  ({String scheme, String host, int port}) _portalAddress(String? portalUrl) {
    var scheme = 'https';
    var host = '';
    var port = -1;
    final value = portalUrl?.trim() ?? '';
    if (value.isNotEmpty) {
      try {
        final uri = Uri.tryParse(value);
        if (uri != null) {
          if (uri.scheme.isNotEmpty) scheme = uri.scheme;
          host = uri.host;
          if (uri.hasPort) port = uri.port;
        }
      } on FormatException {
        // Match Java's default scheme and empty host for invalid portal URLs.
      }
    }
    return (scheme: scheme, host: host, port: port);
  }
}
