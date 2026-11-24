import 'package:flutter/material.dart';
import '../config/lexiquest_design_system.dart';
import '../config/m3_theme.dart';

/// Practice button with a recessed press state and haptic feedback.
class Tactile3DButton extends StatefulWidget {
  const Tactile3DButton({
    super.key,
    required this.text,
    required this.onPressed,
    this.topGradient = const LinearGradient(
      colors: [M3Theme.primary, Color(0xFF303890)],
    ),
    this.baseColor = const Color(0xFF262C70),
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

class _Tactile3DButtonState extends State<Tactile3DButton> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final enabled = widget.enabled && widget.onPressed != null;
    final depth = enabled ? widget.depth : 0.0;
    final offset = enabled && _pressed ? depth : 0.0;

    return Padding(
      padding: EdgeInsets.only(bottom: depth),
      child: Transform.translate(
        offset: Offset(0, offset),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: M3Theme.surface,
            borderRadius: widget.borderRadius,
            gradient: enabled ? widget.topGradient : null,
            boxShadow: [
              if (depth > offset)
                BoxShadow(
                  color: widget.baseColor,
                  offset: Offset(0, depth - offset),
                ),
            ],
          ),
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              borderRadius: widget.borderRadius,
              onTap: enabled
                  ? () {
                      LQHaptics.light();
                      widget.onPressed!();
                    }
                  : null,
              onHighlightChanged: enabled
                  ? (value) => setState(() => _pressed = value)
                  : null,
              child: Semantics(
                button: true,
                enabled: enabled,
                child: ConstrainedBox(
                  constraints: BoxConstraints(minHeight: widget.height),
                  child: SizedBox(
                    width: widget.width,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 10,
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (widget.icon case final icon?) ...[
                            icon,
                            const SizedBox(width: 8),
                          ],
                          Flexible(
                            child: Text(
                              widget.text,
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: enabled
                                    ? widget.textColor
                                    : M3Theme.muted,
                                fontSize: 16,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
