import 'package:flutter/material.dart';
import '../../app/app_theme.dart';

/// A primary action with the SwineSense green finish.
class GradientAction extends StatelessWidget {
  const GradientAction({
    super.key,
    required this.onPressed,
    required this.icon,
    required this.label,
  });
  final VoidCallback? onPressed;
  final Widget icon;
  final Widget label;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: onPressed == null ? null : SwineTokens.greenGradient,
        color: onPressed == null ? Theme.of(context).disabledColor : null,
        borderRadius: BorderRadius.circular(50),
        boxShadow: onPressed == null ? null : [SwineTokens.shadow],
      ),
      child: FilledButton.icon(
        onPressed: onPressed,
        style: FilledButton.styleFrom(
          backgroundColor: Colors.transparent,
          disabledBackgroundColor: Colors.transparent,
          shadowColor: Colors.transparent,
        ),
        icon: icon,
        label: label,
      ),
    );
  }
}
