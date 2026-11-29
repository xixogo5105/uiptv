import 'desktop_media_card.dart';

import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:flutter/gestures.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:screen_retriever/screen_retriever.dart';
import 'package:window_manager/window_manager.dart';

import '../api/uiptv_api_client.dart';
import '../player/desktop_playback_recovery_policy.dart';
import '../player/desktop_channel_queue.dart';
import '../player/desktop_bookmark_queue.dart';
import '../player/desktop_pip_window_placement.dart';
import '../player/desktop_player_hover_policy.dart';
import '../player/desktop_player_layout.dart';
import '../player/desktop_player_launcher.dart';
import '../player/desktop_player_shortcuts.dart';
import '../player/desktop_player_stream_info.dart';
import '../player/desktop_player_track_controls.dart';
import '../player/uiptv_player.dart';
import 'desktop_favourites_layout.dart';
import 'desktop_bookmark_category_manager.dart';
import 'desktop_account_browser_layout.dart';
import 'desktop_card_keyboard_navigation.dart';
import 'desktop_account_card.dart';
import 'desktop_account_mode_pill_bar.dart';
import 'desktop_account_type_filter.dart';
import 'desktop_account_editor.dart';
import 'desktop_channel_card_style.dart';
import 'bulk_account_import_screen.dart';
import 'desktop_cache_reload_screen.dart';
import 'desktop_about_dialog.dart';
import 'desktop_update_available_dialog.dart';
import 'desktop_watching_now_screen.dart';
import 'desktop_logs_screen.dart';
import 'desktop_settings_screen.dart';
import 'desktop_navigation_button.dart';
import '../widgets/desktop_settings_menu.dart';
import '../widgets/desktop_context_menu_region.dart';
import '../widgets/desktop_channel_logo.dart';
import '../widgets/desktop_ellipsis_button_style.dart';
import '../widgets/desktop_hover_action.dart';
import '../widgets/desktop_window_dialog.dart';

enum _DesktopSection { favourites, accounts, watchingNow, settings, logs }

typedef _PlaybackResolver = Future<Map<String, dynamic>> Function();

enum _FavouriteSort {
  saved('autoSortDefault', 'Default'),
  nameAscending('autoSortNameAscending', 'Name ascending'),
  nameDescending('autoSortNameDescending', 'Name descending'),
  accountAscending('autoSortAccountNameAscending', 'Account name ascending'),
  accountDescending('autoSortAccountNameDescending', 'Account name descending');

  const _FavouriteSort(this.labelKey, this.fallback);
  final String labelKey;
  final String fallback;

  int compare(UiptvBookmarkSummary left, UiptvBookmarkSummary right) {
    int compareText(String a, String b) {
      final folded = a.toLowerCase().compareTo(b.toLowerCase());
      return folded == 0 ? a.compareTo(b) : folded;
    }

    final byName = compareText(left.channelName, right.channelName);
    final byAccount = compareText(left.accountName, right.accountName);
    return switch (this) {
      saved => 0,
      nameAscending => byName == 0 ? byAccount : byName,
      nameDescending => -(byName == 0 ? byAccount : byName),
      accountAscending => byAccount == 0 ? byName : byAccount,
      accountDescending => -(byAccount == 0 ? byName : byAccount),
    };
  }
}

class UiptvDesktopShell extends StatefulWidget {
  const UiptvDesktopShell({
    super.key,
    required this.api,
    this.initialStreamUrl = '',
    this.onThemeModeChanged,
    this.onUiZoomPercentChanged,
  });

  final UiptvApiClient api;
  final String initialStreamUrl;
  final ValueChanged<String>? onThemeModeChanged;
  final ValueChanged<int>? onUiZoomPercentChanged;

  @override
  State<UiptvDesktopShell> createState() => _UiptvDesktopShellState();
}

