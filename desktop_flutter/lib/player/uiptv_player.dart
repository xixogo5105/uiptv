import 'dart:async';

import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:flutter/foundation.dart';

class UiptvPlayer {
  /// Defaults shared by the embedded libmpv player on all desktop platforms.
  /// Add runtime-settable mpv properties here; use [defaultMpvProfiles] for
  /// named profiles such as `gpu-hq` that are available in the linked mpv.
  static const String defaultHardwareDecoder = 'auto-safe';
  static const Map<String, String> defaultMpvOptions = {
    'hwdec': defaultHardwareDecoder,
  };
  static const List<String> defaultMpvProfiles = [];

  static const String _mpvOptionOverrides = String.fromEnvironment(
    'UIPTV_MPV_OPTIONS',
  );
  static const String _mpvProfileOverrides = String.fromEnvironment(
    'UIPTV_MPV_PROFILES',
  );
  // Example: --dart-define=UIPTV_MPV_OPTIONS=hwdec=auto-copy,video-sync=audio
  //          --dart-define=UIPTV_MPV_PROFILES=gpu-hq

  UiptvPlayer({
    this._onStateChanged,
    this.onPlaybackStarted,
    this.onPlaybackFailure,
    this.onPlaybackCompleted,
  }) {
    player = Player(
      configuration: PlayerConfiguration(
        bufferSize: 64 * 1024 * 1024,
        ready: () => unawaited(_applyMpvDefaults()),
      ),
    );
    controller = VideoController(
      player,
      configuration: const VideoControllerConfiguration(
        enableHardwareAcceleration: true,
        hwdec: defaultHardwareDecoder,
      ),
    );
    _playingSubscription = player.stream.playing.listen((value) {
      playing = value;
      if (value && !_stopping) onPlaybackStarted?.call();
      _onStateChanged?.call();
    });
    _bufferingSubscription = player.stream.buffering.listen((value) {
      buffering = value;
      _onStateChanged?.call();
    });
    _errorSubscription = player.stream.error.listen((value) {
      error = value;
      if (value.isNotEmpty && !_stopping) onPlaybackFailure?.call(value);
      _onStateChanged?.call();
    });
    _completedSubscription = player.stream.completed.listen((value) {
      if (value && !_stopping) onPlaybackCompleted?.call();
    });
    _widthSubscription = player.stream.width.listen((value) {
      width = value;
      _onStateChanged?.call();
    });
    _heightSubscription = player.stream.height.listen((value) {
      height = value;
      _onStateChanged?.call();
    });
    _positionSubscription = player.stream.position.listen((value) {
      position = value;
      _onStateChanged?.call();
    });
    _durationSubscription = player.stream.duration.listen((value) {
      duration = value;
      _onStateChanged?.call();
    });
    _tracksSubscription = player.stream.tracks.listen((value) {
      tracks = value;
      _onStateChanged?.call();
    });
    _trackSubscription = player.stream.track.listen((_) {
      _onStateChanged?.call();
    });
  }

  final void Function()? _onStateChanged;
  final void Function()? onPlaybackStarted;
  final void Function(String)? onPlaybackFailure;
  final void Function()? onPlaybackCompleted;
  final Completer<void> _mpvDefaultsReady = Completer<void>();
  late final Player player;
  late final VideoController controller;
  late final StreamSubscription<bool> _playingSubscription;
  late final StreamSubscription<bool> _bufferingSubscription;
  late final StreamSubscription<String> _errorSubscription;
  late final StreamSubscription<bool> _completedSubscription;
  late final StreamSubscription<int?> _widthSubscription;
  late final StreamSubscription<int?> _heightSubscription;
  late final StreamSubscription<Duration> _positionSubscription;
  late final StreamSubscription<Duration> _durationSubscription;
  late final StreamSubscription<Tracks> _tracksSubscription;
  late final StreamSubscription<Track> _trackSubscription;

  bool playing = false;
  bool buffering = false;
  String? error;
  int? width;
  int? height;
  Duration position = Duration.zero;
  Duration duration = Duration.zero;
  Tracks tracks = const Tracks();
  Media? _currentMedia;
  double _volume = 50;
  bool _muted = true;
  bool _stopping = false;

  String get videoCodec {
    final selected = player.state.track.video.codec;
    if (selected != null && selected.trim().isNotEmpty) return selected;
    for (final track in tracks.video) {
      if (track.codec?.trim().isNotEmpty == true) return track.codec!;
    }
    return '';
  }

  String get audioCodec {
    final selected = player.state.track.audio.codec;
    if (selected != null && selected.trim().isNotEmpty) return selected;
    for (final track in tracks.audio) {
      if (track.codec?.trim().isNotEmpty == true) return track.codec!;
    }
    return '';
  }

