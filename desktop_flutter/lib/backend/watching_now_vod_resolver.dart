class WatchingNowVodResolverState {
  const WatchingNowVodResolverState({
    required this.categoryId,
    required this.vodId,
    required this.vodName,
    required this.vodLogo,
    required this.command,
    required this.updatedAt,
  });

  final String categoryId;
  final String vodId;
  final String vodName;
  final String vodLogo;
  final String command;
  final int updatedAt;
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

class WatchingNowVodMetadata {
  const WatchingNowVodMetadata({
    required this.logo,
    required this.plot,
    required this.releaseDate,
    required this.rating,
    required this.duration,
  });

  final String logo;
  final String plot;
  final String releaseDate;
  final String rating;
  final String duration;
}

class WatchingNowVodResolvedRow {
  const WatchingNowVodResolvedRow({
    required this.displayTitle,
    required this.metadata,
    required this.playbackChannelName,
  });

  final String displayTitle;
  final WatchingNowVodMetadata metadata;
  final String playbackChannelName;
}

class WatchingNowVodResolver {
  const WatchingNowVodResolver();

  List<WatchingNowVodResolvedRow> resolveForAccount({
    required List<WatchingNowVodResolverState> states,
    required List<WatchingNowVodProviderItem> providerItems,
  }) {
    final rows = <WatchingNowVodResolvedRow>[];
    for (final state in states) {
      final vodId = state.vodId.trim();
      if (vodId.isEmpty) continue;

      WatchingNowVodProviderItem? provider;
      for (final item in providerItems) {
        if (item.vodId == state.vodId) {
          provider = item;
          break;
        }
      }

      final title = _firstNonBlank([
        state.vodName,
        provider?.name ?? '',
        state.vodId,
      ]);
      final metadata = WatchingNowVodMetadata(
        logo: _firstNonBlank([state.vodLogo, provider?.logo ?? '']),
        plot: _firstNonBlank([provider?.plot ?? '']),
        releaseDate: _firstNonBlank([provider?.releaseDate ?? '']),
        rating: _firstNonBlank([provider?.rating ?? '']),
        duration: _firstNonBlank([provider?.duration ?? '']),
      );
      rows.add(
        WatchingNowVodResolvedRow(
          displayTitle: title,
          metadata: metadata,
          playbackChannelName: title,
        ),
      );
    }
    return rows;
  }

  String _firstNonBlank(List<String> values) {
    for (final value in values) {
      final trimmed = value.trim();
      if (trimmed.isNotEmpty) return trimmed;
    }
    return '';
  }
}
