import 'dart:ui';
import 'package:flutter/material.dart';
import '../config/lexiquest_design_system.dart';

/// Item specification for [IosTranslucentTabBar].
class IosTabItem {
  const IosTabItem({
    required this.label,
    required this.iconType,
  });

  final String label;
  final IosIconType iconType;
}

enum IosIconType { home, library, chart, profile }

/// Authentic iOS 18 Frosted Glassmorphism Tab Bar.
/// Replaces clunky pill containers and font glyphs with 100% pure vector CustomPainters,
/// translucent backdrop blur, specular hairline border, and active micro-glow indicators.
class IosTranslucentTabBar extends StatelessWidget {
  const IosTranslucentTabBar({
    super.key,
    required this.currentIndex,
    required this.onTap,
    this.items = const [
      IosTabItem(label: 'หน้าหลัก', iconType: IosIconType.home),
      IosTabItem(label: 'คลังคำ', iconType: IosIconType.library),
      IosTabItem(label: 'สถิติ', iconType: IosIconType.chart),
      IosTabItem(label: 'บัญชี', iconType: IosIconType.profile),
    ],
    this.activeColor = LQColors.electricCyan,
    this.inactiveColor = LQColors.textMuted,
  });

  final int currentIndex;
  final ValueChanged<int> onTap;
  final List<IosTabItem> items;
  final Color activeColor;
  final Color inactiveColor;

