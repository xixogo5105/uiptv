import 'dart:async';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import 'desktop_pill_bar.dart';
import 'desktop_card_keyboard_navigation.dart';

import '../api/uiptv_api_client.dart';
import '../widgets/desktop_context_menu_region.dart';
import '../widgets/desktop_window_dialog.dart';

class DesktopWatchingNowScreen extends StatefulWidget {
  const DesktopWatchingNowScreen({
    super.key,
    required this.entries,
    required this.translations,
    required this.onPlay,
    required this.onPlayEpisode,
    required this.onRemove,
    required this.loadEpisodes,
    required this.loadDetails,
    required this.onLoadMore,
    required this.loadingMore,
    required this.hasMore,
    this.reloadEpisodes,
    this.onSearch,
    this.initialSearch = '',
    this.loadingSearch = false,
    this.searchError,
    this.playerOptions = const [],
    this.onPlayWithPlayer,
    this.onBingeWatch,
    this.onUpdateWatchingNow,
    this.catalogueSeries,
    this.catalogueCategoryTitle,
    this.onCatalogueBack,
    this.onCatalogueClose,
    this.initialSelectedEntry,
    this.onSelectedEntryChanged,
    this.onPlayEpisodeQueue,
    this.activeEpisodePlaybackId,
  });

  final List<UiptvWatchingNowEntry> entries;
  final Map<String, String> translations;
  final ValueChanged<UiptvWatchingNowEntry> onPlay;
  final ValueChanged<UiptvWatchingNowEpisode> onPlayEpisode;
  final Future<void> Function(UiptvWatchingNowEntry) onRemove;
  final Future<List<UiptvWatchingNowEpisode>> Function(
    UiptvWatchingNowEntry,
    void Function(List<UiptvWatchingNowEpisode>),
  )
  loadEpisodes;
  final Future<List<UiptvWatchingNowEpisode>> Function(
    UiptvWatchingNowEntry,
    void Function(List<UiptvWatchingNowEpisode>),
  )?
  reloadEpisodes;
  final Future<Map<String, dynamic>> Function(UiptvWatchingNowEntry)
  loadDetails;
  final ValueChanged<String>? onSearch;
  final String initialSearch;
  final bool loadingSearch;
  final Object? searchError;
  final VoidCallback onLoadMore;
  final bool loadingMore;
  final bool hasMore;
  final List<({String label, String path})> playerOptions;
  final void Function(String id, String mode, String playerPath)?
  onPlayWithPlayer;
  final Future<void> Function(String id, String season, String playerPath)?
  onBingeWatch;
  final Future<void> Function(String playbackId, bool save)?
  onUpdateWatchingNow;
  final UiptvWatchingNowEntry? catalogueSeries;
  final String? catalogueCategoryTitle;
  final VoidCallback? onCatalogueBack;
  final VoidCallback? onCatalogueClose;
  final UiptvWatchingNowEntry? initialSelectedEntry;
  final ValueChanged<UiptvWatchingNowEntry?>? onSelectedEntryChanged;
  final void Function(List<UiptvWatchingNowEpisode> episodes, int index)?
  onPlayEpisodeQueue;
  final String? activeEpisodePlaybackId;

  @override
  State<DesktopWatchingNowScreen> createState() =>
      _DesktopWatchingNowScreenState();
}

class _DesktopWatchingNowScreenState extends State<DesktopWatchingNowScreen> {
  final TextEditingController _searchController = TextEditingController();
  final ScrollController _entryScrollController = ScrollController();
  final ScrollController _episodeScrollController = ScrollController();
  final Map<String, GlobalKey> _episodeCardKeys = {};
  String _mode = 'series';
  Timer? _searchDebounce;
  String _appliedSearch = '';
  String? _highlightedEntryId;
  int _highlightedEpisodeIndex = 0;
  UiptvWatchingNowEntry? _selectedEntry;
  List<UiptvWatchingNowEpisode> _loadedEpisodes = const [];
  int _episodeLoadGeneration = 0;
  bool _episodesLoading = false;
  String? _episodesError;
  Future<Map<String, dynamic>>? _details;
  String? _selectedSeason;

  @override
  void initState() {
    super.initState();
    _appliedSearch = widget.initialSearch;
    _searchController.text = _appliedSearch;
    final series = widget.catalogueSeries;
    if (series != null) {
      _openSeries(series);
    } else if (widget.initialSelectedEntry case final selected?) {
      _openSeries(selected, notifyParent: false);
    }
  }

