// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import 'desktop_responsive_card_grid.dart';

SliverGridDelegate desktopAccountGridDelegate({
  required double availableWidth,
  double textScaleFactor = 1,
  bool plainText = false,
}) {
  final compactPane = availableWidth <= 430;
  return desktopResponsiveCardGridDelegate(
    availableWidth: availableWidth,
    minCardWidth: compactPane ? 230 : 300,
    maxCardWidth: compactPane ? 380 : 430,
    cardHeight:
        (plainText ? 42 : 100) * (textScaleFactor < 1 ? 1 : textScaleFactor),
    horizontalPadding: 16,
    verticalGap: plainText ? 6 : 14,
  );
}

class DesktopAccountBrowserLayout extends StatelessWidget {
  static const singleColumnBreakpoint = 1080.0;
  static const defaultEditorWidth = 420.0;
  static const widePlayerEditorWidth = defaultEditorWidth;

  static bool usesSingleColumn(double width) => width < singleColumnBreakpoint;
  const DesktopAccountBrowserLayout({
    super.key,
    required this.accountPane,
    required this.catalog,
    required this.editor,
    required this.showEditor,
    required this.hasSelectedAccount,
    required this.hasSelectedCategory,
  });

  final Widget accountPane;
  final Widget catalog;
  final Widget editor;
  final bool showEditor;
  final bool hasSelectedAccount;
  final bool hasSelectedCategory;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = !usesSingleColumn(constraints.maxWidth);
        if (showEditor && !hasSelectedAccount) {
          if (!wide) return editor;
          return Row(
            children: [
              SizedBox(width: defaultEditorWidth, child: editor),
              VerticalDivider(
                width: 1,
                thickness: 1,
                color: Theme.of(context).colorScheme.outlineVariant,
              ),
              Expanded(child: accountPane),
            ],
          );
        }
        if (showEditor && (!wide || constraints.maxWidth < 1360)) {
          return editor;
        }
        if (!wide) return hasSelectedAccount ? catalog : accountPane;
        if (!hasSelectedAccount) return accountPane;
        return Row(
          children: [
            if (showEditor) SizedBox(width: defaultEditorWidth, child: editor),
            if (showEditor)
              VerticalDivider(
                width: 1,
                thickness: 1,
                color: Theme.of(context).colorScheme.outlineVariant,
              ),
            SizedBox(
              width: hasSelectedCategory ? 320 : 380,
              child: accountPane,
            ),
            const VerticalDivider(width: 1),
            Expanded(child: catalog),
          ],
        );
      },
    );
  }
}

class DesktopCatalogCloseButton extends StatelessWidget {
  const DesktopCatalogCloseButton({
    super.key,
    required this.tooltip,
    required this.onPressed,
  });

  final String tooltip;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => IconButton.filledTonal(
    key: const Key('account-catalog-close'),
    tooltip: tooltip,
    onPressed: onPressed,
    style: IconButton.styleFrom(
      fixedSize: const Size(44, 44),
      shape: const CircleBorder(),
    ),
    icon: const Icon(Icons.close),
  );
}

class DesktopCatalogNavigationHeader extends StatelessWidget {
  const DesktopCatalogNavigationHeader({
    super.key,
    required this.title,
    required this.backLabel,
    required this.closeTooltip,
    required this.onBack,
    required this.onClose,
  });

  final String title;
  final String backLabel;
  final String closeTooltip;
  final VoidCallback onBack;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(12, 6, 8, 6),
    child: Row(
      children: [
        TextButton.icon(
          key: const Key('account-catalog-back'),
          onPressed: onBack,
          icon: const Icon(Icons.arrow_back),
          label: Text(backLabel),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.titleMedium,
          ),
        ),
        DesktopCatalogCloseButton(tooltip: closeTooltip, onPressed: onClose),
      ],
    ),
  );
}
