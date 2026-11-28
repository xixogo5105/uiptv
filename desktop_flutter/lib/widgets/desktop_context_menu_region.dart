// ignore: deprecated_member_use
import 'package:flutter/material.dart';

class DesktopContextMenuRegion extends StatelessWidget {
  const DesktopContextMenuRegion({
    super.key,
    required this.child,
    required this.items,
    required this.onSelected,
    this.onBeforeOpen,
  });

  final Widget child;
  final List<PopupMenuEntry<String>> items;
  final ValueChanged<String> onSelected;
  final VoidCallback? onBeforeOpen;

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) return child;
    return Builder(
      builder: (context) => GestureDetector(
        onSecondaryTapUp: (details) async {
          onBeforeOpen?.call();
          final size = MediaQuery.sizeOf(context);
          final selected = await showMenu<String>(
            context: context,
            position: RelativeRect.fromLTRB(
              details.globalPosition.dx,
              details.globalPosition.dy,
              size.width - details.globalPosition.dx,
              size.height - details.globalPosition.dy,
            ),
            items: items,
          );
          if (selected != null) onSelected(selected);
        },
        child: child,
      ),
    );
  }
}

class DesktopContextSubmenuEntry extends PopupMenuEntry<String> {
  const DesktopContextSubmenuEntry({
    super.key,
    required this.label,
    required this.items,
  });

  final String label;
  final List<PopupMenuEntry<String>> items;

  @override
  double get height => kMinInteractiveDimension;

  @override
  bool represents(String? value) => false;

  @override
  State<DesktopContextSubmenuEntry> createState() =>
      _DesktopContextSubmenuEntryState();
}

class _DesktopContextSubmenuEntryState
    extends State<DesktopContextSubmenuEntry> {
  bool _opening = false;

  Future<void> _openSubmenu() async {
    if (_opening || widget.items.isEmpty) return;
    final box = context.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return;
    _opening = true;
    try {
      final offset = box.localToGlobal(Offset.zero);
      final size = box.size;
      final screenSize = MediaQuery.sizeOf(context);
      final selected = await showMenu<String>(
        context: context,
        position: RelativeRect.fromLTRB(
          offset.dx + size.width,
          offset.dy,
          screenSize.width - (offset.dx + size.width),
          screenSize.height - offset.dy,
        ),
        items: widget.items,
      );
      if (selected != null && mounted) {
        Navigator.of(context).pop(selected);
      }
    } finally {
      _opening = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: _openSubmenu,
      child: SizedBox(
        height: kMinInteractiveDimension,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  widget.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: 8),
              Icon(
                Icons.chevron_right,
                size: 18,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
