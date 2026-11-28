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
  Widget build(BuildContext context) => SizedBox(
    width: extent,
    height: extent,
    child: AnimatedOpacity(
      key: opacityKey,
      opacity: visible ? 1 : 0,
      duration: const Duration(milliseconds: 100),
      child: IgnorePointer(ignoring: !visible, child: child),
    ),
  );
}
