import 'dart:async';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

int? desktopCardNavigationTargetIndex({
  required int currentIndex,
  required int itemCount,
  required int crossAxisCount,
  required LogicalKeyboardKey key,
}) {
  if (itemCount <= 0) return null;
  final current = currentIndex.clamp(0, itemCount - 1);
  final columns = crossAxisCount < 1 ? 1 : crossAxisCount;
  return switch (key) {
    LogicalKeyboardKey.arrowLeft => (current - 1).clamp(0, itemCount - 1),
    LogicalKeyboardKey.arrowRight => (current + 1).clamp(0, itemCount - 1),
    LogicalKeyboardKey.arrowUp => (current - columns).clamp(0, itemCount - 1),
    LogicalKeyboardKey.arrowDown => (current + columns).clamp(0, itemCount - 1),
    LogicalKeyboardKey.home => 0,
    LogicalKeyboardKey.end => itemCount - 1,
    _ => null,
  };
}

({Set<int> indices, int anchorIndex}) desktopCardSelectionAfterClick({
  required Set<int> selectedIndices,
  required int anchorIndex,
  required int clickedIndex,
  required int itemCount,
  required bool shortcutPressed,
  required bool shiftPressed,
}) {
  if (itemCount <= 0) return (indices: <int>{}, anchorIndex: -1);
  final clicked = clickedIndex.clamp(0, itemCount - 1);
  if (shiftPressed && anchorIndex >= 0 && anchorIndex < itemCount) {
    final start = anchorIndex < clicked ? anchorIndex : clicked;
    final end = anchorIndex > clicked ? anchorIndex : clicked;
    return (
      indices: {for (var index = start; index <= end; index++) index},
      anchorIndex: anchorIndex,
    );
  }
  if (shortcutPressed) {
    final next = Set<int>.of(selectedIndices);
    if (!next.add(clicked)) next.remove(clicked);
    return (indices: next, anchorIndex: clicked);
  }
  return (indices: {clicked}, anchorIndex: clicked);
}

class DesktopCardKeyboardNavigator extends StatefulWidget {
  const DesktopCardKeyboardNavigator({
    super.key,
    required this.child,
    required this.itemCount,
    required this.crossAxisCount,
    required this.selectedIndex,
    required this.onSelected,
    required this.onActivate,
    this.selectedIndices = const {},
    this.onSelectionChanged,
    this.onDeleteSelected,
    this.scrollController,
    this.itemExtent,
    this.mainAxisSpacing = 0,
    this.leadingPadding = 0,
  });

  final Widget child;
  final int itemCount;
  final int crossAxisCount;
  final int selectedIndex;
  final ValueChanged<int> onSelected;
  final ValueChanged<int> onActivate;
  final Set<int> selectedIndices;
  final ValueChanged<Set<int>>? onSelectionChanged;
  final VoidCallback? onDeleteSelected;
  final ScrollController? scrollController;
  final double? itemExtent;
  final double mainAxisSpacing;
  final double leadingPadding;

  @override
  State<DesktopCardKeyboardNavigator> createState() =>
      _DesktopCardKeyboardNavigatorState();
}

