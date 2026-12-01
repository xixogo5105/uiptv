import 'dart:convert';

import 'epg_guide.dart';

typedef EpgProgramme = ({
  String title,
  String description,
  int start,
  int stop,
});

class EpgTimeParser {
  const EpgTimeParser();

  int providerTime(String? value, String sourceTimezone) =>
      _providerTime(value, sourceTimezone);

  DateTime? xmltvTime(String value) {
    final parts = value.trim().split(RegExp(r'\s+'));
    if (parts.isEmpty || parts.first.length < 12) return null;
    var digits = parts.first;
    if (digits.length == 12) digits = '${digits}00';
    if (digits.length != 14 || !RegExp(r'^\d{14}$').hasMatch(digits)) {
      return null;
    }
    try {
      final year = int.parse(digits.substring(0, 4));
      final month = int.parse(digits.substring(4, 6));
      final day = int.parse(digits.substring(6, 8));
      final hour = int.parse(digits.substring(8, 10));
      final minute = int.parse(digits.substring(10, 12));
      final second = int.parse(digits.substring(12, 14));
      final local = DateTime.utc(year, month, day, hour, minute, second);
      if (local.year != year ||
          local.month != month ||
          local.day != day ||
          local.hour != hour ||
          local.minute != minute ||
          local.second != second) {
        return null;
      }

      var offsetMinutes = 0;
      if (parts.length > 1) {
        final zone = parts[1].toUpperCase();
        if (zone == 'BST') {
          offsetMinutes = 60;
        } else if (zone != 'UTC' && zone != 'GMT') {
          final match = RegExp(r'^([+-])(\d{2}):?(\d{2})$').firstMatch(zone);
          if (match == null) return null;
          final hours = int.parse(match.group(2)!);
          final minutes = int.parse(match.group(3)!);
          if (hours > 23 || minutes > 59) return null;
          offsetMinutes =
              (hours * 60 + minutes) * (match.group(1) == '+' ? 1 : -1);
        }
      }
      return local.subtract(Duration(minutes: offsetMinutes));
    } on FormatException {
      return null;
    }
  }

  List<EpgProgramme> parseProviderProgrammes(
    String? payload, {
    required bool encoded,
    required String sourceTimezone,
    required String channelId,
    required int nowMilliseconds,
  }) {
    if (payload == null || payload.trim().isEmpty || payload.length > 10 * 1024 * 1024) {
      return const [];
    }

    Object? data;
    try {
      data = jsonDecode(payload);
    } on FormatException {
      return const [];
    }

    var timezone = _knownTimezone(sourceTimezone) ? sourceTimezone : 'UTC';
    for (var depth = 0; depth < 5 && data is Map; depth++) {
      timezone = _timezoneFrom(data, timezone);
      if (data.containsKey('js')) {
        data = data['js'];
      } else if (data.containsKey('epg_listings')) {
        data = data['epg_listings'];
      } else if (data.containsKey('data')) {
        data = data['data'];
      } else if (data.containsKey(channelId)) {
        data = data[channelId];
      } else {
        return const [];
      }
    }
    if (data is! List) return const [];

    final programmes = <EpgProgramme>[];
    for (final entry in data.take(2000)) {
      if (entry is! Map) continue;
      final associated = _first(entry, const ['ch_id', 'channel_id', 'stream_id']);
      if (associated.isNotEmpty && associated != channelId) continue;
      final entryTimezone = _timezoneFrom(entry, timezone);
      final start = _programmeTime(entry, entryTimezone, const [
        'start_timestamp',
        'start',
        'time',
        'start_time',
        'start_datetime',
      ]);
      var stop = _programmeTime(entry, entryTimezone, const [
        'stop_timestamp',
        'end_timestamp',
        'end',
        'stop',
        'end_time',
        'time_to',
        'stop_datetime',
      ]);
      if (stop == 0 && start > 0) {
        final duration = _integer(entry['duration']);
        if (duration > 0 && duration < 86400) stop = start + duration * 1000;
      }
      final title = _decodedText(_first(entry, const ['title', 'name']), encoded);
      if (start <= nowMilliseconds - 86400000 ||
          start >= nowMilliseconds + 7 * 86400000 ||
          stop <= start ||
          title.trim().isEmpty) {
        continue;
      }
      final description = _decodedText(
        _first(entry, const ['description', 'descr', 'desc']),
        encoded,
      );
      programmes.add((
        title: _truncate(title, 512),
        description: _truncate(description, 2048),
        start: start,
        stop: stop,
      ));
    }
    programmes.sort((a, b) => a.start.compareTo(b.start));
    return const EpgSchedules().normalize(programmes);
  }

