// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart';

/// Audio and subtitle selectors for the embedded desktop player.
///
/// media_kit always includes `auto` and `no` sentinel entries in its track
/// lists. These are not available stream tracks and must not make a selector
/// look actionable when there is no alternate audio or subtitle track.
class DesktopPlayerTrackControls extends StatelessWidget {
  const DesktopPlayerTrackControls({
    super.key,
    required this.tracks,
    required this.selectedAudioTrack,
    required this.selectedSubtitleTrack,
    required this.audioLabel,
    required this.subtitleLabel,
    required this.disabledLabel,
    required this.audioTrackSelected,
    required this.subtitleTrackSelected,
    this.selectionInProgress = false,
  });

  final Tracks tracks;
  final AudioTrack selectedAudioTrack;
  final SubtitleTrack selectedSubtitleTrack;
  final String audioLabel;
  final String subtitleLabel;
  final String disabledLabel;
  final ValueChanged<AudioTrack> audioTrackSelected;
  final ValueChanged<SubtitleTrack> subtitleTrackSelected;
  final bool selectionInProgress;

  static List<AudioTrack> availableAudioTracks(Tracks tracks) => tracks.audio
      .where((track) => track.id != 'auto' && track.id != 'no')
      .toList(growable: false);

  static List<SubtitleTrack> availableSubtitleTracks(Tracks tracks) => tracks
      .subtitle
      .where((track) => track.id != 'auto' && track.id != 'no')
      .toList(growable: false);

  @override
  Widget build(BuildContext context) {
    final audioTracks = availableAudioTracks(tracks);
    final subtitleTracks = availableSubtitleTracks(tracks);

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [_audioButton(audioTracks), _subtitleButton(subtitleTracks)],
    );
  }

  Widget _audioButton(List<AudioTrack> audioTracks) {
    final enabled = audioTracks.length > 1 && !selectionInProgress;
    if (!enabled) {
      return _disabledButton(
        tooltip: audioLabel,
        icon: Icons.audiotrack,
        key: const ValueKey('audio-track-button'),
      );
    }

    return SizedBox(
      width: 30,
      height: 30,
      child: PopupMenuButton<AudioTrack>(
        key: const ValueKey('audio-track-button'),
        tooltip: audioLabel,
        icon: const Icon(Icons.audiotrack, size: 17),
        iconColor: Colors.white,
        padding: EdgeInsets.zero,
        onSelected: audioTrackSelected,
        itemBuilder: (context) => [
          PopupMenuItem<AudioTrack>(enabled: false, child: Text(audioLabel)),
          for (final track in audioTracks)
            CheckedPopupMenuItem<AudioTrack>(
              value: track,
              checked: selectedAudioTrack.id == track.id,
              child: Text(_trackLabel(track.title, track.language, track.id)),
            ),
        ],
      ),
    );
  }

  Widget _subtitleButton(List<SubtitleTrack> subtitleTracks) {
    final enabled = subtitleTracks.isNotEmpty && !selectionInProgress;
    if (!enabled) {
      return _disabledButton(
        tooltip: subtitleLabel,
        icon: Icons.subtitles,
        key: const ValueKey('subtitle-track-button'),
      );
    }

    final options = <SubtitleTrack>[SubtitleTrack.no(), ...subtitleTracks];
    return SizedBox(
      width: 30,
      height: 30,
      child: PopupMenuButton<SubtitleTrack>(
        key: const ValueKey('subtitle-track-button'),
        tooltip: subtitleLabel,
        icon: const Icon(Icons.subtitles, size: 17),
        iconColor: Colors.white,
        padding: EdgeInsets.zero,
        onSelected: subtitleTrackSelected,
        itemBuilder: (context) => [
          PopupMenuItem<SubtitleTrack>(
            enabled: false,
            child: Text(subtitleLabel),
          ),
          for (final track in options)
            CheckedPopupMenuItem<SubtitleTrack>(
              value: track,
              checked: selectedSubtitleTrack.id == track.id,
              child: Text(
                track.id == 'no'
                    ? disabledLabel
                    : _trackLabel(track.title, track.language, track.id),
              ),
            ),
        ],
      ),
    );
  }

  Widget _disabledButton({
    required String tooltip,
    required IconData icon,
    required Key key,
  }) => IconButton(
    key: key,
    tooltip: tooltip,
    onPressed: null,
    color: Colors.white,
    disabledColor: Colors.white38,
    icon: Icon(icon, size: 17),
    iconSize: 17,
    visualDensity: VisualDensity.compact,
    constraints: const BoxConstraints.tightFor(width: 30, height: 30),
    padding: EdgeInsets.zero,
  );

  String _trackLabel(String? title, String? language, String id) {
    final parts = [title, language]
        .whereType<String>()
        .where((value) => value.isNotEmpty)
        .toList(growable: false);
    return parts.isEmpty ? id : parts.join(' · ');
  }
}
