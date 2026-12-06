import 'package:flutter/material.dart';

import 'ocarina.dart';

class FingeringDiagram extends StatelessWidget {
  const FingeringDiagram({super.key, required this.note, required this.layout, this.showLabels = true});

  final int note;
  final OcarinaHoles layout;
  final bool showLabels;

  static const clay = Color(0xFFEFB889);
  static const ink = Color(0xFF3B2330);

  @override
  Widget build(BuildContext context) {
    final covered = fingering(note);
    final description = Hole.values
        .where(covered.contains)
        .map((hole) {
          return switch (hole) {
            Hole.firstSmall => 'small hole at the right middle finger',
            Hole.secondSmall when layout == OcarinaHoles.split =>
              'small hole at the left middle finger',
            Hole.secondSmall => 'small hole at the right index finger',
            _ => hole.label,
          };
        })
        .join(', ');
    return Semantics(
      label:
          '${ocarinaNoteName(note)} fingering. '
          '${covered.isEmpty ? 'All holes open.' : 'Cover $description.'}',
      excludeSemantics: true,
      child: FittedBox(
        fit: BoxFit.contain,
        child: SizedBox(
          width: 344,
          height: 178,
          child: CustomPaint(
            painter: _HolesPainter(covered, layout),
            child: showLabels ? const Column(
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceAround,
                  children: [Text('LEFT HAND'), Text('RIGHT HAND')],
                ),
                Spacer(),
                Text('THUMBS'),
              ],
            ) : null,
          ),
        ),
      ),
    );
  }
}

class _HolesPainter extends CustomPainter {
  const _HolesPainter(this.covered, this.layout);

  final Set<Hole> covered;
  final OcarinaHoles layout;

  @override
  void paint(Canvas canvas, Size size) {
    const clay = FingeringDiagram.clay;
    const ink = FingeringDiagram.ink;
    final paint = Paint()..color = clay;
    final body = Path()
      ..moveTo(16, 78)
      ..cubicTo(35, 38, 108, 22, 185, 25)
      ..cubicTo(258, 25, 316, 42, 331, 69)
      ..cubicTo(342, 96, 279, 110, 201, 111)
      ..lineTo(189, 127)
      ..quadraticBezierTo(174, 133, 159, 127)
      ..lineTo(146, 112)
      ..cubicTo(84, 114, 26, 104, 16, 90)
      ..quadraticBezierTo(13, 85, 16, 78)
      ..close();
    canvas.drawPath(body, paint);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(114, 133, 116, 28),
        const Radius.circular(14),
      ),
      paint,
    );

    final holes = {
      Hole.leftPinky: const Offset(45, 81),
      Hole.leftRing: const Offset(74, 73),
      Hole.leftMiddle: const Offset(104, 68),
      Hole.leftIndex: const Offset(136, 69),
      Hole.rightIndex: const Offset(207, 69),
      Hole.rightMiddle: const Offset(239, 68),
      Hole.rightRing: const Offset(269, 73),
      Hole.rightPinky: const Offset(298, 81),
      Hole.leftThumb: const Offset(141, 147),
      Hole.rightThumb: const Offset(203, 147),
      Hole.firstSmall: const Offset(239, 44),
      Hole.secondSmall: layout == OcarinaHoles.split
          ? const Offset(104, 44)
          : const Offset(207, 44),
    };

    // Keep the hole symbols on top so their open/covered state stays legible
    // through the translucent fingers. The same fingers move for every note.
    final fingerPaint = Paint()
      ..color = const Color(0x7069E4D0)
      ..strokeWidth = 17
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke;
    final fingerOutline = Paint()
      ..color = const Color(0x402DBEAB)
      ..strokeWidth = 19
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke;

    void finger(Path path) {
      canvas.drawPath(path, fingerOutline);
      canvas.drawPath(path, fingerPaint);
    }

    for (final hole in [
      Hole.leftPinky,
      Hole.leftRing,
      Hole.leftMiddle,
      Hole.leftIndex,
      Hole.rightIndex,
      Hole.rightMiddle,
      Hole.rightRing,
      Hole.rightPinky,
    ]) {
      final center = holes[hole]!;
      final left = center.dx < 172;
      final smallHole = switch (hole) {
        Hole.leftMiddle when layout == OcarinaHoles.split => Hole.secondSmall,
        Hole.rightIndex when layout == OcarinaHoles.right => Hole.secondSmall,
        Hole.rightMiddle => Hole.firstSmall,
        _ => null,
      };
      final coversSmall = smallHole != null && covered.contains(smallHole);
      final down = covered.contains(hole);
      final tipY = coversSmall && !left
          ? holes[smallHole]!.dy
          : center.dy + (down ? 0 : (left ? -23 : 23));
      final path = Path();
      if (left) {
        path
          ..moveTo(center.dx, 31)
          ..lineTo(center.dx, tipY);
      } else {
        path
          ..moveTo(center.dx, 110)
          ..lineTo(center.dx, tipY);
      }
      finger(path);
    }

    for (final hole in [Hole.leftThumb, Hole.rightThumb]) {
      final center = holes[hole]!;
      final left = hole == Hole.leftThumb;
      final direction = left ? -1.0 : 1.0;
      final tipX = center.dx + (covered.contains(hole) ? 0 : direction * 21);
      finger(
        Path()
          ..moveTo(center.dx + direction * 30, center.dy)
          ..lineTo(tipX, center.dy),
      );
    }

    for (final entry in holes.entries) {
      final small =
          entry.key == Hole.firstSmall || entry.key == Hole.secondSmall;
      final filled = covered.contains(entry.key);
      final radius = small ? 6.5 : 10.5;
      paint
        ..color = ink
        ..style = filled ? PaintingStyle.fill : PaintingStyle.stroke
        ..strokeWidth = 2;
      canvas.drawCircle(entry.value, radius, paint);
    }
  }

  @override
  bool shouldRepaint(_HolesPainter oldDelegate) =>
      layout != oldDelegate.layout ||
      covered.length != oldDelegate.covered.length ||
      !covered.containsAll(oldDelegate.covered);
}