  int _providerTime(String? input, String sourceTimezone) {
    final value = input?.trim() ?? '';
    if (value.isEmpty) return 0;
    final numeric = int.tryParse(value);
    if (numeric != null) return numeric.abs() < 100000000000 ? numeric * 1000 : numeric;

    final explicitZone = RegExp(r'(?:Z|[+-]\d{2}:?\d{2})$', caseSensitive: false)
        .hasMatch(value);
    if (explicitZone) {
      final parsed = DateTime.tryParse(value.replaceFirst(' ', 'T'));
      return parsed?.toUtc().millisecondsSinceEpoch ?? 0;
    }

    final match = RegExp(
      r'^(\d{4})-(\d{2})-(\d{2})[T ](\d{2}):(\d{2})(?::(\d{2})(?:\.(\d+))?)?$',
    ).firstMatch(value);
    if (match == null) return 0;
    final year = int.parse(match.group(1)!);
    final month = int.parse(match.group(2)!);
    final day = int.parse(match.group(3)!);
    final hour = int.parse(match.group(4)!);
    final minute = int.parse(match.group(5)!);
    final second = int.parse(match.group(6) ?? '0');
    final fraction = (match.group(7) ?? '').padRight(3, '0');
    final millisecond = fraction.isEmpty ? 0 : int.parse(fraction.substring(0, 3));
    final wallTime = DateTime.utc(year, month, day, hour, minute, second, millisecond);
    if (wallTime.year != year || wallTime.month != month || wallTime.day != day ||
        wallTime.hour != hour || wallTime.minute != minute || wallTime.second != second) {
      return 0;
    }
    final timezone = _knownTimezone(sourceTimezone) ? sourceTimezone : 'UTC';
    return wallTime.millisecondsSinceEpoch -
        _offsetMinutes(wallTime, timezone) * 60000;
  }

  int _programmeTime(Map entry, String timezone, List<String> fields) {
    for (final field in fields) {
      final value = _providerTime(_string(entry[field]), timezone);
      if (value > 0) return value;
    }
    return 0;
  }

  String _timezoneFrom(Map data, String fallback) {
    var candidate = data['timezone']?.toString() ?? '';
    final serverInfo = data['server_info'];
    if (serverInfo is Map && serverInfo['timezone']?.toString().trim().isNotEmpty == true) {
      candidate = serverInfo['timezone'].toString();
    }
    return _knownTimezone(candidate) ? candidate : fallback;
  }

  bool _knownTimezone(String timezone) {
    final value = timezone.trim();
    if (value.isEmpty || !const {
      'UTC', 'GMT', 'Z', 'Etc/UTC', 'Etc/GMT', 'Europe/London',
      'Europe/Dublin', 'Europe/Lisbon', 'Europe/Paris', 'Europe/Berlin',
      'Europe/Rome', 'Europe/Madrid', 'Europe/Amsterdam', 'Europe/Brussels',
      'Europe/Zurich', 'Europe/Vienna', 'Europe/Prague', 'Europe/Warsaw',
      'Europe/Athens', 'Europe/Helsinki', 'Europe/Istanbul',
      'Asia/Kolkata', 'Asia/Calcutta', 'Asia/Tokyo', 'Asia/Seoul',
      'Asia/Shanghai', 'Asia/Hong_Kong', 'Asia/Singapore', 'Asia/Dubai',
      'Asia/Karachi', 'Asia/Dhaka', 'Asia/Jerusalem',
      'America/New_York', 'America/Chicago', 'America/Denver',
      'America/Los_Angeles', 'America/Phoenix', 'America/Toronto',
      'America/Vancouver', 'Australia/Sydney', 'Australia/Perth',
      'Pacific/Auckland',
    }.contains(value)) {
      return false;
    }
    return true;
  }

