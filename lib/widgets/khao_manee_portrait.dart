import 'package:flutter/material.dart';

class KhaoManeePortrait extends CustomPainter {
  const KhaoManeePortrait({required this.collar});

  final bool collar;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 108, size.height / 108);
    final fur = Paint()..color = const Color(0xFFFFF9EF);
    final innerEar = Paint()..color = const Color(0xFFDEA1A5);
    final pupil = Paint()..color = const Color(0xFF182741);
    final face = Path()
      ..moveTo(27, 54)
      ..lineTo(27, 29)
      ..quadraticBezierTo(27, 21, 34, 26)
      ..lineTo(47, 39)
      ..quadraticBezierTo(54, 37, 61, 39)
      ..lineTo(74, 26)
      ..quadraticBezierTo(81, 21, 81, 29)
      ..lineTo(81, 54)
      ..cubicTo(93, 76, 75, 87, 54, 87)
      ..cubicTo(33, 87, 15, 76, 27, 54)
      ..close();
    canvas.drawPath(face, fur);
    for (final (outside, inside) in [(32.0, 41.0), (76.0, 67.0)]) {
      canvas.drawPath(
        Path()
          ..moveTo(outside, 32)
          ..lineTo(inside, 41)
          ..lineTo(outside, 47)
          ..close(),
        innerEar,
      );
    }
    canvas.drawCircle(
      const Offset(42, 61),
      5,
      Paint()..color = const Color(0xFF3279A7),
    );
    canvas.drawCircle(
      const Offset(66, 61),
      5,
      Paint()..color = const Color(0xFFAA6B20),
    );
    canvas.drawOval(const Rect.fromLTWH(40.5, 58, 3, 6), pupil);
    canvas.drawOval(const Rect.fromLTWH(64.5, 58, 3, 6), pupil);
    canvas.drawOval(const Rect.fromLTWH(50, 69, 8, 5), innerEar);
    if (collar) {
      canvas.drawPath(
        Path()
          ..moveTo(36, 84)
          ..quadraticBezierTo(54, 93, 72, 84),
        Paint()
          ..color = const Color(0xFFCE5575)
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeWidth = 7,
      );
      canvas.drawCircle(
        const Offset(54, 93),
        5,
        Paint()..color = const Color(0xFFFFD47D),
      );
    }
  }

  @override
  bool shouldRepaint(KhaoManeePortrait oldDelegate) =>
      oldDelegate.collar != collar;
}
