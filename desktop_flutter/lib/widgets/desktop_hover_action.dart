// ignore: deprecated_member_use
import 'package:flutter/material.dart';

class DesktopHoverAction extends StatelessWidget {
  const DesktopHoverAction({
    super.key,
    required this.visible,
    required this.child,
    this.extent = 28,
    this.opacityKey,
  });

  final bool visible;
  final Widget child;
  final double extent;
  final Key? opacityKey;

  @override
  Widget build(BuildContext context) => visible
      ? SizedBox(key: opacityKey, width: extent, height: extent, child: child)
      : const SizedBox.shrink();
}
