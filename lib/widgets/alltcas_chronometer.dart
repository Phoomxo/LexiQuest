import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../config/lexiquest_design_system.dart';

/// LexiChronometer 60-Microtick Dial (LexiQuest Deep Focus Engine).
/// Renders an authentic dark-mode study timer with 60 radial second ticks,
/// a dual-tone glowing progress arc, and central digital countdown.
class LexiChronometer extends StatelessWidget {
  const LexiChronometer({
    super.key,
    required this.remainingSeconds,
    required this.totalSeconds,
    this.size = 280.0,
    this.primaryColor = LQColors.electricCyan,
    this.secondaryColor = LQColors.vividIndigo,
    this.trackColor = const Color(0xFF1E293B),
    this.isRunning = true,
  });

  final int remainingSeconds;
  final int totalSeconds;
  final double size;
  final Color primaryColor;
  final Color secondaryColor;
  final Color trackColor;
  final bool isRunning;

  String get _formattedTime {
    final m = remainingSeconds ~/ 60;
    final s = remainingSeconds % 60;
    return '${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final progress = totalSeconds > 0 ? (totalSeconds - remainingSeconds) / totalSeconds : 0.0;

    return Center(
      child: SizedBox(
        width: size,
        height: size,
        child: Stack(
          alignment: Alignment.center,
          children: [
            // 1. Radial Microticks & Progress Arc
            CustomPaint(
              size: Size(size, size),
              painter: _ChronometerPainter(
                progress: progress.clamp(0.0, 1.0),
                primaryColor: primaryColor,
                secondaryColor: secondaryColor,
                trackColor: trackColor,
              ),
            ),

            // 2. Center Ambient Glow & Digital Time
            Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  _formattedTime,
                  style: LQTypography.display.copyWith(
                    fontSize: size * 0.17,
                    fontWeight: FontWeight.w900,
                    letterSpacing: -1.0,
                    color: Colors.white,
                    shadows: [
                      Shadow(
                        color: primaryColor.withValues(alpha: 0.5),
                        blurRadius: 16,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 4),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: primaryColor.withValues(alpha: 0.15),
                    borderRadius: LQRounds.roundedPill,
                    border: Border.all(
                      color: primaryColor.withValues(alpha: 0.35),
                      width: 1.0,
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 6,
                        height: 6,
                        decoration: BoxDecoration(
                          color: isRunning ? primaryColor : Colors.grey,
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        isRunning ? 'กำลังจับเวลา' : 'หยุดชั่วคราว',
                        style: LQTypography.caption.copyWith(
                          color: primaryColor,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _ChronometerPainter extends CustomPainter {
  const _ChronometerPainter({
    required this.progress,
    required this.primaryColor,
    required this.secondaryColor,
    required this.trackColor,
  });

  final double progress;
  final Color primaryColor;
  final Color secondaryColor;
  final Color trackColor;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = size.width / 2;

    // 1. Draw 60 Radial Microticks
    const tickCount = 60;
    for (int i = 0; i < tickCount; i++) {
      final angle = (i * 2 * math.pi / tickCount) - (math.pi / 2);
      final isMajor = i % 5 == 0;
      final tickLength = isMajor ? 12.0 : 6.0;
      final outerR = radius - 4.0;
      final innerR = outerR - tickLength;

      final p1 = Offset(center.dx + outerR * math.cos(angle), center.dy + outerR * math.sin(angle));
      final p2 = Offset(center.dx + innerR * math.cos(angle), center.dy + innerR * math.sin(angle));

      final tickFraction = i / tickCount;
      final isElapsed = tickFraction <= progress;

      final tickPaint = Paint()
        ..color = isElapsed
            ? primaryColor
            : (isMajor ? trackColor.withValues(alpha: 0.9) : trackColor.withValues(alpha: 0.4))
        ..strokeWidth = isMajor ? 2.0 : 1.0
        ..strokeCap = StrokeCap.round;

      canvas.drawLine(p1, p2, tickPaint);
    }

    // 2. Track Background Arc
    final arcRadius = radius - 24.0;
    final trackPaint = Paint()
      ..color = trackColor.withValues(alpha: 0.5)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 6.0
      ..strokeCap = StrokeCap.round;

    canvas.drawCircle(center, arcRadius, trackPaint);

    // 3. Dual-Tone Progress Sweep Arc
    if (progress > 0) {
      final sweepAngle = 2 * math.pi * progress;
      final rect = Rect.fromCircle(center: center, radius: arcRadius);

      final progressPaint = Paint()
        ..shader = SweepGradient(
          startAngle: -math.pi / 2,
          endAngle: 3 * math.pi / 2,
          colors: [secondaryColor, primaryColor],
        ).createShader(rect)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 6.0
        ..strokeCap = StrokeCap.round;

      canvas.drawArc(rect, -math.pi / 2, sweepAngle, false, progressPaint);

      // Glowing Thumb Head
      final thumbAngle = -math.pi / 2 + sweepAngle;
      final thumbCenter = Offset(
        center.dx + arcRadius * math.cos(thumbAngle),
        center.dy + arcRadius * math.sin(thumbAngle),
      );

      final glowPaint = Paint()
        ..color = primaryColor.withValues(alpha: 0.6)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6);
      canvas.drawCircle(thumbCenter, 8.0, glowPaint);

      final headPaint = Paint()..color = Colors.white;
      canvas.drawCircle(thumbCenter, 4.0, headPaint);
    }
  }

  @override
  bool shouldRepaint(covariant _ChronometerPainter oldDelegate) =>
      oldDelegate.progress != progress ||
      oldDelegate.primaryColor != primaryColor ||
      oldDelegate.secondaryColor != secondaryColor;
}

/// Backwards compatibility alias
typedef AllTcasChronometer = LexiChronometer;
