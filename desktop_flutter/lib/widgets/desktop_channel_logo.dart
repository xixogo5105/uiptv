// ignore: deprecated_member_use
import 'package:flutter/material.dart';

class DesktopChannelLogo extends StatelessWidget {
  const DesktopChannelLogo({
    super.key,
    required this.logo,
    required this.selected,
    this.label = '',
    this.size = 48,
    this.poster = false,
    this.posterWidth = 136,
  });

  final String logo;
  final bool selected;
  final String label;
  final double size;
  final bool poster;
  final double posterWidth;

  @override
  Widget build(BuildContext context) {
    final width = poster ? posterWidth : size;
    final height = poster ? posterWidth * 1.5 : size;
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final colorScheme = theme.colorScheme;
    final missingImage = logo.trim().isEmpty;
    final background = selected
        ? Colors.white.withValues(alpha: isDark ? 0.08 : 0.14)
        : (isDark ? const Color(0xFF2B2B2B) : const Color(0xFFF2F2F2));
    final border = selected
        ? Colors.white.withValues(alpha: isDark ? 0.16 : 0.25)
        : (isDark ? const Color(0xFF3D3D3D) : const Color(0xFFE0E0E0));
    final initialsColor = selected
        ? colorScheme.onPrimaryContainer
        : colorScheme.primary;

    Widget fallback() => Text(
      channelLogoInitials(label),
      maxLines: 1,
      style: theme.textTheme.labelLarge?.copyWith(
        color: initialsColor,
        fontWeight: FontWeight.w800,
        letterSpacing: 0.4,
        fontSize: poster ? 28 : null,
      ),
    );

    Widget failedImageFallback() => Container(
      width: width,
      height: height,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: background,
        border: Border.all(color: border),
        borderRadius: BorderRadius.circular(12),
      ),
      child: fallback(),
    );

    Widget loadingFallback() => SizedBox(
      width: width,
      height: height,
      child: Center(child: failedImageFallback()),
    );

    return Container(
      key: const ValueKey('desktop-channel-logo-tile'),
      width: width,
      height: height,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: missingImage ? background : Colors.transparent,
        border: missingImage ? Border.all(color: border) : null,
        borderRadius: BorderRadius.circular(12),
      ),
      child: missingImage
          ? fallback()
          : Image.network(
              logo,
              width: poster ? width : size - 4,
              height: poster ? height : size - 4,
              fit: BoxFit.contain,
              frameBuilder: (context, child, frame, wasSynchronouslyLoaded) {
                if (wasSynchronouslyLoaded || frame != null) return child;
                return loadingFallback();
              },
              errorBuilder: (_, _, _) => failedImageFallback(),
            ),
    );
  }
}

/// Matches the web and Android logo fallback: initials from the first two
/// words, or the first two characters of a single word.
String channelLogoInitials(String label, {String fallback = 'TV'}) {
  final clean = label
      .replaceAll(RegExp(r'[^\p{L}\p{N}\s]+', unicode: true), ' ')
      .trim();
  final words = clean.split(RegExp(r'\s+')).where((word) => word.isNotEmpty);
  final parts = words.toList(growable: false);
  if (parts.length >= 2) {
    return parts
        .take(2)
        .map((word) => String.fromCharCode(word.runes.first).toUpperCase())
        .join();
  }
  if (parts.length == 1) {
    return String.fromCharCodes(parts.first.runes.take(2)).toUpperCase();
  }
  return fallback.runes.take(3).map(String.fromCharCode).join().toUpperCase();
}