  @override
  Widget build(BuildContext context) {
    return ClipRect(
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
        child: Container(
          height: 84,
          decoration: BoxDecoration(
            color: LQColors.obsidianBackdrop.withValues(alpha: 0.90),
            border: const Border(
              top: BorderSide(
                color: Color(0x26FFFFFF), // Specular hairline 15%
                width: 0.8,
              ),
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Tab Items Row
              Expanded(
                child: Row(
                  children: [
                    for (int i = 0; i < items.length; i++)
                      Expanded(
                        child: _TabButton(
                          item: items[i],
                          isActive: i == currentIndex,
                          activeColor: activeColor,
                          inactiveColor: inactiveColor,
                          onTap: () {
                            if (i != currentIndex) {
                              LQHaptics.selection();
                              onTap(i);
                            }
                          },
                        ),
                      ),
                  ],
                ),
              ),

              // Authentic iOS Home Indicator Bar
              Padding(
                padding: const EdgeInsets.only(bottom: 8.0),
                child: Center(
                  child: Container(
                    width: 140,
                    height: 5,
                    decoration: BoxDecoration(
                      color: LQColors.textMuted.withValues(alpha: 0.45),
                      borderRadius: BorderRadius.circular(2.5),
                    ),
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

class _TabButton extends StatelessWidget {
  const _TabButton({
    required this.item,
    required this.isActive,
    required this.activeColor,
    required this.inactiveColor,
    required this.onTap,
  });

  final IosTabItem item;
  final bool isActive;
  final Color activeColor;
  final Color inactiveColor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = isActive ? activeColor : inactiveColor;

    return Semantics(
      button: true,
      selected: isActive,
      label: item.label,
      child: InkWell(
        onTap: onTap,
        splashColor: Colors.transparent,
        highlightColor: Colors.transparent,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            // 100% Vector Icon Painter (Zero Tofu Font Glyphs!)
            SizedBox(
              width: 24,
              height: 24,
              child: CustomPaint(
                painter: _VectorIconPainter(
                  type: item.iconType,
                  color: color,
                ),
              ),
            ),
            const SizedBox(height: 4),

            // Typography
            Text(
              item.label,
              style: LQTypography.caption.copyWith(
                color: color,
                fontSize: 11,
                fontWeight: isActive ? FontWeight.w700 : FontWeight.w500,
              ),
            ),

            // Micro-Glow Indicator Dot
            const SizedBox(height: 3),
            AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              curve: Curves.easeOut,
              width: isActive ? 5.0 : 0.0,
              height: isActive ? 5.0 : 0.0,
              decoration: BoxDecoration(
                color: activeColor,
                shape: BoxShape.circle,
                boxShadow: isActive
                    ? [
                        BoxShadow(
                          color: activeColor.withValues(alpha: 0.6),
                          blurRadius: 6,
                          spreadRadius: 1,
                        ),
                      ]
                    : null,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Pure Vector CustomPainter rendering Apple HIG icons without font codepoints.
class _VectorIconPainter extends CustomPainter {
  const _VectorIconPainter({required this.type, required this.color});

  final IosIconType type;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paintFill = Paint()
      ..color = color
      ..style = PaintingStyle.fill;

    final paintStroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.8
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    switch (type) {
      case IosIconType.home:
        final path = Path()
          ..moveTo(size.width * 0.5, size.height * 0.12)
          ..lineTo(size.width * 0.12, size.height * 0.46)
          ..lineTo(size.width * 0.21, size.height * 0.46)
          ..lineTo(size.width * 0.21, size.height * 0.88)
          ..lineTo(size.width * 0.42, size.height * 0.88)
          ..lineTo(size.width * 0.42, size.height * 0.62)
          ..lineTo(size.width * 0.58, size.height * 0.62)
          ..lineTo(size.width * 0.58, size.height * 0.88)
          ..lineTo(size.width * 0.79, size.height * 0.88)
          ..lineTo(size.width * 0.79, size.height * 0.46)
          ..lineTo(size.width * 0.88, size.height * 0.46)
          ..close();
        canvas.drawPath(path, paintFill);

      case IosIconType.library:
        final path1 = Path()
          ..moveTo(size.width * 0.17, size.height * 0.21)
          ..cubicTo(size.width * 0.33, size.height * 0.17, size.width * 0.46, size.height * 0.21, size.width * 0.5, size.height * 0.29)
          ..cubicTo(size.width * 0.54, size.height * 0.21, size.width * 0.67, size.height * 0.17, size.width * 0.83, size.height * 0.21)
          ..lineTo(size.width * 0.83, size.height * 0.79)
          ..cubicTo(size.width * 0.67, size.height * 0.75, size.width * 0.54, size.height * 0.79, size.width * 0.5, size.height * 0.88)
          ..cubicTo(size.width * 0.46, size.height * 0.79, size.width * 0.33, size.height * 0.75, size.width * 0.17, size.height * 0.79)
          ..close();
        canvas.drawPath(path1, paintStroke);
        canvas.drawLine(
          Offset(size.width * 0.5, size.height * 0.29),
          Offset(size.width * 0.5, size.height * 0.88),
          paintStroke,
        );

      case IosIconType.chart:
        final p = Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.2
          ..strokeCap = StrokeCap.round;
        // 4 bars of increasing heights
        canvas.drawLine(Offset(size.width * 0.21, size.height * 0.79), Offset(size.width * 0.21, size.height * 0.54), p);
        canvas.drawLine(Offset(size.width * 0.42, size.height * 0.79), Offset(size.width * 0.42, size.height * 0.25), p);
        canvas.drawLine(Offset(size.width * 0.63, size.height * 0.79), Offset(size.width * 0.63, size.height * 0.38), p);
        canvas.drawLine(Offset(size.width * 0.84, size.height * 0.79), Offset(size.width * 0.84, size.height * 0.58), p);

      case IosIconType.profile:
        // Head
        canvas.drawCircle(Offset(size.width * 0.5, size.height * 0.33), size.width * 0.17, paintStroke);
        // Body shoulders
        final bodyPath = Path()
          ..moveTo(size.width * 0.21, size.height * 0.83)
          ..cubicTo(size.width * 0.21, size.height * 0.67, size.width * 0.33, size.height * 0.62, size.width * 0.5, size.height * 0.62)
          ..cubicTo(size.width * 0.67, size.height * 0.62, size.width * 0.79, size.height * 0.67, size.width * 0.79, size.height * 0.83);
        canvas.drawPath(bodyPath, paintStroke);
    }
  }

  @override
  bool shouldRepaint(covariant _VectorIconPainter oldDelegate) =>
      oldDelegate.type != type || oldDelegate.color != color;
}