  @override
  void didUpdateWidget(covariant DesktopWatchingNowScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.activeEpisodePlaybackId != oldWidget.activeEpisodePlaybackId &&
        widget.activeEpisodePlaybackId != null) {
      _highlightedEntryId = widget.activeEpisodePlaybackId;
    }
    if (widget.catalogueSeries == null &&
        widget.initialSelectedEntry?.playbackId != _selectedEntry?.playbackId &&
        widget.initialSelectedEntry?.playbackId !=
            oldWidget.initialSelectedEntry?.playbackId) {
      final selected = widget.initialSelectedEntry;
      if (selected == null) {
        setState(() {
          _selectedEntry = null;
          _loadedEpisodes = const [];
          _details = null;
        });
      } else {
        _openSeries(selected, notifyParent: false);
      }
    }
    if (widget.activeEpisodePlaybackId != oldWidget.activeEpisodePlaybackId &&
        widget.activeEpisodePlaybackId != null &&
        _selectedEntry != null) {
      _selectActiveEpisode(widget.activeEpisodePlaybackId!);
    }
  }

  void _selectActiveEpisode(String playbackId) {
    final matchIndex = _loadedEpisodes.indexWhere(
      (episode) => episode.playbackId == playbackId,
    );
    if (matchIndex < 0) return;
    final episode = _loadedEpisodes[matchIndex];
    final season = episode.season.isEmpty ? '1' : episode.season;
    final seasonEpisodes = _loadedEpisodes
        .where((item) => (item.season.isEmpty ? '1' : item.season) == season)
        .toList(growable: false);
    final seasonIndex = seasonEpisodes.indexWhere(
      (item) => item.playbackId == playbackId,
    );
    setState(() {
      _selectedSeason = season;
      _highlightedEpisodeIndex = seasonIndex < 0 ? 0 : seasonIndex;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final cardContext = _episodeCardKeys[playbackId]?.currentContext;
      if (cardContext != null) {
        Scrollable.ensureVisible(
          cardContext,
          alignment: 0.2,
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOut,
        );
      }
    });
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _searchController.dispose();
    _entryScrollController.dispose();
    _episodeScrollController.dispose();
    super.dispose();
  }

  String _text(String key, String fallback) =>
      widget.translations[key] ?? fallback;

  void _openSeries(UiptvWatchingNowEntry entry, {bool notifyParent = true}) {
    final details = widget.loadDetails(entry);
    setState(() {
      _selectedEntry = entry;
      _loadedEpisodes = const [];
      _episodesLoading = true;
      _episodesError = null;
      unawaited(_loadEpisodes(entry));
      _details = details;
      _selectedSeason = null;
      _highlightedEpisodeIndex = 0;
    });
    if (notifyParent) widget.onSelectedEntryChanged?.call(entry);
  }

  void _playEpisodeAt(List<UiptvWatchingNowEpisode> episodes, int index) {
    if (widget.onPlayEpisodeQueue case final playQueue?) {
      playQueue(episodes, index);
    } else {
      widget.onPlayEpisode(episodes[index]);
    }
  }

  Future<void> _loadEpisodes(
    UiptvWatchingNowEntry entry, {
    bool reload = false,
  }) async {
    final generation = ++_episodeLoadGeneration;
    bool isCurrent() =>
        mounted &&
        generation == _episodeLoadGeneration &&
        _selectedEntry?.playbackId == entry.playbackId;
    try {
      final loader = reload
          ? widget.reloadEpisodes ?? widget.loadEpisodes
          : widget.loadEpisodes;
      final result = await loader(entry, (batch) {
        if (!isCurrent()) return;
        setState(() => _loadedEpisodes = [..._loadedEpisodes, ...batch]);
      });
      if (isCurrent()) {
        final details = await _details;
        final hydrated = _hydrateEpisodes(result, details);
        if (isCurrent()) {
          setState(() => _loadedEpisodes = hydrated);
          final active = widget.activeEpisodePlaybackId;
          if (active != null) _selectActiveEpisode(active);
        }
      }
    } catch (error) {
      if (isCurrent()) setState(() => _episodesError = error.toString());
    } finally {
      if (isCurrent()) setState(() => _episodesLoading = false);
    }
  }

  List<UiptvWatchingNowEpisode> _hydrateEpisodes(
    List<UiptvWatchingNowEpisode> episodes,
    Map<String, dynamic>? details,
  ) {
    final metadata = (details?['episodesMeta'] as List<dynamic>? ?? const [])
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .toList(growable: false);
    if (metadata.isEmpty) return episodes;
    String digits(String value) => value.replaceAll(RegExp(r'\D'), '');
    String normalize(String value) => value
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9 ]'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    return episodes
        .map((episode) {
          final season = digits(episode.season.isEmpty ? '1' : episode.season);
          final number = digits(episode.episodeNum);
          Map<String, dynamic>? match;
          if (season.isNotEmpty && number.isNotEmpty) {
            for (final row in metadata) {
              if (digits('${row['season'] ?? ''}') == season &&
                  digits('${row['episodeNum'] ?? ''}') == number) {
                match = row;
                break;
              }
            }
          }
          if (match == null) {
            final title = normalize(episode.title);
            for (final row in metadata) {
              if (normalize('${row['title'] ?? ''}') == title &&
                  title.isNotEmpty) {
                match = row;
                break;
              }
            }
          }
          if (match == null) return episode;
          return episode.copyWith(
            image: '${match['logo'] ?? ''}'.isNotEmpty
                ? '${match['logo']}'
                : episode.image,
            description: episode.description.isNotEmpty
                ? episode.description
                : '${match['plot'] ?? match['description'] ?? match['overview'] ?? ''}',
            rating: episode.rating.isNotEmpty
                ? episode.rating
                : '${match['rating'] ?? ''}',
            releaseDate: episode.releaseDate.isNotEmpty
                ? episode.releaseDate
                : '${match['releaseDate'] ?? ''}',
          );
        })
        .toList(growable: false);
  }

  void _activateEntry(UiptvWatchingNowEntry entry) {
    setState(() => _highlightedEntryId = entry.playbackId);
    if (entry.isSeries) {
      _openSeries(entry);
    } else {
      widget.onPlay(entry);
    }
  }

  Widget _selectableEntryContent(
    UiptvWatchingNowEntry entry,
    Widget child,
    String area,
  ) {
    return GestureDetector(
      key: Key('watching-entry-select-${entry.playbackId}-$area'),
      behavior: HitTestBehavior.opaque,
      onTap: () => setState(() => _highlightedEntryId = entry.playbackId),
      onDoubleTap: () => _activateEntry(entry),
      child: child,
    );
  }

  void _reloadSeries() {
    final entry = _selectedEntry;
    if (entry == null) return;
    setState(() {
      _loadedEpisodes = const [];
      _episodesLoading = true;
      _episodesError = null;
      unawaited(_loadEpisodes(entry, reload: true));
      _details = widget.loadDetails(entry);
      _selectedSeason = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final selected = _selectedEntry;
    if (selected != null) return _buildSeriesDetails(selected);
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final tabs = _buildModeTabs();
              final search = _buildSearchField();
              if (constraints.maxWidth < 620) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [tabs, const SizedBox(height: 8), search],
                );
              }
              return Row(
                children: [
                  Expanded(flex: 3, child: tabs),
                  const SizedBox(width: 8),
                  Expanded(flex: 1, child: search),
                ],
              );
            },
          ),
        ),
        Expanded(child: _buildEntryGrid()),
      ],
    );
  }

  Widget _buildModeTabs() {
    return DesktopPillBar(
      barKey: 'watching-mode-pill-bar',
      dropdownKey: 'watching-mode-pill-dropdown',
      optionKeyPrefix: 'watching-mode',
      options: [
        ('series', _text('autoSeries', 'Series')),
        ('vod', _text('autoVod', 'VOD')),
      ],
      selectedValue: _mode,
      onSelected: (mode) {
        _searchDebounce?.cancel();
        setState(() {
          _mode = mode;
        });
        _applyWatchingSearch(_searchController.text);
      },
    );
  }

  void _applyWatchingSearch(String value) {
    _searchDebounce?.cancel();
    final query = value.trim();
    if (query == _appliedSearch) return;
    setState(() => _appliedSearch = query);
    widget.onSearch?.call(query);
  }

  Widget _buildSearchField() {
    return TextField(
      controller: _searchController,
      onChanged: (value) {
        _searchDebounce?.cancel();
        if (value.trim().isEmpty) {
          _applyWatchingSearch(value);
        } else {
          setState(() {});
          _searchDebounce = Timer(
            const Duration(milliseconds: 180),
            () => _applyWatchingSearch(value),
          );
        }
      },
      onSubmitted: _applyWatchingSearch,
      decoration: InputDecoration(
        hintText: _text('commonSearch', 'Search'),
        prefixIcon: const Icon(Icons.search),
        suffixIcon: _searchController.text.isEmpty
            ? null
            : IconButton(
                tooltip: _text('autoClear', 'Clear'),
                onPressed: () {
                  _searchController.clear();
                  _applyWatchingSearch('');
                },
                icon: const Icon(Icons.close),
              ),
      ),
    );
  }

  Widget _buildEntryGrid() {
    if (widget.loadingSearch) {
      return const Center(child: CircularProgressIndicator());
    }
    if (widget.searchError case final error?) {
      return Center(child: Text(error.toString()));
    }
    final query = _appliedSearch.toLowerCase();
    final filtered = widget.entries
        .where((entry) {
          if (entry.isSeries != (_mode == 'series')) return false;
          return query.isEmpty || entry.title.toLowerCase().contains(query);
        })
        .toList(growable: false);
    if (filtered.isEmpty) {
      return Center(
        child: Text(
          _text(
            'autoNothingFoundFor',
            'Nothing found for {0}',
          ).replaceAll('{0}', _appliedSearch),
        ),
      );
    }
    return NotificationListener<ScrollNotification>(
      onNotification: (notification) {
        if (widget.hasMore &&
            !widget.loadingMore &&
            notification.metrics.maxScrollExtent - notification.metrics.pixels <
                300) {
          widget.onLoadMore();
        }
        return false;
      },
      child: LayoutBuilder(
        builder: (context, constraints) {
          final columns = ((constraints.maxWidth + 14) / 634).ceil().clamp(
            1,
            filtered.length,
          );
          final highlightedIndex = filtered.indexWhere(
            (entry) => entry.playbackId == _highlightedEntryId,
          );
          return DesktopCardKeyboardNavigator(
            itemCount: filtered.length,
            crossAxisCount: columns,
            selectedIndex: highlightedIndex,
            scrollController: _entryScrollController,
            itemExtent: 246,
            mainAxisSpacing: 14,
            onSelected: (index) => setState(
              () => _highlightedEntryId = filtered[index].playbackId,
            ),
            onActivate: (index) => _activateEntry(filtered[index]),
            child: GridView.builder(
              controller: _entryScrollController,
              padding: const EdgeInsets.fromLTRB(14, 8, 14, 16),
              itemCount: filtered.length + (widget.loadingMore ? 1 : 0),
              gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                maxCrossAxisExtent: 620,
                mainAxisExtent: 246,
                crossAxisSpacing: 14,
                mainAxisSpacing: 14,
              ),
              itemBuilder: (context, index) {
                if (index >= filtered.length) {
                  return const Center(child: CircularProgressIndicator());
                }
                return _entryCard(filtered[index]);
              },
            ),
          );
        },
      ),
    );
  }

  List<PopupMenuEntry<String>> _playerMenu() => [
    if (widget.playerOptions.isEmpty)
      PopupMenuItem(
        value: '__embedded_player__',
        child: Text(_text('autoEmbeddedPlayer', 'Embedded Player')),
      ),
    for (final option in widget.playerOptions)
      PopupMenuItem(value: option.path, child: Text(option.label)),
  ];

  Widget _entryCard(UiptvWatchingNowEntry entry) => DesktopContextMenuRegion(
    items: [
      if (entry.isSeries)
        PopupMenuItem(
          value: 'episodes',
          child: Text(_text('autoViewEpisodes', 'View Episodes...')),
        )
      else
        ..._playerMenu(),
      const PopupMenuDivider(),
      PopupMenuItem(
        value: 'remove',
        child: Text(_text('autoRemoveWatchingNow', 'Remove Watching Now')),
      ),
    ],
    onSelected: (action) {
      if (action == 'episodes') {
        _openSeries(entry);
      } else if (action == 'remove') {
        unawaited(widget.onRemove(entry));
      } else if (widget.onPlayWithPlayer case final play?) {
        play(entry.playbackId, 'vod', action);
      } else {
        widget.onPlay(entry);
      }
    },
    child: _entryCardBody(entry),
  );

  Widget _entryCardBody(UiptvWatchingNowEntry entry) {
    return Card(
      key: Key('watching-entry-card-${entry.playbackId}'),
      clipBehavior: Clip.antiAlias,
      color: _highlightedEntryId == entry.playbackId
          ? Theme.of(context).colorScheme.primaryContainer
          : null,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _selectableEntryContent(
              entry,
              _poster(entry.image, width: 136, height: 204),
              'poster',
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: _selectableEntryContent(
                          entry,
                          Text(
                            entry.title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                          'title',
                        ),
                      ),
                      IconButton(
                        tooltip: _text('autoRemove', 'Remove'),
                        color: Theme.of(context).colorScheme.error,
                        onPressed: () => widget.onRemove(entry),
                        icon: const Icon(Icons.delete_outline),
                      ),
                    ],
                  ),
                  _selectableEntryContent(
                    entry,
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          entry.accountName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.bodyMedium
                              ?.copyWith(
                                color: Theme.of(context)
                                    .colorScheme
                                    .onSurfaceVariant,
                              ),
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 6,
                          runSpacing: 4,
                          children: [
                            _metadataChip(
                              entry.isSeries
                                  ? _text('autoSeries', 'Series')
                                  : _text('autoVod', 'VOD'),
                            ),
                            if (entry.season.isNotEmpty)
                              _metadataChip(
                                _text(
                                  'autoSeasonNumber',
                                  'Season {0}',
                                ).replaceAll('{0}', entry.season),
                              ),
                            if (entry.details.isNotEmpty)
                              _metadataChip(entry.details),
                          ],
                        ),
                      ],
                    ),
                    'details',
                  ),
                  const Spacer(),
                  Align(
                    alignment: Alignment.bottomLeft,
                    child: entry.isSeries
                        ? OutlinedButton(
                            onPressed: () => _openSeries(entry),
                            child: Text(
                              _text('autoViewEpisodes', 'View Episodes...'),
                            ),
                          )
                        : FilledButton.tonalIcon(
                            onPressed: () => widget.onPlay(entry),
                            icon: const Icon(Icons.play_arrow),
                            label: Text(_text('autoPlay', 'Play')),
                          ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSeriesDetails(UiptvWatchingNowEntry entry) {
    final title = entry.title;
    final isCatalogueSeries = widget.catalogueSeries != null;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 6, 8, 6),
          child: Row(
            children: [
              Tooltip(
                message: _text('autoBack', 'Back'),
                child: TextButton.icon(
                  key: const Key('account-series-back'),
                  onPressed:
                      widget.onCatalogueBack ??
                      () {
                        setState(() => _selectedEntry = null);
                        widget.onSelectedEntryChanged?.call(null);
                      },
                  label: Text(_text('autoBack', 'Back')),
                  icon: const Icon(Icons.arrow_back),
                ),
              ),
              if (isCatalogueSeries) ...[
                OutlinedButton.icon(
                  onPressed: _episodesLoading ? null : _reloadSeries,
                  icon: const Icon(Icons.refresh),
                  label: Text(
                    _text('autoReloadFromServer', 'Reload from server'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    widget.catalogueCategoryTitle ?? title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.titleMedium
                        ?.copyWith(fontWeight: FontWeight.w700),
                  ),
                ),
                DesktopCircleCloseButton(
                  buttonKey: const Key('account-series-close'),
                  tooltip: _text('autoClose', 'Close'),
                  onPressed: widget.onCatalogueClose,
                ),
              ] else ...[
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _text('autoWatchingNow', 'Watching Now'),
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
                    ],
                  ),
                ),
                OutlinedButton.icon(
                  onPressed: _episodesLoading ? null : _reloadSeries,
                  icon: const Icon(Icons.refresh),
                  label: Text(
                    _text('autoReloadFromServer', 'Reload from server'),
                  ),
                ),
              ],
            ],
          ),
        ),
        Expanded(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final metadata = _seriesMetadata(entry);
              final episodes = _seriesEpisodes();
              if (constraints.maxWidth < 840) {
                final metadataHeight = (constraints.maxHeight * 0.38).clamp(
                  210.0,
                  280.0,
                );
                return Padding(
                  padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                  child: Column(
                    children: [
                      SizedBox(
                        height: metadataHeight,
                        child: _seriesMetadata(entry, compact: true),
                      ),
                      const SizedBox(height: 8),
                      Expanded(child: episodes),
                    ],
                  ),
                );
              }
              return Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(width: 330, child: metadata),
                  const SizedBox(width: 12),
                  Expanded(child: episodes),
                ],
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _seriesMetadata(UiptvWatchingNowEntry entry, {bool compact = false}) {
    return FutureBuilder<Map<String, dynamic>>(
      future: _details,
      builder: (context, snapshot) {
        final data = snapshot.data ?? const <String, dynamic>{};
        final image = data['poster'] as String? ?? entry.image;
        final title = data['name'] as String? ?? entry.title;
        final plot = data['plot'] as String? ?? '';
        final rating = data['rating'] as String? ?? '';
        final genre = data['genre'] as String? ?? '';
        final releaseDate = data['releaseDate'] as String? ?? '';
        final content = Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: Theme.of(context).textTheme.titleMedium),
            if (widget.catalogueSeries == null) ...[
              const SizedBox(height: 4),
              Text(
                entry.accountName,
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ],
            if (rating.isNotEmpty) ...[
              if (widget.catalogueSeries != null) ...[
                const SizedBox(height: 8),
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: const Color(0xFFF5C518),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 5,
                    ),
                    child: Text(
                      'IMDb  $rating',
                      style: const TextStyle(
                        color: Colors.black,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
              ] else
                _metadataLine(
                  _text(
                    'autoRatingPrefix',
                    'Rating: {0}',
                  ).replaceAll('{0}', rating),
                ),
            ],
            if (snapshot.connectionState == ConnectionState.waiting)
              const Padding(
                padding: EdgeInsets.only(top: 10),
                child: LinearProgressIndicator(),
              ),
            if (genre.isNotEmpty)
              _metadataLine(
                _text('autoGenrePrefix', 'Genre: {0}').replaceAll('{0}', genre),
              ),
            if (releaseDate.isNotEmpty)
              _metadataLine(
                _text(
                  'autoReleasePrefix',
                  'Release: {0}',
                ).replaceAll('{0}', releaseDate),
              ),
            if (plot.isNotEmpty) ...[const SizedBox(height: 6), Text(plot)],
          ],
        );
        return Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: compact
                ? Row(
                    children: [
                      _poster(image, width: 120, height: 180),
                      const SizedBox(width: 12),
                      Expanded(child: SingleChildScrollView(child: content)),
                    ],
                  )
                : Column(
                    children: [
                      Center(child: _poster(image, width: 260, height: 390)),
                      const SizedBox(height: 12),
                      Expanded(child: SingleChildScrollView(child: content)),
                    ],
                  ),
          ),
        );
      },
    );
  }

  Widget _seriesEpisodes() {
    final episodes = _loadedEpisodes;
    if (episodes.isEmpty && !_episodesLoading) {
      return Center(
        child: Text(
          _episodesError ?? _text('autoNoEpisodesFound', 'No episodes found.'),
        ),
      );
    }
    if (episodes.isEmpty) {
      return Column(
        children: [
          const LinearProgressIndicator(minHeight: 3),
          Expanded(
            child: Center(
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const SizedBox.square(
                    dimension: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                  const SizedBox(width: 10),
                  Text(_loadingEpisodesLabel()),
                ],
              ),
            ),
          ),
        ],
      );
    }
    final seasons =
        episodes
            .map((episode) => episode.season.isEmpty ? '1' : episode.season)
            .toSet()
            .toList()
          ..sort(
            (a, b) =>
                int.tryParse(a)?.compareTo(int.tryParse(b) ?? 0) ??
                a.compareTo(b),
          );
    final selected = seasons.contains(_selectedSeason)
        ? _selectedSeason!
        : seasons.first;
    final visible = episodes
        .where(
          (episode) =>
              (episode.season.isEmpty ? '1' : episode.season) == selected,
        )
        .toList(growable: false);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_episodesLoading) const LinearProgressIndicator(minHeight: 3),
        if (_episodesLoading)
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 8, 14, 0),
            child: Text('${_loadingEpisodesLabel()} (${episodes.length})'),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 4),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _text('autoEpisodes', 'Episodes'),
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    if (widget.catalogueSeries != null)
                      Text(
                        widget.catalogueSeries!.title,
                        style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                      ),
                  ],
                ),
              ),
              if (visible.isNotEmpty && widget.onBingeWatch != null)
                PopupMenuButton<String>(
                  enabled: !_episodesLoading && widget.onBingeWatch != null,
                  tooltip: _text('autoBingeWatch', 'Binge Watch'),
                  onSelected: (playerPath) => widget.onBingeWatch!(
                    _selectedEntry!.playbackId,
                    selected,
                    playerPath,
                  ),
                  itemBuilder: (context) => [
                    for (final option in widget.playerOptions)
                      PopupMenuItem(
                        value: option.path,
                        child: Text(option.label),
                      ),
                  ],
                  child: Material(
                    color: Theme.of(context).colorScheme.secondaryContainer,
                    borderRadius: BorderRadius.circular(24),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 10,
                      ),
                      child: Text(
                        'Binge Watch S${selected.padLeft(2, '0')}',
                        style: TextStyle(
                          color: Theme.of(context)
                              .colorScheme
                              .onSecondaryContainer,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                )
              else
                Text('${episodes.length}'),
            ],
          ),
        ),
        if (seasons.length > 1)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Wrap(
              spacing: 6,
              children: [
                for (final season in seasons)
                  ChoiceChip(
                    label: Text(
                      widget.catalogueSeries != null
                          ? season
                          : _text(
                              'autoSeasonNumber',
                              'Season {0}',
                            ).replaceAll('{0}', season),
                    ),
                    selected: selected == season,
                    onSelected: (_) => setState(() {
                      _selectedSeason = season;
                      _highlightedEpisodeIndex = 0;
                    }),
                  ),
              ],
            ),
          ),
        Expanded(
          child: DesktopCardKeyboardNavigator(
            itemCount: visible.length,
            crossAxisCount: 1,
            selectedIndex: _highlightedEpisodeIndex,
            scrollController: _episodeScrollController,
            itemExtent: null,
            mainAxisSpacing: 10,
            onSelected: (index) =>
                setState(() => _highlightedEpisodeIndex = index),
            onActivate: (index) => _playEpisodeAt(visible, index),
            child: ListView.separated(
              controller: _episodeScrollController,
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
              itemCount: visible.length,
              separatorBuilder: (_, _) => const SizedBox(height: 10),
              itemBuilder: (context, index) => _episodeCard(
                visible[index],
                episodeQueue: visible,
                selected: index == _highlightedEpisodeIndex,
                onTap: () => setState(() => _highlightedEpisodeIndex = index),
                onDoubleTap: () => _playEpisodeAt(visible, index),
              ),
            ),
          ),
        ),
      ],
    );
  }

  String _loadingEpisodesLabel() => _text(
    'autoLoadingEpisodesFor',
    'Loading episodes for {0}…',
  ).replaceAll('{0}', _selectedEntry?.title ?? '');

  Widget _episodeCard(
    UiptvWatchingNowEpisode episode, {
    required List<UiptvWatchingNowEpisode> episodeQueue,
    required bool selected,
    required VoidCallback onTap,
    required VoidCallback onDoubleTap,
  }) => DesktopContextMenuRegion(
    items: [
      PopupMenuItem(
        value: episode.watched ? 'remove-watching' : 'mark-watching',
        child: Text(
          episode.watched
              ? _text('autoRemoveWatchingNow', 'Remove Watching Now')
              : _text('autoWatchingNow', 'Watching Now'),
        ),
      ),
      const PopupMenuDivider(),
      ..._playerMenu(),
    ],
    onBeforeOpen: onTap,
    onSelected: (action) {
      if (action == 'mark-watching' || action == 'remove-watching') {
        final update = widget.onUpdateWatchingNow;
        if (update != null) {
          unawaited(update(episode.playbackId, action == 'mark-watching'));
        }
      } else if (widget.onPlayWithPlayer case final play?) {
        if (action == '__embedded_player__') {
          _playEpisodeAt(episodeQueue, episodeQueue.indexOf(episode));
        } else {
          play(episode.playbackId, 'series', action);
        }
      } else {
        _playEpisodeAt(episodeQueue, episodeQueue.indexOf(episode));
      }
    },
    child: _episodeCardBody(
      episode,
      episodeQueue: episodeQueue,
      selected: selected,
      onTap: onTap,
      onDoubleTap: onDoubleTap,
    ),
  );

  Widget _episodeCardBody(
    UiptvWatchingNowEpisode episode, {
    required List<UiptvWatchingNowEpisode> episodeQueue,
    required bool selected,
    required VoidCallback onTap,
    required VoidCallback onDoubleTap,
  }) {
    return Card(
      key: _episodeCardKeys.putIfAbsent(episode.playbackId, () => GlobalKey()),
      color: selected ? Theme.of(context).colorScheme.primaryContainer : null,
      child: InkWell(
        onTap: onTap,
        onDoubleTap: onDoubleTap,
        child: LayoutBuilder(
          builder: (context, constraints) {
            const singleColumnBreakpoint = 720.0;
            final singleColumn = constraints.maxWidth <= singleColumnBreakpoint;
            final posterWidth = singleColumn ? constraints.maxWidth : 236.0;
            final posterHeight = singleColumn ? posterWidth * 9 / 16 : 132.0;
            final poster = _poster(
              episode.image,
              width: posterWidth,
              height: posterHeight,
              landscape: true,
            );
            final details = Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${_text('autoSeasonNumber', 'Season {0}').replaceAll('{0}', episode.season.isEmpty ? '1' : episode.season)} - ${_text('autoEpisodeNumber', 'Episode {0}').replaceAll('{0}', episode.episodeNum)}',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                if (episode.title.isNotEmpty) Text(episode.title),
                if (episode.rating.isNotEmpty)
                  _metadataLine(
                    _text(
                      'autoRatingPrefix',
                      'Rating: {0}',
                    ).replaceAll('{0}', episode.rating),
                  ),
                if (episode.releaseDate.isNotEmpty)
                  _metadataLine(
                    _text(
                      'autoReleasePrefix',
                      'Release: {0}',
                    ).replaceAll('{0}', episode.releaseDate),
                  ),
                if (episode.description.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    episode.description,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
                const SizedBox(height: 6),
                Align(
                  alignment: Alignment.centerRight,
                  child: IconButton.filledTonal(
                    tooltip: _text('autoPlay', 'Play'),
                    onPressed: () => _playEpisodeAt(
                      episodeQueue,
                      episodeQueue.indexOf(episode),
                    ),
                    icon: const Icon(Icons.play_arrow),
                  ),
                ),
              ],
            );

            return Stack(
              fit: StackFit.passthrough,
              children: [
                Padding(
                  padding: const EdgeInsets.all(10),
                  child: singleColumn
                      ? Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            KeyedSubtree(
                              key: ValueKey(
                                'episode-poster-${episode.playbackId}',
                              ),
                              child: poster,
                            ),
                            const SizedBox(height: 10),
                            details,
                          ],
                        )
                      : Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            KeyedSubtree(
                              key: ValueKey(
                                'episode-poster-${episode.playbackId}',
                              ),
                              child: poster,
                            ),
                            const SizedBox(width: 10),
                            Expanded(child: details),
                          ],
                        ),
                ),
                if (episode.watched)
                  Positioned(
                    top: 14,
                    right: 14,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: Theme.of(context).colorScheme.primary,
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 9,
                          vertical: 4,
                        ),
                        child: Text(
                          _text('autoWatchingNow', 'Watching Now'),
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.onPrimary,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _metadataLine(String text) => Padding(
    padding: const EdgeInsets.only(top: 5),
    child: Text(
      text,
      style: Theme.of(context).textTheme.bodyMedium
          ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
    ),
  );

  Widget _metadataChip(String text) => Chip(
    label: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis),
    visualDensity: VisualDensity.compact,
    padding: EdgeInsets.zero,
  );

  Widget _poster(
    String url, {
    required double width,
    required double height,
    bool landscape = false,
  }) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(9),
      child: SizedBox(
        width: width,
        height: height,
        child: url.isEmpty
            ? ColoredBox(
                color: Theme.of(context).colorScheme.surfaceContainerHighest,
                child: Icon(
                  landscape ? Icons.movie_outlined : Icons.live_tv,
                  size: 38,
                ),
              )
            : Image.network(
                url,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => ColoredBox(
                  color: Theme.of(context).colorScheme.surfaceContainerHighest,
                  child: const Icon(Icons.live_tv, size: 38),
                ),
              ),
      ),
    );
  }
}
