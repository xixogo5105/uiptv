class WatchingNowVodState {
  const WatchingNowVodState({
    required this.vodId,
    required this.vodName,
    required this.vodLogo,
    required this.command,
    required this.updatedAt,
    this.accountId = '',
    this.accountName = '',
    this.accountType = '',
    this.categoryId = '',
  });

  final String vodId;
  final String vodName;
  final String vodLogo;
  final String command;
  final int updatedAt;
  final String accountId;
  final String accountName;
  final String accountType;
  final String categoryId;
}

class WatchingNowVodProviderItem {
  const WatchingNowVodProviderItem({
    required this.vodId,
    required this.name,
    required this.logo,
    required this.plot,
    required this.releaseDate,
    required this.rating,
    required this.duration,
  });

  final String vodId;
  final String name;
  final String logo;
  final String plot;
  final String releaseDate;
  final String rating;
  final String duration;
}

class WatchingNowVodHttpResponse {
  const WatchingNowVodHttpResponse({
    required this.statusCode,
    required this.rows,
  });

  final int statusCode;
  final List<Map<String, Object?>> rows;
}

class WatchingNowVodHttpHandler {
  const WatchingNowVodHttpHandler();

  WatchingNowVodHttpResponse handle({
    required String method,
    required List<WatchingNowVodState> states,
    required List<WatchingNowVodProviderItem> providerItems,
  }) {
    if (method.toUpperCase() != 'GET') {
      return const WatchingNowVodHttpResponse(statusCode: 405, rows: []);
    }
    final sortedStates = states
        .where((state) => state.vodId.trim().isNotEmpty)
        .toList();
    sortedStates.sort((a, b) {
      final newestFirst = b.updatedAt.compareTo(a.updatedAt);
      if (newestFirst != 0) return newestFirst;
      return a.vodName.toLowerCase().compareTo(b.vodName.toLowerCase());
    });
    final providersById = {
      for (final item in providerItems) item.vodId: item,
    };
    return WatchingNowVodHttpResponse(
      statusCode: 200,
      rows: [
        for (final state in sortedStates)
          _row(state, providersById[state.vodId]),
      ],
    );
  }

  Map<String, Object?> _row(
    WatchingNowVodState state,
    WatchingNowVodProviderItem? provider,
  ) {
    final name = _firstNonBlank([state.vodName, provider?.name ?? '', state.vodId]);
    final logo = _firstNonBlank([state.vodLogo, provider?.logo ?? '']);
    return {
      'accountId': state.accountId,
      'accountName': state.accountName,
      'accountType': state.accountType,
      'categoryId': state.categoryId,
      'vodId': state.vodId,
      'vodName': name,
      'vodLogo': logo,
      'plot': provider?.plot ?? '',
      'releaseDate': provider?.releaseDate ?? '',
      'rating': provider?.rating ?? '',
      'duration': provider?.duration ?? '',
      'updatedAt': state.updatedAt,
      'playItem': {
        'dbId': '',
        'channelId': state.vodId,
        'categoryId': state.categoryId,
        'name': name,
        'number': '',
        'cmd': state.command,
        'logo': logo,
        'description': '',
        'season': '',
        'episodeNum': '',
        'releaseDate': '',
        'rating': '',
        'duration': '',
        'extraJson': '',
        'censored': 0,
        'status': 0,
        'hd': 0,
        'watched': '0',
      },
    };
  }

  String _firstNonBlank(List<String> values) {
    for (final value in values) {
      final trimmed = value.trim();
      if (trimmed.isNotEmpty) return trimmed;
    }
    return '';
  }
}