  double? get videoFrameRate {
    final selected = player.state.track.video.fps;
    if (selected != null && selected.isFinite && selected > 0) {
      return selected;
    }
    final firstTrack = _firstVideoTrack?.fps;
    if (firstTrack != null && firstTrack.isFinite && firstTrack > 0) {
      return firstTrack;
    }
    return null;
  }

  int? get videoWidth =>
      width ?? player.state.track.video.w ?? _firstVideoTrack?.w;

  int? get videoHeight =>
      height ?? player.state.track.video.h ?? _firstVideoTrack?.h;

  VideoTrack? get _firstVideoTrack =>
      tracks.video.isEmpty ? null : tracks.video.first;

  Future<void> playUrl(String url, {Map<String, String>? headers}) async {
    await _mpvDefaultsReady.future;
    _stopping = false;
    _currentMedia = Media(url, httpHeaders: headers);
    error = null;
    _onStateChanged?.call();
    await player.setVolume(_muted ? 0 : _volume);
    await player.open(_currentMedia!);
  }

  Future<void> _applyMpvDefaults() async {
    try {
      final nativePlayer = player.platform;
      if (nativePlayer is NativePlayer) {
        final options = <String, String>{
          ...defaultMpvOptions,
          ..._parseAssignments(_mpvOptionOverrides),
        };
        for (final entry in options.entries) {
          if (entry.key == 'profile') {
            await nativePlayer.command(['apply-profile', entry.value]);
          } else {
            await nativePlayer.setProperty(entry.key, entry.value);
          }
        }

        final profiles = [
          ...defaultMpvProfiles,
          ..._mpvProfileOverrides
              .split(',')
              .map((value) => value.trim())
              .where((value) => value.isNotEmpty),
        ];
        for (final profile in profiles) {
          await nativePlayer.command(['apply-profile', profile]);
        }
      }
    } catch (error, stackTrace) {
      debugPrint('Unable to apply configured mpv defaults: $error');
      debugPrintStack(stackTrace: stackTrace);
    } finally {
      if (!_mpvDefaultsReady.isCompleted) _mpvDefaultsReady.complete();
    }
  }

  static Map<String, String> _parseAssignments(String value) {
    final options = <String, String>{};
    for (final assignment in value.split(',')) {
      final separator = assignment.indexOf('=');
      if (separator <= 0) continue;
      final key = assignment.substring(0, separator).trim();
      final optionValue = assignment.substring(separator + 1).trim();
      if (key.isNotEmpty && optionValue.isNotEmpty) {
        options[key] = optionValue;
      }
    }
    return options;
  }

  Future<void> play() => player.play();

  Future<void> pause() => player.pause();

  Future<void> stop() async {
    _stopping = true;
    _currentMedia = null;
    try {
      await player.stop();
    } finally {
      _stopping = false;
    }
  }

  Future<void> seek(Duration value) => player.seek(value);

  Future<void> seekBy(Duration offset) async {
    var target = position + offset;
    if (target < Duration.zero) target = Duration.zero;
    if (duration > Duration.zero && target > duration) target = duration;
    await seek(target);
  }

  Future<void> reload() async {
    final media = _currentMedia;
    if (media != null) await player.open(media);
  }

  Future<void> setPlaylistMode(PlaylistMode mode) =>
      player.setPlaylistMode(mode);

  Future<void> setVideoTrack(VideoTrack track) => player.setVideoTrack(track);

  Future<void> showMpvStats() async {
    final nativePlayer = player.platform;
    if (nativePlayer is! NativePlayer) return;
    try {
      await nativePlayer.command(['script-binding', 'stats/display-stats']);
    } catch (error, stackTrace) {
      debugPrint('Unable to show mpv playback statistics: $error');
      debugPrintStack(stackTrace: stackTrace);
    }
  }

  Future<void> setAudioTrack(AudioTrack track) => player.setAudioTrack(track);

  Future<void> setSubtitleTrack(SubtitleTrack track) =>
      player.setSubtitleTrack(track);

  Future<void> setVolume(double volume) async {
    _volume = volume.clamp(0, 100).toDouble();
    await player.setVolume(_muted ? 0 : _volume);
  }

  Future<void> setMuted(bool muted) async {
    _muted = muted;
    await player.setVolume(_muted ? 0 : _volume);
  }

  Future<void> dispose() async {
    await _playingSubscription.cancel();
    await _bufferingSubscription.cancel();
    await _errorSubscription.cancel();
    await _completedSubscription.cancel();
    await _widthSubscription.cancel();
    await _heightSubscription.cancel();
    await _positionSubscription.cancel();
    await _durationSubscription.cancel();
    await _tracksSubscription.cancel();
    await _trackSubscription.cancel();
    await player.dispose();
  }
}
