// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../api/uiptv_api_client.dart';
import 'desktop_responsive_card_grid.dart';
import 'desktop_pill_bar.dart';

ButtonStyle desktopBookmarkToolbarButtonStyle(BuildContext context) {
  final colorScheme = Theme.of(context).colorScheme;
  return OutlinedButton.styleFrom(
    backgroundColor: colorScheme.surfaceContainerLow,
    foregroundColor: colorScheme.onSurface,
    side: BorderSide(color: colorScheme.outlineVariant),
    minimumSize: const Size(0, 50),
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
    textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
  );
}

BoxDecoration desktopBookmarkToolbarButtonDecoration(BuildContext context) {
  final colorScheme = Theme.of(context).colorScheme;
  return BoxDecoration(
    color: colorScheme.surfaceContainerLow,
    border: Border.all(color: colorScheme.outlineVariant),
    borderRadius: BorderRadius.circular(10),
  );
}

class DesktopBookmarkCategorySelector extends StatelessWidget {
  const DesktopBookmarkCategorySelector({
    super.key,
    required this.categories,
    required this.selectedCategoryId,
    required this.onSelected,
  });

  final List<UiptvBookmarkCategory> categories;
  final String selectedCategoryId;
  final ValueChanged<UiptvBookmarkCategory> onSelected;

  @override
  Widget build(BuildContext context) {
    if (categories.isEmpty) return const SizedBox.shrink();
    return DesktopPillBar(
      barKey: 'bookmark-category-pill-bar',
      dropdownKey: 'bookmark-category-pill-dropdown',
      optionKeyPrefix: 'bookmark-category',
      options: [
        for (final category in categories) (category.id, category.name),
      ],
      selectedValue: selectedCategoryId,
      onSelected: (id) =>
          onSelected(categories.firstWhere((category) => category.id == id)),
    );
  }
}

SliverGridDelegate desktopBookmarkGridDelegate({
  required double availableWidth,
  bool plainText = false,
}) {
  return desktopResponsiveCardGridDelegate(
    availableWidth: availableWidth,
    minCardWidth: 255,
    maxCardWidth: 345,
    cardHeight: plainText ? 46 : 108,
    horizontalPadding: 28,
    horizontalGap: 16,
    verticalGap: plainText ? 6 : 12,
    minimumColumnCount: 1,
    maximumColumnCount: 6,
  );
}
