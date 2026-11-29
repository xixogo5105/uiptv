// ignore: deprecated_member_use
import 'package:flutter/material.dart';

class DesktopPillBar extends StatelessWidget {
  const DesktopPillBar({
    super.key,
    required this.barKey,
    required this.options,
    required this.selectedValue,
    required this.onSelected,
    this.optionKeyPrefix,
    this.dropdownKey,
    this.compactAsDropdown = true,
  });

  final String barKey;
  final List<(String, String)> options;
  final String selectedValue;
  final ValueChanged<String> onSelected;
  final String? optionKeyPrefix;
  final String? dropdownKey;
  final bool compactAsDropdown;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final theme = Theme.of(context);
        final textStyle =
            theme.textTheme.bodyMedium?.copyWith(fontSize: 12.2) ??
            const TextStyle(fontSize: 12.2);
        final painter = TextPainter(textDirection: Directionality.of(context));
        var requiredWidth = 12.0 + (options.length - 1) * 5;
        for (final option in options) {
          painter.text = TextSpan(text: option.$2, style: textStyle);
          painter.layout();
          requiredWidth += painter.width + 30;
        }
        if (compactAsDropdown &&
            options.length > 1 &&
            requiredWidth > constraints.maxWidth) {
          return _buildDropdown(context, theme);
        }

        final barColor = theme.brightness == Brightness.light
            ? const Color(0xFFF5F5F5)
            : Colors.white.withValues(alpha: 0.035);
        final borderColor = theme.brightness == Brightness.light
            ? const Color(0xFFE5E5E5)
            : Colors.white.withValues(alpha: 0.055);
        return Container(
          key: Key(barKey),
          height: 50,
          padding: const EdgeInsets.all(5),
          decoration: BoxDecoration(
            color: barColor,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: borderColor),
          ),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (var index = 0; index < options.length; index++) ...[
                  if (index > 0) const SizedBox(width: 5),
                  _buildPill(context, options[index]),
                ],
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildPill(BuildContext context, (String, String) option) {
    final theme = Theme.of(context);
    final selected = selectedValue == option.$1;
    final keyPrefix = optionKeyPrefix ?? '$barKey-option';
    final selectedColor = theme.brightness == Brightness.light
        ? const Color(0xFFFFFFFF)
        : Colors.white.withValues(alpha: 0.16);
    final textColor = theme.brightness == Brightness.light
        ? const Color(0xFF111318)
        : const Color(0xFFF2F2F2);
    final unselectedTextColor = theme.brightness == Brightness.light
        ? const Color(0xFF737373)
        : const Color(0xFFB8B8B8);
    return Material(
      color: selected ? selectedColor : Colors.transparent,
      surfaceTintColor: Colors.transparent,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        key: Key('$keyPrefix-${option.$1}'),
        borderRadius: BorderRadius.circular(12),
        overlayColor: selected
            ? const WidgetStatePropertyAll<Color?>(Colors.transparent)
            : null,
        onTap: () => onSelected(option.$1),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 5),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            boxShadow: selected
                ? [
                    BoxShadow(
                      color: Colors.black.withValues(
                        alpha: theme.brightness == Brightness.light
                            ? 0.08
                            : 0.45,
                      ),
                      blurRadius: 10,
                      offset: const Offset(0, 2),
                    ),
                  ]
                : null,
            border: selected && theme.brightness == Brightness.dark
                ? Border.all(color: Colors.white.withValues(alpha: 0.28))
                : null,
          ),
          child: Text(
            option.$2,
            style: TextStyle(
              fontSize: 12.2,
              color: selected ? textColor : unselectedTextColor,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildDropdown(BuildContext context, ThemeData theme) {
    final selected = options.any((option) => option.$1 == selectedValue)
        ? selectedValue
        : options.first.$1;
    final popupKey = dropdownKey ?? barKey;
    final isLight = theme.brightness == Brightness.light;
    final foreground = isLight
        ? const Color(0xFF111318)
        : const Color(0xFFF2F2F2);
    final popupColor = isLight ? Colors.white : const Color(0xFF252525);
    return PopupMenuButton<String>(
      key: Key(popupKey),
      tooltip: '',
      position: PopupMenuPosition.under,
      style: ButtonStyle(
        padding: const WidgetStatePropertyAll(EdgeInsets.zero),
        shape: WidgetStatePropertyAll(
          RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        ),
        overlayColor: const WidgetStatePropertyAll(Colors.transparent),
      ),
      color: popupColor,
      surfaceTintColor: Colors.transparent,
      elevation: 8,
      shape: RoundedRectangleBorder(
        side: BorderSide(
          color: isLight ? const Color(0x1F0F172A) : const Color(0xFF3D3D3D),
        ),
        borderRadius: BorderRadius.circular(14),
      ),
      onSelected: onSelected,
      itemBuilder: (context) => [
        for (final option in options)
          PopupMenuItem<String>(
            value: option.$1,
            height: 40,
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: SizedBox(
              key: ValueKey('$popupKey-option-${option.$1}'),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      option.$2,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: foreground,
                        fontSize: 13,
                        fontWeight: option.$1 == selected
                            ? FontWeight.w600
                            : FontWeight.normal,
                      ),
                    ),
                  ),
                  if (option.$1 == selected)
                    Icon(Icons.check, size: 16, color: foreground),
                ],
              ),
            ),
          ),
      ],
      child: Container(
        key: Key('$popupKey-surface'),
        height: 44,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        decoration: BoxDecoration(
          color: isLight
              ? Colors.white.withValues(alpha: 0.78)
              : Colors.white.withValues(alpha: 0.035),
          border: Border.all(
            color: isLight
                ? const Color(0x1F0F172A)
                : Colors.white.withValues(alpha: 0.075),
          ),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Row(
          children: [
            Expanded(
              child: Text(
                options.firstWhere((option) => option.$1 == selected).$2,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: foreground,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            Icon(Icons.keyboard_arrow_down, color: foreground, size: 20),
          ],
        ),
      ),
    );
  }
}