class _DesktopCardKeyboardNavigatorState
    extends State<DesktopCardKeyboardNavigator> {
  final FocusNode _focusNode = FocusNode(debugLabel: 'UIPTV card grid');
  late int _focusedIndex;
  late int _anchorIndex;

  @override
  void initState() {
    super.initState();
    _scheduleReveal();
    _focusedIndex = _initialIndex;
    _anchorIndex = widget.selectedIndices.isEmpty
        ? _focusedIndex
        : widget.selectedIndices.first;
  }

  int get _initialIndex => widget.selectedIndex < 0 ? 0 : widget.selectedIndex;

  @override
  void didUpdateWidget(covariant DesktopCardKeyboardNavigator oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.selectedIndex != oldWidget.selectedIndex ||
        widget.crossAxisCount != oldWidget.crossAxisCount ||
        widget.itemExtent != oldWidget.itemExtent) {
      _scheduleReveal();
    }
    if (oldWidget.selectedIndex != widget.selectedIndex) {
      _focusedIndex = _initialIndex;
      if (widget.selectedIndices.isEmpty) _anchorIndex = _focusedIndex;
    }
    if (widget.selectedIndices.length == 1) {
      _anchorIndex = widget.selectedIndices.first;
    }
    if (widget.itemCount > 0) {
      _focusedIndex = _focusedIndex.clamp(0, widget.itemCount - 1);
    }
  }

  @override
  void dispose() {
    _focusNode.dispose();
    super.dispose();
  }

  KeyEventResult _handleKeyEvent(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    if (widget.itemCount == 0) return KeyEventResult.ignored;

    final shortcutPressed =
        HardwareKeyboard.instance.isMetaPressed ||
        HardwareKeyboard.instance.isControlPressed;
    if (widget.onSelectionChanged != null &&
        event.logicalKey == LogicalKeyboardKey.keyA &&
        shortcutPressed) {
      if (event is KeyDownEvent) {
        widget.onSelectionChanged!({
          for (var index = 0; index < widget.itemCount; index++) index,
        });
      }
      return KeyEventResult.handled;
    }

    if (widget.onDeleteSelected != null &&
        (event.logicalKey == LogicalKeyboardKey.delete ||
            event.logicalKey == LogicalKeyboardKey.backspace)) {
      if (event is KeyDownEvent && widget.selectedIndices.isNotEmpty) {
        widget.onDeleteSelected!();
      }
      return KeyEventResult.handled;
    }

    if (event.logicalKey == LogicalKeyboardKey.enter ||
        event.logicalKey == LogicalKeyboardKey.space) {
      if (event is KeyDownEvent) {
        final index = _focusedIndex.clamp(0, widget.itemCount - 1);
        widget.onSelected(index);
        widget.onActivate(index);
      }
      return KeyEventResult.handled;
    }

    final target = desktopCardNavigationTargetIndex(
      currentIndex: _focusedIndex,
      itemCount: widget.itemCount,
      crossAxisCount: widget.crossAxisCount,
      key: event.logicalKey,
    );
    if (target == null) return KeyEventResult.ignored;
    if (target != _focusedIndex) {
      setState(() => _focusedIndex = target);
      if (widget.onSelectionChanged != null) {
        if (HardwareKeyboard.instance.isShiftPressed) {
          final range = desktopCardSelectionAfterClick(
            selectedIndices: widget.selectedIndices,
            anchorIndex: _anchorIndex,
            clickedIndex: target,
            itemCount: widget.itemCount,
            shortcutPressed: false,
            shiftPressed: true,
          );
          _anchorIndex = range.anchorIndex;
          widget.onSelectionChanged!(range.indices);
        } else if (!shortcutPressed) {
          _anchorIndex = target;
          widget.onSelectionChanged!({target});
        }
      }
      widget.onSelected(target);
      _scrollIntoView(target);
    }
    return KeyEventResult.handled;
  }

  void _scheduleReveal() {
    if (widget.selectedIndex < 0 || widget.itemExtent == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && widget.selectedIndex >= 0) {
        _scrollIntoView(widget.selectedIndex);
      }
    });
  }

  void _scrollIntoView(int index) {
    final controller = widget.scrollController;
    final extent = widget.itemExtent;
    if (controller == null || extent == null || !controller.hasClients) return;

    final columns = widget.crossAxisCount < 1 ? 1 : widget.crossAxisCount;
    final row = index ~/ columns;
    final itemTop =
        widget.leadingPadding + row * (extent + widget.mainAxisSpacing);
    final position = controller.position;
    final visibleTop = position.pixels;
    final visibleBottom = visibleTop + position.viewportDimension;
    final target = itemTop < visibleTop
        ? itemTop
        : itemTop + extent > visibleBottom
        ? itemTop + extent - position.viewportDimension
        : null;
    if (target == null) return;
    unawaited(
      controller.animateTo(
        target.clamp(0.0, position.maxScrollExtent),
        duration: const Duration(milliseconds: 120),
        curve: Curves.easeOut,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Focus(
      focusNode: _focusNode,
      onKeyEvent: _handleKeyEvent,
      child: Listener(
        onPointerDown: (_) => _focusNode.requestFocus(),
        child: widget.child,
      ),
    );
  }
}