class _UiptvDesktopShellState extends State<UiptvDesktopShell>
    with WindowListener {
  static const _applicationMenuChannel = MethodChannel(
    'com.uiptv.desktop/app_menu',
  );
  static const _recentBookmarkCategoryId = '__recent_bookmarks__';

  _DesktopSection _section = _DesktopSection.favourites;
  late final UiptvPlayer _player;
  final TextEditingController _streamUrlController = TextEditingController();
  Timer? _remoteSyncPoll;
  bool _checkingRemoteSync = false;
  int _remoteSyncNotification = 0;
  Timer? _categorySearchDebounce;
  String _watchingSearch = '';
  final TextEditingController _catalogueSearchController =
      TextEditingController();
  final TextEditingController _accountSearchController =
      TextEditingController();
  final TextEditingController _favouriteSearchController =
      TextEditingController();
  final ScrollController _bookmarkGridScrollController = ScrollController();
  final ScrollController _accountGridScrollController = ScrollController();
  final ScrollController _categoryListScrollController = ScrollController();
  final ScrollController _channelGridScrollController = ScrollController();
  late Future<List<UiptvAccountSummary>> _accounts;
  late Future<List<UiptvBookmarkCategory>> _bookmarkCategories;
  List<UiptvBookmarkCategory> _bookmarkCategoryItems = const [];
  late Future<List<UiptvBookmarkSummary>> _bookmarks;
  late Future<UiptvWatchingNowSnapshot> _watchingNow;
  UiptvAccountSummary? _selectedAccount;
  String? _highlightedAccountDbId;
  final Set<String> _selectedAccountDbIds = {};
  int _accountSelectionAnchor = -1;
  UiptvCategorySummary? _selectedCategory;
  String? _highlightedCategoryDbId;
  final Set<String> _selectedCategoryDbIds = {};
  int _categorySelectionAnchor = -1;
  String? _highlightedChannelDbId;
  final Set<String> _selectedChannelDbIds = {};
  int _channelSelectionAnchor = -1;
  String? _hoveredChannelDbId;
  String? _highlightedBookmarkDbId;
  final Set<String> _selectedBookmarkDbIds = {};
  int _bookmarkSelectionAnchor = -1;
  String? _hoveredBookmarkDbId;
  String? _hoveredCategoryDbId;
  bool _showAccountEditor = false;
  String? _editingAccountId;
  String _accountSortMode = 'DEFAULT';
  String _accountTypeFilter = 'ALL';
  Future<List<UiptvCategorySummary>>? _categories;
  Future<UiptvChannelPage>? _channels;
  final List<UiptvChannelSummary> _additionalChannels = [];
  UiptvChannelPage? _lastChannelPage;
  bool _loadingMoreChannels = false;
  bool _mediaCatalogueLoading = false;
  bool _loadingMoreWatchingNow = false;
  bool _checkingUpdates = false;
  bool _showPlayer = false;
  bool _playerFloating = false;
  bool _playerWindowPip = false;
  bool _playerFullscreen = false;
  bool _wideView = false;
  bool _stayOnTop = false;
  bool _menuActionBusy = false;
  double _volume = 50;
  bool _playerMuted = true;
  bool _playerHovered = false;
  bool _playerControlsHovered = false;
  final GlobalKey _playerControlsMouseRegionKey = GlobalKey(
    debugLabel: 'UIPTV player controls mouse region',
  );
  Timer? _playerIdleTimer;
  Timer? _playerStatsTimer;
  Timer? _playerStatsAutoHideTimer;
  bool _showPlayerStats = false;
  bool _playerStatsReadInFlight = false;
  Map<String, String> _playerStats = const {};
  final FocusNode _playerFocusNode = FocusNode(debugLabel: 'UIPTV player');
  bool _playerControlsHidden = false;
  ({
    bool maximized,
    bool fullscreen,
    bool alwaysOnTop,
    Size size,
    Offset position,
  })?
  _windowPipRestoreState;
  Completer<void>? _pipFullscreenExitCompleter;
  bool _repeatEnabled = false;
  _PlaybackResolver? _activePlaybackResolver;
  Timer? _playbackRecoveryTimer;
  int _playbackGeneration = 0;
  int _playbackRecoveryAttempts = 0;
  bool _activePlaybackIsLive = false;
  bool _playbackLoading = false;
  String? _playingChannelCardDbId;
  String? _playingBookmarkDbId;
  String? _playbackTerminalError;
  bool _playerGuideLoading = false;
  int _playerGuideRequestGeneration = 0;
  Map<String, dynamic>? _playerGuide;
  bool _showPlayerGuideOverlay = false;
  int _playerGuidePageOffset = 0;
  int _aspectRatioMode = 0;
  ({String accountId, String categoryId, String channelId})?
  _playerGuideContext;
  String? _playerGuideBookmarkId;
  String? _playerGuideChannelName;
  List<UiptvChannelSummary> _playerChannelQueue = const [];
  int _playerChannelIndex = -1;
  List<UiptvWatchingNowEpisode> _playerEpisodeQueue = const [];
  int _playerEpisodeIndex = -1;
  List<UiptvBookmarkSummary> _playerBookmarkQueue = const [];
  int _playerBookmarkIndex = -1;
  bool _playerChannelNavigationBusy = false;
  String? _playerChannelAccountDbId;
  String? _playerChannelCategoryDbId;
  String _playerChannelMode = 'itv';
  String _selectedMode = 'itv';
  _FavouriteSort _favouriteSort = _FavouriteSort.saved;
  UiptvWatchingNowEntry? _selectedWatchingSeries;
  String? _activeWatchingPlaybackId;
  String _favouriteCategory = _recentBookmarkCategoryId;
  Map<String, String> _bookmarkTranslations = const {};
  Map<String, dynamic> _menuSettings = const {};

  int get _playerNavigationQueueLength => _playerBookmarkQueue.isNotEmpty
      ? _playerBookmarkQueue.length
      : _playerEpisodeQueue.isNotEmpty
      ? _playerEpisodeQueue.length
      : _playerChannelQueue.length;

  int get _playerNavigationIndex => _playerBookmarkQueue.isNotEmpty
      ? _playerBookmarkIndex
      : _playerEpisodeQueue.isNotEmpty
      ? _playerEpisodeIndex
      : _playerChannelIndex;

  void _refreshPlayerStatus() {
    if (!mounted) {
      return;
    }
    setState(() {});
  }

  int _beginPlaybackSource(
    _PlaybackResolver resolver, {
    required bool live,
    bool showEmbeddedPlayer = true,
  }) {
    _cancelPlaybackRecovery();
    _playbackGeneration++;
    _activePlaybackResolver = resolver;
    _activePlaybackIsLive = live;
    _playbackRecoveryAttempts = 0;
    _playbackTerminalError = null;
    _playbackLoading = showEmbeddedPlayer;
    if (mounted) {
      setState(() => _showPlayer = showEmbeddedPlayer);
    }
    return _playbackGeneration;
  }

  Future<Map<String, dynamic>> _resolveAndPlaySource(
    _PlaybackResolver resolver,
    int generation, {
    String playerPath = '__embedded_player__',
  }) async {
    final playback = await resolver();
    return _openResolvedPlayback(
      playback,
      resolver,
      generation,
      playerPath: playerPath,
    );
  }

  Future<Map<String, dynamic>> _openResolvedPlayback(
    Map<String, dynamic> playback,
    _PlaybackResolver resolver,
    int generation, {
    String playerPath = '__embedded_player__',
  }) async {
    if (generation != _playbackGeneration ||
        !identical(resolver, _activePlaybackResolver)) {
      return playback;
    }
    final url = playback['url'] as String?;
    if (url == null || url.isEmpty) {
      throw UiptvApiException(422, 'The playback source did not resolve');
    }
    if (playerPath != '__embedded_player__') {
      await _launchExternalPlayback(playerPath, url);
      if (mounted && generation == _playbackGeneration) {
        setState(() {
          _showPlayer = false;
          _playbackLoading = false;
          _playbackTerminalError = null;
        });
      }
      _cancelPlaybackRecovery();
      if (identical(resolver, _activePlaybackResolver)) {
        _activePlaybackResolver = null;
      }
      return playback;
    }
    final rawHeaders = playback['headers'];
    final headers = rawHeaders is Map
        ? Map<String, String>.from(rawHeaders)
        : null;
    await _player.playUrl(url, headers: headers);
    if (mounted && generation == _playbackGeneration) {
      setState(() {
        _showPlayer = true;
        _playbackTerminalError = null;
      });
    }
    return playback;
  }

  void _onPlaybackStarted() {
    _cancelPlaybackRecovery();
    _playbackRecoveryAttempts = 0;
    if (mounted && (_playbackTerminalError != null || _playbackLoading)) {
      setState(() {
        _playbackLoading = false;
        _playbackTerminalError = null;
      });
    }
  }

  void _showPlaybackRequestError({
    bool showEmbeddedPlayer = true,
    Object? error,
  }) {
    if (!mounted) return;
    if (!showEmbeddedPlayer) {
      final message = error is UiptvApiException
          ? error.message
          : error is ProcessException
          ? '${_bookmarkText('autoAnErrorOccurredDuringPlayback', 'Unable to play this stream.')}: ${error.message} (${error.executable})'
          : _bookmarkText(
              'autoAnErrorOccurredDuringPlayback',
              'Unable to play this stream.',
            );
      setState(() {
        _playbackLoading = false;
        _showPlayer = false;
        _playbackTerminalError = null;
      });
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));
      return;
    }
    setState(() {
      _playbackLoading = false;
      _showPlayer = true;
      _playbackTerminalError = _bookmarkText(
        'autoAnErrorOccurredDuringPlayback',
        'Unable to play this stream.',
      );
    });
  }

  void _onPlaybackFailure(String _) => _schedulePlaybackRecovery();

  void _onPlaybackCompleted() => _schedulePlaybackRecovery();

  void _schedulePlaybackRecovery() {
    final resolver = _activePlaybackResolver;
    if (!mounted || resolver == null || _playbackRecoveryTimer != null) return;
    final live = _activePlaybackIsLive;
    if (!live && !_repeatEnabled) return;
    final delay = DesktopPlaybackRecoveryPolicy.delayBeforeNextAttempt(
      live: live,
      repeatEnabled: _repeatEnabled,
      completedAttempts: _playbackRecoveryAttempts,
    );
    if (delay == null) {
      _activePlaybackResolver = null;
      _playbackTerminalError = _bookmarkText(
        'autoFailedToReconnectAfter5Attempts',
        'Failed to reconnect after 5 attempts',
      );
      setState(() {});
      unawaited(_player.stop());
      return;
    }
    final generation = _playbackGeneration;
    _playbackRecoveryAttempts++;
    setState(() => _playbackTerminalError = null);
    _playbackRecoveryTimer = Timer(delay, () {
      _playbackRecoveryTimer = null;
      if (generation != _playbackGeneration ||
          !identical(resolver, _activePlaybackResolver) ||
          (!live && !_repeatEnabled)) {
        return;
      }
      unawaited(_recoverPlaybackSource(resolver, generation));
    });
  }

  Future<void> _recoverPlaybackSource(
    _PlaybackResolver resolver,
    int generation,
  ) async {
    await _player.stop();
    if (generation != _playbackGeneration ||
        !identical(resolver, _activePlaybackResolver)) {
      return;
    }
    try {
      await _resolveAndPlaySource(resolver, generation);
    } catch (_) {
      if (generation == _playbackGeneration &&
          identical(resolver, _activePlaybackResolver)) {
        _schedulePlaybackRecovery();
      }
    }
  }

  Future<void> _reloadPlayerSource() async {
    final resolver = _activePlaybackResolver;
    if (resolver == null) {
      await _player.reload();
      return;
    }
    _cancelPlaybackRecovery();
    await _recoverPlaybackSource(resolver, _playbackGeneration);
  }

  void _cancelPlaybackRecovery() {
    _playbackRecoveryTimer?.cancel();
    _playbackRecoveryTimer = null;
  }

  Future<void> _loadPlayerLayoutSettings() async {
    try {
      final settings = await widget.api.settings();
      if (mounted) {
        setState(() {
          _menuSettings = settings;
          _wideView = settings['wideView'] as bool? ?? false;
        });
        if (_showPlayer &&
            settings['epgEnabled'] == true &&
            (_playerGuideContext != null || _playerGuideBookmarkId != null)) {
          unawaited(_loadPlayerGuide());
        }
      }
    } catch (_) {
      return;
    }
  }

  Future<void> _toggleWideView() async {
    final previous = _wideView;
    final next = !previous;
    if (!DesktopPlayerLayout.showsPlayerStats(
      wideView: next,
      isFullscreen: _playerFullscreen,
      isFloating: _playerFloating,
      isWindowPip: _playerWindowPip,
    )) {
      _hidePlayerStats();
    }
    setState(() => _wideView = next);
    try {
      final settings = await widget.api.updateSettings({'wideView': next});
      if (mounted) {
        _settingsSaved(settings);
      }
    } catch (_) {
      if (mounted) {
        setState(() => _wideView = previous);
      }
    }
  }

  Future<void> _setPlayerFullscreen(bool fullscreen) async {
    if (_playerFullscreen == fullscreen) {
      return;
    }
    final previous = _playerFullscreen;
    if (!DesktopPlayerLayout.showsPlayerStats(
      wideView: _wideView,
      isFullscreen: fullscreen,
      isFloating: fullscreen ? false : _playerFloating,
      isWindowPip: _playerWindowPip,
    )) {
      _hidePlayerStats();
    }
    setState(() {
      _playerFullscreen = fullscreen;
      if (fullscreen) _playerFloating = false;
    });
    try {
      await windowManager.setFullScreen(fullscreen);
    } catch (_) {
      if (mounted) setState(() => _playerFullscreen = previous);
    }
  }

  List<({String label, String path})> _configuredPlayerOptions() {
    String playerName(String path) {
      var value = path.trim();
      if (value.length > 1 &&
          ((value.startsWith('"') && value.endsWith('"')) ||
              (value.startsWith("'") && value.endsWith("'")))) {
        value = value.substring(1, value.length - 1).trim();
      }
      value = value.replaceAll('\\', '/').replaceAll(RegExp(r'/+$'), '');
      final name = value.split('/').last;
      return name.replaceFirst(
        RegExp(
          r'(\.app|\.appimage|\.bat|\.bin|\.cmd|\.com|\.exe|\.run|\.sh)$',
          caseSensitive: false,
        ),
        '',
      );
    }

    final options = <({String label, String path})>[
      (
        label: _bookmarkText('autoEmbeddedPlayer', 'Embedded Player'),
        path: '__embedded_player__',
      ),
      (
        label: _bookmarkText('configDefaultWebBrowserPlayer', 'Web Browser'),
        path: '__web_browser_player__',
      ),
    ];
    for (var index = 1; index <= 3; index++) {
      final path = (_menuSettings['playerPath$index'] as String? ?? '').trim();
      if (path.isEmpty) continue;
      final name = playerName(path);
      final slot = _bookmarkText('autoPlayer$index', 'Player $index');
      options.add((label: name.isEmpty ? slot : '$slot ($name)', path: path));
    }
    return options;
  }

  Future<void> _launchExternalPlayback(String path, String url) async {
    if (url.isEmpty) {
      throw UiptvApiException(422, 'The playback source did not resolve');
    }
    if (path == '__web_browser_player__') {
      final launcher = Platform.isMacOS
          ? 'open'
          : Platform.isWindows
          ? 'cmd'
          : 'xdg-open';
      final args = Platform.isWindows ? ['/c', 'start', '', url] : [url];
      await Process.start(launcher, args, mode: ProcessStartMode.detached);
      return;
    }
    final arguments = DesktopPlayerLauncher.configuredPlayerArguments(
      path,
      url,
    );
    if (arguments.isEmpty || arguments.first.isEmpty) {
      throw UiptvApiException(
        422,
        'No executable is configured for this player',
      );
    }
    await Process.start(
      arguments.first,
      arguments.skip(1).toList(growable: false),
      mode: ProcessStartMode.detached,
    );
  }

  Future<int> _webPlayerPort() async {
    final configuredPort = int.tryParse(
      _menuSettings['serverPort'] as String? ?? '',
    );
    if (configuredPort != null && configuredPort > 0) return configuredPort;

    final settings = await widget.api.settings();
    if (mounted) {
      setState(() => _menuSettings = {..._menuSettings, ...settings});
    }
    return int.tryParse(settings['serverPort'] as String? ?? '') ??
        DesktopPlayerLauncher.defaultWebServerPort;
  }

  Future<void> _togglePlayerFullscreen() => _togglePlayerFullscreenMode();

  Future<void> _togglePlayerFullscreenMode() async {
    if (_playerWindowPip) await _exitPlayerWindowPip();
    await _setPlayerFullscreen(!_playerFullscreen);
  }

  Future<void> _toggleFloatingPlayer() async {
    if (_playerWindowPip) {
      await _exitPlayerWindowPip();
      return;
    }
    if (!mounted || !_showPlayer) return;
    _hidePlayerStats();

    final fullscreen = await windowManager.isFullScreen();
    final maximized = await windowManager.isMaximized();
    final alwaysOnTop = await windowManager.isAlwaysOnTop();
    final restoreState = (
      fullscreen: fullscreen,
      maximized: maximized,
      alwaysOnTop: alwaysOnTop,
      size: await windowManager.getSize(),
      position: await windowManager.getPosition(),
    );
    _windowPipRestoreState = restoreState;
    setState(() {
      _playerWindowPip = true;
      _playerFloating = true;
      _playerFullscreen = false;
    });

    try {
      final displays = await screenRetriever.getAllDisplays();
      final primaryDisplay = await screenRetriever.getPrimaryDisplay();
      final currentWindowBounds = Rect.fromLTWH(
        restoreState.position.dx,
        restoreState.position.dy,
        restoreState.size.width,
        restoreState.size.height,
      );
      final currentDisplay = DesktopPipWindowPlacement.displayForWindow(
        displays,
        primaryDisplay,
        currentWindowBounds,
      );
      final pipSize = DesktopPipWindowPlacement.fitWindowSize(
        display: currentDisplay,
        requestedSize: const Size(520, 360),
      );
      final pipPosition =
          DesktopPipWindowPlacement.bottomRightPositionOnDisplay(
            display: currentDisplay,
            pipWindowSize: pipSize,
          );
      debugPrint(
        '[UIPTV] PiP target display=${currentDisplay.id} '
        'position=${currentDisplay.visiblePosition} '
        'workArea=${currentDisplay.visibleSize}; size=$pipSize at=$pipPosition',
      );
      await windowManager.setTitleBarStyle(
        TitleBarStyle.hidden,
        windowButtonVisibility: false,
      );
      if (fullscreen) await _leaveFullscreenBeforePositioningPip();
      if (maximized) await windowManager.unmaximize();
      await windowManager.setMinimumSize(
        Size(math.min(400, pipSize.width), math.min(280, pipSize.height)),
      );
      // Set size before position without animations so the bottom-right
      // coordinates are calculated for the final PiP frame.
      await windowManager.setSize(pipSize);
      await windowManager.setPosition(pipPosition);
      await windowManager.setAlwaysOnTop(true);
    } catch (_) {
      if (mounted) {
        setState(() {
          _playerWindowPip = false;
          _playerFloating = false;
          _playerFullscreen = fullscreen;
        });
      }
      await _restorePlayerWindow(restoreState);
      _windowPipRestoreState = null;
    }
  }

  Future<void> _leaveFullscreenBeforePositioningPip() async {
    final transition = Completer<void>();
    _pipFullscreenExitCompleter = transition;
    try {
      await windowManager.setFullScreen(false);
      await transition.future.timeout(const Duration(seconds: 2));
    } on TimeoutException {
      // Continue when a window manager does not report the transition.
    } finally {
      if (identical(_pipFullscreenExitCompleter, transition)) {
        _pipFullscreenExitCompleter = null;
      }
    }
  }

  Future<void> _exitPlayerWindowPip() async {
    final restoreState = _windowPipRestoreState;
    if (mounted) {
      setState(() {
        _playerWindowPip = false;
        _playerFloating = false;
        _playerFullscreen = restoreState?.fullscreen ?? false;
      });
    }
    if (restoreState != null) await _restorePlayerWindow(restoreState);
    _windowPipRestoreState = null;
  }

  Future<void> _restorePlayerWindow(
    ({
      bool maximized,
      bool fullscreen,
      bool alwaysOnTop,
      Size size,
      Offset position,
    })
    state,
  ) async {
    await windowManager.setTitleBarStyle(
      TitleBarStyle.normal,
      windowButtonVisibility: true,
    );
    await windowManager.setAlwaysOnTop(state.alwaysOnTop);
    await windowManager.setMinimumSize(const Size(640, 640));
    if (state.fullscreen) {
      await windowManager.setFullScreen(true);
    } else if (state.maximized) {
      await windowManager.maximize();
    } else {
      await windowManager.setSize(state.size, animate: true);
      await windowManager.setPosition(state.position, animate: true);
    }
  }

  Future<void> _closePlayer() async {
    _hidePlayerStats();
    if (_playerWindowPip) await _exitPlayerWindowPip();
    _playerStatsTimer?.cancel();
    _playerStatsTimer = null;
    _cancelPlaybackRecovery();
    _playbackGeneration++;
    _activePlaybackResolver = null;
    _playingChannelCardDbId = null;
    _playingBookmarkDbId = null;
    _playbackLoading = false;
    await _player.stop();
    if (_playerFullscreen) {
      await _setPlayerFullscreen(false);
    }
    if (mounted) {
      setState(() {
        _showPlayer = false;
        _playerFloating = false;
        _playbackTerminalError = null;
      });
    }
  }

  void _toggleAspectRatio() {
    setState(() => _aspectRatioMode = (_aspectRatioMode + 1) % 3);
  }

  Future<void> _toggleRepeat() async {
    final enabled = !_repeatEnabled;
    setState(() => _repeatEnabled = enabled);
  }

  Future<Map<String, dynamic>?> _loadPlayerGuide({
    bool reportErrors = false,
  }) async {
    final guideContext = _playerGuideContext;
    final bookmarkId = _playerGuideBookmarkId;
    if (guideContext == null && bookmarkId == null) {
      return null;
    }
    final requestGeneration = ++_playerGuideRequestGeneration;
    setState(() {
      _playerGuideLoading = true;
    });
    try {
      final guide = await widget.api.playerGuide(
        accountId: guideContext?.accountId,
        categoryId: guideContext?.categoryId,
        channelId: guideContext?.channelId,
        bookmarkId: bookmarkId,
      );
      if (!mounted || requestGeneration != _playerGuideRequestGeneration) {
        return null;
      }
      setState(() => _playerGuide = guide);
      return guide;
    } catch (error) {
      if (mounted && requestGeneration == _playerGuideRequestGeneration) {
        if (reportErrors) _showMenuError(error);
      }
      return null;
    } finally {
      if (mounted && requestGeneration == _playerGuideRequestGeneration) {
        setState(() => _playerGuideLoading = false);
      }
    }
  }

  Future<void> _showPlayerGuide() async {
    final guide = await _loadPlayerGuide(reportErrors: true);
    if (!mounted || guide == null) return;

    Widget programme(dynamic value) {
      if (value is! Map) {
        return Text(
          _bookmarkText('epgNoGuide', 'No programme guide available'),
        );
      }
      final item = Map<String, dynamic>.from(value);
      final title = item['title']?.toString() ?? '';
      final description = item['description']?.toString() ?? '';
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
          if (description.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(description),
          ],
        ],
      );
    }

    await showDialog<void>(
      context: context,
      builder: (context) => DesktopWindowAlertDialog(
        title: Text(
          (guide['channelName'] as String?) ??
              _playerGuideChannelName ??
              _bookmarkText('epgOpenGuide', 'View Guide'),
        ),
        content: SizedBox(
          width: 440,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                _bookmarkText('epgNow', 'Now'),
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 4),
              programme(guide['now']),
              const SizedBox(height: 16),
              Text(
                _bookmarkText('epgNext', 'Next'),
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 4),
              programme(guide['next']),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(_bookmarkText('commonClose', 'Close')),
          ),
        ],
      ),
    );
  }

  List<PopupMenuEntry<String>> _bookmarkContextMenuItems(
    UiptvBookmarkSummary bookmark,
  ) {
    final addToItems = <PopupMenuEntry<String>>[
      PopupMenuItem(
        value: 'category:',
        child: Text(_bookmarkText('autoAll', 'All')),
      ),
      for (final category in _bookmarkCategoryItems)
        PopupMenuItem(
          value: 'category:${category.id}',
          child: Text(category.name),
        ),
    ];
    final items = <PopupMenuEntry<String>>[
      for (final option in _configuredPlayerOptions())
        PopupMenuItem(
          value: 'player:${option.path}',
          child: Text(option.label),
        ),
      DesktopContextSubmenuEntry(
        label: _bookmarkText('autoAddTo', 'Add to'),
        items: addToItems,
      ),
    ];
    if (bookmark.isBookmarked &&
        _favouriteCategory != _recentBookmarkCategoryId) {
      items.add(
        PopupMenuItem(
          value: 'removeFavorite',
          child: Text(
            _bookmarkText('autoRemoveFromFavorite', 'Remove from favorite'),
          ),
        ),
      );
    }
    if (bookmark.mode.toLowerCase() == 'itv') {
      items.add(
        PopupMenuItem(
          value: 'guide',
          child: Text(_bookmarkText('epgOpenGuide', 'View Guide')),
        ),
      );
    }
    if (_favouriteCategory == _recentBookmarkCategoryId) {
      items.add(
        PopupMenuItem(
          value: 'removeRecent',
          child: Text(_bookmarkText('autoRemove', 'Remove from Recent')),
        ),
      );
    }
    return items;
  }

  Future<void> _handleBookmarkContextAction(
    UiptvBookmarkSummary bookmark,
    String action, {
    List<UiptvBookmarkSummary>? selectionItems,
  }) async {
    try {
      if (action.startsWith('player:')) {
        await _playBookmark(
          bookmark.dbId,
          channelName: bookmark.channelName,
          mode: bookmark.mode,
          playerPath: action.substring('player:'.length),
          bookmarkQueue: selectionItems,
        );
        return;
      }
      if (action == 'guide') {
        await _showBookmarkGuide(bookmark);
        return;
      }
      final items = selectionItems ?? [bookmark];
      final selected =
          (_selectedBookmarkDbIds.contains(bookmark.dbId)
                  ? items.where(
                      (item) => _selectedBookmarkDbIds.contains(item.dbId),
                    )
                  : [bookmark])
              .toList(growable: false);
      if (action == 'removeFavorite') {
        if (_favouriteCategory == _recentBookmarkCategoryId) return;
        await _confirmAndDeleteBookmarks(selected);
        return;
      } else if (action == 'removeRecent') {
        if (_favouriteCategory != _recentBookmarkCategoryId) return;
        for (final item in selected) {
          await widget.api.removeRecentBookmark(item.dbId);
        }
        final refreshed = await widget.api.recentBookmarks();
        if (mounted) {
          setState(() {
            _selectedBookmarkDbIds.removeAll(selected.map((item) => item.dbId));
            _bookmarkSelectionAnchor = -1;
            if (_favouriteCategory == _recentBookmarkCategoryId) {
              _bookmarks = Future.value(refreshed);
            }
          });
        }
        return;
      } else if (action.startsWith('category:')) {
        for (final item in selected) {
          await widget.api.moveBookmarkToCategory(
            bookmarkDbId: item.dbId,
            categoryId: action.substring('category:'.length),
          );
        }
      } else {
        return;
      }
      if (mounted) {
        final refreshedBookmarks = _loadFavouriteItems(_favouriteCategory);
        setState(() {
          _bookmarks = refreshedBookmarks;
        });
      }
    } catch (error) {
      if (mounted && action == 'removeRecent') {
        final refreshedBookmarks = _loadFavouriteItems(_favouriteCategory);
        setState(() {
          _bookmarks = refreshedBookmarks;
        });
      }
      _showMenuError(error);
    }
  }

  void _selectBookmarkCard(List<UiptvBookmarkSummary> items, int index) {
    final selectedIndices = {
      for (var itemIndex = 0; itemIndex < items.length; itemIndex++)
        if (_selectedBookmarkDbIds.contains(items[itemIndex].dbId)) itemIndex,
    };
    final selection = desktopCardSelectionAfterClick(
      selectedIndices: selectedIndices,
      anchorIndex: _bookmarkSelectionAnchor,
      clickedIndex: index,
      itemCount: items.length,
      shortcutPressed:
          HardwareKeyboard.instance.isMetaPressed ||
          HardwareKeyboard.instance.isControlPressed,
      shiftPressed: HardwareKeyboard.instance.isShiftPressed,
    );
    setState(() {
      _bookmarkSelectionAnchor = selection.anchorIndex;
      _selectedBookmarkDbIds
        ..clear()
        ..addAll(
          selection.indices.map((selectedIndex) => items[selectedIndex].dbId),
        );
      _highlightedBookmarkDbId = items[index].dbId;
    });
  }

  void _updateBookmarkSelection(
    List<UiptvBookmarkSummary> items,
    Set<int> indices,
  ) {
    setState(() {
      _selectedBookmarkDbIds
        ..clear()
        ..addAll(
          indices
              .where((index) => index >= 0 && index < items.length)
              .map((index) => items[index].dbId),
        );
    });
  }

  Future<void> _deleteSelectedBookmarks(
    List<UiptvBookmarkSummary> visibleBookmarks,
  ) async {
    if (_favouriteCategory == _recentBookmarkCategoryId) return;
    final selected = visibleBookmarks
        .where((bookmark) => _selectedBookmarkDbIds.contains(bookmark.dbId))
        .toList();
    await _confirmAndDeleteBookmarks(selected);
  }

  Future<void> _confirmAndDeleteBookmarks(
    List<UiptvBookmarkSummary> selected,
  ) async {
    if (selected.isEmpty) return;
    final message =
        _bookmarkText(
              'autoRemoveBookmarksFromFavoriteConfirm',
              'Remove these selected items from Favorites?\n{1}',
            )
            .replaceAll(
              '{1}',
              selected.map((bookmark) => bookmark.channelName).join(', '),
            )
            .replaceAll('{0}', selected.length.toString());
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => DesktopWindowAlertDialog(
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(_bookmarkText('autoCancel', 'Cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(
              _bookmarkText('autoRemoveFromFavorite', 'Remove from Favorites'),
            ),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    var removedAny = false;
    for (final bookmark in selected) {
      try {
        await widget.api.deleteBookmark(bookmark.dbId);
        removedAny = true;
      } catch (_) {
        // Continue best-effort removal for the remaining selected bookmarks.
      }
    }
    if (removedAny && mounted) {
      setState(() {
        _selectedBookmarkDbIds.clear();
        _bookmarks = _loadFavouriteItems(_favouriteCategory);
      });
    }
  }

  Future<void> _showBookmarkGuide(UiptvBookmarkSummary bookmark) async {
    setState(() {
      _playerGuideContext = null;
      _playerGuideBookmarkId = bookmark.dbId;
      _playerGuideChannelName = bookmark.channelName;
      _playerGuide = null;
    });
    await _showPlayerGuide();
  }

  Future<void> _showChannelGuide(
    UiptvChannelSummary channel,
    UiptvAccountSummary account,
    UiptvCategorySummary category,
  ) async {
    setState(() {
      _playerGuideContext = (
        accountId: account.dbId,
        categoryId: category.dbId,
        channelId: channel.dbId,
      );
      _playerGuideBookmarkId = null;
      _playerGuideChannelName = channel.name;
      _playerGuide = null;
    });
    await _showPlayerGuide();
  }

  @override
  void onWindowEnterFullScreen() {
    if (mounted) setState(() => _playerFullscreen = true);
  }

  @override
  void onWindowLeaveFullScreen() {
    final transition = _pipFullscreenExitCompleter;
    if (transition != null && !transition.isCompleted) transition.complete();
    if (mounted) setState(() => _playerFullscreen = false);
  }

  Future<void> _checkIncomingRemoteSync() async {
    if (!mounted || _checkingRemoteSync) return;
    _checkingRemoteSync = true;
    try {
      final response = await widget.api.remoteSyncStatus(incoming: true);
      if (!mounted) return;
      final notification = response['notification'] as Map?;
      final sequence = notification?['sequence'] as int? ?? 0;
      if (sequence > _remoteSyncNotification) {
        _remoteSyncNotification = sequence;
        if (notification?['success'] == true) {
          _refreshAfterDatabaseRestore();
          unawaited(
            widget.api
                .settings()
                .then((settings) {
                  if (mounted) _settingsSaved(settings);
                })
                .catchError((Object _) {}),
          );
        }
        final message = notification?['message'] as String? ?? '';
        if (message.isNotEmpty) {
          ScaffoldMessenger.of(context)
              .showSnackBar(SnackBar(content: Text(message)));
        }
      }
      final approval = response['approval'] as Map?;
      if (approval == null || !mounted) return;
      final approved = await showDialog<bool>(
        context: context,
        builder: (context) => DesktopWindowAlertDialog(
          title: Text(
            _bookmarkText('remoteSyncApprovalTitle', 'Remote Database Sync'),
          ),
          content: Text(approval['message'] as String? ?? ''),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(_bookmarkText('remoteSyncReject', 'Reject')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(_bookmarkText('remoteSyncAllow', 'Allow')),
            ),
          ],
        ),
      );
      if (!mounted) return;
      await widget.api.remoteSyncAction({
        'action': 'decision',
        'sessionId': approval['sessionId'],
        'approved': approved == true,
      });
    } catch (_) {
      // The local backend can be unavailable during startup or shutdown.
    } finally {
      _checkingRemoteSync = false;
    }
  }

  void _refreshAfterDatabaseRestore() {
    setState(() {
      _accounts = widget.api.accounts();
      _bookmarkCategories = _loadBookmarkCategories();
      _bookmarks = _loadFavouriteItems(_favouriteCategory);
      _watchingNow = widget.api.watchingNow(search: _watchingSearch);
      _selectedAccount = null;
      _selectedCategory = null;
      _categories = null;
      _channels = null;
      _additionalChannels.clear();
    });
  }

  void _showAboutDialog() {
    showDialog<void>(
      context: context,
      builder: (context) => DesktopAboutDialog(api: widget.api),
    );
  }

  Future<void> _handleApplicationMenuCall(MethodCall call) async {
    if (call.method == 'showAbout') {
      _showAboutDialog();
      return;
    }
    if (call.method == 'prepareForTermination') {
      await _preparePlayerForTermination();
      _allowWindowClose = true;
      await windowManager.setPreventClose(false);
      return;
    }
    throw MissingPluginException('Unknown application menu action');
  }

  Future<void>? _playerShutdownFuture;
  bool _allowWindowClose = false;

  Future<void> _preparePlayerForTermination() {
    return _playerShutdownFuture ??= _disposePlayerForTermination();
  }

  Future<void> _disposePlayerForTermination() async {
    _playerIdleTimer?.cancel();
    _playerStatsTimer?.cancel();
    _playerStatsAutoHideTimer?.cancel();
    _cancelPlaybackRecovery();
    _playbackGeneration++;
    _activePlaybackResolver = null;

    try {
      await _player.stop();
    } catch (error, stackTrace) {
      debugPrint('[UIPTV] Player stop failed during shutdown: $error');
      debugPrintStack(stackTrace: stackTrace);
    }

    try {
      await _player.dispose();
    } catch (error, stackTrace) {
      debugPrint('[UIPTV] Player disposal failed during shutdown: $error');
      debugPrintStack(stackTrace: stackTrace);
    }

    // media_kit schedules mpv_terminate_destroy five seconds after dispose.
    // Keep the process alive until its native playback thread has exited.
    await Future<void>.delayed(const Duration(seconds: 6));
  }

  @override
  void onWindowClose() {
    if (_allowWindowClose) return;
    unawaited(_closeWindowAfterPlayerShutdown());
  }

  Future<void> _closeWindowAfterPlayerShutdown() async {
    await _preparePlayerForTermination();
    await windowManager.setPreventClose(false);
    _allowWindowClose = true;
    await windowManager.close();
  }

  Future<void> _showBulkImportDialog() async {
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) {
        final size = MediaQuery.sizeOf(dialogContext);
        return DesktopWindowDialog(
          title: _bookmarkText(
            'autoImportBulkAccounts',
            'Import Bulk Accounts',
          ),
          closeLabel: _bookmarkText('commonClose', 'Close'),
          width: _modalExtent(size.width, 0.85),
          height: _modalExtent(size.height, 0.84),
          closeKey: const ValueKey('bulk-import-dialog-close'),
          child: BulkAccountImportScreen(
            api: widget.api,
            onImported: (verificationAccountIds) {
              if (!mounted) return;
              final refreshedAccounts = widget.api.accounts();
              setState(() {
                _accounts = refreshedAccounts;
              });
              if (verificationAccountIds.isEmpty) return;
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (!mounted || !dialogContext.mounted) return;
                Navigator.of(dialogContext).pop();
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (mounted) {
                    unawaited(
                      _showCacheReloadDialog(
                        initialSelectedAccountIds: verificationAccountIds,
                      ),
                    );
                  }
                });
              });
            },
          ),
        );
      },
    );
  }

  Future<void> _showCacheReloadDialog({
    List<String> initialSelectedAccountIds = const [],
  }) async {
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) {
        final size = MediaQuery.sizeOf(dialogContext);
        return DesktopWindowDialog(
          title: _bookmarkText(
            'autoReloadAccountsCache',
            'Reload Accounts Cache',
          ),
          closeLabel: _bookmarkText('commonClose', 'Close'),
          width: _modalExtent(size.width, 0.85),
          height: _modalExtent(size.height, 0.84),
          closeKey: const ValueKey('cache-reload-dialog-close'),
          child: DesktopCacheReloadScreen(
            api: widget.api,
            initialSelectedAccountIds: initialSelectedAccountIds,
            showTitle: false,
          ),
        );
      },
    );
  }

  double _modalExtent(double screenExtent, double fraction) {
    final maximum = math.max(280.0, screenExtent - 48);
    final minimum = math.min(320.0, maximum);
    return (screenExtent * fraction).clamp(minimum, maximum).toDouble();
  }

  void _settingsSaved(Map<String, dynamic> settings) {
    final languageChanged =
        _menuSettings['languageLocale'] != settings['languageLocale'];
    final wasWideView = _wideView;
    final wasEpgEnabled = _menuSettings['epgEnabled'] as bool? ?? false;
    final wideView = settings['wideView'] as bool? ?? _wideView;
    final epgEnabled = settings['epgEnabled'] as bool? ?? false;
    if (!DesktopPlayerLayout.showsPlayerStats(
      wideView: wideView,
      isFullscreen: _playerFullscreen,
      isFloating: _playerFloating,
      isWindowPip: _playerWindowPip,
    )) {
      _hidePlayerStats();
    }
    if (mounted) {
      setState(() {
        _menuSettings = settings;
        _wideView = wideView;
        if (!epgEnabled) {
          _playerGuideRequestGeneration++;
          _playerGuideLoading = false;
          _playerGuide = null;
        }
      });
    }
    if (languageChanged) _loadBookmarkTranslations();
    widget.onThemeModeChanged?.call(
      settings['themeMode'] as String? ?? 'system',
    );
    final uiZoomPercent = settings['uiZoomPercent'];
    if (uiZoomPercent is num) {
      widget.onUiZoomPercentChanged?.call(uiZoomPercent.toInt());
    }
    if (mounted &&
        _showPlayer &&
        epgEnabled &&
        (wasWideView != wideView || !wasEpgEnabled) &&
        (_playerGuideContext != null || _playerGuideBookmarkId != null)) {
      unawaited(_loadPlayerGuide());
    }
  }

  Future<void> _updateMenuSettings(Map<String, dynamic> updates) async {
    if (_menuActionBusy) return;
    final previousSettings = _menuSettings;
    final optimisticSettings = {...previousSettings, ...updates};
    setState(() {
      _menuActionBusy = true;
      _menuSettings = optimisticSettings;
    });
    if (updates.containsKey('themeMode')) {
      widget.onThemeModeChanged?.call(
        optimisticSettings['themeMode'] as String? ?? 'system',
      );
    }
    try {
      final settings = await widget.api.updateSettings(updates);
      if (mounted) _settingsSaved(settings);
    } catch (error) {
      if (mounted) {
        setState(() => _menuSettings = previousSettings);
        if (updates.containsKey('themeMode')) {
          widget.onThemeModeChanged?.call(
            previousSettings['themeMode'] as String? ?? 'system',
          );
        }
      }
      _showMenuError(error);
    } finally {
      if (mounted) setState(() => _menuActionBusy = false);
    }
  }

  Future<void> _togglePlainTextMode() async {
    final enabled = _menuSettings['enableThumbnails'] as bool? ?? true;
    await _updateMenuSettings({'enableThumbnails': !enabled});
  }

  Future<void> _toggleEpg() async {
    final enabled = _menuSettings['epgEnabled'] as bool? ?? false;
    await _updateMenuSettings({'epgEnabled': !enabled});
  }

  Future<void> _cycleThemeMode() async {
    final mode = _menuSettings['themeMode'] as String? ?? 'system';
    final next = switch (mode) {
      'light' => 'dark',
      'dark' => 'system',
      _ => 'light',
    };
    await _updateMenuSettings({'themeMode': next});
  }

  Future<void> _toggleStayOnTop() async {
    final next = !_stayOnTop;
    try {
      await windowManager.setAlwaysOnTop(next);
      if (mounted) setState(() => _stayOnTop = next);
    } catch (error) {
      _showMenuError(error);
    }
  }

  Future<void> _toggleParentalLockAccess() async {
    if (_menuActionBusy) return;
    setState(() => _menuActionBusy = true);
    try {
      final status = await widget.api.filterLockStatus();
      if (status['passwordConfigured'] == true && status['unlocked'] != true) {
        final password = await _askForFilterLockPassword();
        if (password == null) return;
        await widget.api.filterLockAction(
          action: 'unlock',
          currentPassword: password,
        );
      }
      final filters = await widget.api.filterLockFilters();
      final current = filters['restrictionsActive'] as bool? ?? true;
      final saved = await widget.api.updateFilterLockFilters(
        categories: filters['filterCategoriesList'] as String? ?? '',
        channels: filters['filterChannelsList'] as String? ?? '',
        restrictionsActive: !current,
      );
      if (mounted) {
        setState(() {
          _menuSettings = {
            ..._menuSettings,
            'pauseFiltering': !(saved['restrictionsActive'] as bool? ?? true),
          };
        });
        final messageKey = saved['restrictionsActive'] == true
            ? 'autoParentalLockAccessEnabled'
            : 'autoParentalLockAccessDisabled';
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(_bookmarkText(messageKey, 'Saved'))),
        );
      }
    } catch (error) {
      _showMenuError(error);
    } finally {
      if (mounted) setState(() => _menuActionBusy = false);
    }
  }

  Future<String?> _askForFilterLockPassword() async {
    final controller = TextEditingController();
    try {
      return await showDialog<String>(
        context: context,
        builder: (context) => DesktopWindowAlertDialog(
          title: Text(
            _bookmarkText('filterLockUnlockTitle', 'Unlock parental lock'),
          ),
          content: TextField(
            controller: controller,
            autofocus: true,
            obscureText: true,
            decoration: InputDecoration(
              labelText: _bookmarkText(
                'filterLockPasswordPrompt',
                'Parental lock password',
              ),
            ),
            onSubmitted: (value) => Navigator.pop(context, value),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(_bookmarkText('autoCancel', 'Cancel')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, controller.text),
              child: Text(_bookmarkText('commonConfirm', 'Unlock')),
            ),
          ],
        ),
      );
    } finally {
      controller.dispose();
    }
  }

  Future<void> _switchToLightweightMode() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => DesktopWindowAlertDialog(
        title: Text(
          _bookmarkText(
            'configLightweightModeSwitchTitle',
            'Switch to Lightweight Mode',
          ),
        ),
        content: Text(
          _bookmarkText(
            'configLightweightModeSwitchConfirm',
            'Switching to Lightweight Mode will close UIPTV. Restart it to use the lightweight interface. Continue?',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(_bookmarkText('autoCancel', 'Cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(
              _bookmarkText(
                'configLightweightModeSwitchTitle',
                'Switch to Lightweight Mode',
              ),
            ),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await widget.api.updateSettings({'lightweightModeEnabled': true});
      await windowManager.close();
    } catch (error) {
      _showMenuError(error);
    }
  }

  Future<void> _openExternalUrl(String value) async {
    final uri = Uri.tryParse(value);
    if (uri == null || uri.scheme != 'https' || uri.host != 'github.com') {
      return;
    }
    try {
      if (Platform.isMacOS) {
        await Process.start('open', [uri.toString()]);
      } else if (Platform.isWindows) {
        await Process.start('cmd', ['/c', 'start', '', uri.toString()]);
      } else if (Platform.isLinux) {
        await Process.start('xdg-open', [uri.toString()]);
      }
    } catch (error) {
      _showMenuError(error);
    }
  }

  Future<void> _checkForUpdates() async {
    if (_checkingUpdates) return;
    setState(() => _checkingUpdates = true);
    try {
      final about = await widget.api.about();
      final update = await widget.api.checkForUpdates(
        currentVersion: about['version'] as String? ?? '0',
      );
      if (!mounted) return;
      if (!update.isAvailable) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              _bookmarkText(
                'autoYouAreCurrentlyOnTheLatestVersion',
                'You are currently on the latest version.',
              ),
            ),
          ),
        );
        return;
      }
      final download = await showDesktopUpdateAvailableDialog(
        context: context,
        update: update,
        labels: _bookmarkTranslations,
      );
      if (download == true && mounted) await _openExternalUrl(update.url);
    } catch (error) {
      _showMenuError(error);
    } finally {
      if (mounted) setState(() => _checkingUpdates = false);
    }
  }

  void _showMenuError(Object error) {
    if (!mounted) return;
    final message = error is UiptvApiException
        ? error.message
        : error.toString();
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_handleShellHardwareKeyEvent);
    _applicationMenuChannel.setMethodCallHandler(_handleApplicationMenuCall);
    windowManager.addListener(this);
    _player = UiptvPlayer(
      onStateChanged: _refreshPlayerStatus,
      onPlaybackStarted: _onPlaybackStarted,
      onPlaybackFailure: _onPlaybackFailure,
      onPlaybackCompleted: _onPlaybackCompleted,
    );
    _accounts = widget.api.accounts();
    _bookmarkCategories = _loadBookmarkCategories();
    _bookmarks = _loadFavouriteItems(_favouriteCategory);
    _watchingNow = widget.api.watchingNow(search: _watchingSearch);
    _loadPlayerLayoutSettings();
    _loadBookmarkTranslations();
    _remoteSyncPoll = Timer.periodic(
      const Duration(seconds: 2),
      (_) => unawaited(_checkIncomingRemoteSync()),
    );
    if (widget.initialStreamUrl.isNotEmpty) {
      Future<Map<String, dynamic>> resolveInitialStream() async => {
        'url': widget.initialStreamUrl,
      };
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final resolver = resolveInitialStream;
        final generation = _beginPlaybackSource(resolver, live: false);
        unawaited(
          _resolveAndPlaySource(resolver, generation).then<void>(
            (_) {},
            onError: (Object _) {
              if (generation == _playbackGeneration) {
                _showPlaybackRequestError();
              }
            },
          ),
        );
      });
    }
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_handleShellHardwareKeyEvent);
    _applicationMenuChannel.setMethodCallHandler(null);
    windowManager.removeListener(this);
    _playerIdleTimer?.cancel();
    _playerStatsTimer?.cancel();
    _playerStatsAutoHideTimer?.cancel();
    unawaited(_preparePlayerForTermination());
    _playerFocusNode.dispose();
    _streamUrlController.dispose();
    _remoteSyncPoll?.cancel();
    _categorySearchDebounce?.cancel();
    _catalogueSearchController.dispose();
    _accountSearchController.dispose();
    _favouriteSearchController.dispose();
    _bookmarkGridScrollController.dispose();
    _accountGridScrollController.dispose();
    _categoryListScrollController.dispose();
    _channelGridScrollController.dispose();
    super.dispose();
  }

  void _loadBookmarkTranslations() {
    widget.api
        .translations(const [
          'bookmarkRecent',
          'autoSeasonNumber',
          'autoFavoritesEmptyDetail',
          'autoRecentItemsEmptyDetail',
          'autoManageCategories',
          'autoCategoryName',
          'autoAdd',
          'autoAddTo',
          'autoAll',
          'autoBookmark',
          'autoRemoveFromFavorite',
          'autoRemoveBookmark',
          'autoEmbeddedPlayer',
          'configDefaultWebBrowserPlayer',
          'autoPlayer1',
          'autoPlayer2',
          'autoPlayer3',
          ...desktopSettingsMenuTranslationKeys,
          'autoRemove',
          'autoManage',
          'autoCancel',
          'autoClear',
          'commonAll',
          'commonClose',
          'commonConfirm',
          'commonError',
          'commonInfo',
          'commonLoading',
          'commonSearch',
          'configClearRecent',
          'configRecentClearConfirm',
          'configRecentCleared',
          'configRecentClearFailed',
          'autoYouAreCurrentlyOnTheLatestVersion',
          'autoUpdateCheckFailed',
          'autoRemoveFromWatchingNowConfirm',
          'autoUpdateAvailablePrompt',
          'autoUiptvVersion',
          'autoOk',
          'autoEpisodeNumber',
          'autoEpisodes',
          'autoViewEpisodes',
          'autoReloadFromServer',
          'autoRatingPrefix',
          'autoGenrePrefix',
          'autoReleasePrefix',
          'autoWatchingNow',
          'configWideView',
          'autoFit',
          'playerScaleCrop',
          'playerScaleStretch',
          'autoAudioTracksSection',
          'autoSubtitleTracksSection',
          'autoNoAudioTracks',
          'autoNoOptions',
          'commonSystem',
          'commonDisabled',
          'autoPlay',
          'autoAnErrorOccurredDuringPlayback',
          'autoFailedToReconnectAfter5Attempts',
          'autoStop',
          'autoHideThisBar',
          'epgNow',
          'epgNext',
          'epgNoGuide',
          'epgOpenGuide',
          'playerPreviousItem',
          'playerNextItem',
          'autoAccount',
          'autoNewAccount',
          'autoEditManageAccount',
          'autoDeleteAccount',
          'autoTvChannels',
          'autoVod',
          'autoSeries',
          'autoBack',
          'autoCategories',
          'autoNothingFoundFor',
          'autoManageMACAddresses',
          'autoAddMACAddressEsCommaSeparated',
          'autoReloadCache',
          'autoAdd',
          'autoPinAccountOnTop',
          'commonSave',
          'commonConfirm',
          'manageAccountNameMustBeUniquePrompt',
          'manageUserNamePrompt',
          'managePasswordPrompt',
          'manageUrlPrompt',
          'manageEpgPrompt',
          'managePrimaryMacAddressHint',
          'manageMacAddressListPrompt',
          'manageSerialNumberPrompt',
          'manageDeviceId1Prompt',
          'manageDeviceId2Prompt',
          'manageSignaturePrompt',
          'manageM3u8FilePathUrlPrompt',
          'autoBrowse',
          'remoteSyncAllow',
          'remoteSyncReject',
          'remoteSyncApprovalTitle',
          'mobileAccountCredentialsLabel',
          'configClearCache',
          'manageClearAllCachedDataForThisAccount',
          'autoCacheCleared',
          'manageHttpMethodPrompt',
          'manageTimezonePrompt',
          'manageAccountDisableCaching',
          'manageResolveChainAndDeepRedirects',
          'manageWebPlaybackProxy',
          'autoEnableParentalLockAccess',
          'autoDisableParentalLockAccess',
          'autoParentalLockAccessEnabled',
          'autoParentalLockAccessDisabled',
          'autoSettings',
          'autoImportBulkAccounts',
          'autoReloadAccountsCache',
          'autoLogs',
          'autoEnablePlainTextMode',
          'autoDisablePlainTextMode',
          'epgEnableMode',
          'epgDisableMode',
          'autoEnableDarkTheme',
          'autoDisableDarkTheme',
          'autoUseSystemTheme',
          'autoStayOnTop',
          'configLightweightModeSwitchTitle',
          'configLightweightModeSwitchConfirm',
          'autoHelp',
          'autoCheckForUpdates2',
          'autoAbout',
          'filterLockUnlockTitle',
          'filterLockPasswordPrompt',
          'commonConfirm',
          'autoCancel',
          'filterLockStateToggleLabel',
          'autoInputCannotBeEmpty',
          'autoSort',
          'autoSortAccountNameAscending',
          'autoSortAccountNameAscendingCompact',
          'autoSortAccountNameDescending',
          'autoSortAccountNameDescendingCompact',
          'autoSortDefault',
          'autoSortDefaultCompact',
          'autoSortNameAscending',
          'autoSortNameAscendingCompact',
          'autoSortNameDescending',
          'autoSortNameDescendingCompact',
        ])
        .then((translations) {
          if (mounted) {
            setState(() => _bookmarkTranslations = translations);
          }
        })
        .catchError((Object _) {});
  }

  Future<List<UiptvBookmarkCategory>> _loadBookmarkCategories() async {
    final categories = await widget.api.bookmarkCategories();
    _bookmarkCategoryItems = categories;
    if (mounted) setState(() {});
    return categories;
  }

  String _bookmarkText(String key, String fallback) =>
      _bookmarkTranslations[key] ?? fallback;

  Future<List<UiptvBookmarkSummary>> _loadFavouriteItems(String categoryId) {
    if (categoryId == _recentBookmarkCategoryId) {
      return widget.api.recentBookmarks();
    }
    return widget.api.allBookmarks(
      categoryId: categoryId.isEmpty ? null : categoryId,
    );
  }

  Future<void> _clearRecentBookmarks() async {
    try {
      await widget.api.clearRecentBookmarks();
      if (!mounted) return;
      setState(() => _bookmarks = _loadFavouriteItems(_favouriteCategory));
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            _bookmarkText(
              'configRecentCleared',
              'Recently played items cleared',
            ),
          ),
        ),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            _bookmarkText(
              'configRecentClearFailed',
              'An error occurred while clearing recently played items.',
            ),
          ),
        ),
      );
    }
  }

  Future<void> _manageBookmarkCategories(
    List<UiptvBookmarkCategory> initialCategories,
  ) async {
    Future<List<UiptvBookmarkCategory>> reloadCategories() async {
      final updated = await widget.api.bookmarkCategories();
      if (mounted) {
        setState(() {
          _bookmarkCategoryItems = updated;
          _bookmarkCategories = Future.value(updated);
        });
      }
      return updated;
    }

    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => DesktopBookmarkCategoryManagerDialog(
        categories: initialCategories,
        title: _bookmarkText('autoManageCategories', 'Manage Categories'),
        categoriesLabel: _bookmarkText('autoCategories', 'Categories'),
        categoryLabel: _bookmarkText('autoCategoryName', 'Category Name'),
        addLabel: _bookmarkText('autoAdd', 'Add'),
        removeLabel: _bookmarkText('autoRemove', 'Remove'),
        closeLabel: _bookmarkText('commonClose', 'Close'),
        emptyLabel: _bookmarkText('commonNoResults', 'No categories found'),
        onAdd: (name) async {
          await widget.api.addBookmarkCategory(name);
          return reloadCategories();
        },
        onRemove: (id) async {
          await widget.api.deleteBookmarkCategory(id);
          final updated = await reloadCategories();
          if (mounted) {
            setState(() {
              if (_favouriteCategory == id) _favouriteCategory = '';
              _bookmarks = _loadFavouriteItems(_favouriteCategory);
            });
          }
          return updated;
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final desktopContent = DesktopPlayerLayout(
      content: _outlinedPanel(_buildSection()),
      player: _buildPlayerPanel(),
      playerFooter: _buildNarrowPlayerEpgPanel(),
      showPlayer: _showPlayer,
      isFullscreen: _playerFullscreen,
      isFloating: _playerFloating,
      isWindowPip: _playerWindowPip,
      wideView: _wideView,
    );
    return Scaffold(
      extendBodyBehindAppBar: !_playerFullscreen && !_playerWindowPip,
      appBar: _playerFullscreen || _playerWindowPip
          ? null
          : AppBar(
              toolbarHeight: 54,
              backgroundColor: Colors.transparent,
              surfaceTintColor: Colors.transparent,
              titleSpacing: 14,
              title: Row(
                children: [
                  _navigationButton(
                    _DesktopSection.favourites,
                    Icons.favorite,
                    _bookmarkText('autoFavoritesTitle', 'Favourites'),
                  ),
                  _navigationButton(
                    _DesktopSection.accounts,
                    Icons.person,
                    _bookmarkText('autoAccount', 'Accounts'),
                  ),
                  _navigationButton(
                    _DesktopSection.watchingNow,
                    Icons.play_arrow,
                    _bookmarkText('autoWatchingNow', 'Watching'),
                  ),
                ],
              ),
              actions: [_buildSettingsMenu()],
            ),
      body: _playerWindowPip
          ? DesktopWindowDragArea(
              onDragStart: () => unawaited(windowManager.startDragging()),
              child: desktopContent,
            )
          : _playerFullscreen
          ? desktopContent
          : Stack(
              children: [
                Positioned.fill(child: _buildGlassBackdrop(context)),
                Positioned.fill(
                  child: Padding(
                    padding: const EdgeInsets.only(top: 54),
                    child: desktopContent,
                  ),
                ),
              ],
            ),
    );
  }

  Widget _navigationButton(
    _DesktopSection section,
    IconData icon,
    String label,
  ) {
    return DesktopNavigationButton(
      icon: icon,
      label: label,
      selected: _section == section,
      iconOnly: DesktopNavigationButton.usesIconOnlyNavigation(
        MediaQuery.sizeOf(context).width,
      ),
      onPressed: () => setState(() => _section = section),
    );
  }

  Widget _buildSettingsMenu() => DesktopSettingsMenu(
    labels: _bookmarkTranslations,
    pauseFiltering: _menuSettings['pauseFiltering'] as bool? ?? false,
    thumbnailsEnabled: _menuSettings['enableThumbnails'] as bool? ?? true,
    epgEnabled: _menuSettings['epgEnabled'] as bool? ?? false,
    themeMode: _menuSettings['themeMode'] as String? ?? 'system',
    stayOnTop: _stayOnTop,
    enabled: !_menuActionBusy,
    onSelected: _handleSettingsMenuAction,
  );

  void _handleSettingsMenuAction(DesktopSettingsMenuAction action) {
    switch (action) {
      case DesktopSettingsMenuAction.settings:
        unawaited(
          showDesktopSettingsDialog(
            context: context,
            api: widget.api,
            onRestored: _refreshAfterDatabaseRestore,
            onSettingsSaved: _settingsSaved,
          ),
        );
      case DesktopSettingsMenuAction.import:
        unawaited(_showBulkImportDialog());
      case DesktopSettingsMenuAction.cacheReload:
        unawaited(_showCacheReloadDialog());
      case DesktopSettingsMenuAction.logs:
        setState(() => _section = _DesktopSection.logs);
      case DesktopSettingsMenuAction.parentalLock:
        _toggleParentalLockAccess();
      case DesktopSettingsMenuAction.plainTextMode:
        _togglePlainTextMode();
      case DesktopSettingsMenuAction.epg:
        _toggleEpg();
      case DesktopSettingsMenuAction.theme:
        _cycleThemeMode();
      case DesktopSettingsMenuAction.stayOnTop:
        _toggleStayOnTop();
      case DesktopSettingsMenuAction.lightweightMode:
        _switchToLightweightMode();
      case DesktopSettingsMenuAction.help:
        _openExternalUrl(
          'https://github.com/xixogo5105/uiptv/blob/main/GUIDE.md',
        );
      case DesktopSettingsMenuAction.updates:
        _checkForUpdates();
      case DesktopSettingsMenuAction.about:
        _showAboutDialog();
    }
  }

  Widget _outlinedPanel(Widget child) {
    final colorScheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final borderRadius = BorderRadius.circular(14);
    return ClipRRect(
      borderRadius: borderRadius,
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 22, sigmaY: 22),
        child: Material(
          clipBehavior: Clip.antiAlias,
          color: colorScheme.surface.withValues(alpha: isDark ? 0.86 : 0.80),
          shape: RoundedRectangleBorder(
            side: BorderSide(
              color: colorScheme.outlineVariant.withValues(alpha: 0.72),
            ),
            borderRadius: borderRadius,
          ),
          child: child,
        ),
      ),
    );
  }

  Widget _buildGlassBackdrop(BuildContext context) {
    return ColoredBox(color: Theme.of(context).scaffoldBackgroundColor);
  }

  Widget _playerActionButton({
    String? tooltip,
    required VoidCallback? onPressed,
    required Widget icon,
  }) {
    return IconButton(
      tooltip: tooltip,
      onPressed: onPressed,
      color: Colors.white,
      disabledColor: Colors.white38,
      icon: icon,
      iconSize: 17,
      visualDensity: VisualDensity.compact,
      constraints: const BoxConstraints.tightFor(width: 30, height: 30),
      padding: EdgeInsets.zero,
      style: IconButton.styleFrom(
        foregroundColor: Colors.white,
        disabledForegroundColor: Colors.white38,
        hoverColor: const Color(0x24FFFFFF),
        highlightColor: const Color(0x18FFFFFF),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      ),
    );
  }

  Widget _playerAssetButton({
    required String icon,
    String? tooltip,
    required VoidCallback? onPressed,
  }) {
    return _playerActionButton(
      tooltip: tooltip,
      onPressed: onPressed,
      icon: Image.asset(
        'assets/icons/videoPlayer/$icon',
        width: 17,
        height: 17,
        color: Colors.white,
      ),
    );
  }

  void _selectPlayerTrack(Future<void> Function() selectTrack) {
    if (!mounted) return;
    unawaited(() async {
      try {
        await selectTrack();
      } catch (error) {
        _showMenuError(error);
      }
    }());
  }

  void _selectAudioTrack(AudioTrack track) {
    if (_player.player.state.track.audio.id == track.id) return;
    _selectPlayerTrack(() => _player.setAudioTrack(track));
  }

  void _selectSubtitleTrack(SubtitleTrack track) {
    if (_player.player.state.track.subtitle.id == track.id) return;
    _selectPlayerTrack(() => _player.setSubtitleTrack(track));
  }

  Widget _buildPlayerPanel() {
    return _buildPlayerVideoSurface();
  }

  void _togglePlayerGuideOverlay() {
    setState(() {
      _showPlayerGuideOverlay = !_showPlayerGuideOverlay;
      _playerGuidePageOffset = 0;
    });
    if (_showPlayerGuideOverlay && _playerGuide == null) {
      unawaited(_loadPlayerGuide(reportErrors: true));
    }
  }

  List<Map<String, dynamic>> _playerGuideProgrammes() {
    final guide = _playerGuide;
    if (guide == null) return const [];
    final raw = guide['programmes'];
    if (raw is List && raw.isNotEmpty) {
      return raw
          .whereType<Map>()
          .map((item) => Map<String, dynamic>.from(item))
          .toList(growable: false);
    }
    return [
      if (guide['now'] is Map) Map<String, dynamic>.from(guide['now'] as Map),
      if (guide['next'] is Map) Map<String, dynamic>.from(guide['next'] as Map),
    ];
  }

  String _formatProgrammeTime(Map<String, dynamic> item) {
    String shortClock(Object? raw) {
      final parsed = DesktopPlayerStreamInfo.parseProgrammeTime(raw);
      if (parsed != null) return _programmeClock(parsed);
      final text = raw?.toString().trim() ?? '';
      if (text.isEmpty) return '';
      final match = RegExp(r'(\d{2}:\d{2})').firstMatch(text);
      return match?.group(1) ?? text;
    }

    final s = shortClock(_programmeStartValue(item));
    final e = shortClock(_programmeStopValue(item));
    if (s.isNotEmpty && e.isNotEmpty) return '$s – $e';
    return s.isNotEmpty ? s : e;
  }

  String _formatProgrammeDateTime(Map<String, dynamic> item) {
    final start = DesktopPlayerStreamInfo.parseProgrammeTime(
      _programmeStartValue(item),
    );
    final stop = DesktopPlayerStreamInfo.parseProgrammeTime(
      _programmeStopValue(item),
    );
    if (start == null || stop == null) return _formatProgrammeTime(item);

    final localizations = MaterialLocalizations.of(context);
    final startDate = localizations.formatMediumDate(start);
    final stopDate = localizations.formatMediumDate(stop);
    final startClock = _programmeClock(start);
    final stopClock = _programmeClock(stop);
    final sameDate =
        start.year == stop.year &&
        start.month == stop.month &&
        start.day == stop.day;
    if (sameDate) return '$startDate · $startClock – $stopClock';
    return '$startDate $startClock – $stopDate $stopClock';
  }

  Object? _programmeStartValue(Map<String, dynamic> item) =>
      item['start'] ?? item['startTime'] ?? item['startTimestamp'];

  Object? _programmeStopValue(Map<String, dynamic> item) =>
      item['stop'] ?? item['end'] ?? item['endTime'] ?? item['stopTimestamp'];

  String _programmeClock(DateTime value) =>
      '${value.hour.toString().padLeft(2, '0')}:${value.minute.toString().padLeft(2, '0')}';

  double? _programmeProgress(Map<String, dynamic> item) {
    final start = DesktopPlayerStreamInfo.parseProgrammeTime(
      _programmeStartValue(item),
    );
    final stop = DesktopPlayerStreamInfo.parseProgrammeTime(
      _programmeStopValue(item),
    );
    if (start == null || stop == null) return null;
    final total = stop.difference(start).inSeconds;
    if (total <= 0) return null;
    final elapsed = DateTime.now().difference(start).inSeconds;
    return (elapsed / total).clamp(0.0, 1.0);
  }

  Widget? _buildNarrowPlayerEpgPanel() {
    if (!_showPlayer ||
        !DesktopPlayerLayout.showsInlineEpg(
          wideView: _wideView,
          isFullscreen: _playerFullscreen,
          isFloating: _playerFloating,
        ) ||
        _menuSettings['epgEnabled'] != true ||
        (_playerGuideContext == null && _playerGuideBookmarkId == null)) {
      return null;
    }
    final colors = Theme.of(context).colorScheme;
    final programmes = _playerGuideProgrammes();
    final channelTitle =
        (_playerGuide?['channelName'] as String?)?.trim().isNotEmpty == true
        ? (_playerGuide!['channelName'] as String).trim()
        : (_playerGuideChannelName ?? '');

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (channelTitle.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Text(
              channelTitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: colors.onSurfaceVariant,
              ),
            ),
          ),
        if (_playerGuideLoading && programmes.isEmpty)
          const Padding(
            padding: EdgeInsets.all(16),
            child: Center(child: CircularProgressIndicator()),
          )
        else if (programmes.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Text(
              _bookmarkText('epgNoGuide', 'No programme guide available'),
              style: TextStyle(fontSize: 12, color: colors.onSurfaceVariant),
            ),
          )
        else
          Expanded(
            child: ListView.separated(
              itemCount: programmes.length,
              separatorBuilder: (_, _) => const SizedBox(height: 8),
              itemBuilder: (context, index) {
                final item = programmes[index];
                final isNow = index == 0;
                final isNext = index == 1;
                final title = item['title']?.toString() ?? '';
                final description = item['description']?.toString() ?? '';
                final time = _formatProgrammeTime(item);
                final progress = isNow ? _programmeProgress(item) : null;
                return Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: colors.surfaceContainerLow,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: isNow
                          ? colors.primary.withValues(alpha: 0.7)
                          : colors.outlineVariant,
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (isNow || isNext)
                        Container(
                          margin: const EdgeInsets.only(bottom: 4),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: isNow
                                ? colors.primaryContainer
                                : colors.surfaceContainerHigh,
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            isNow
                                ? _bookmarkText('epgNow', 'Now')
                                : _bookmarkText('epgNext', 'Next'),
                            style: TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w700,
                              color: isNow
                                  ? colors.onPrimaryContainer
                                  : colors.onSurfaceVariant,
                            ),
                          ),
                        ),
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      if (time.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(
                          time,
                          style: TextStyle(
                            fontSize: 11,
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                      ],
                      if (progress != null) ...[
                        const SizedBox(height: 6),
                        LinearProgressIndicator(value: progress, minHeight: 3),
                      ],
                      if (description.isNotEmpty) ...[
                        const SizedBox(height: 6),
                        Text(
                          description,
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11.5,
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ],
                  ),
                );
              },
            ),
          ),
      ],
    );
  }

  Widget _buildPlayerGuideOverlay() {
    final colors = Theme.of(context).colorScheme;
    final programmes = _playerGuideProgrammes();
    final channelTitle =
        (_playerGuide?['channelName'] as String?)?.trim().isNotEmpty == true
        ? (_playerGuide!['channelName'] as String).trim()
        : (_playerGuideChannelName ??
              _bookmarkText('epgOpenGuide', 'View Guide'));
    final maxOffset = programmes.length > 3 ? programmes.length - 3 : 0;
    final offset = _playerGuidePageOffset.clamp(0, maxOffset);
    final visible = programmes.skip(offset).take(3).toList(growable: false);

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 780, maxHeight: 340),
        child: Container(
          margin: const EdgeInsets.all(20),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: const Color(0xE016191E),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: const Color(0x33FFFFFF)),
            boxShadow: const [
              BoxShadow(
                color: Color(0x77000000),
                blurRadius: 24,
                offset: Offset(0, 8),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      channelTitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  DesktopCircleCloseButton(
                    tooltip: _bookmarkText('commonClose', 'Close'),
                    onPressed: () =>
                        setState(() => _showPlayerGuideOverlay = false),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              if (_playerGuideLoading && programmes.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 36),
                  child: Center(child: CircularProgressIndicator()),
                )
              else if (visible.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 28),
                  child: Center(
                    child: Text(
                      _bookmarkText(
                        'epgNoGuide',
                        'No programme guide available',
                      ),
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 13,
                      ),
                    ),
                  ),
                )
              else
                Flexible(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (var i = 0; i < visible.length; i++) ...[
                        if (i > 0) const SizedBox(width: 10),
                        Expanded(
                          child: _buildOverlayProgrammeCard(
                            visible[i],
                            globalIndex: offset + i,
                            accent: colors.primary,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              if (programmes.length > 3) ...[
                const SizedBox(height: 10),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    IconButton(
                      onPressed: offset > 0
                          ? () => setState(
                              () => _playerGuidePageOffset = offset - 1,
                            )
                          : null,
                      icon: const Icon(Icons.chevron_left, size: 18),
                      color: Colors.white,
                      disabledColor: Colors.white30,
                      constraints: const BoxConstraints.tightFor(
                        width: 28,
                        height: 28,
                      ),
                      padding: EdgeInsets.zero,
                    ),
                    const SizedBox(width: 4),
                    TextButton(
                      onPressed: offset == 0
                          ? null
                          : () => setState(() => _playerGuidePageOffset = 0),
                      style: TextButton.styleFrom(
                        foregroundColor: Colors.white,
                        minimumSize: const Size(0, 28),
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                      ),
                      child: Text(
                        _bookmarkText('epgNow', 'Now'),
                        style: const TextStyle(fontSize: 12),
                      ),
                    ),
                    const SizedBox(width: 4),
                    IconButton(
                      onPressed: offset < maxOffset
                          ? () => setState(
                              () => _playerGuidePageOffset = offset + 1,
                            )
                          : null,
                      icon: const Icon(Icons.chevron_right, size: 18),
                      color: Colors.white,
                      disabledColor: Colors.white30,
                      constraints: const BoxConstraints.tightFor(
                        width: 28,
                        height: 28,
                      ),
                      padding: EdgeInsets.zero,
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildOverlayProgrammeCard(
    Map<String, dynamic> item, {
    required int globalIndex,
    required Color accent,
  }) {
    final isNow = globalIndex == 0;
    final isNext = globalIndex == 1;
    final title = item['title']?.toString() ?? '';
    final description = item['description']?.toString() ?? '';
    final time = _formatProgrammeDateTime(item);
    final progress = isNow ? _programmeProgress(item) : null;
    final badge = isNow
        ? _bookmarkText('epgNow', 'Now')
        : isNext
        ? _bookmarkText('epgNext', 'Next')
        : time;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFF1F2329),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: isNow
              ? accent.withValues(alpha: 0.85)
              : const Color(0x26FFFFFF),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (badge.isNotEmpty)
            Container(
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
              decoration: BoxDecoration(
                color: isNow ? accent : const Color(0xFF31363F),
                borderRadius: BorderRadius.circular(5),
              ),
              child: Text(
                badge,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 10.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          Text(
            title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 13.5,
              fontWeight: FontWeight.w600,
            ),
          ),
          if (time.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              time,
              style: const TextStyle(color: Colors.white60, fontSize: 11),
            ),
          ],
          if (progress != null) ...[
            const SizedBox(height: 6),
            LinearProgressIndicator(
              value: progress,
              minHeight: 3,
              backgroundColor: Colors.white12,
              valueColor: AlwaysStoppedAnimation<Color>(accent),
            ),
          ],
          if (description.isNotEmpty) ...[
            const SizedBox(height: 8),
            Expanded(
              child: SingleChildScrollView(
                child: Text(
                  description,
                  style: const TextStyle(
                    color: Colors.white70,
                    fontSize: 11.5,
                    height: 1.35,
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildPlayerVideoSurface() {
    final isOnDemand = DesktopPlayerLayout.showsTimeline(
      mode: _playerChannelMode,
    );
    final guideSummary = isOnDemand
        ? ''
        : DesktopPlayerStreamInfo.guideSummary(_playerGuide);
    final guideChannelName =
        _playerGuide?['channelName']?.toString().trim() ?? '';
    final streamTitle = _playerGuideChannelName?.trim().isNotEmpty == true
        ? _playerGuideChannelName!.trim()
        : guideChannelName;
    final decoderMode = _player.decoderMode;
    final streamDetails = DesktopPlayerStreamInfo.build(
      width: _player.videoWidth,
      height: _player.videoHeight,
      frameRate: _player.videoFrameRate,
      videoCodec: _player.videoCodec,
      audioCodec: _player.audioCodec,
      decoderMode: decoderMode,
    );
    final streamDetailsWithoutDecoder =
        decoderMode != null && streamDetails.endsWith(' $decoderMode')
        ? streamDetails.substring(
            0,
            streamDetails.length - decoderMode.length - 1,
          )
        : streamDetails;
    final totalMs = _player.duration.inMilliseconds;
    final currentMs = _player.position.inMilliseconds.clamp(
      0,
      totalMs > 0 ? totalMs : 1,
    );
    String clock(Duration value) {
      final minutes = value.inMinutes;
      final seconds = value.inSeconds % 60;
      return '$minutes:${seconds.toString().padLeft(2, '0')}';
    }

    final aspectIcon = switch (_aspectRatioMode) {
      1 => 'video-scale-crop.png',
      2 => 'video-scale-stretch.png',
      _ => 'video-scale-fit.png',
    };
    final aspectTooltip = switch (_aspectRatioMode) {
      1 => _bookmarkText('playerScaleCrop', 'Crop'),
      2 => _bookmarkText('playerScaleStretch', 'Stretch'),
      _ => _bookmarkText('autoFit', 'Fit'),
    };

    return Material(
      color: Colors.black,
      clipBehavior: Clip.antiAlias,
      elevation: _playerFullscreen ? 0 : 12,
      shadowColor: Colors.black45,
      borderRadius: BorderRadius.circular(_playerFullscreen ? 0 : 12),
      child: Focus(
        focusNode: _playerFocusNode,
        onKeyEvent: _handlePlayerKeyEvent,
        child: MouseRegion(
          onEnter: (_) => _handlePlayerPointerEnter(),
          onHover: (event) => _handlePlayerPointerActivity(event.position),
          onExit: (_) {
            _playerIdleTimer?.cancel();
            _playerControlsHovered = false;
            if (_playerHovered) setState(() => _playerHovered = false);
          },
          child: Listener(
            onPointerHover: (event) =>
                _handlePlayerPointerActivity(event.position),
            onPointerMove: (event) =>
                _handlePlayerPointerActivity(event.position),
            onPointerDown: (event) =>
                _handlePlayerPointerActivity(event.position),
            onPointerSignal: (event) {
              if (event is PointerScrollEvent &&
                  event.scrollDelta.dy.abs() >= 0.01) {
                _adjustPlayerVolume(event.scrollDelta.dy < 0 ? 5 : -5);
                _handlePlayerPointerActivity(event.position);
              }
            },
            child: Stack(
              children: [
                Positioned.fill(
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTapDown: (_) {
                      _playerFocusNode.requestFocus();
                      _handlePlayerPointerActivity();
                    },
                    onDoubleTap: _togglePlayerFullscreen,
                    onSecondaryTap: () {
                      _playerFocusNode.requestFocus();
                      _revealPlayerControls();
                    },
                    child: Video(
                      controller: _player.controller,
                      controls: NoVideoControls,
                      fit: switch (_aspectRatioMode) {
                        1 => BoxFit.cover,
                        2 => BoxFit.fill,
                        _ => BoxFit.contain,
                      },
                    ),
                  ),
                ),
                if (_playbackLoading)
                  const Positioned(
                    top: 12,
                    right: 12,
                    child: IgnorePointer(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: Color(0xB3000000),
                          borderRadius: BorderRadius.all(Radius.circular(18)),
                        ),
                        child: Padding(
                          padding: EdgeInsets.all(8),
                          child: SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                if (_showPlayerStats && _canShowPlayerStats)
                  _buildPlayerStatsOverlay(),
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: Padding(
                    padding: const EdgeInsets.all(8),
                    child: LayoutBuilder(
                      builder: (context, playerConstraints) {
                        final showSeekButtonsInToolbar =
                            DesktopPlayerLayout.showsSeekButtonsInToolbar(
                              mode: _playerChannelMode,
                              playerWidth: playerConstraints.maxWidth,
                            );
                        final showSeekButtonsBesideTimeline =
                            DesktopPlayerLayout.showsSeekButtonsBesideTimeline(
                              mode: _playerChannelMode,
                              playerWidth: playerConstraints.maxWidth,
                            );
                        final controlBarMaxWidth =
                            DesktopPlayerLayout.controlBarMaxWidth(
                              playerWidth: playerConstraints.maxWidth,
                              wideView: _wideView,
                              isFullscreen: _playerFullscreen,
                              isFloating: _playerFloating,
                            );
                        return Align(
                          alignment: Alignment.bottomCenter,
                          child: ConstrainedBox(
                            constraints: BoxConstraints(
                              maxWidth: controlBarMaxWidth,
                            ),
                            child: AnimatedOpacity(
                              opacity: _playerHovered && !_playerControlsHidden
                                  ? 1
                                  : 0,
                              duration: const Duration(milliseconds: 160),
                              child: MouseRegion(
                                key: _playerControlsMouseRegionKey,
                                onEnter: (_) => _handlePlayerControlsEnter(),
                                onExit: (_) => _handlePlayerControlsExit(),
                                child: IgnorePointer(
                                  ignoring:
                                      !_playerHovered || _playerControlsHidden,
                                  child: ClipRRect(
                                    borderRadius: BorderRadius.circular(12),
                                    child: BackdropFilter(
                                      filter: ImageFilter.blur(
                                        sigmaX: 14,
                                        sigmaY: 14,
                                      ),
                                      child: Container(
                                        width: double.infinity,
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 12,
                                          vertical: 5,
                                        ),
                                        decoration: BoxDecoration(
                                          color: const Color(0xAA1A1D20),
                                          border: Border.all(
                                            color: const Color(0x30FFFFFF),
                                          ),
                                          borderRadius: BorderRadius.circular(
                                            12,
                                          ),
                                          boxShadow: const [
                                            BoxShadow(
                                              color: Color(0x55000000),
                                              blurRadius: 16,
                                              offset: Offset(0, 6),
                                            ),
                                          ],
                                        ),
                                        child: Column(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            if (guideSummary.isNotEmpty)
                                              SizedBox(
                                                width: double.infinity,
                                                child: Text(
                                                  guideSummary,
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: const TextStyle(
                                                    color: Colors.white70,
                                                    fontSize: 12,
                                                    height: 1.15,
                                                  ),
                                                ),
                                              ),
                                            if (streamTitle.isNotEmpty ||
                                                streamDetailsWithoutDecoder
                                                    .isNotEmpty ||
                                                decoderMode != null)
                                              SizedBox(
                                                width: double.infinity,
                                                child: RichText(
                                                  maxLines: 2,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  text: TextSpan(
                                                    style:
                                                        DefaultTextStyle.of(
                                                          context,
                                                        ).style.copyWith(
                                                          color: Colors.white,
                                                          fontSize: 12,
                                                        ),
                                                    children: [
                                                      if (!isOnDemand &&
                                                          streamTitle
                                                              .isNotEmpty)
                                                        const WidgetSpan(
                                                          alignment:
                                                              PlaceholderAlignment
                                                                  .middle,
                                                          child: Padding(
                                                            padding:
                                                                EdgeInsets.only(
                                                                  right: 6,
                                                                ),
                                                            child: DecoratedBox(
                                                              decoration:
                                                                  BoxDecoration(
                                                                    color: Color(
                                                                      0xFF55D98B,
                                                                    ),
                                                                    shape: BoxShape
                                                                        .circle,
                                                                  ),
                                                              child: SizedBox(
                                                                width: 7,
                                                                height: 7,
                                                              ),
                                                            ),
                                                          ),
                                                        ),
                                                      if (streamTitle
                                                          .isNotEmpty)
                                                        TextSpan(
                                                          text: streamTitle,
                                                          style:
                                                              const TextStyle(
                                                                color: Colors
                                                                    .white,
                                                                fontSize: 12,
                                                                height: 1.15,
                                                                fontWeight:
                                                                    FontWeight
                                                                        .w700,
                                                              ),
                                                        ),
                                                      if (streamTitle
                                                              .isNotEmpty &&
                                                          (streamDetailsWithoutDecoder
                                                                  .isNotEmpty ||
                                                              decoderMode !=
                                                                  null))
                                                        const TextSpan(
                                                          text: '  ',
                                                        ),
                                                      if (streamDetailsWithoutDecoder
                                                          .isNotEmpty)
                                                        TextSpan(
                                                          text:
                                                              streamDetailsWithoutDecoder,
                                                          style:
                                                              const TextStyle(
                                                                color: Colors
                                                                    .white70,
                                                                fontSize: 8,
                                                                height: 1.15,
                                                              ),
                                                        ),
                                                      if (streamDetailsWithoutDecoder
                                                              .isNotEmpty &&
                                                          decoderMode != null)
                                                        const TextSpan(
                                                          text: ' ',
                                                        ),
                                                      if (decoderMode != null)
                                                        TextSpan(
                                                          text: decoderMode,
                                                          style: TextStyle(
                                                            color:
                                                                decoderMode ==
                                                                    'HW'
                                                                ? const Color(
                                                                    0xFF55D98B,
                                                                  )
                                                                : const Color(
                                                                    0xFFFF5F6D,
                                                                  ),
                                                            fontSize: 8,
                                                            height: 1.15,
                                                            fontWeight:
                                                                FontWeight.w700,
                                                          ),
                                                        ),
                                                    ],
                                                  ),
                                                ),
                                              ),
                                            Row(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.center,
                                              children: [
                                                _playerAssetButton(
                                                  icon: _player.playing
                                                      ? 'pause.png'
                                                      : 'play.png',
                                                  tooltip: _player.playing
                                                      ? null
                                                      : _bookmarkText(
                                                          'autoPlay',
                                                          'Play',
                                                        ),
                                                  onPressed: _player.playing
                                                      ? _player.pause
                                                      : _player.play,
                                                ),
                                                _playerAssetButton(
                                                  icon: 'stop.png',
                                                  tooltip: _bookmarkText(
                                                    'autoStop',
                                                    'Stop',
                                                  ),
                                                  onPressed: _closePlayer,
                                                ),
                                                if (DesktopPlayerLayout.showsChannelNavigation(
                                                  queueLength:
                                                      _playerNavigationQueueLength,
                                                ))
                                                  _playerActionButton(
                                                    tooltip: _bookmarkText(
                                                      'playerPreviousItem',
                                                      'Previous item',
                                                    ),
                                                    onPressed:
                                                        !_playerChannelNavigationBusy &&
                                                            DesktopPlayerLayout.canNavigateChannel(
                                                              currentIndex:
                                                                  _playerNavigationIndex,
                                                              queueLength:
                                                                  _playerNavigationQueueLength,
                                                              next: false,
                                                            )
                                                        ? () =>
                                                              _navigatePlayerChannel(
                                                                -1,
                                                              )
                                                        : null,
                                                    icon: const Icon(
                                                      Icons.skip_previous,
                                                    ),
                                                  ),
                                                if (DesktopPlayerLayout.showsChannelNavigation(
                                                  queueLength:
                                                      _playerNavigationQueueLength,
                                                ))
                                                  _playerActionButton(
                                                    tooltip: _bookmarkText(
                                                      'playerNextItem',
                                                      'Next item',
                                                    ),
                                                    onPressed:
                                                        !_playerChannelNavigationBusy &&
                                                            DesktopPlayerLayout.canNavigateChannel(
                                                              currentIndex:
                                                                  _playerNavigationIndex,
                                                              queueLength:
                                                                  _playerNavigationQueueLength,
                                                              next: true,
                                                            )
                                                        ? () =>
                                                              _navigatePlayerChannel(
                                                                1,
                                                              )
                                                        : null,
                                                    icon: const Icon(
                                                      Icons.skip_next,
                                                    ),
                                                  ),
                                                if (showSeekButtonsInToolbar)
                                                  _playerAssetButton(
                                                    icon: 'reverse-rewind.png',
                                                    onPressed: () =>
                                                        _player.seekBy(
                                                          const Duration(
                                                            seconds: -15,
                                                          ),
                                                        ),
                                                  ),
                                                if (showSeekButtonsInToolbar)
                                                  _playerAssetButton(
                                                    icon: 'fast-forward.png',
                                                    onPressed: () =>
                                                        _player.seekBy(
                                                          const Duration(
                                                            seconds: 15,
                                                          ),
                                                        ),
                                                  ),
                                                _playerAssetButton(
                                                  icon: _repeatEnabled
                                                      ? 'repeat-on.png'
                                                      : 'repeat-off.png',
                                                  onPressed: _toggleRepeat,
                                                ),
                                                _playerAssetButton(
                                                  icon: 'reload.png',
                                                  onPressed:
                                                      _reloadPlayerSource,
                                                ),
                                                _playerAssetButton(
                                                  icon: _playerFullscreen
                                                      ? 'fullscreen-exit.png'
                                                      : 'fullscreen.png',
                                                  onPressed:
                                                      _togglePlayerFullscreen,
                                                ),
                                                _playerAssetButton(
                                                  icon: _playerFloating
                                                      ? 'picture-in-picture-exit.png'
                                                      : 'picture-in-picture.png',
                                                  onPressed:
                                                      _toggleFloatingPlayer,
                                                ),
                                                if (controlBarMaxWidth >= 520)
                                                  const Spacer()
                                                else
                                                  const SizedBox(width: 6),
                                                _playerAssetButton(
                                                  icon: _playerMuted
                                                      ? 'mute-on.png'
                                                      : 'mute-off.png',
                                                  onPressed: _togglePlayerMute,
                                                ),
                                                SizedBox(
                                                  width: 84,
                                                  height: 28,
                                                  child: Overlay.wrap(
                                                    alwaysSizeToContent: true,
                                                    clipBehavior: Clip.none,
                                                    child: SliderTheme(
                                                      data:
                                                          SliderTheme.of(
                                                            context,
                                                          ).copyWith(
                                                            trackHeight: 3,
                                                            thumbShape:
                                                                const RoundSliderThumbShape(
                                                                  enabledThumbRadius:
                                                                      5,
                                                                ),
                                                            overlayShape:
                                                                SliderComponentShape
                                                                    .noOverlay,
                                                            activeTrackColor:
                                                                Theme.of(
                                                                      context,
                                                                    )
                                                                    .colorScheme
                                                                    .primary,
                                                            thumbColor:
                                                                Colors.white,
                                                            inactiveTrackColor:
                                                                Colors.white24,
                                                          ),
                                                      child: Slider(
                                                        value: _volume,
                                                        min: 0,
                                                        max: 100,
                                                        onChanged:
                                                            _setPlayerVolume,
                                                      ),
                                                    ),
                                                  ),
                                                ),
                                                const SizedBox(width: 4),
                                                _playerActionButton(
                                                  tooltip: _bookmarkText(
                                                    'configWideView',
                                                    'Wide View',
                                                  ),
                                                  onPressed: _toggleWideView,
                                                  icon: Icon(
                                                    _wideView
                                                        ? Icons.view_sidebar
                                                        : Icons.view_column,
                                                  ),
                                                ),
                                                _playerAssetButton(
                                                  icon: aspectIcon,
                                                  tooltip: aspectTooltip,
                                                  onPressed: _toggleAspectRatio,
                                                ),
                                                DesktopPlayerTrackControls(
                                                  tracks: _player.tracks,
                                                  selectedAudioTrack: _player
                                                      .player
                                                      .state
                                                      .track
                                                      .audio,
                                                  selectedSubtitleTrack: _player
                                                      .player
                                                      .state
                                                      .track
                                                      .subtitle,
                                                  audioLabel: _bookmarkText(
                                                    'autoAudioTracksSection',
                                                    'Audio',
                                                  ),
                                                  subtitleLabel: _bookmarkText(
                                                    'autoSubtitleTracksSection',
                                                    'Subtitles',
                                                  ),
                                                  disabledLabel: _bookmarkText(
                                                    'commonDisabled',
                                                    'Disabled',
                                                  ),
                                                  selectionInProgress: false,
                                                  audioTrackSelected:
                                                      _selectAudioTrack,
                                                  subtitleTrackSelected:
                                                      _selectSubtitleTrack,
                                                ),
                                                _playerAssetButton(
                                                  icon: 'arrow-down.png',
                                                  tooltip: _bookmarkText(
                                                    'autoHideThisBar',
                                                    'Hide this bar',
                                                  ),
                                                  onPressed:
                                                      _hidePlayerControls,
                                                ),
                                                if (DesktopPlayerLayout.showsEpgControl(
                                                      wideView: _wideView,
                                                      isFullscreen:
                                                          _playerFullscreen,
                                                      isFloating:
                                                          _playerFloating,
                                                    ) &&
                                                    _menuSettings['epgEnabled'] ==
                                                        true &&
                                                    (_playerGuideContext !=
                                                            null ||
                                                        _playerGuideBookmarkId !=
                                                            null))
                                                  _playerActionButton(
                                                    tooltip: _bookmarkText(
                                                      'epgOpenGuide',
                                                      'View Guide',
                                                    ),
                                                    onPressed:
                                                        _togglePlayerGuideOverlay,
                                                    icon: Icon(
                                                      _showPlayerGuideOverlay
                                                          ? Icons.article
                                                          : Icons
                                                                .article_outlined,
                                                    ),
                                                  ),
                                              ],
                                            ),
                                            if (isOnDemand)
                                              Row(
                                                children: [
                                                  if (DesktopPlayerLayout.showsChannelNavigation(
                                                    queueLength:
                                                        _playerNavigationQueueLength,
                                                  ))
                                                    _playerActionButton(
                                                      tooltip: _bookmarkText(
                                                        'playerPreviousItem',
                                                        'Previous episode',
                                                      ),
                                                      onPressed:
                                                          DesktopPlayerLayout.canNavigateChannel(
                                                            currentIndex:
                                                                _playerNavigationIndex,
                                                            queueLength:
                                                                _playerNavigationQueueLength,
                                                            next: false,
                                                          )
                                                          ? () =>
                                                                _navigatePlayerChannel(
                                                                  -1,
                                                                )
                                                          : null,
                                                      icon: const Icon(
                                                        Icons.skip_previous,
                                                      ),
                                                    ),
                                                  if (showSeekButtonsBesideTimeline)
                                                    _playerAssetButton(
                                                      icon:
                                                          'reverse-rewind.png',
                                                      onPressed: () =>
                                                          _player.seekBy(
                                                            const Duration(
                                                              seconds: -15,
                                                            ),
                                                          ),
                                                    ),
                                                  if (showSeekButtonsBesideTimeline)
                                                    _playerAssetButton(
                                                      icon: 'fast-forward.png',
                                                      onPressed: () =>
                                                          _player.seekBy(
                                                            const Duration(
                                                              seconds: 15,
                                                            ),
                                                          ),
                                                    ),
                                                  Text(
                                                    clock(_player.position),
                                                    style: const TextStyle(
                                                      color: Colors.white,
                                                      fontSize: 10,
                                                    ),
                                                  ),
                                                  Expanded(
                                                    child: Overlay.wrap(
                                                      alwaysSizeToContent: true,
                                                      clipBehavior: Clip.none,
                                                      child: Slider(
                                                        value: currentMs
                                                            .toDouble(),
                                                        min: 0,
                                                        max: totalMs > 0
                                                            ? totalMs.toDouble()
                                                            : 1,
                                                        onChanged: totalMs <= 0
                                                            ? null
                                                            : (
                                                                value,
                                                              ) => _player.seek(
                                                                Duration(
                                                                  milliseconds:
                                                                      value
                                                                          .round(),
                                                                ),
                                                              ),
                                                      ),
                                                    ),
                                                  ),
                                                  Text(
                                                    totalMs > 0
                                                        ? clock(
                                                            _player.duration,
                                                          )
                                                        : '--:--',
                                                    style: const TextStyle(
                                                      color: Colors.white,
                                                      fontSize: 10,
                                                    ),
                                                  ),
                                                  if (DesktopPlayerLayout.showsChannelNavigation(
                                                    queueLength:
                                                        _playerNavigationQueueLength,
                                                  ))
                                                    _playerActionButton(
                                                      tooltip: _bookmarkText(
                                                        'playerNextItem',
                                                        'Next episode',
                                                      ),
                                                      onPressed:
                                                          DesktopPlayerLayout.canNavigateChannel(
                                                            currentIndex:
                                                                _playerNavigationIndex,
                                                            queueLength:
                                                                _playerNavigationQueueLength,
                                                            next: true,
                                                          )
                                                          ? () =>
                                                                _navigatePlayerChannel(
                                                                  1,
                                                                )
                                                          : null,
                                                      icon: const Icon(
                                                        Icons.skip_next,
                                                      ),
                                                    ),
                                                ],
                                              ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ),
                if (_showPlayerGuideOverlay &&
                    _menuSettings['epgEnabled'] == true &&
                    DesktopPlayerLayout.showsEpgControl(
                      wideView: _wideView,
                      isFullscreen: _playerFullscreen,
                      isFloating: _playerFloating,
                    ))
                  Positioned.fill(child: _buildPlayerGuideOverlay()),
              ],
            ),
          ),
        ),
      ),
    );
  }

  KeyEventResult _handlePlayerKeyEvent(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final volumeChange = desktopPlayerVolumeChangeForKeyEvent(event);
    if (volumeChange != null) {
      _adjustPlayerVolume(volumeChange);
      unawaited(SystemSound.play(SystemSoundType.alert));
      return KeyEventResult.handled;
    }
    if (event.logicalKey == LogicalKeyboardKey.keyF) {
      _togglePlayerFullscreen();
    } else if (event.logicalKey == LogicalKeyboardKey.keyM) {
      _togglePlayerMute();
    } else if (event.logicalKey == LogicalKeyboardKey.keyB) {
      _revealPlayerControls();
    } else if (event.logicalKey == LogicalKeyboardKey.escape &&
        _showPlayerGuideOverlay) {
      setState(() => _showPlayerGuideOverlay = false);
    } else if (event.logicalKey == LogicalKeyboardKey.escape &&
        _playerFullscreen) {
      _togglePlayerFullscreen();
    } else {
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  bool _handleShellHardwareKeyEvent(KeyEvent event) {
    if (!desktopPlayerStatsToggleForKeyEvent(event) ||
        !_canShowPlayerStats ||
        _isTextInputFocused()) {
      return false;
    }
    _togglePlayerStats();
    return true;
  }

  bool get _canShowPlayerStats =>
      _showPlayer &&
      DesktopPlayerLayout.showsPlayerStats(
        wideView: _wideView,
        isFullscreen: _playerFullscreen,
        isFloating: _playerFloating,
        isWindowPip: _playerWindowPip,
      );

  bool _isTextInputFocused() {
    for (
      var node = FocusManager.instance.primaryFocus;
      node != null;
      node = node.parent
    ) {
      final focusContext = node.context;
      if (focusContext == null) continue;
      if (focusContext.widget is EditableText ||
          focusContext.findAncestorWidgetOfExactType<EditableText>() != null) {
        return true;
      }
    }
    return false;
  }

  void _togglePlayerStats() {
    if (!_canShowPlayerStats) return;
    if (_showPlayerStats) {
      _hidePlayerStats();
      return;
    }
    _playerStatsTimer?.cancel();
    _playerStatsAutoHideTimer?.cancel();
    setState(() {
      _showPlayerStats = true;
    });
    unawaited(_refreshPlayerStats());
    _playerStatsTimer = Timer.periodic(
      const Duration(seconds: 1),
      (_) => unawaited(_refreshPlayerStats()),
    );
    _playerStatsAutoHideTimer = Timer(
      const Duration(seconds: 15),
      _hidePlayerStats,
    );
  }

  void _hidePlayerStats() {
    _playerStatsTimer?.cancel();
    _playerStatsTimer = null;
    _playerStatsAutoHideTimer?.cancel();
    _playerStatsAutoHideTimer = null;
    if (!_showPlayerStats) return;
    if (mounted) {
      setState(() {
        _showPlayerStats = false;
        _playerStats = const {};
      });
    } else {
      _showPlayerStats = false;
      _playerStats = const {};
    }
  }

  Future<void> _refreshPlayerStats() async {
    if (_playerStatsReadInFlight || !_showPlayerStats) return;
    _playerStatsReadInFlight = true;
    try {
      final values = await _player.readMpvStats();
      if (mounted && _showPlayerStats) setState(() => _playerStats = values);
    } finally {
      _playerStatsReadInFlight = false;
    }
  }

  Widget _buildPlayerStatsOverlay() {
    final maxHeight = MediaQuery.sizeOf(context).height * 0.72;
    return Positioned(
      top: 16,
      left: 16,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: 480, maxHeight: maxHeight),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: const Color(0xD9000000),
            border: Border.all(color: const Color(0x66FFFFFF)),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 12, 14),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text(
                      'mpv',
                      style: TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w700,
                        fontSize: 15,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      _bookmarkText('commonInfo', 'Information'),
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 13,
                      ),
                    ),
                    DesktopCircleCloseButton(
                      tooltip: _bookmarkText('commonClose', 'Close'),
                      onPressed: _hidePlayerStats,
                    ),
                  ],
                ),
                Flexible(
                  child: SingleChildScrollView(
                    child: SelectableText(
                      _playerStats.isEmpty
                          ? _bookmarkText('commonLoading', 'Loading...')
                          : _playerStats.entries
                                .map((entry) => '${entry.key}: ${entry.value}')
                                .join('\n'),
                      style: const TextStyle(
                        color: Colors.white,
                        fontFamily: 'monospace',
                        fontSize: 13,
                        height: 1.4,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _setPlayerVolume(double value) {
    final next = value.clamp(0, 100).toDouble();
    setState(() => _volume = next);
    unawaited(_player.setVolume(next));
  }

  void _togglePlayerMute() {
    setState(() => _playerMuted = !_playerMuted);
    unawaited(_player.setMuted(_playerMuted));
  }

  void _adjustPlayerVolume(double change) {
    _setPlayerVolume(_volume + change);
  }

  void _handlePlayerPointerActivity([Offset? globalPosition]) {
    if (!_showPlayer) return;
    if (globalPosition != null) {
      _playerControlsHovered = _playerControlsContain(globalPosition);
    }
    final activity = DesktopPlayerHoverPolicy.onPointerActivity(
      controlsManuallyHidden: _playerControlsHidden,
      pointerOverControls: _playerControlsHovered,
    );
    if (!activity.revealControls) return;
    _playerIdleTimer?.cancel();
    if (!_playerHovered) setState(() => _playerHovered = true);
    if (!activity.scheduleIdleHide) return;
    _playerIdleTimer = Timer(const Duration(seconds: 5), () {
      if (!mounted || _playerControlsHidden || _playerControlsHovered) return;
      setState(() => _playerHovered = false);
    });
  }

  void _handlePlayerPointerEnter() {
    _playerControlsHovered = false;
    _handlePlayerPointerActivity();
  }

  bool _playerControlsContain(Offset globalPosition) {
    final renderObject = _playerControlsMouseRegionKey.currentContext
        ?.findRenderObject();
    if (renderObject is! RenderBox || !renderObject.hasSize) return false;
    final topLeft = renderObject.localToGlobal(Offset.zero);
    return (topLeft & renderObject.size).contains(globalPosition);
  }

  void _handlePlayerControlsEnter() {
    _playerControlsHovered = true;
    _handlePlayerPointerActivity();
  }

  void _handlePlayerControlsExit() {
    _playerControlsHovered = false;
    _handlePlayerPointerActivity();
  }

  void _revealPlayerControls() {
    setState(() {
      _playerControlsHidden = false;
      _playerHovered = true;
    });
    _handlePlayerPointerActivity();
  }

  void _hidePlayerControls() {
    _playerIdleTimer?.cancel();
    setState(() {
      _playerControlsHidden = true;
      _playerHovered = false;
    });
  }

  Widget _buildSection() {
    switch (_section) {
      case _DesktopSection.accounts:
        return _buildAccountBrowser();
      case _DesktopSection.settings:
        return DesktopSettingsScreen(
          api: widget.api,
          onRestored: _refreshAfterDatabaseRestore,
          onSettingsSaved: _settingsSaved,
        );
      case _DesktopSection.favourites:
        return FutureBuilder<List<UiptvBookmarkCategory>>(
          future: _bookmarkCategories,
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) {
              return const Center(child: CircularProgressIndicator());
            }
            if (snapshot.hasError) {
              return _error(snapshot.error);
            }
            final categories = snapshot.data ?? const [];
            final categoryOptions = <UiptvBookmarkCategory>[
              UiptvBookmarkCategory(
                id: _recentBookmarkCategoryId,
                name: _bookmarkText('bookmarkRecent', 'Recent'),
              ),
              ...categories,
              UiptvBookmarkCategory(
                id: '',
                name: _bookmarkText('commonAll', 'All'),
              ),
            ];
            return Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
                  child: Row(
                    children: [
                      Expanded(
                        child: DesktopBookmarkCategorySelector(
                          categories: categoryOptions,
                          selectedCategoryId: _favouriteCategory,
                          onSelected: (category) => setState(() {
                            _favouriteCategory = category.id;
                            _selectedBookmarkDbIds.clear();
                            _highlightedBookmarkDbId = null;
                            _bookmarks = _loadFavouriteItems(category.id);
                          }),
                        ),
                      ),
                      const SizedBox(width: 8),
                      if (_favouriteCategory == _recentBookmarkCategoryId)
                        OutlinedButton(
                          key: const ValueKey('clear-recent-bookmarks'),
                          onPressed: _clearRecentBookmarks,
                          style: desktopBookmarkToolbarButtonStyle(context),
                          child: Text(_bookmarkText('autoClear', 'Clear')),
                        )
                      else
                        PopupMenuButton<_FavouriteSort>(
                          key: const ValueKey('favourite-sort'),
                          tooltip: _bookmarkText('autoSort', 'Sort'),
                          initialValue: _favouriteSort,
                          onSelected: (sort) => setState(() {
                            _favouriteSort = sort;
                            _bookmarkSelectionAnchor = -1;
                          }),
                          itemBuilder: (_) => [
                            for (final sort in _FavouriteSort.values)
                              CheckedPopupMenuItem(
                                value: sort,
                                checked: sort == _favouriteSort,
                                child: Text(
                                  _bookmarkText(sort.labelKey, sort.fallback),
                                ),
                              ),
                          ],
                          child: Container(
                            height: 50,
                            padding: const EdgeInsets.symmetric(horizontal: 14),
                            decoration: desktopBookmarkToolbarButtonDecoration(
                              context,
                            ),
                            child: Row(
                              key: const ValueKey('favourite-sort-button'),
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(Icons.sort, size: 18),
                                const SizedBox(width: 6),
                                Text(
                                  _bookmarkText(
                                    '${_favouriteSort.labelKey}Compact',
                                    _favouriteSort.fallback,
                                  ),
                                ),
                                const Icon(Icons.arrow_drop_down, size: 18),
                              ],
                            ),
                          ),
                        ),
                      const SizedBox(width: 6),
                      OutlinedButton.icon(
                        key: const ValueKey('manage-bookmark-categories'),
                        onPressed: () => _manageBookmarkCategories(categories),
                        icon: const Icon(Icons.tune),
                        label: Text(_bookmarkText('autoManage', 'Manage')),
                        style: desktopBookmarkToolbarButtonStyle(context),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 2, 12, 8),
                  child: TextField(
                    controller: _favouriteSearchController,
                    onChanged: (_) => setState(() {
                      _selectedBookmarkDbIds.clear();
                      _highlightedBookmarkDbId = null;
                      _bookmarkSelectionAnchor = -1;
                    }),
                    decoration: InputDecoration(
                      hintText: _bookmarkText('commonSearch', 'Search'),
                      prefixIcon: const Icon(Icons.search),
                      suffixIcon: _favouriteSearchController.text.isEmpty
                          ? null
                          : IconButton(
                              tooltip: _bookmarkText('autoClear', 'Clear'),
                              onPressed: () {
                                _favouriteSearchController.clear();
                                setState(() {});
                              },
                              icon: const Icon(Icons.close),
                            ),
                    ),
                  ),
                ),
                Expanded(
                  child: FutureBuilder<List<UiptvBookmarkSummary>>(
                    future: _bookmarks,
                    builder: (context, bookmarkSnapshot) {
                      if (bookmarkSnapshot.connectionState ==
                          ConnectionState.waiting) {
                        return const Center(child: CircularProgressIndicator());
                      }
                      if (bookmarkSnapshot.hasError) {
                        return _error(bookmarkSnapshot.error);
                      }
                      final bookmarks = bookmarkSnapshot.data ?? const [];
                      if (bookmarks.isEmpty) {
                        final emptyKey =
                            _favouriteCategory == _recentBookmarkCategoryId
                            ? 'autoRecentItemsEmptyDetail'
                            : 'autoFavoritesEmptyDetail';
                        final fallback =
                            _favouriteCategory == _recentBookmarkCategoryId
                            ? 'Play a channel or title to build this list.'
                            : 'Save a channel or title from an account to see it here.';
                        return Center(
                          child: Padding(
                            padding: const EdgeInsets.all(24),
                            child: Text(_bookmarkText(emptyKey, fallback)),
                          ),
                        );
                      }
                      final query = _favouriteSearchController.text
                          .trim()
                          .toLowerCase();
                      final visibleBookmarks = bookmarks
                          .where((bookmark) {
                            return query.isEmpty ||
                                <String>[
                                  bookmark.channelName,
                                  bookmark.accountName,
                                ].any(
                                  (value) =>
                                      value.toLowerCase().contains(query),
                                );
                          })
                          .toList(growable: false);
                      if (visibleBookmarks.isEmpty) {
                        return Center(
                          child: Text(
                            _bookmarkText(
                              'autoNothingFoundFor',
                              'Nothing found for {0}',
                            ).replaceAll(
                              '{0}',
                              _favouriteSearchController.text.trim(),
                            ),
                          ),
                        );
                      }
                      if (_favouriteCategory != _recentBookmarkCategoryId &&
                          _favouriteSort != _FavouriteSort.saved) {
                        visibleBookmarks.sort(_favouriteSort.compare);
                      }
                      return LayoutBuilder(
                        builder: (context, constraints) {
                          final gridDelegate = desktopBookmarkGridDelegate(
                            availableWidth: constraints.maxWidth,
                            plainText:
                                !(_menuSettings['enableThumbnails'] as bool? ??
                                    true),
                          ) as SliverGridDelegateWithFixedCrossAxisCount;
                          final focusedIndex = visibleBookmarks.indexWhere(
                            (bookmark) =>
                                bookmark.dbId == _highlightedBookmarkDbId,
                          );
                          return DesktopCardKeyboardNavigator(
                            key: ValueKey(
                              'favourite-cards-$_favouriteCategory',
                            ),
                            itemCount: visibleBookmarks.length,
                            crossAxisCount: gridDelegate.crossAxisCount,
                            selectedIndex: focusedIndex,
                            selectedIndices: {
                              for (
                                var index = 0;
                                index < visibleBookmarks.length;
                                index++
                              )
                                if (_selectedBookmarkDbIds.contains(
                                  visibleBookmarks[index].dbId,
                                ))
                                  index,
                            },
                            onSelectionChanged: (indices) =>
                                _updateBookmarkSelection(
                                  visibleBookmarks,
                                  indices,
                                ),
                            onDeleteSelected:
                                _favouriteCategory == _recentBookmarkCategoryId
                                ? null
                                : () => _deleteSelectedBookmarks(
                                    visibleBookmarks,
                                  ),
                            scrollController: _bookmarkGridScrollController,
                            leadingPadding: 14,
                            itemExtent: gridDelegate.mainAxisExtent,
                            mainAxisSpacing: gridDelegate.mainAxisSpacing,
                            onSelected: (index) => setState(
                              () => _highlightedBookmarkDbId =
                                  visibleBookmarks[index].dbId,
                            ),
                            onActivate: (index) => _playBookmark(
                              visibleBookmarks[index].dbId,
                              channelName: visibleBookmarks[index].channelName,
                              mode: visibleBookmarks[index].mode,
                              bookmarkQueue: visibleBookmarks,
                            ),
                            child: GridView.builder(
                              controller: _bookmarkGridScrollController,
                              padding: const EdgeInsets.all(14),
                              gridDelegate: gridDelegate,
                              itemCount: visibleBookmarks.length,
                              itemBuilder: (context, index) {
                                final bookmark = visibleBookmarks[index];
                                final colorScheme = Theme.of(context)
                                    .colorScheme;
                                final selected = _selectedBookmarkDbIds
                                    .contains(bookmark.dbId);
                                final focused =
                                    _highlightedBookmarkDbId == bookmark.dbId;
                                final isRecent =
                                    _favouriteCategory ==
                                    _recentBookmarkCategoryId;
                                return MouseRegion(
                                  onEnter: (_) => setState(
                                    () => _hoveredBookmarkDbId = bookmark.dbId,
                                  ),
                                  onExit: (_) {
                                    if (_hoveredBookmarkDbId == bookmark.dbId) {
                                      setState(
                                        () => _hoveredBookmarkDbId = null,
                                      );
                                    }
                                  },
                                  child: DesktopContextMenuRegion(
                                    items: _bookmarkContextMenuItems(bookmark),
                                    onBeforeOpen: () {
                                      if (!_selectedBookmarkDbIds.contains(
                                        bookmark.dbId,
                                      )) {
                                        _selectBookmarkCard(
                                          visibleBookmarks,
                                          index,
                                        );
                                      }
                                    },
                                    onSelected: (action) {
                                      setState(
                                        () => _highlightedBookmarkDbId =
                                            bookmark.dbId,
                                      );
                                      unawaited(
                                        _handleBookmarkContextAction(
                                          bookmark,
                                          action,
                                          selectionItems: visibleBookmarks,
                                        ),
                                      );
                                    },
                                    child: Material(
                                      color: DesktopChannelCardStyle.background(
                                        colorScheme,
                                        selected: selected,
                                      ),
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(16),
                                        side: BorderSide(
                                          color: selected
                                              ? DesktopChannelCardStyle.border(
                                                  colorScheme,
                                                  selected: true,
                                                )
                                              : focused
                                              ? colorScheme.primary
                                              : DesktopChannelCardStyle.border(
                                                  colorScheme,
                                                  selected: false,
                                                ),
                                        ),
                                      ),
                                      child: InkWell(
                                        borderRadius: BorderRadius.circular(16),
                                        onTap: () => _selectBookmarkCard(
                                          visibleBookmarks,
                                          index,
                                        ),
                                        onDoubleTap: () => _playBookmark(
                                          bookmark.dbId,
                                          channelName: bookmark.channelName,
                                          mode: bookmark.mode,
                                          bookmarkQueue: visibleBookmarks,
                                        ),
                                        child: Padding(
                                          padding: const EdgeInsets.all(12),
                                          child: Row(
                                            children: [
                                              if (_menuSettings['enableThumbnails']
                                                      as bool? ??
                                                  true) ...[
                                                DesktopChannelLogo(
                                                  logo: bookmark.logo,
                                                  selected: selected,
                                                  label: bookmark.channelName,
                                                ),
                                                const SizedBox(width: 10),
                                              ],
                                              Expanded(
                                                child:
                                                    (_menuSettings['enableThumbnails']
                                                            as bool? ??
                                                        true)
                                                    ? Column(
                                                        mainAxisAlignment:
                                                            MainAxisAlignment
                                                                .center,
                                                        crossAxisAlignment:
                                                            CrossAxisAlignment
                                                                .start,
                                                        children: [
                                                          Row(
                                                            children: [
                                                              Expanded(
                                                                child: Text(
                                                                  bookmark
                                                                      .channelName,
                                                                  maxLines: 2,
                                                                  overflow:
                                                                      TextOverflow
                                                                          .ellipsis,
                                                                  style: TextStyle(
                                                                    fontSize:
                                                                        DesktopChannelCardStyle
                                                                            .bookmarkTitleFontSize,
                                                                    fontWeight:
                                                                        FontWeight
                                                                            .normal,
                                                                    color: DesktopChannelCardStyle.foreground(
                                                                      colorScheme,
                                                                      selected:
                                                                          selected,
                                                                    ),
                                                                  ),
                                                                ),
                                                              ),
                                                              DesktopHoverAction(
                                                                visible:
                                                                    _hoveredBookmarkDbId ==
                                                                    bookmark
                                                                        .dbId,
                                                                extent: 24,
                                                                child: PopupMenuButton<String>(
                                                                  key: ValueKey(
                                                                    'bookmark-menu-${bookmark.dbId}',
                                                                  ),
                                                                  style:
                                                                      desktopEllipsisButtonStyle(
                                                                        context,
                                                                        diameter:
                                                                            24,
                                                                      ),
                                                                  tooltip:
                                                                      _bookmarkText(
                                                                        'autoManage',
                                                                        'Actions',
                                                                      ),
                                                                  onOpened: () {
                                                                    if (!_selectedBookmarkDbIds
                                                                        .contains(
                                                                          bookmark
                                                                              .dbId,
                                                                        )) {
                                                                      _selectBookmarkCard(
                                                                        visibleBookmarks,
                                                                        index,
                                                                      );
                                                                    }
                                                                  },
                                                                  padding:
                                                                      EdgeInsets
                                                                          .zero,
                                                                  icon: Icon(
                                                                    Icons
                                                                        .more_horiz,
                                                                    size: 18,
                                                                    color: DesktopChannelCardStyle.mutedForeground(
                                                                      colorScheme,
                                                                      selected:
                                                                          selected,
                                                                    ),
                                                                  ),
                                                                  onSelected:
                                                                      (
                                                                        action,
                                                                      ) => _handleBookmarkContextAction(
                                                                        bookmark,
                                                                        action,
                                                                        selectionItems:
                                                                            visibleBookmarks,
                                                                      ),
                                                                  itemBuilder: (_) =>
                                                                      _bookmarkContextMenuItems(
                                                                        bookmark,
                                                                      ),
                                                                ),
                                                              ),
                                                              if (_playingBookmarkDbId ==
                                                                  bookmark.dbId)
                                                                Padding(
                                                                  padding:
                                                                      const EdgeInsets.only(
                                                                        left: 5,
                                                                      ),
                                                                  child: SizedBox(
                                                                    width: 14,
                                                                    height: 24,
                                                                    child:
                                                                        const _PlayingCardIndicator(),
                                                                  ),
                                                                ),
                                                              if (isRecent &&
                                                                  bookmark
                                                                      .isBookmarked)
                                                                Padding(
                                                                  padding:
                                                                      const EdgeInsets.only(
                                                                        left: 5,
                                                                      ),
                                                                  child: SizedBox(
                                                                    width: 16,
                                                                    height: 24,
                                                                    child: Center(
                                                                      child: Icon(
                                                                        Icons
                                                                            .favorite,
                                                                        color: Color(
                                                                          0xFFE03131,
                                                                        ),
                                                                        size:
                                                                            16,
                                                                      ),
                                                                    ),
                                                                  ),
                                                                ),
                                                            ],
                                                          ),
                                                          const SizedBox(
                                                            height: 4,
                                                          ),
                                                          Text(
                                                            bookmark
                                                                .accountName,
                                                            maxLines: 1,
                                                            overflow:
                                                                TextOverflow
                                                                    .ellipsis,
                                                            style: TextStyle(
                                                              fontSize:
                                                                  DesktopChannelCardStyle
                                                                      .bookmarkSubtitleFontSize,
                                                              color:
                                                                  DesktopChannelCardStyle.mutedForeground(
                                                                    colorScheme,
                                                                    selected:
                                                                        selected,
                                                                  ),
                                                            ),
                                                          ),
                                                        ],
                                                      )
                                                    : Row(
                                                        children: [
                                                          Expanded(
                                                            child: Text(
                                                              bookmark
                                                                  .channelName,
                                                              maxLines: 1,
                                                              overflow:
                                                                  TextOverflow
                                                                      .ellipsis,
                                                              style: TextStyle(
                                                                color: DesktopChannelCardStyle.foreground(
                                                                  colorScheme,
                                                                  selected:
                                                                      selected,
                                                                ),
                                                              ),
                                                            ),
                                                          ),
                                                          DesktopHoverAction(
                                                            visible:
                                                                _hoveredBookmarkDbId ==
                                                                bookmark.dbId,
                                                            extent: 24,
                                                            child: PopupMenuButton<String>(
                                                              key: ValueKey(
                                                                'bookmark-menu-${bookmark.dbId}',
                                                              ),
                                                              style:
                                                                  desktopEllipsisButtonStyle(
                                                                    context,
                                                                    diameter:
                                                                        24,
                                                                  ),
                                                              onSelected: (action) =>
                                                                  _handleBookmarkContextAction(
                                                                    bookmark,
                                                                    action,
                                                                    selectionItems:
                                                                        visibleBookmarks,
                                                                  ),
                                                              itemBuilder: (_) =>
                                                                  _bookmarkContextMenuItems(
                                                                    bookmark,
                                                                  ),
                                                              padding:
                                                                  EdgeInsets
                                                                      .zero,
                                                              icon: const Icon(
                                                                Icons
                                                                    .more_horiz,
                                                                size: 18,
                                                              ),
                                                            ),
                                                          ),
                                                          if (_playingBookmarkDbId ==
                                                              bookmark.dbId)
                                                            Padding(
                                                              padding:
                                                                  const EdgeInsets.only(
                                                                    left: 5,
                                                                  ),
                                                              child: SizedBox(
                                                                width: 14,
                                                                height: 24,
                                                                child:
                                                                    const _PlayingCardIndicator(),
                                                              ),
                                                            ),
                                                          if (isRecent &&
                                                              bookmark
                                                                  .isBookmarked)
                                                            Padding(
                                                              padding:
                                                                  const EdgeInsets.only(
                                                                    left: 5,
                                                                  ),
                                                              child: SizedBox(
                                                                width: 16,
                                                                height: 24,
                                                                child: Center(
                                                                  child: Icon(
                                                                    Icons
                                                                        .favorite,
                                                                    color: Color(
                                                                      0xFFE03131,
                                                                    ),
                                                                    size: 16,
                                                                  ),
                                                                ),
                                                              ),
                                                            ),
                                                        ],
                                                      ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                );
                              },
                            ),
                          );
                        },
                      );
                    },
                  ),
                ),
              ],
            );
          },
        );
      case _DesktopSection.watchingNow:
        return FutureBuilder<UiptvWatchingNowSnapshot>(
          future: _watchingNow,
          builder: (context, snapshot) {
            final current = snapshot.data;
            return DesktopWatchingNowScreen(
              key: GlobalObjectKey('watching-now-screen'),
              initialSelectedEntry: _selectedWatchingSeries,
              activeEpisodePlaybackId: _activeWatchingPlaybackId,
              onSelectedEntryChanged: (entry) =>
                  setState(() => _selectedWatchingSeries = entry),
              entries: current?.entries ?? const [],
              loadingSearch:
                  snapshot.connectionState == ConnectionState.waiting,
              searchError: snapshot.error,
              initialSearch: _watchingSearch,
              onSearch: (query) => setState(() {
                _watchingSearch = query;
                _watchingNow = widget.api.watchingNow(search: query);
              }),
              translations: _bookmarkTranslations,
              onPlay: _playWatchingNow,
              onPlayEpisode: _playWatchingEpisode,
              onPlayEpisodeQueue: (episodes, index) =>
                  _playWatchingEpisodeQueue(episodes, index),
              onUpdateWatchingNow: _updateWatchingNowAction,
              playerOptions: _configuredPlayerOptions(),
              onPlayWithPlayer: (id, mode, path) =>
                  _playWatchingReference(id, mode, playerPath: path),
              onBingeWatch: _playBingeWatchSeason,
              onRemove: _removeWatchingNow,
              reloadEpisodes: (entry, onBatch) =>
                  widget.api.watchingNowEpisodes(
                    entry.playbackId,
                    onBatch: onBatch,
                    reload: true,
                  ),
              loadEpisodes: (entry, onBatch) => widget.api.watchingNowEpisodes(
                entry.playbackId,
                onBatch: onBatch,
              ),
              loadDetails: (entry) =>
                  widget.api.watchingNowDetails(entry.playbackId),
              onLoadMore: current == null
                  ? () {}
                  : () => _loadMoreWatchingNow(current),
              loadingMore: _loadingMoreWatchingNow,
              hasMore:
                  current?.hasMoreSeries == true || current?.hasMoreVod == true,
            );
          },
        );
      case _DesktopSection.logs:
        return DesktopLogsScreen(api: widget.api);
    }
  }

  Widget _buildAccountBrowser() {
    return LayoutBuilder(
      builder: (context, constraints) {
        return DesktopAccountBrowserLayout(
          showEditor: _showAccountEditor,
          hasSelectedAccount: _selectedAccount != null,
          hasSelectedCategory: _selectedCategory != null,
          editor: _accountEditorPane(),
          accountPane: _buildAccountsPane(),
          catalog: _buildAccountCatalogContent(
            singleColumn: DesktopAccountBrowserLayout.usesSingleColumn(
              constraints.maxWidth,
            ),
          ),
        );
      },
    );
  }

  Widget _accountEditorPane() => DesktopAccountEditor(
    key: ValueKey(_editingAccountId ?? 'new-account'),
    api: widget.api,
    translations: _bookmarkTranslations,
    accountId: _editingAccountId,
    onSaved: _accountSaved,
    onAccountDeleted: _accountDeleted,
    onCancel: () => setState(() => _showAccountEditor = false),
  );

  Future<void> _accountSaved(Map<String, dynamic> accountData) async {
    final account = UiptvAccountSummary.fromJson(accountData);
    setState(() {
      _showAccountEditor = false;
      _editingAccountId = null;
      _accounts = widget.api.accounts();
      _selectedAccount = account;
      _selectedCategory = null;
      _selectedMode = 'itv';
      _categories = widget.api.categories(accountId: account.dbId, mode: 'itv');
      _channels = null;
    });
  }

  void _accountDeleted() {
    setState(() {
      _showAccountEditor = false;
      _editingAccountId = null;
      _accounts = widget.api.accounts();
      _selectedAccount = null;
      _selectedAccountDbIds.clear();
      _selectedCategory = null;
      _selectedCategoryDbIds.clear();
      _selectedChannelDbIds.clear();
      _categories = null;
      _channels = null;
    });
  }

  Widget _buildAccountsPane() {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(10, 8, 8, 4),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  _bookmarkText('autoAccount', 'Account'),
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(10, 0, 10, 6),
          child: Row(
            children: [
              Expanded(
                child: DesktopAccountTypeFilter(
                  selectedType: _accountTypeFilter,
                  allLabel: _bookmarkText('commonAll', 'All'),
                  onSelected: (value) =>
                      setState(() => _accountTypeFilter = value),
                ),
              ),
              const SizedBox(width: 8),
              PopupMenuButton<String>(
                tooltip: _bookmarkText('autoSortDefault', 'Sort accounts'),
                onSelected: (mode) => setState(() => _accountSortMode = mode),
                itemBuilder: (_) => [
                  PopupMenuItem(
                    value: 'DEFAULT',
                    child: Text(_bookmarkText('autoSortDefault', 'Default')),
                  ),
                  PopupMenuItem(
                    value: 'ASCENDING',
                    child: Text(
                      _bookmarkText('autoSortNameAscending', 'Name ascending'),
                    ),
                  ),
                  PopupMenuItem(
                    value: 'DESCENDING',
                    child: Text(
                      _bookmarkText(
                        'autoSortNameDescending',
                        'Name descending',
                      ),
                    ),
                  ),
                ],
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    border: Border.all(
                      color: Theme.of(context).colorScheme.outlineVariant,
                    ),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.sort, size: 18),
                      const SizedBox(width: 6),
                      Text(
                        _accountSortMode == 'DEFAULT'
                            ? _bookmarkText('autoSortDefaultCompact', 'Default')
                            : _accountSortMode == 'ASCENDING'
                            ? _bookmarkText(
                                'autoSortNameAscendingCompact',
                                'A–Z',
                              )
                            : _bookmarkText(
                                'autoSortNameDescendingCompact',
                                'Z–A',
                              ),
                      ),
                      const SizedBox(width: 4),
                      const Icon(Icons.arrow_drop_down, size: 18),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 4),
              IconButton(
                tooltip: _bookmarkText('autoNewAccount', 'Add'),
                onPressed: () => setState(() {
                  _showAccountEditor = true;
                  _editingAccountId = null;
                }),
                icon: const Icon(Icons.add),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(10, 2, 10, 8),
          child: TextField(
            controller: _accountSearchController,
            onChanged: (_) => setState(() {
              _selectedAccountDbIds.clear();
              _highlightedAccountDbId = null;
              _accountSelectionAnchor = -1;
            }),
            decoration: InputDecoration(
              hintText: _bookmarkText('commonSearch', 'Search'),
              prefixIcon: const Icon(Icons.search),
              isDense: true,
              border: const OutlineInputBorder(),
              suffixIcon: _accountSearchController.text.isEmpty
                  ? null
                  : IconButton(
                      tooltip: _bookmarkText('autoClear', 'Clear'),
                      onPressed: () {
                        _accountSearchController.clear();
                        setState(() {});
                      },
                      icon: const Icon(Icons.close),
                    ),
            ),
          ),
        ),
        Expanded(
          child: FutureBuilder<List<UiptvAccountSummary>>(
            future: _accounts,
            builder: (context, snapshot) {
              if (snapshot.connectionState == ConnectionState.waiting) {
                return const Center(child: CircularProgressIndicator());
              }
              if (snapshot.hasError) return _error(snapshot.error);
              final query = _accountSearchController.text.trim().toLowerCase();
              final allAccounts =
                  snapshot.data ?? const <UiptvAccountSummary>[];
              final accounts = allAccounts
                  .where(
                    (account) =>
                        query.isEmpty ||
                        account.accountName.toLowerCase().contains(query),
                  )
                  .where((account) {
                    return switch (_accountTypeFilter) {
                      'ALL' => true,
                      'M3U8' =>
                        account.type == 'M3U8_LOCAL' ||
                            account.type == 'M3U8_URL',
                      _ => account.type == _accountTypeFilter,
                    };
                  })
                  .toList();
              if (accounts.isEmpty) {
                final emptyTerm = query.isEmpty
                    ? _bookmarkText('autoAccount', 'accounts')
                    : query;
                return Center(
                  child: Text(
                    _bookmarkText(
                      'autoNothingFoundFor',
                      'Nothing found for {0}',
                    ).replaceFirst('{0}', emptyTerm),
                  ),
                );
              }
              final originalOrder = {
                for (var index = 0; index < allAccounts.length; index++)
                  allAccounts[index].dbId: index,
              };
              accounts.sort((a, b) {
                if (_accountSortMode == 'DEFAULT') {
                  if (a.pinToTop != b.pinToTop) return a.pinToTop ? -1 : 1;
                  return originalOrder[a.dbId]!.compareTo(
                    originalOrder[b.dbId]!,
                  );
                }
                final comparison = a.accountName.toLowerCase().compareTo(
                  b.accountName.toLowerCase(),
                );
                return _accountSortMode == 'DESCENDING'
                    ? -comparison
                    : comparison;
              });
              return LayoutBuilder(
                builder: (context, constraints) {
                  final gridDelegate = desktopAccountGridDelegate(
                    availableWidth: constraints.maxWidth,
                    plainText:
                        !(_menuSettings['enableThumbnails'] as bool? ?? true),
                    textScaleFactor:
                        MediaQuery.textScalerOf(context).scale(14) / 14,
                  ) as SliverGridDelegateWithFixedCrossAxisCount;
                  final highlightedIndex = accounts.indexWhere(
                    (account) => account.dbId == _highlightedAccountDbId,
                  );
                  final focusedIndex = highlightedIndex >= 0
                      ? highlightedIndex
                      : accounts.indexWhere(
                          (account) => account.dbId == _selectedAccount?.dbId,
                        );
                  return DesktopCardKeyboardNavigator(
                    itemCount: accounts.length,
                    crossAxisCount: gridDelegate.crossAxisCount,
                    selectedIndex: focusedIndex,
                    selectedIndices: {
                      for (var index = 0; index < accounts.length; index++)
                        if (_selectedAccountDbIds.contains(
                          accounts[index].dbId,
                        ))
                          index,
                    },
                    onSelectionChanged: (indices) =>
                        _updateAccountSelection(accounts, indices),
                    onDeleteSelected: () => _deleteSelectedAccounts(accounts),
                    scrollController: _accountGridScrollController,
                    itemExtent: gridDelegate.mainAxisExtent,
                    mainAxisSpacing: gridDelegate.mainAxisSpacing,
                    onSelected: (index) => _highlightAccount(accounts[index]),
                    onActivate: (index) => _selectAccount(accounts[index]),
                    child: GridView.builder(
                      controller: _accountGridScrollController,
                      padding: const EdgeInsets.fromLTRB(8, 2, 8, 8),
                      gridDelegate: gridDelegate,
                      itemCount: accounts.length,
                      itemBuilder: (context, index) {
                        final account = accounts[index];
                        final selected = _selectedAccountDbIds.contains(
                          account.dbId,
                        );
                        final menuItems = _accountMenuItems(account);
                        return DesktopContextMenuRegion(
                          items: menuItems,
                          onBeforeOpen: () {
                            if (!_selectedAccountDbIds.contains(account.dbId)) {
                              _selectAccountCard(accounts, index);
                            }
                          },
                          onSelected: (action) =>
                              _handleAccountMenu(account, action),
                          child: DesktopAccountCard(
                            account: account,
                            selected: selected,
                            focused: _highlightedAccountDbId == account.dbId,
                            categoriesLabel: _bookmarkText(
                              'autoCategories',
                              'Categories',
                            ),
                            channelsLabel: _bookmarkText(
                              'autoChannels',
                              'Channels',
                            ),
                            manageLabel: _bookmarkText('autoManage', 'Manage'),
                            plainText:
                                !(_menuSettings['enableThumbnails'] as bool? ??
                                    true),
                            menuItems: menuItems,
                            onMenuSelected: (action) {
                              if (action == 'delete') {
                                unawaited(_deleteSelectedAccounts(accounts));
                              } else {
                                _handleAccountMenu(account, action);
                              }
                            },
                            onMenuOpened: () {
                              if (!_selectedAccountDbIds.contains(
                                account.dbId,
                              )) {
                                _selectAccountCard(accounts, index);
                              }
                            },
                            onTap: () => _selectAccountCard(accounts, index),
                            onDoubleTap: () => _selectAccount(account),
                          ),
                        );
                      },
                    ),
                  );
                },
              );
            },
          ),
        ),
      ],
    );
  }

  List<PopupMenuEntry<String>> _accountMenuItems(UiptvAccountSummary account) {
    final items = <PopupMenuEntry<String>>[
      PopupMenuItem(
        value: 'manage',
        child: Text(
          _bookmarkText('autoEditManageAccount', 'Edit/Manage Account'),
        ),
      ),
      PopupMenuItem(
        value: 'itv',
        child: Text(_bookmarkText('autoTvChannels', 'TV Channels')),
      ),
    ];
    if (account.type == 'STALKER_PORTAL' || account.type == 'XTREME_API') {
      items
        ..add(
          PopupMenuItem(
            value: 'vod',
            child: Text(_bookmarkText('autoVod', 'VOD')),
          ),
        )
        ..add(
          PopupMenuItem(
            value: 'series',
            child: Text(_bookmarkText('autoSeries', 'Series')),
          ),
        );
    }
    if (const {
      'STALKER_PORTAL',
      'XTREME_API',
      'M3U8_URL',
      'M3U8_LOCAL',
    }.contains(account.type)) {
      items.add(
        PopupMenuItem(
          value: 'reload',
          child: Text(_bookmarkText('autoReloadCache', 'Reload Cache')),
        ),
      );
    }
    items.add(const PopupMenuDivider());
    items.add(
      PopupMenuItem(
        value: 'delete',
        child: Text(_bookmarkText('autoDeleteAccount', 'Delete Account')),
      ),
    );
    return items;
  }

  void _selectAccount(UiptvAccountSummary account, {String mode = 'itv'}) {
    setState(() {
      _selectedAccount = account;
      _highlightedAccountDbId = account.dbId;
      _selectedAccountDbIds
        ..clear()
        ..add(account.dbId);
      if (_showAccountEditor) _editingAccountId = account.dbId;
      _selectedMode = mode;
      _selectedCategory = null;
      _highlightedCategoryDbId = null;
      _selectedCategoryDbIds.clear();
      _highlightedChannelDbId = null;
      _selectedChannelDbIds.clear();
      _catalogueSearchController.clear();
      _categories = widget.api.categories(accountId: account.dbId, mode: mode);
      _channels = null;
      _additionalChannels.clear();
      _lastChannelPage = null;
    });
  }

  void _highlightAccount(UiptvAccountSummary account) {
    setState(() {
      _highlightedAccountDbId = account.dbId;
      if (_showAccountEditor) _editingAccountId = account.dbId;
    });
  }

  void _selectAccountCard(List<UiptvAccountSummary> accounts, int index) {
    final selectedIndices = {
      for (var itemIndex = 0; itemIndex < accounts.length; itemIndex++)
        if (_selectedAccountDbIds.contains(accounts[itemIndex].dbId)) itemIndex,
    };
    final selection = desktopCardSelectionAfterClick(
      selectedIndices: selectedIndices,
      anchorIndex: _accountSelectionAnchor,
      clickedIndex: index,
      itemCount: accounts.length,
      shortcutPressed:
          HardwareKeyboard.instance.isMetaPressed ||
          HardwareKeyboard.instance.isControlPressed,
      shiftPressed: HardwareKeyboard.instance.isShiftPressed,
    );
    final selectedAccounts = selection.indices
        .map((selectedIndex) => accounts[selectedIndex])
        .toList();
    setState(() {
      _accountSelectionAnchor = selection.anchorIndex;
      _selectedAccountDbIds
        ..clear()
        ..addAll(selectedAccounts.map((account) => account.dbId));
      _highlightedAccountDbId = accounts[index].dbId;
      if (_showAccountEditor && selectedAccounts.length == 1) {
        _editingAccountId = selectedAccounts.single.dbId;
      }
    });
  }

  void _updateAccountSelection(
    List<UiptvAccountSummary> accounts,
    Set<int> indices,
  ) {
    final selectedAccounts = indices
        .where((index) => index >= 0 && index < accounts.length)
        .map((index) => accounts[index])
        .toList();
    setState(() {
      _selectedAccountDbIds
        ..clear()
        ..addAll(selectedAccounts.map((account) => account.dbId));
      if (_showAccountEditor && selectedAccounts.length == 1) {
        _editingAccountId = selectedAccounts.single.dbId;
      }
    });
  }

  void _openAccountCategory(
    UiptvAccountSummary account,
    UiptvCategorySummary category,
  ) {
    final mode = _selectedMode;
    setState(() {
      _selectedCategory = category;
      _highlightedCategoryDbId = category.dbId;
      _selectedCategoryDbIds
        ..clear()
        ..add(category.dbId);
      _selectedChannelDbIds.clear();
      _highlightedChannelDbId = null;
      _catalogueSearchController.clear();
      _additionalChannels.clear();
      _lastChannelPage = null;
      _mediaCatalogueLoading = mode != 'itv';
      _channels = widget.api.channels(
        accountId: account.dbId,
        categoryDbId: category.dbId,
        mode: _selectedMode,
      );
    });
    if (mode != 'itv') {
      unawaited(_streamMediaCatalogue(_channels!, account, category, mode));
    }
  }

  Future<void> _streamMediaCatalogue(
    Future<UiptvChannelPage> firstPage,
    UiptvAccountSummary account,
    UiptvCategorySummary category,
    String mode,
  ) async {
    bool current() => mounted && identical(_channels, firstPage);
    try {
      var page = await firstPage;
      if (current()) _lastChannelPage = page;
      while (current() && page.hasMore) {
        final next = await widget.api.channels(
          accountId: account.dbId,
          categoryDbId: category.dbId,
          mode: mode,
          page: page.nextPage,
          apiOffset: page.apiOffset,
        );
        if (!current()) return;
        setState(() {
          _additionalChannels.addAll(next.items);
          _lastChannelPage = next;
        });
        if (next.nextPage == page.nextPage &&
            next.apiOffset == page.apiOffset) {
          break;
        }
        page = next;
      }
    } catch (error) {
      if (current() && _lastChannelPage != null) _showMenuError(error);
    } finally {
      if (current()) setState(() => _mediaCatalogueLoading = false);
    }
  }

  void _backToAccountCategories() {
    setState(() {
      _selectedCategory = null;
      _channels = null;
      _catalogueSearchController.clear();
      _additionalChannels.clear();
      _lastChannelPage = null;
    });
  }

  void _handleAccountMenu(UiptvAccountSummary account, String action) {
    switch (action) {
      case 'manage':
        setState(() {
          _showAccountEditor = true;
          _editingAccountId = account.dbId;
          _selectedAccountDbIds
            ..clear()
            ..add(account.dbId);
          _highlightedAccountDbId = account.dbId;
        });
        break;
      case 'itv':
      case 'vod':
      case 'series':
        _selectAccount(account, mode: action);
        break;
      case 'reload':
        unawaited(
          _showCacheReloadDialog(initialSelectedAccountIds: [account.dbId]),
        );
        break;
      case 'delete':
        _deleteAccount(account);
        break;
    }
  }

  Future<void> _deleteAccount(UiptvAccountSummary account) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => DesktopWindowAlertDialog(
        title: Text(_bookmarkText('commonConfirm', 'Confirm')),
        content: Text(
          '${_bookmarkText('autoDeleteAccount', 'Delete Account')}: ${account.accountName}?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(_bookmarkText('autoCancel', 'Cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(_bookmarkText('autoDeleteAccount', 'Delete Account')),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await widget.api.deleteAccount(account.dbId);
      if (!mounted) return;
      setState(() {
        _accounts = widget.api.accounts();
        if (_selectedAccount?.dbId == account.dbId) {
          _selectedAccount = null;
          _selectedCategory = null;
          _categories = null;
          _channels = null;
        }
        if (_editingAccountId == account.dbId) _showAccountEditor = false;
      });
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(error.toString())));
    }
  }

  Future<void> _deleteSelectedAccounts(
    List<UiptvAccountSummary> visibleAccounts,
  ) async {
    final selected = visibleAccounts
        .where((account) => _selectedAccountDbIds.contains(account.dbId))
        .toList();
    if (selected.isEmpty) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => DesktopWindowAlertDialog(
        title: Text(_bookmarkText('commonConfirm', 'Confirm')),
        content: Text(
          '${_bookmarkText('autoDeleteAccount', 'Delete Account')} (${selected.length})?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(_bookmarkText('autoCancel', 'Cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(_bookmarkText('autoDeleteAccount', 'Delete Account')),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    final deleted = <UiptvAccountSummary>[];
    String? failure;
    for (final account in selected) {
      try {
        await widget.api.deleteAccount(account.dbId);
        deleted.add(account);
      } catch (error) {
        failure ??= error.toString();
      }
    }
    if (!mounted) return;
    if (deleted.isNotEmpty) {
      final deletedIds = deleted.map((account) => account.dbId).toSet();
      setState(() {
        _accounts = widget.api.accounts();
        _selectedAccountDbIds.removeAll(deletedIds);
        if (_selectedAccount != null &&
            deletedIds.contains(_selectedAccount!.dbId)) {
          _selectedAccount = null;
          _selectedCategory = null;
          _selectedCategoryDbIds.clear();
          _selectedChannelDbIds.clear();
          _categories = null;
          _channels = null;
        }
        if (_editingAccountId != null &&
            deletedIds.contains(_editingAccountId)) {
          _showAccountEditor = false;
          _editingAccountId = null;
        }
      });
    }
    if (failure != null) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(failure)));
    }
  }

  Widget _buildAccountCatalogContent({required bool singleColumn}) {
    final selectedAccount = _selectedAccount;
    final selectedCategory = _selectedCategory;
    final series = _catalogueSeries;
    if (series != null &&
        _selectedMode == 'series' &&
        identical(_catalogueSeriesCategory, selectedCategory)) {
      return _catalogueSeriesDetails(series);
    }
    if (selectedAccount != null && selectedCategory != null) {
      return Column(
        children: [
          DesktopCatalogNavigationHeader(
            title: selectedCategory.title,
            backLabel: _bookmarkText('autoBack', 'Back'),
            closeTooltip: _bookmarkText('autoClose', 'Close'),
            onBack: _backToAccountCategories,
            onClose: _closeAccountBrowser,
          ),
          if (_selectedMode != 'itv' && _mediaCatalogueLoading)
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 14),
              child: LinearProgressIndicator(),
            ),
          Expanded(
            child: FutureBuilder<UiptvChannelPage>(
              future: _channels,
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return _selectedMode == 'itv'
                      ? const Center(child: CircularProgressIndicator())
                      : const SizedBox.shrink();
                }
                if (snapshot.hasError) {
                  return _error(snapshot.error);
                }
                final firstPage = snapshot.data;
                if (firstPage == null ||
                    firstPage.items.isEmpty &&
                        _additionalChannels.isEmpty &&
                        !_mediaCatalogueLoading) {
                  return const Center(child: Text('No channels'));
                }
                final channels = [...firstPage.items, ..._additionalChannels];
                final query = _catalogueSearchController.text
                    .trim()
                    .toLowerCase();
                final visibleChannels = DesktopChannelQueue.filter(
                  channels: channels,
                  query: query,
                );
                final playableChannels = DesktopChannelQueue.filter(
                  channels: visibleChannels,
                  playableOnly: true,
                );
                final page = _lastChannelPage ?? firstPage;
                return Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(14, 4, 14, 8),
                      child: TextField(
                        controller: _catalogueSearchController,
                        onChanged: (_) => setState(() {
                          _selectedChannelDbIds.clear();
                          _highlightedChannelDbId = null;
                          _channelSelectionAnchor = -1;
                        }),
                        decoration: InputDecoration(
                          prefixIcon: Icon(Icons.search),
                          hintText: _bookmarkText('commonSearch', 'Search'),
                          isDense: true,
                        ),
                      ),
                    ),
                    Expanded(
                      child: LayoutBuilder(
                        builder: (context, gridConstraints) {
                          final hasThumbnails =
                              _menuSettings['enableThumbnails'] as bool? ??
                              true;
                          final mediaCards =
                              _selectedMode != 'itv' && hasThumbnails;
                          final seriesColumns = !mediaCards
                              ? 1
                              : gridConstraints.maxWidth >= 1040
                              ? 3
                              : gridConstraints.maxWidth >= 690
                              ? 2
                              : 1;
                          final seriesCardHeight = seriesColumns == 3
                              ? 360.0
                              : 340.0;
                          return NotificationListener<ScrollNotification>(
                            onNotification: (notification) {
                              if (_selectedMode == 'itv' &&
                                  notification.metrics.extentAfter < 300 &&
                                  page.hasMore &&
                                  !_loadingMoreChannels) {
                                _loadMoreChannels(
                                  page,
                                  selectedAccount,
                                  selectedCategory,
                                );
                              }
                              return false;
                            },
                            child: DesktopCardKeyboardNavigator(
                              itemCount: visibleChannels.length,
                              crossAxisCount: seriesColumns,
                              selectedIndex: visibleChannels.indexWhere(
                                (channel) =>
                                    channel.dbId == _highlightedChannelDbId,
                              ),
                              selectedIndices: {
                                for (
                                  var index = 0;
                                  index < visibleChannels.length;
                                  index++
                                )
                                  if (_selectedChannelDbIds.contains(
                                    visibleChannels[index].dbId,
                                  ))
                                    index,
                              },
                              onSelectionChanged: (indices) =>
                                  _updateChannelSelection(
                                    visibleChannels,
                                    indices,
                                  ),
                              scrollController: _channelGridScrollController,
                              itemExtent: mediaCards
                                  ? seriesCardHeight
                                  : ((_menuSettings['enableThumbnails']
                                                as bool? ??
                                            true)
                                        ? 108
                                        : 50),
                              mainAxisSpacing: 12,
                              onSelected: (index) => setState(
                                () => _highlightedChannelDbId =
                                    visibleChannels[index].dbId,
                              ),
                              onActivate: (index) {
                                if (_selectedMode == 'series') {
                                  _openCatalogueSeries(
                                    visibleChannels[index],
                                    selectedAccount,
                                  );
                                  return;
                                }
                                _playChannel(
                                  selectedAccount.dbId,
                                  selectedCategory.dbId,
                                  visibleChannels[index].playbackId.isEmpty
                                      ? visibleChannels[index].dbId
                                      : visibleChannels[index].playbackId,
                                  mode: _selectedMode,
                                  channelCardDbId: visibleChannels[index].dbId,
                                  guideChannelDbId: visibleChannels[index].dbId,
                                  channelName: visibleChannels[index].name,
                                  channelLogo: visibleChannels[index].logo,
                                  channelQueue: playableChannels,
                                );
                              },
                              child: GridView.builder(
                                controller: _channelGridScrollController,
                                padding: const EdgeInsets.fromLTRB(
                                  14,
                                  0,
                                  14,
                                  14,
                                ),
                                gridDelegate:
                                    SliverGridDelegateWithFixedCrossAxisCount(
                                      crossAxisCount: seriesColumns,
                                      mainAxisExtent: mediaCards
                                          ? seriesCardHeight
                                          : ((_menuSettings['enableThumbnails']
                                                        as bool? ??
                                                    true)
                                                ? 108
                                                : 50),
                                      crossAxisSpacing: 12,
                                      mainAxisSpacing: 12,
                                    ),
                                itemCount:
                                    visibleChannels.length +
                                    (_loadingMoreChannels ? 1 : 0),
                                itemBuilder: (context, index) {
                                  if (index >= visibleChannels.length) {
                                    return const Center(
                                      child: CircularProgressIndicator(),
                                    );
                                  }
                                  return _channelCard(
                                    visibleChannels[index],
                                    selectedAccount,
                                    selectedCategory,
                                    visibleChannels: visibleChannels,
                                    channelIndex: index,
                                    channelQueue: playableChannels,
                                  );
                                },
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ],
      );
    }

    if (selectedAccount != null) {
      return Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 6, 8, 6),
            child: Row(
              children: [
                Expanded(
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: _accountModePills(
                      selectedAccount,
                      fillAvailable: singleColumn,
                    ),
                  ),
                ),
                DesktopCatalogCloseButton(
                  tooltip: _bookmarkText('autoClose', 'Close'),
                  onPressed: _closeAccountBrowser,
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 4, 14, 6),
            child: TextField(
              controller: _catalogueSearchController,
              onChanged: (value) {
                _categorySearchDebounce?.cancel();
                final mode = _selectedMode;
                _categorySearchDebounce = Timer(
                  const Duration(milliseconds: 180),
                  () {
                    if (!mounted ||
                        _selectedCategory != null ||
                        _selectedAccount?.dbId != selectedAccount.dbId ||
                        _selectedMode != mode ||
                        _catalogueSearchController.text != value) {
                      return;
                    }
                    setState(() {
                      _selectedCategoryDbIds.clear();
                      _highlightedCategoryDbId = null;
                      _categorySelectionAnchor = -1;
                      _categories = widget.api.categories(
                        accountId: selectedAccount.dbId,
                        mode: mode,
                        search: value.trim(),
                      );
                    });
                  },
                );
              },
              decoration: InputDecoration(
                prefixIcon: const Icon(Icons.search),
                hintText: _bookmarkText('commonSearch', 'Search'),
                isDense: true,
                border: const OutlineInputBorder(),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 4, 14, 2),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(
                '${_bookmarkText('autoCategories', 'Categories')} - ${selectedAccount.accountName}',
                style: Theme.of(context).textTheme.titleMedium
                    ?.copyWith(fontWeight: FontWeight.w700),
              ),
            ),
          ),
          Expanded(
            child: FutureBuilder<List<UiptvCategorySummary>>(
              future: _categories,
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return const Center(child: CircularProgressIndicator());
                }
                if (snapshot.hasError) {
                  return _error(snapshot.error);
                }
                final categories = snapshot.data ?? const [];
                final query = _catalogueSearchController.text
                    .trim()
                    .toLowerCase();
                final visibleCategories = categories;
                if (visibleCategories.isEmpty) {
                  final emptyTerm = categories.isEmpty
                      ? _bookmarkText('autoCategories', 'categories')
                      : query;
                  return Center(
                    child: Text(
                      _bookmarkText(
                        'autoNothingFoundFor',
                        'Nothing found for {0}',
                      ).replaceFirst('{0}', emptyTerm),
                    ),
                  );
                }
                return DesktopCardKeyboardNavigator(
                  itemCount: visibleCategories.length,
                  crossAxisCount: 1,
                  selectedIndex: visibleCategories.indexWhere(
                    (category) => category.dbId == _highlightedCategoryDbId,
                  ),
                  selectedIndices: {
                    for (
                      var index = 0;
                      index < visibleCategories.length;
                      index++
                    )
                      if (_selectedCategoryDbIds.contains(
                        visibleCategories[index].dbId,
                      ))
                        index,
                  },
                  onSelectionChanged: (indices) =>
                      _updateCategorySelection(visibleCategories, indices),
                  onDeleteSelected: () => _removeSelectedCategories(
                    selectedAccount,
                    visibleCategories,
                  ),
                  scrollController: _categoryListScrollController,
                  itemExtent: 48,
                  mainAxisSpacing: 6,
                  onSelected: (index) => setState(
                    () => _highlightedCategoryDbId =
                        visibleCategories[index].dbId,
                  ),
                  onActivate: (index) => _openAccountCategory(
                    selectedAccount,
                    visibleCategories[index],
                  ),
                  child: ListView.builder(
                    controller: _categoryListScrollController,
                    padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
                    itemCount: visibleCategories.length,
                    itemBuilder: (context, index) {
                      final category = visibleCategories[index];
                      return _categoryRow(
                        selectedAccount,
                        category,
                        onTap: () =>
                            _selectCategoryCard(visibleCategories, index),
                        onRemove: () => _removeSelectedCategories(
                          selectedAccount,
                          visibleCategories,
                        ),
                        onContextMenu: () {
                          if (!_selectedCategoryDbIds.contains(category.dbId)) {
                            _selectCategoryCard(visibleCategories, index);
                          }
                        },
                        onDoubleTap: () =>
                            _openAccountCategory(selectedAccount, category),
                      );
                    },
                  ),
                );
              },
            ),
          ),
        ],
      );
    }

    return const SizedBox.shrink();
  }

  Widget _categoryRow(
    UiptvAccountSummary account,
    UiptvCategorySummary category, {
    required VoidCallback onTap,
    required VoidCallback onRemove,
    required VoidCallback onContextMenu,
    required VoidCallback onDoubleTap,
  }) {
    final menuItems = category.dbId == 'all'
        ? const <PopupMenuEntry<String>>[]
        : <PopupMenuEntry<String>>[
            PopupMenuItem(
              value: 'remove-cache',
              child: Text(_bookmarkText('autoRemove', 'Remove from cache')),
            ),
          ];
    final selected = _selectedCategoryDbIds.contains(category.dbId);
    final focused = _highlightedCategoryDbId == category.dbId;
    final card = Card(
      margin: const EdgeInsets.symmetric(vertical: 3),
      clipBehavior: Clip.antiAlias,
      color: selected
          ? Theme.of(context).colorScheme.secondaryContainer
                .withValues(alpha: 0.88)
          : null,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(
          color: selected || focused
              ? Theme.of(context).colorScheme.primary
              : Theme.of(context).colorScheme.outlineVariant,
        ),
      ),
      child: InkWell(
        onTap: onTap,
        onDoubleTap: onDoubleTap,
        child: Padding(
          padding: const EdgeInsets.only(left: 14, right: 4),
          child: Row(
            children: [
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 11),
                  child: Text(
                    category.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
              if (menuItems.isNotEmpty)
                DesktopHoverAction(
                  visible: _hoveredCategoryDbId == category.dbId,
                  extent: 24,
                  child: PopupMenuButton<String>(
                    tooltip: _bookmarkText('autoManage', 'Manage'),
                    style: desktopEllipsisButtonStyle(context, diameter: 24),
                    onSelected: (_) => onRemove(),
                    itemBuilder: (_) => menuItems,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
    return MouseRegion(
      onEnter: (_) => setState(() => _hoveredCategoryDbId = category.dbId),
      onExit: (_) {
        if (_hoveredCategoryDbId == category.dbId) {
          setState(() => _hoveredCategoryDbId = null);
        }
      },
      child: DesktopContextMenuRegion(
        items: menuItems,
        onBeforeOpen: onContextMenu,
        onSelected: (_) => onRemove(),
        child: card,
      ),
    );
  }

  void _selectCategoryCard(List<UiptvCategorySummary> categories, int index) {
    final selectedIndices = {
      for (var itemIndex = 0; itemIndex < categories.length; itemIndex++)
        if (_selectedCategoryDbIds.contains(categories[itemIndex].dbId))
          itemIndex,
    };
    final selection = desktopCardSelectionAfterClick(
      selectedIndices: selectedIndices,
      anchorIndex: _categorySelectionAnchor,
      clickedIndex: index,
      itemCount: categories.length,
      shortcutPressed:
          HardwareKeyboard.instance.isMetaPressed ||
          HardwareKeyboard.instance.isControlPressed,
      shiftPressed: HardwareKeyboard.instance.isShiftPressed,
    );
    setState(() {
      _categorySelectionAnchor = selection.anchorIndex;
      _selectedCategoryDbIds
        ..clear()
        ..addAll(
          selection.indices.map(
            (selectedIndex) => categories[selectedIndex].dbId,
          ),
        );
      _highlightedCategoryDbId = categories[index].dbId;
    });
  }

  void _updateCategorySelection(
    List<UiptvCategorySummary> categories,
    Set<int> indices,
  ) {
    setState(() {
      _selectedCategoryDbIds
        ..clear()
        ..addAll(
          indices
              .where((index) => index >= 0 && index < categories.length)
              .map((index) => categories[index].dbId),
        );
    });
  }

  Future<void> _removeSelectedCategories(
    UiptvAccountSummary account,
    List<UiptvCategorySummary> visibleCategories,
  ) async {
    final selected = visibleCategories
        .where(
          (category) =>
              category.dbId != 'all' &&
              _selectedCategoryDbIds.contains(category.dbId),
        )
        .toList();
    if (selected.isEmpty &&
        _highlightedCategoryDbId != null &&
        _highlightedCategoryDbId != 'all') {
      selected.addAll(
        visibleCategories.where(
          (category) => category.dbId == _highlightedCategoryDbId,
        ),
      );
    }
    if (selected.isEmpty) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => DesktopWindowAlertDialog(
        title: Text(_bookmarkText('commonConfirm', 'Confirm')),
        content: Text(
          '${_bookmarkText('autoRemove', 'Remove from cache')} (${selected.length})?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(_bookmarkText('autoCancel', 'Cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(_bookmarkText('autoRemove', 'Remove from cache')),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await widget.api.removeCachedCategories(
        accountId: account.dbId,
        mode: _selectedMode,
        categoryIds: selected.map((category) => category.dbId).toList(),
      );
      if (!mounted) return;
      setState(() {
        _categories = widget.api.categories(
          accountId: account.dbId,
          mode: _selectedMode,
        );
        final removedIds = selected.map((category) => category.dbId).toSet();
        _selectedCategoryDbIds.removeAll(removedIds);
        if (_selectedCategory != null &&
            removedIds.contains(_selectedCategory!.dbId)) {
          _selectedCategory = null;
          _channels = null;
        }
      });
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(error.toString())));
    }
  }

  void _selectChannelCard(List<UiptvChannelSummary> channels, int index) {
    final selectedIndices = {
      for (var itemIndex = 0; itemIndex < channels.length; itemIndex++)
        if (_selectedChannelDbIds.contains(channels[itemIndex].dbId)) itemIndex,
    };
    final selection = desktopCardSelectionAfterClick(
      selectedIndices: selectedIndices,
      anchorIndex: _channelSelectionAnchor,
      clickedIndex: index,
      itemCount: channels.length,
      shortcutPressed:
          HardwareKeyboard.instance.isMetaPressed ||
          HardwareKeyboard.instance.isControlPressed,
      shiftPressed: HardwareKeyboard.instance.isShiftPressed,
    );
    setState(() {
      _channelSelectionAnchor = selection.anchorIndex;
      _selectedChannelDbIds
        ..clear()
        ..addAll(
          selection.indices.map(
            (selectedIndex) => channels[selectedIndex].dbId,
          ),
        );
      _highlightedChannelDbId = channels[index].dbId;
    });
  }

  void _updateChannelSelection(
    List<UiptvChannelSummary> channels,
    Set<int> indices,
  ) {
    setState(() {
      _selectedChannelDbIds
        ..clear()
        ..addAll(
          indices
              .where((index) => index >= 0 && index < channels.length)
              .map((index) => channels[index].dbId),
        );
    });
  }

  Future<void> _applyChannelBookmarkAction(
    UiptvChannelSummary channel,
    List<UiptvChannelSummary> selectionItems,
    String action, {
    UiptvAccountSummary? account,
    UiptvCategorySummary? category,
  }) async {
    final selected = _selectedChannelDbIds.contains(channel.dbId)
        ? selectionItems
              .where((item) => _selectedChannelDbIds.contains(item.dbId))
              .toList()
        : [channel];
    if (action == 'removeBookmark') {
      for (final item in selected.where(
        (item) => item.isBookmarked && item.bookmarkId.isNotEmpty,
      )) {
        await _removeChannelBookmark(item);
      }
      return;
    }
    if (account == null || category == null) return;
    final bookmarkCategoryId = action.substring('bookmark:'.length);
    for (final item in selected) {
      await _addLiveBookmark(
        account.dbId,
        category.dbId,
        item.dbId,
        bookmarkCategoryId: bookmarkCategoryId,
      );
    }
  }

  UiptvWatchingNowEntry? _catalogueSeries;
  UiptvCategorySummary? _catalogueSeriesCategory;

  void _openCatalogueSeries(
    UiptvChannelSummary channel,
    UiptvAccountSummary account,
  ) {
    if (channel.playbackId.isEmpty) return;
    setState(() {
      _catalogueSeriesCategory = _selectedCategory;
      _catalogueSeries = UiptvWatchingNowEntry(
        isSeries: true,
        playbackId: channel.playbackId,
        accountName: account.accountName,
        title: channel.name,
        image: channel.logo,
        details: channel.description,
        season: '',
        updatedAt: 0,
      );
    });
  }

  Widget _catalogueSeriesDetails(UiptvWatchingNowEntry series) {
    return DesktopWatchingNowScreen(
      key: GlobalObjectKey('account-series-${series.playbackId}'),
      catalogueSeries: series,
      activeEpisodePlaybackId: _activeWatchingPlaybackId,
      catalogueCategoryTitle: _catalogueSeriesCategory?.title,
      onCatalogueBack: () => setState(() => _catalogueSeries = null),
      onCatalogueClose: _closeAccountBrowser,
      entries: const [],
      translations: _bookmarkTranslations,
      onPlay: (_) {},
      onPlayEpisode: _playWatchingEpisode,
      onPlayEpisodeQueue: (episodes, index) =>
          _playWatchingEpisodeQueue(episodes, index),
      onUpdateWatchingNow: _updateWatchingNowAction,
      playerOptions: _configuredPlayerOptions(),
      onPlayWithPlayer: (id, mode, path) =>
          _playWatchingReference(id, mode, playerPath: path),
      onBingeWatch: _playBingeWatchSeason,
      onRemove: (_) async {},
      reloadEpisodes: (entry, onBatch) => widget.api.watchingNowEpisodes(
        entry.playbackId,
        onBatch: onBatch,
        reload: true,
      ),
      loadEpisodes: (entry, onBatch) =>
          widget.api.watchingNowEpisodes(entry.playbackId, onBatch: onBatch),
      loadDetails: (entry) => widget.api.watchingNowDetails(entry.playbackId),
      onLoadMore: () {},
      loadingMore: false,
      hasMore: false,
    );
  }

  Widget _channelCard(
    UiptvChannelSummary channel,
    UiptvAccountSummary account,
    UiptvCategorySummary category, {
    List<UiptvChannelSummary>? visibleChannels,
    int channelIndex = 0,
    List<UiptvChannelSummary>? channelQueue,
  }) {
    final menuItems = <PopupMenuEntry<String>>[
      if (_selectedMode == 'series')
        PopupMenuItem(
          value: 'episodes',
          child: Text(_bookmarkText('autoViewEpisodes', 'View Episodes...')),
        ),
      for (final option
          in _selectedMode == 'series'
              ? const <({String label, String path})>[]
              : _configuredPlayerOptions())
        PopupMenuItem(
          value: 'player:${option.path}',
          child: Text(option.label),
        ),
      if (_selectedMode == 'itv' && channel.dbId.isNotEmpty) ...[
        DesktopContextSubmenuEntry(
          label: _bookmarkText('autoAddTo', 'Add to'),
          items: [
            PopupMenuItem(
              value: 'bookmark:',
              child: Text(_bookmarkText('autoAll', 'All')),
            ),
            for (final bookmarkCategory in _bookmarkCategoryItems)
              PopupMenuItem(
                value: 'bookmark:${bookmarkCategory.id}',
                child: Text(bookmarkCategory.name),
              ),
          ],
        ),
        if (channel.isBookmarked && channel.bookmarkId.isNotEmpty)
          PopupMenuItem(
            value: 'removeBookmark',
            child: Text(
              _bookmarkText('autoRemoveFromFavorite', 'Remove from favorite'),
            ),
          ),
        PopupMenuItem(
          value: 'guide',
          child: Text(_bookmarkText('epgOpenGuide', 'View Guide')),
        ),
      ],
    ];
    void playChannel({String playerPath = '__embedded_player__'}) =>
        _playChannel(
          account.dbId,
          category.dbId,
          channel.playbackId.isEmpty ? channel.dbId : channel.playbackId,
          mode: _selectedMode,
          channelCardDbId: channel.dbId,
          guideChannelDbId: channel.dbId,
          channelName: channel.name,
          channelLogo: channel.logo,
          watchingActionId: channel.watchingActionId,
          playerPath: playerPath,
          channelQueue: channelQueue,
        );
    final selectionItems = visibleChannels ?? [channel];
    void selectChannel() => _selectChannelCard(selectionItems, channelIndex);

    void playSelectedChannel({String playerPath = '__embedded_player__'}) {
      selectChannel();
      if (_selectedMode == 'series') {
        _openCatalogueSeries(channel, account);
      } else {
        playChannel(playerPath: playerPath);
      }
    }

    void onMenuSelected(String action) {
      if (action == 'episodes') {
        playSelectedChannel();
      } else if (action.startsWith('player:')) {
        playSelectedChannel(playerPath: action.substring('player:'.length));
      } else if (action == 'guide') {
        _showChannelGuide(channel, account, category);
      } else if (action == 'removeBookmark') {
        unawaited(_applyChannelBookmarkAction(channel, selectionItems, action));
      } else if (action.startsWith('bookmark:')) {
        unawaited(
          _applyChannelBookmarkAction(
            channel,
            selectionItems,
            action,
            account: account,
            category: category,
          ),
        );
      }
    }

    final selected = _selectedChannelDbIds.contains(channel.dbId);
    final focused = _highlightedChannelDbId == channel.dbId;
    final colorScheme = Theme.of(context).colorScheme;
    final card = _selectedMode != 'itv'
        ? DesktopMediaCard(
            key: Key('channel-card-${channel.dbId}'),
            title: channel.name,
            accountName: account.accountName,
            labels: [
              _selectedMode == 'series'
                  ? _bookmarkText('autoSeries', 'Series')
                  : _bookmarkText('autoVod', 'VOD'),
              if (_selectedMode == 'vod' && channel.description.isNotEmpty)
                channel.description,
            ],
            poster: DesktopChannelLogo(
              logo: channel.logo,
              selected: selected,
              label: channel.name,
              poster: true,
              posterWidth: 136,
            ),
            showPoster: _menuSettings['enableThumbnails'] as bool? ?? true,
            selected: selected || focused,
            actionLabel: _selectedMode == 'series'
                ? _bookmarkText('autoViewEpisodes', 'View Episodes...')
                : _bookmarkText('autoPlay', 'Play'),
            onActivate: playSelectedChannel,
            selectable: (child, _) => GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: _selectedMode == 'series'
                  ? playSelectedChannel
                  : selectChannel,
              onDoubleTap: _selectedMode == 'series'
                  ? null
                  : playSelectedChannel,
              child: child,
            ),
            trailing: PopupMenuButton<String>(
              tooltip: _bookmarkText('autoManage', 'Actions'),
              style: desktopEllipsisButtonStyle(context, diameter: 24),
              onSelected: onMenuSelected,
              itemBuilder: (_) => menuItems,
            ),
          )
        : Material(
            key: Key('channel-card-${channel.dbId}'),
            color: DesktopChannelCardStyle.background(
              colorScheme,
              selected: selected,
            ),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
              side: BorderSide(
                color: selected
                    ? DesktopChannelCardStyle.border(
                        colorScheme,
                        selected: true,
                      )
                    : focused
                    ? colorScheme.primary
                    : DesktopChannelCardStyle.border(
                        colorScheme,
                        selected: false,
                      ),
              ),
            ),
            child: InkWell(
              borderRadius: BorderRadius.circular(16),
              onTap: _selectedMode == 'series'
                  ? playSelectedChannel
                  : selectChannel,
              onDoubleTap: _selectedMode == 'series'
                  ? null
                  : playSelectedChannel,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Row(
                  children: [
                    if (_menuSettings['enableThumbnails'] as bool? ?? true) ...[
                      DesktopChannelLogo(
                        logo: channel.logo,
                        selected: selected,
                        label: channel.name,
                      ),
                      const SizedBox(width: 12),
                    ],
                    Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            channel.name,
                            maxLines:
                                (_menuSettings['enableThumbnails'] as bool? ??
                                    true)
                                ? 2
                                : 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: DesktopChannelCardStyle.foreground(
                                colorScheme,
                                selected: selected,
                              ),
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          if (_menuSettings['enableThumbnails'] as bool? ??
                              true)
                            const SizedBox(height: 5),
                          if (_menuSettings['enableThumbnails'] as bool? ??
                              true)
                            Text(
                              channel.number.isEmpty
                                  ? channel.description
                                  : '${channel.number}  ${channel.description}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: DesktopChannelCardStyle.mutedForeground(
                                  colorScheme,
                                  selected: selected,
                                ),
                                fontSize: 12,
                              ),
                            ),
                        ],
                      ),
                    ),
                    if (_playingChannelCardDbId == channel.dbId)
                      const Padding(
                        padding: EdgeInsets.only(left: 5),
                        child: SizedBox(
                          width: 14,
                          height: 24,
                          child: _PlayingCardIndicator(),
                        ),
                      ),
                    DesktopHoverAction(
                      visible: _hoveredChannelDbId == channel.dbId,
                      extent: 24,
                      child: PopupMenuButton<String>(
                        tooltip: _bookmarkText('autoManage', 'Actions'),
                        style: desktopEllipsisButtonStyle(
                          context,
                          diameter: 24,
                        ),
                        icon: Icon(
                          Icons.more_horiz,
                          color: DesktopChannelCardStyle.mutedForeground(
                            colorScheme,
                            selected: selected,
                          ),
                        ),
                        onSelected: onMenuSelected,
                        itemBuilder: (_) => menuItems,
                      ),
                    ),
                    if (channel.isBookmarked)
                      const Padding(
                        padding: EdgeInsets.only(left: 5),
                        child: SizedBox(
                          width: 16,
                          height: 24,
                          child: Center(
                            child: Icon(
                              Icons.favorite,
                              color: Color(0xFFE03131),
                              size: 16,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          );
    return MouseRegion(
      onEnter: (_) => setState(() => _hoveredChannelDbId = channel.dbId),
      onExit: (_) {
        if (_hoveredChannelDbId == channel.dbId) {
          setState(() => _hoveredChannelDbId = null);
        }
      },
      child: DesktopContextMenuRegion(
        items: menuItems,
        onBeforeOpen: () {
          if (!_selectedChannelDbIds.contains(channel.dbId)) selectChannel();
        },
        onSelected: onMenuSelected,
        child: card,
      ),
    );
  }

  Future<void> _playChannel(
    String accountDbId,
    String categoryDbId,
    String channelDbId, {
    String mode = 'itv',
    String? channelCardDbId,
    String? guideChannelDbId,
    String? channelName,
    String? channelLogo,
    String? watchingActionId,
    String playerPath = '__embedded_player__',
    List<UiptvChannelSummary>? channelQueue,
  }) async {
    Future<Map<String, dynamic>> resolveChannelPlayback() =>
        widget.api.resolveLivePlayback(
          accountId: accountDbId,
          categoryDbId: categoryDbId,
          channelDbId: channelDbId,
          mode: mode,
        );
    final resolver = resolveChannelPlayback;
    final isEmbeddedPlayer = playerPath == '__embedded_player__';
    final stopExistingEmbeddedPlayer = _showPlayer;
    _playingChannelCardDbId = channelCardDbId;
    _playingBookmarkDbId = null;
    final generation = _beginPlaybackSource(
      resolver,
      live: mode == 'itv',
      showEmbeddedPlayer: isEmbeddedPlayer,
    );
    try {
      if (isEmbeddedPlayer || stopExistingEmbeddedPlayer) {
        await _player.stop();
      }
      if (playerPath == '__web_browser_player__') {
        final channelRowDbId = channelCardDbId ?? '';
        final browserUri = DesktopPlayerLauncher.channelBrowserUri(
          serverPort: await _webPlayerPort(),
          accountId: accountDbId,
          categoryId: categoryDbId,
          channelDbId: channelRowDbId,
          channelReference: channelRowDbId.isEmpty ? channelDbId : '',
          channelName: channelName ?? '',
          channelLogo: channelLogo ?? '',
          mode: mode,
        );
        await _launchExternalPlayback(playerPath, browserUri.toString());
        _cancelPlaybackRecovery();
        _activePlaybackResolver = null;
        if (mounted && generation == _playbackGeneration) {
          setState(() {
            _showPlayer = false;
            _playbackLoading = false;
            _playbackTerminalError = null;
          });
        }
      } else {
        await _resolveAndPlaySource(
          resolver,
          generation,
          playerPath: playerPath,
        );
      }
      if (!mounted || generation != _playbackGeneration) return;
      if (mounted) {
        setState(() {
          _playerGuideRequestGeneration++;
          _playerGuideLoading = false;
          _playerGuideContext = mode == 'itv' && guideChannelDbId != null
              ? (
                  accountId: accountDbId,
                  categoryId: categoryDbId,
                  channelId: guideChannelDbId,
                )
              : null;
          _playerGuideBookmarkId = null;
          _playerGuideChannelName = channelName;
          _playerGuide = null;
          _playerChannelQueue = List.unmodifiable(channelQueue ?? const []);
          _playerChannelIndex = _playerChannelQueue.indexWhere(
            (channel) => channel.dbId == guideChannelDbId,
          );
          if (_selectedAccount?.dbId == accountDbId &&
              _selectedCategory?.dbId == categoryDbId &&
              _selectedMode == mode &&
              channelCardDbId != null) {
            _highlightedChannelDbId = channelCardDbId;
            _selectedChannelDbIds
              ..clear()
              ..add(channelCardDbId);
            _channelSelectionAnchor = -1;
          }
          _playerEpisodeQueue = const [];
          _playerEpisodeIndex = -1;
          _playerBookmarkQueue = const [];
          _playerBookmarkIndex = -1;
          _playerChannelAccountDbId = accountDbId;
          _playerChannelCategoryDbId = categoryDbId;
          _playerChannelMode = mode;
          if (mode == 'vod' && watchingActionId?.isNotEmpty == true) {
            _activeWatchingPlaybackId = watchingActionId;
          }
          if (playerPath != '__embedded_player__') {
            _showPlayer = false;
            _playbackLoading = false;
          }
        });
        if (DesktopPlayerLayout.supportsEpgForMode(mode: mode) &&
            _menuSettings['epgEnabled'] == true) {
          unawaited(_loadPlayerGuide());
        }
        if (mode == 'vod' && watchingActionId?.isNotEmpty == true) {
          await widget.api.updateWatchingNowAction(
            playbackId: watchingActionId!,
            save: true,
          );
          if (mounted) {
            final refreshedWatchingNow = widget.api.watchingNow(
              search: _watchingSearch,
            );
            setState(() {
              _watchingNow = refreshedWatchingNow;
            });
          }
        }
      }
    } catch (error) {
      if (!mounted || generation != _playbackGeneration) return;
      _activePlaybackResolver = null;
      _cancelPlaybackRecovery();
      _showPlaybackRequestError(
        showEmbeddedPlayer: isEmbeddedPlayer,
        error: error,
      );
    }
  }

  Future<void> _navigatePlayerChannel(int direction) async {
    if (_playerChannelNavigationBusy) return;
    if (_playerEpisodeQueue.isNotEmpty) {
      final nextIndex = _playerEpisodeIndex + direction;
      if (nextIndex < 0 || nextIndex >= _playerEpisodeQueue.length) return;
      final episode = _playerEpisodeQueue[nextIndex];
      setState(() => _playerChannelNavigationBusy = true);
      try {
        await _playWatchingReference(
          episode.playbackId,
          'series',
          episodeQueue: _playerEpisodeQueue,
          episodeIndex: nextIndex,
        );
      } finally {
        if (mounted) setState(() => _playerChannelNavigationBusy = false);
      }
      return;
    }
    if (_playerBookmarkQueue.isNotEmpty) {
      final nextIndex = _playerBookmarkIndex + direction;
      if (nextIndex < 0 || nextIndex >= _playerBookmarkQueue.length) return;
      final bookmark = _playerBookmarkQueue[nextIndex];
      setState(() => _playerChannelNavigationBusy = true);
      try {
        await _playBookmark(
          bookmark.dbId,
          channelName: bookmark.channelName,
          mode: bookmark.mode,
          bookmarkQueue: _playerBookmarkQueue,
        );
      } finally {
        if (mounted) {
          setState(() => _playerChannelNavigationBusy = false);
        }
      }
      return;
    }
    final nextIndex = _playerChannelIndex + direction;
    if (_playerChannelNavigationBusy ||
        nextIndex < 0 ||
        nextIndex >= _playerChannelQueue.length ||
        _playerChannelAccountDbId == null ||
        _playerChannelCategoryDbId == null) {
      return;
    }
    final channel = _playerChannelQueue[nextIndex];
    setState(() => _playerChannelNavigationBusy = true);
    try {
      await _playChannel(
        _playerChannelAccountDbId!,
        _playerChannelCategoryDbId!,
        channel.playbackId.isEmpty ? channel.dbId : channel.playbackId,
        mode: _playerChannelMode,
        channelCardDbId: channel.dbId,
        guideChannelDbId: channel.dbId,
        channelName: channel.name,
        channelLogo: channel.logo,
        channelQueue: _playerChannelQueue,
      );
    } finally {
      if (mounted) {
        setState(() => _playerChannelNavigationBusy = false);
      }
    }
  }

  Future<void> _playBookmark(
    String bookmarkDbId, {
    String? channelName,
    String mode = 'itv',
    String playerPath = '__embedded_player__',
    List<UiptvBookmarkSummary>? bookmarkQueue,
  }) async {
    Future<Map<String, dynamic>> resolveBookmark() =>
        widget.api.resolveBookmarkPlayback(bookmarkDbId);
    final resolver = resolveBookmark;
    final isEmbeddedPlayer = playerPath == '__embedded_player__';
    final stopExistingEmbeddedPlayer = _showPlayer;
    if (_section == _DesktopSection.favourites) {
      _highlightedBookmarkDbId = bookmarkDbId;
      _selectedBookmarkDbIds
        ..clear()
        ..add(bookmarkDbId);
      _bookmarkSelectionAnchor = -1;
    }
    _playingBookmarkDbId = bookmarkDbId;
    _playingChannelCardDbId = null;
    final generation = _beginPlaybackSource(
      resolver,
      live: false,
      showEmbeddedPlayer: isEmbeddedPlayer,
    );
    try {
      if (isEmbeddedPlayer || stopExistingEmbeddedPlayer) {
        await _player.stop();
      }
      if (playerPath == '__web_browser_player__') {
        final browserUri = DesktopPlayerLauncher.bookmarkBrowserUri(
          serverPort: await _webPlayerPort(),
          bookmarkId: bookmarkDbId,
          mode: mode,
        );
        await _launchExternalPlayback(playerPath, browserUri.toString());
        if (!mounted || generation != _playbackGeneration) return;
        _cancelPlaybackRecovery();
        _activePlaybackResolver = null;
        _activePlaybackIsLive = mode == 'itv';
        setState(() {
          _showPlayer = false;
          _playbackLoading = false;
          _playbackTerminalError = null;
          _playerChannelMode = mode;
          _playerChannelQueue = const [];
          _playerChannelIndex = -1;
          _playerBookmarkQueue = const [];
          _playerBookmarkIndex = -1;
          _playerChannelAccountDbId = null;
          _playerChannelCategoryDbId = null;
          _playerGuideRequestGeneration++;
          _playerGuideLoading = false;
          _playerGuideContext = null;
          _playerGuideBookmarkId = null;
          _playerGuideChannelName = channelName;
          _playerGuide = null;
        });
        return;
      }
      final playback = await resolver();
      if (generation != _playbackGeneration) return;
      final resolvedMode = (playback['mode'] as String? ?? mode).toLowerCase();
      _activePlaybackIsLive = resolvedMode == 'itv';
      final playbackTitle = (playback['title'] as String?) ?? channelName ?? '';
      await _openResolvedPlayback(
        playback,
        resolver,
        generation,
        playerPath: playerPath,
      );
      if (!mounted || generation != _playbackGeneration) return;
      if (mounted) {
        final playableBookmarkQueue = playerPath == '__embedded_player__'
            ? DesktopBookmarkQueue.forPlayback(
                bookmarks: bookmarkQueue ?? const <UiptvBookmarkSummary>[],
                currentBookmarkDbId: bookmarkDbId,
              )
            : const <UiptvBookmarkSummary>[];
        final canLoadGuide = DesktopPlayerLayout.supportsEpgForMode(
          mode: resolvedMode,
        );
        setState(() {
          _playerChannelMode = resolvedMode;
          _playerChannelQueue = const [];
          _playerChannelIndex = -1;
          _playerEpisodeQueue = const [];
          _playerEpisodeIndex = -1;
          _playerBookmarkQueue = List.unmodifiable(playableBookmarkQueue);
          _playerBookmarkIndex = playableBookmarkQueue.indexWhere(
            (item) => item.dbId == bookmarkDbId,
          );
          _playerChannelAccountDbId = null;
          _playerChannelCategoryDbId = null;
          _playerGuideRequestGeneration++;
          _playerGuideLoading = false;
          _playerGuideContext = null;
          _playerGuideBookmarkId = canLoadGuide ? bookmarkDbId : null;
          _playerGuideChannelName = playbackTitle.isEmpty
              ? null
              : playbackTitle;
          _playerGuide = null;
        });
        if (canLoadGuide && _menuSettings['epgEnabled'] == true) {
          unawaited(_loadPlayerGuide());
        }
      }
    } catch (error) {
      if (!mounted || generation != _playbackGeneration) return;
      _activePlaybackResolver = null;
      _cancelPlaybackRecovery();
      _showPlaybackRequestError(
        showEmbeddedPlayer: isEmbeddedPlayer,
        error: error,
      );
    }
  }

  Future<void> _addLiveBookmark(
    String accountDbId,
    String categoryDbId,
    String channelDbId, {
    String? bookmarkCategoryId,
  }) async {
    try {
      await widget.api.addLiveBookmark(
        accountDbId: accountDbId,
        categoryDbId: categoryDbId,
        channelDbId: channelDbId,
        bookmarkCategoryId: bookmarkCategoryId,
      );
      if (mounted) {
        setState(() {
          _bookmarks = _loadFavouriteItems(_favouriteCategory);
          if (_selectedAccount?.dbId == accountDbId &&
              _selectedCategory?.dbId == categoryDbId) {
            _channels = widget.api.channels(
              accountId: accountDbId,
              categoryDbId: categoryDbId,
              mode: _selectedMode,
            );
            _additionalChannels.clear();
            _lastChannelPage = null;
          }
        });
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('Added to favourites')));
      }
    } catch (error) {
      if (mounted) {
        final message = error is UiptvApiException
            ? error.message
            : 'Unable to add favourite';
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(message)));
      }
    }
  }

  Future<void> _removeChannelBookmark(UiptvChannelSummary channel) async {
    try {
      await widget.api.deleteBookmark(channel.bookmarkId);
      if (!mounted) return;
      final account = _selectedAccount;
      final category = _selectedCategory;
      setState(() {
        if (account != null && category != null) {
          _channels = widget.api.channels(
            accountId: account.dbId,
            categoryDbId: category.dbId,
            mode: _selectedMode,
          );
          _additionalChannels.clear();
          _lastChannelPage = null;
        }
        _bookmarks = _loadFavouriteItems(_favouriteCategory);
      });
    } catch (error) {
      _showMenuError(error);
    }
  }

  Future<void> _loadMoreWatchingNow(UiptvWatchingNowSnapshot current) async {
    if (_loadingMoreWatchingNow) return;
    final request = _watchingNow;
    setState(() => _loadingMoreWatchingNow = true);
    try {
      final next = await widget.api.watchingNow(
        offset: current.offset + 100,
        search: _watchingSearch,
      );
      if (!mounted || !identical(request, _watchingNow)) {
        return;
      }
      final entries = [...current.entries, ...next.entries]
        ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
      setState(() {
        _watchingNow = Future.value(
          UiptvWatchingNowSnapshot(
            entries: entries,
            offset: next.offset,
            hasMoreSeries: next.hasMoreSeries,
            hasMoreVod: next.hasMoreVod,
          ),
        );
      });
    } catch (error) {
      if (mounted) {
        final message = error is UiptvApiException
            ? error.message
            : 'Unable to load more watching history';
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(message)));
      }
    } finally {
      if (mounted) {
        setState(() => _loadingMoreWatchingNow = false);
      }
    }
  }

  Widget _accountModePills(
    UiptvAccountSummary account, {
    required bool fillAvailable,
  }) {
    final supportsVodAndSeries =
        account.type.toUpperCase().contains('STALKER') ||
        account.type.toUpperCase().contains('XTREME');
    return DesktopAccountModePillBar(
      selectedMode: _selectedMode,
      supportsVodAndSeries: supportsVodAndSeries,
      fillAvailable: fillAvailable,
      labels: {
        'autoAccount': _bookmarkText('autoAccount', 'Accounts'),
        'autoTvChannels': _bookmarkText('autoTvChannels', 'TV Channels'),
        'autoVod': _bookmarkText('autoVod', 'VOD'),
        'autoSeries': _bookmarkText('autoSeries', 'Series'),
      },
      onSelected: (mode) {
        if (mode == 'accounts') {
          _closeAccountBrowser();
          return;
        }
        setState(() {
          _selectedMode = mode;
          _selectedCategory = null;
          _channels = null;
          _additionalChannels.clear();
          _lastChannelPage = null;
          _categories = widget.api.categories(
            accountId: account.dbId,
            mode: mode,
          );
        });
      },
    );
  }

  void _closeAccountBrowser() {
    setState(() {
      _selectedAccount = null;
      _selectedCategory = null;
      _selectedMode = 'itv';
      _categories = null;
      _channels = null;
      _catalogueSearchController.clear();
      _additionalChannels.clear();
      _lastChannelPage = null;
    });
  }

  Future<void> _playWatchingNow(UiptvWatchingNowEntry entry) async {
    await _playWatchingReference(
      entry.playbackId,
      entry.isSeries ? 'series' : 'vod',
    );
  }

  Future<void> _playWatchingEpisode(UiptvWatchingNowEpisode episode) async {
    await _playWatchingReference(episode.playbackId, 'series');
  }

  Future<void> _playWatchingEpisodeQueue(
    List<UiptvWatchingNowEpisode> episodes,
    int index,
  ) async {
    if (index < 0 || index >= episodes.length) return;
    if (mounted) {
      setState(() => _activeWatchingPlaybackId = episodes[index].playbackId);
    }
    await _playWatchingReference(
      episodes[index].playbackId,
      'series',
      episodeQueue: episodes,
      episodeIndex: index,
    );
  }

  String _seriesEpisodeDisplayTitle(UiptvWatchingNowEpisode episode) {
    final rawSeriesTitle = _section == _DesktopSection.watchingNow
        ? _selectedWatchingSeries?.title
        : _catalogueSeries?.title;
    var seriesTitle = (rawSeriesTitle ?? '').trim();
    seriesTitle = seriesTitle
        .replaceFirst(RegExp(r'^[A-Za-z]{2}\s*-\s*'), '')
        .replaceFirst(RegExp(r'\s*\([^)]*\)\s*$'), '')
        .replaceFirst(
          RegExp(r'\s+(?:4K|UHD|FHD|HD)\s*$', caseSensitive: false),
          '',
        )
        .trim();
    final season = episode.season.isEmpty ? '1' : episode.season;
    var episodeNumber = episode.episodeNum.trim();
    if (episodeNumber.isEmpty) {
      final match = RegExp(
        r'(?:s\d{1,2}\s*e|\b\d{1,2}x|episode\s*)(\d{1,3})',
        caseSensitive: false,
      ).firstMatch(episode.title);
      episodeNumber = match?.group(1) ?? episode.title.trim();
    }
    final episodeLabel = 'Season $season - Episode $episodeNumber';
    return seriesTitle.isEmpty ? episodeLabel : '$seriesTitle $episodeLabel';
  }

  Future<void> _removeWatchingNow(UiptvWatchingNowEntry entry) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => DesktopWindowAlertDialog(
        title: Text(_bookmarkText('autoRemove', 'Remove')),
        content: Text(
          _bookmarkText(
            'autoRemoveFromWatchingNowConfirm',
            'Remove "{0}" from Watching Now?',
          ).replaceAll('{0}', entry.title),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(_bookmarkText('commonClose', 'Close')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(_bookmarkText('commonConfirm', 'Confirm')),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      await widget.api.removeWatchingNow(entry.playbackId);
      if (mounted) {
        final refreshedWatchingNow = widget.api.watchingNow();
        setState(() {
          _watchingNow = refreshedWatchingNow;
        });
      }
    } catch (error) {
      if (mounted) {
        final message = error is UiptvApiException
            ? error.message
            : 'Unable to remove this item from Watching Now';
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(message)));
      }
    }
  }

  Future<bool> _updateWatchingNowAction(String playbackId, bool save) async {
    try {
      await widget.api.updateWatchingNowAction(
        playbackId: playbackId,
        save: save,
      );
      if (mounted) {
        final refreshedWatchingNow = widget.api.watchingNow(
          search: _watchingSearch,
        );
        setState(() {
          _watchingNow = refreshedWatchingNow;
          _activeWatchingPlaybackId = null;
        });
      }
      return true;
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(error.toString())));
      }
      return false;
    }
  }

  Future<void> _playBingeWatchSeason(
    String seriesPlaybackId,
    String season,
    String playerPath,
  ) async {
    try {
      final playlist = await widget.api.createBingeWatchPlaylist(
        playbackId: seriesPlaybackId,
        season: season,
      );
      final playlistUrl = playlist.url;
      if (playlistUrl.isEmpty) {
        throw UiptvApiException(422, 'The season playlist did not resolve');
      }
      if (playerPath != '__embedded_player__') {
        // A separate player owns its own process; keep embedded playback intact.
        await _launchExternalPlayback(playerPath, playlistUrl);
        return;
      }
      if (!mounted) return;
      final episodeTitle = _seriesEpisodeDisplayTitle(
        UiptvWatchingNowEpisode(
          playbackId: playlist.firstEpisodePlaybackId,
          title: playlist.firstEpisodeTitle,
          season: season,
          episodeNum: playlist.firstEpisodeNumber,
          image: '',
        ),
      );
      Future<Map<String, dynamic>> resolvePlaylist() async => {
        'url': playlistUrl,
        'title': episodeTitle,
      };
      final resolver = resolvePlaylist;
      final generation = _beginPlaybackSource(
        resolver,
        live: false,
        showEmbeddedPlayer: true,
      );
      setState(() {
        _activeWatchingPlaybackId = null;
        _playingBookmarkDbId = null;
        _playingChannelCardDbId = null;
        _playerChannelMode = 'series';
        _playerEpisodeQueue = const [];
        _playerEpisodeIndex = -1;
        _playerBookmarkQueue = const [];
        _playerBookmarkIndex = -1;
        _playerChannelQueue = const [];
        _playerChannelIndex = -1;
        _playerChannelAccountDbId = null;
        _playerChannelCategoryDbId = null;
        _playerGuideRequestGeneration++;
        _playerGuideLoading = false;
        _playerGuideContext = null;
        _playerGuideBookmarkId = null;
        _playerGuideChannelName = episodeTitle;
        _playerGuide = null;
      });
      await _player.stop();
      await _resolveAndPlaySource(resolver, generation);
      if (mounted && generation == _playbackGeneration) {
        setState(
          () => _activeWatchingPlaybackId = playlist.firstEpisodePlaybackId,
        );
      }
    } catch (error) {
      if (!mounted) return;
      final message = error is UiptvApiException
          ? error.message
          : error is ProcessException
          ? '${_bookmarkText('autoAnErrorOccurredDuringPlayback', 'Unable to play this stream.')}: ${error.message} (${error.executable})'
          : _bookmarkText(
              'autoAnErrorOccurredDuringPlayback',
              'Unable to play this stream.',
            );
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));
    }
  }

  Future<void> _playWatchingReference(
    String playbackId,
    String mode, {
    String playerPath = '__embedded_player__',
    List<UiptvWatchingNowEpisode> episodeQueue = const [],
    int episodeIndex = -1,
  }) async {
    Future<Map<String, dynamic>> resolveWatchingReference() =>
        widget.api.resolveWatchingNowPlayback(playbackId, mode: mode);
    final resolver = resolveWatchingReference;
    final embedded = playerPath == '__embedded_player__';
    if (!embedded) {
      // External targets own their playback lifecycle. Resolving or launching
      // one must not invalidate recovery for, hide, or stop the embedded player.
      try {
        final playback = await resolver();
        final url = playback['url'] as String?;
        if (url == null || url.isEmpty) {
          throw UiptvApiException(422, 'The playback source did not resolve');
        }
        await _launchExternalPlayback(playerPath, url);
        await widget.api.updateWatchingNowAction(
          playbackId: playbackId,
          save: true,
        );
        if (mounted) {
          final refreshedWatchingNow = widget.api.watchingNow(
            search: _watchingSearch,
          );
          setState(() {
            _activeWatchingPlaybackId = playbackId;
            _watchingNow = refreshedWatchingNow;
          });
        }
      } catch (error) {
        if (!mounted) return;
        final message = error is UiptvApiException
            ? error.message
            : error is ProcessException
            ? '${_bookmarkText('autoAnErrorOccurredDuringPlayback', 'Unable to play this stream.')}: ${error.message} (${error.executable})'
            : _bookmarkText(
                'autoAnErrorOccurredDuringPlayback',
                'Unable to play this stream.',
              );
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(message)));
      }
      return;
    }
    final generation = _beginPlaybackSource(
      resolver,
      live: false,
      showEmbeddedPlayer: true,
    );
    try {
      await _player.stop();
      final playback = await _resolveAndPlaySource(resolver, generation);
      final episodeTitle =
          episodeQueue.isNotEmpty &&
              episodeIndex >= 0 &&
              episodeIndex < episodeQueue.length
          ? _seriesEpisodeDisplayTitle(episodeQueue[episodeIndex])
          : '';
      await widget.api.updateWatchingNowAction(
        playbackId: playbackId,
        save: true,
      );
      if (!mounted || generation != _playbackGeneration) return;
      if (mounted) {
        final refreshedWatchingNow = widget.api.watchingNow(
          search: _watchingSearch,
        );
        setState(() {
          _playerChannelMode = mode;
          _playerEpisodeQueue = episodeQueue;
          _playerEpisodeIndex = episodeQueue.isEmpty ? -1 : episodeIndex;
          _playerChannelQueue = const [];
          _playerChannelIndex = -1;
          _playerBookmarkQueue = const [];
          _playerBookmarkIndex = -1;
          _playerGuideRequestGeneration++;
          _playerGuideLoading = false;
          _playerGuideContext = null;
          _playerGuideBookmarkId = null;
          _playerGuideChannelName = episodeTitle.isNotEmpty
              ? episodeTitle
              : (playback['title'] as String? ?? '').trim();
          _playerGuide = null;
          _activeWatchingPlaybackId = playbackId;
          _watchingNow = refreshedWatchingNow;
        });
      }
    } catch (error) {
      if (!mounted || generation != _playbackGeneration) return;
      _activePlaybackResolver = null;
      _cancelPlaybackRecovery();
      _showPlaybackRequestError(showEmbeddedPlayer: embedded, error: error);
    }
  }

  Future<void> _loadMoreChannels(
    UiptvChannelPage currentPage,
    UiptvAccountSummary account,
    UiptvCategorySummary category,
  ) async {
    setState(() => _loadingMoreChannels = true);
    try {
      final nextPage = await widget.api.channels(
        accountId: account.dbId,
        categoryDbId: category.dbId,
        mode: _selectedMode,
        page: currentPage.nextPage,
        apiOffset: currentPage.apiOffset,
      );
      if (!mounted || _selectedCategory?.dbId != category.dbId) {
        return;
      }
      final query = _catalogueSearchController.text.trim();
      setState(() {
        _additionalChannels.addAll(nextPage.items);
        _lastChannelPage = nextPage;
        if (_playerChannelIndex >= 0 &&
            _playerChannelAccountDbId == account.dbId &&
            _playerChannelCategoryDbId == category.dbId) {
          _playerChannelQueue = DesktopChannelQueue.appendFiltered(
            current: _playerChannelQueue,
            nextPage: nextPage.items,
            query: query,
          );
        }
      });
    } catch (error) {
      if (mounted) {
        final message = error is UiptvApiException
            ? error.message
            : 'Unable to load more channels';
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(message)));
      }
    } finally {
      if (mounted) {
        setState(() => _loadingMoreChannels = false);
      }
    }
  }

  Widget _error(Object? error) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Text(
          error is UiptvApiException
              ? error.message
              : 'Unable to connect to the local UIPTV API',
          textAlign: TextAlign.center,
        ),
      ),
    );
  }
}

class _PlayingCardIndicator extends StatelessWidget {
  const _PlayingCardIndicator();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: SizedBox(
        key: const ValueKey('playing-card-indicator'),
        width: 14,
        height: 14,
        child: Center(
          child: Container(
            width: 6,
            height: 6,
            decoration: const BoxDecoration(
              color: Color(0xFF22C55E),
              shape: BoxShape.circle,
            ),
          ),
        ),
      ),
    );
  }
}
