// ignore: deprecated_member_use
import 'package:flutter/material.dart';

class DesktopWindowDialogHeader extends StatelessWidget {
  const DesktopWindowDialogHeader({
    super.key,
    required this.title,
    required this.closeLabel,
    required this.onClose,
    this.closeKey,
  });

  final Widget title;
  final String closeLabel;
  final VoidCallback onClose;
  final Key? closeKey;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      height: 48,
      padding: const EdgeInsets.only(left: 18, right: 8),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerLow,
        border: Border(
          bottom: BorderSide(color: theme.colorScheme.outlineVariant),
        ),
      ),
      child: Row(
        children: [
          Expanded(
            child: DefaultTextStyle.merge(
              style: theme.textTheme.titleMedium?.copyWith(
                color: theme.colorScheme.onSurface,
                fontWeight: FontWeight.w600,
              ),
              child: title,
            ),
          ),
          IconButton(
            key: closeKey,
            tooltip: closeLabel,
            onPressed: onClose,
            visualDensity: VisualDensity.compact,
            icon: const Icon(Icons.close, size: 18),
          ),
        ],
      ),
    );
  }
}

class DesktopWindowDialog extends StatelessWidget {
  const DesktopWindowDialog({
    super.key,
    required this.title,
    required this.closeLabel,
    required this.child,
    required this.width,
    required this.height,
    this.onClose,
    this.closeKey,
    this.insetPadding = const EdgeInsets.all(24),
  });

  final String title;
  final String closeLabel;
  final Widget child;
  final double width;
  final double height;
  final VoidCallback? onClose;
  final Key? closeKey;
  final EdgeInsets insetPadding;

  @override
  Widget build(BuildContext context) {
    final dialogMediaQuery = MediaQuery.of(context)
        .copyWith(size: Size(width, height));
    return Dialog(
      insetPadding: insetPadding,
      clipBehavior: Clip.antiAlias,
      child: SizedBox(
        width: width,
        height: height,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            DesktopWindowDialogHeader(
              title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
              closeLabel: closeLabel,
              closeKey: closeKey,
              onClose: onClose ?? () => Navigator.of(context).maybePop(),
            ),
            Expanded(
              child: MediaQuery(data: dialogMediaQuery, child: child),
            ),
          ],
        ),
      ),
    );
  }
}

class DesktopWindowAlertDialog extends StatelessWidget {
  const DesktopWindowAlertDialog({
    super.key,
    this.title,
    this.closeLabel,
    this.content,
    this.actions = const [],
    this.onClose,
    this.closeKey,
  });

  final Widget? title;
  final String? closeLabel;
  final Widget? content;
  final List<Widget> actions;
  final VoidCallback? onClose;
  final Key? closeKey;

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      titlePadding: EdgeInsets.zero,
      title: DesktopWindowDialogHeader(
        title: title ?? const Text('UIPTV'),
        closeLabel:
            closeLabel ?? MaterialLocalizations.of(context).closeButtonTooltip,
        closeKey: closeKey,
        onClose: onClose ?? () => Navigator.of(context).maybePop(),
      ),
      content: content,
      actions: actions,
    );
  }
}
