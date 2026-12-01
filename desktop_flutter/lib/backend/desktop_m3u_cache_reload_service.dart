import 'dart:convert';
import 'dart:async';

import 'package:crypto/crypto.dart';

import 'm3u_playlist_parser.dart';
import 'desktop_cache_reload_job_manager.dart';
import 'sqlite_database.dart';

/// Production cache refresh for local and remote M3U accounts.
///
/// The source is parsed completely before the existing catalogue is touched.
/// A successful replacement writes categories and channels in one SQLite
/// transaction, so a failed download or malformed source leaves the old cache
/// available.
class DesktopM3uCacheReloadService {
  const DesktopM3uCacheReloadService({
    required this.database,
    this.parser = const M3uPlaylistParser(),
  });

  final SqliteDatabase database;
  final M3uPlaylistParser parser;

  Future<int> reload(String accountId) async {
    final id = int.tryParse(accountId.trim());
    if (id == null) throw ArgumentError('Account no longer exists');
    final rows = database.query(
      'SELECT id, accountName, type, m3u8Path, cacheEnabled '
      'FROM Account WHERE id = ? LIMIT 1',
      [id],
    );
    if (rows.isEmpty) throw ArgumentError('Account no longer exists');
    final account = rows.single;
    final type = '${account['type'] ?? ''}';
    if (type != 'M3U8_URL' && type != 'M3U8_LOCAL') {
      throw ArgumentError('Account type does not support this cache reloader');
    }
    final cacheEnabled = '${account['cacheEnabled'] ?? '1'}'.toLowerCase();
    if (cacheEnabled == '0' || cacheEnabled == 'false') return 0;

    final source = '${account['m3u8Path'] ?? ''}'.trim();
    if (source.isEmpty) throw StateError('M3U source is empty');
    final entries = await parser.parseChannels(source);
    if (entries.isEmpty) throw StateError('M3U source returned no channels');

    final all = <_M3uCacheChannel>[];
    final grouped = <String, List<_M3uCacheChannel>>{};
    final categoryIds = <String, String>{};
    for (final entry in entries) {
      final channelId = entry.id?.trim().isNotEmpty == true
          ? entry.id!.trim()
          : _stableId('${entry.title ?? ''}${entry.sourceUrl ?? ''}');
      final channel = _M3uCacheChannel(
        id: channelId,
        title: entry.title?.trim().isNotEmpty == true
            ? entry.title!.trim()
            : entry.sourceUrl ?? '',
        number: entry.metadata?['tvg-chno']?.toString(),
        command: entry.sourceUrl ?? '',
        logo: entry.logo ?? '',
        group: entry.groupTitle.trim(),
        drmType: entry.drmType,
        drmLicenseUrl: entry.drmLicenseUrl,
        clearKeysJson: entry.clearKeys == null
            ? null
            : jsonEncode(entry.clearKeys),
        inputStreamAddon: entry.inputStreamAddon,
        manifestType: entry.manifestType,
        extraJson: entry.metadata == null || entry.metadata!.isEmpty
            ? null
            : jsonEncode({'m3u': entry.metadata}),
      );
      all.add(channel);
      final group = channel.group;
      if (group.isEmpty || _isAll(group)) continue;
      final key = group.toLowerCase();
      categoryIds.putIfAbsent(
        key,
        () => entry.id?.trim().isNotEmpty == true ? entry.id!.trim() : group,
      );
      (grouped[key] ??= []).add(channel);
    }

    final nonAllGroups = grouped.entries
        .where((entry) => entry.value.isNotEmpty)
        .toList();
    // Java treats a playlist with just one group as a single All catalogue.
    final saveGrouped = nonAllGroups.length > 1;
    final categories = <_M3uCacheCategory>[
      _M3uCacheCategory(id: 'all', title: 'All', channels: all),
      if (saveGrouped)
        for (final entry in nonAllGroups)
          _M3uCacheCategory(
            id: categoryIds[entry.key] ?? entry.key,
            title: _groupTitle(entries, entry.key),
            channels: entry.value,
          ),
    ];

    database.transaction(() {
      final oldCategories = database.query(
        'SELECT id FROM Category WHERE accountId = ? AND accountType = ?',
        [accountId, 'itv'],
      );
      for (final old in oldCategories) {
        database.execute('DELETE FROM Channel WHERE categoryId = ?', [
          old['id'],
        ]);
      }
      database.execute(
        'DELETE FROM Category WHERE accountId = ? AND accountType = ?',
        [accountId, 'itv'],
      );
      for (final category in categories) {
        database.execute(
          'INSERT INTO Category (categoryId, accountId, accountType, title, alias, '
          'activeSub, censored) VALUES (?, ?, ?, ?, ?, 0, 0)',
          [category.id, accountId, 'itv', category.title, category.title],
        );
        final localCategoryId = database.lastInsertRowId.toString();
        for (final channel in category.channels) {
          database.execute(
            'INSERT INTO Channel (channelId, categoryId, name, number, cmd, logo, '
            'censored, status, hd, drmType, drmLicenseUrl, clearKeysJson, '
            'inputstreamaddon, manifestType, extraJson) '
            'VALUES (?, ?, ?, ?, ?, ?, 0, 0, 0, ?, ?, ?, ?, ?, ?)',
            [
              channel.id,
              localCategoryId,
              channel.title,
              channel.number,
              channel.command,
              channel.logo,
              channel.drmType,
              channel.drmLicenseUrl,
              channel.clearKeysJson,
              channel.inputStreamAddon,
              channel.manifestType,
              channel.extraJson,
            ],
          );
        }
      }
    });
    return all.length;
  }

  static bool _isAll(String group) => group.trim().toLowerCase() == 'all';

  static String _groupTitle(List<M3uPlaylistEntry> entries, String key) {
    for (final entry in entries) {
      final title = entry.groupTitle.trim();
      if (title.toLowerCase() == key) return title;
    }
    return key;
  }

  static String _stableId(String input) {
    final bytes = md5.convert(utf8.encode(input)).bytes.toList();
    bytes[6] = (bytes[6] & 0x0f) | 0x30;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    final hex = bytes
        .map((value) => value.toRadixString(16).padLeft(2, '0'))
        .join();
    return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-'
        '${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
  }
}

class DesktopM3uReloadCacheAdapter implements ReloadCacheService {
  const DesktopM3uReloadCacheAdapter({required this.service});

  final DesktopM3uCacheReloadService service;

  @override
  Future<void> reloadCacheWithPhases(
    ReloadAccount account,
    FutureOr<void> Function(String message) log,
  ) async {
    final count = await service.reload(account.dbId);
    await log('Found Channels $count');
  }
}

class _M3uCacheCategory {
  const _M3uCacheCategory({
    required this.id,
    required this.title,
    required this.channels,
  });

  final String id;
  final String title;
  final List<_M3uCacheChannel> channels;
}

class _M3uCacheChannel {
  const _M3uCacheChannel({
    required this.id,
    required this.title,
    required this.number,
    required this.command,
    required this.logo,
    required this.group,
    required this.drmType,
    required this.drmLicenseUrl,
    required this.clearKeysJson,
    required this.inputStreamAddon,
    required this.manifestType,
    required this.extraJson,
  });

  final String id;
  final String title;
  final String? number;
  final String command;
  final String logo;
  final String group;
  final String? drmType;
  final String? drmLicenseUrl;
  final String? clearKeysJson;
  final String? inputStreamAddon;
  final String? manifestType;
  final String? extraJson;
}
