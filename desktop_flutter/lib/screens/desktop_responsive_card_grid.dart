// ignore: deprecated_member_use
import 'package:flutter/material.dart';

SliverGridDelegate desktopResponsiveCardGridDelegate({
  required double availableWidth,
  required double minCardWidth,
  required double maxCardWidth,
  required double cardHeight,
  required double horizontalPadding,
  double horizontalGap = 12,
  double verticalGap = 12,
  int minimumColumnCount = 1,
  int maximumColumnCount = 1000,
}) {
  final contentWidth = (availableWidth - horizontalPadding)
      .clamp(0.0, double.infinity)
      .toDouble();
  var columnCount =
      ((contentWidth + horizontalGap) / (minCardWidth + horizontalGap))
          .floor()
          .clamp(1, 1000)
          .toInt();
  final meetsMinimumColumnCount = columnCount >= minimumColumnCount;
  if (!meetsMinimumColumnCount) columnCount = 1;
  if (columnCount > maximumColumnCount) columnCount = maximumColumnCount;
  var cardWidth =
      (contentWidth - (columnCount - 1) * horizontalGap) / columnCount;
  while (meetsMinimumColumnCount &&
      cardWidth > maxCardWidth &&
      columnCount < maximumColumnCount) {
    final nextColumnCount = columnCount + 1;
    final nextCardWidth =
        (contentWidth - (nextColumnCount - 1) * horizontalGap) /
        nextColumnCount;
    if (nextCardWidth < minCardWidth) break;
    columnCount = nextColumnCount;
    cardWidth = nextCardWidth;
  }

  return SliverGridDelegateWithFixedCrossAxisCount(
    crossAxisCount: columnCount,
    mainAxisExtent: cardHeight,
    crossAxisSpacing: horizontalGap,
    mainAxisSpacing: verticalGap,
  );
}

SliverGridDelegate desktopChannelGridDelegate({
  double cardHeight = 108,
  double horizontalGap = 12,
  double verticalGap = 12,
  bool plainText = false,
}) {
  return SliverGridDelegateWithFixedCrossAxisCount(
    crossAxisCount: 1,
    mainAxisExtent: plainText ? 50 : cardHeight,
    crossAxisSpacing: plainText ? 0 : horizontalGap,
    mainAxisSpacing: plainText ? 6 : verticalGap,
  );
}
