import 'package:flutter/material.dart';
import '../config/lexiquest_design_system.dart';

/// Physical 3D Tactile Keycap Button (Duolingo Max Specification).
/// Features 4dp extruded depth, interactive depressed state, specular light sheen,
/// and iOS haptic feedback on touch.
class Tactile3DButton extends StatefulWidget {
  const Tactile3DButton({
    super.key,
    required this.text,
    required this.onPressed,
    this.topGradient = LQColors.emeraldKeycap,
    this.baseColor = LQColors.emeraldDark,
    this.textColor = Colors.white,
    this.icon,
    this.height = 54.0,
    this.width = double.infinity,
    this.borderRadius = LQRounds.roundedLg,
    this.depth = 4.0,
    this.enabled = true,
  });

  final String text;
  final VoidCallback? onPressed;
  final Gradient topGradient;
  final Color baseColor;
  final Color textColor;
  final Widget? icon;
  final double height;
  final double width;
  final BorderRadius borderRadius;
  final double depth;
  final bool enabled;

  @override
  State<Tactile3DButton> createState() => _Tactile3DButtonState();
}

class _Tactile3DButtonState extends State<Tactile3DButton> with SingleTickerProviderStateMixin {
  bool _isPressed = false;

  void _handleTapDown(TapDownDetails details) {
    if (!widget.enabled || widget.onPressed == null) return;
    setState(() => _isPressed = true);
    LQHaptics.light();
  }

  void _handleTapUp(TapUpDetails details) {
    if (!widget.enabled || widget.onPressed == null) return;
    setState(() => _isPressed = false);
    widget.onPressed?.call();
  }

  void _handleTapCancel() {
    if (!widget.enabled || widget.onPressed == null) return;
    setState(() => _isPressed = false);
  }

  @override
  Widget build(BuildContext context) {
    final effectiveDepth = widget.enabled ? widget.depth : 2.0;
    final currentOffset = _isPressed ? effectiveDepth * 0.8 : 0.0;

    return Semantics(
      button: true,
      enabled: widget.enabled,
      label: widget.text,
      child: GestureDetector(
        onTapDown: _handleTapDown,
        onTapUp: _handleTapUp,
        onTapCancel: _handleTapCancel,
        child: SizedBox(
          width: widget.width,
          height: widget.height + effectiveDepth,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              // 1. Extruded 3D Bottom Base (The Drop Shelf)
              Positioned(
                top: effectiveDepth,
                left: 0,
                right: 0,
                bottom: 0,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: widget.enabled ? widget.baseColor : Colors.grey.shade800,
                    borderRadius: widget.borderRadius,
                    boxShadow: widget.enabled
                        ? [
                            BoxShadow(
                              color: widget.baseColor.withValues(alpha: 0.35),
                              blurRadius: 8,
                              offset: const Offset(0, 4),
                            ),
                          ]
                        : null,
                  ),
                ),
              ),

              // 2. Interactive Top Surface
              AnimatedPositioned(
                duration: const Duration(milliseconds: 60),
                curve: Curves.easeOutQuad,
                top: currentOffset,
                left: 0,
                right: 0,
                height: widget.height,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: widget.enabled
                        ? widget.topGradient
                        : LinearGradient(colors: [Colors.grey.shade700, Colors.grey.shade800]),
                    borderRadius: widget.borderRadius,
                  ),
                  child: Stack(
                    children: [
                      // Specular Top Hairline (Specular light reflection)
                      if (widget.enabled && !_isPressed)
                        Positioned(
                          top: 1.5,
                          left: 14,
                          right: 14,
                          height: 1.2,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.45),
                              borderRadius: BorderRadius.circular(1),
                            ),
                          ),
                        ),

                      // Center Typography & Optional Icon
                      Center(
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            if (widget.icon != null) ...[
                              widget.icon!,
                              const SizedBox(width: 8),
                            ],
                            Text(
                              widget.text,
                              style: LQTypography.title.copyWith(
                                color: widget.enabled ? widget.textColor : Colors.grey.shade400,
                                fontSize: 16,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 0.3,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