  int _offsetMinutes(DateTime local, String timezone) {
    final zone = timezone.trim();
    if (zone == 'UTC' || zone == 'GMT' || zone == 'Z' ||
        zone == 'Etc/UTC' || zone == 'Etc/GMT') {
      return 0;
    }
    if (zone == 'Asia/Kolkata' || zone == 'Asia/Calcutta') return 330;
    if (zone == 'Asia/Tokyo' || zone == 'Asia/Seoul') return 540;
    if (zone == 'Asia/Shanghai' || zone == 'Asia/Hong_Kong' ||
        zone == 'Asia/Singapore') {
      return 480;
    }
    if (zone == 'Asia/Dubai') return 240;
    if (zone == 'Asia/Karachi') return 300;
    if (zone == 'Asia/Dhaka') return 360;
    if (zone == 'Asia/Jerusalem') return _europeanDst(local) ? 180 : 120;
    if (zone == 'America/Phoenix') return -420;
    if (zone.startsWith('America/')) {
      final standard = switch (zone) {
        'America/New_York' || 'America/Toronto' => -300,
        'America/Chicago' => -360,
        'America/Denver' => -420,
        'America/Los_Angeles' || 'America/Vancouver' => -480,
        _ => 0,
      };
      return standard == 0 ? 0 : standard + (_americanDst(local) ? 60 : 0);
    }
    if (zone == 'Australia/Perth') return 480;
    if (zone == 'Australia/Sydney') return _australianDst(local) ? 660 : 600;
    if (zone == 'Pacific/Auckland') return _australianDst(local) ? 780 : 720;
    if (zone.startsWith('Europe/')) {
      final standard = switch (zone) {
        'Europe/Paris' || 'Europe/Berlin' || 'Europe/Rome' ||
        'Europe/Madrid' || 'Europe/Amsterdam' || 'Europe/Brussels' ||
        'Europe/Zurich' || 'Europe/Vienna' || 'Europe/Prague' ||
        'Europe/Warsaw' => 60,
        'Europe/Athens' || 'Europe/Helsinki' || 'Europe/Istanbul' => 120,
        _ => 0,
      };
      return standard + (_europeanDst(local) ? 60 : 0);
    }
    return 0;
  }

  bool _europeanDst(DateTime local) {
    final start = _lastSunday(local.year, 3);
    final end = _lastSunday(local.year, 10);
    final afterStart = local.month > 3 ||
        (local.month == 3 &&
            (local.day > start || (local.day == start && local.hour >= 2)));
    final beforeEnd = local.month < 10 ||
        (local.month == 10 &&
            (local.day < end || (local.day == end && local.hour < 2)));
    return afterStart && beforeEnd;
  }

  bool _americanDst(DateTime local) {
    final start = _nthSunday(local.year, 3, 2);
    final end = _nthSunday(local.year, 11, 1);
    final afterStart = local.month > 3 ||
        (local.month == 3 &&
            (local.day > start || (local.day == start && local.hour >= 2)));
    final beforeEnd = local.month < 11 ||
        (local.month == 11 &&
            (local.day < end || (local.day == end && local.hour < 2)));
    return afterStart && beforeEnd;
  }

  bool _australianDst(DateTime local) {
    final start = _nthSunday(local.year, 10, 1);
    final end = _nthSunday(local.year, 4, 1);
    if (local.month > 10 || local.month < 4) return true;
    if (local.month > 4 && local.month < 10) return false;
    if (local.month == 10) return local.day > start || (local.day == start && local.hour >= 2);
    return local.day < end || (local.day == end && local.hour < 3);
  }

  int _lastSunday(int year, int month) {
    final last = DateTime.utc(year, month + 1, 0);
    return last.day - last.weekday % 7;
  }

  int _nthSunday(int year, int month, int n) {
    final first = DateTime.utc(year, month, 1);
    final firstSunday = 1 + (7 - first.weekday) % 7;
    return firstSunday + 7 * (n - 1);
  }

  int _integer(Object? value) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    return int.tryParse(value?.toString() ?? '') ?? 0;
  }

  String _string(Object? value) => value == null ? '' : value.toString();

  String _first(Map data, List<String> fields) {
    for (final field in fields) {
      final value = _string(data[field]);
      if (value.trim().isNotEmpty) return value;
    }
    return '';
  }

  String _decodedText(String value, bool encoded) {
    if (!encoded || value.trim().isEmpty) return value;
    try {
      return utf8.decode(base64.decode(value));
    } on FormatException {
      return value;
    }
  }

  String _truncate(String value, int maximum) =>
      value.length <= maximum ? value : value.substring(0, maximum);
}
