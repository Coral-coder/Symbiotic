import 'dart:math';
import 'package:flutter/material.dart';
import '../models/creature.dart';

class CreatureAvatar extends StatefulWidget {
  final Creature creature;
  final double size;

  const CreatureAvatar({
    super.key,
    required this.creature,
    this.size = 200,
  });

  @override
  State<CreatureAvatar> createState() => _CreatureAvatarState();
}

class _CreatureAvatarState extends State<CreatureAvatar> with SingleTickerProviderStateMixin {
  late AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 4),
    )..repeat();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, child) {
        return CustomPaint(
          size: Size(widget.size, widget.size),
          painter: BlobPainter(
            creature: widget.creature,
            animationValue: _controller.value,
          ),
        );
      },
    );
  }
}

class BlobPainter extends CustomPainter {
  final Creature creature;
  final double animationValue;

  BlobPainter({required this.creature, required this.animationValue});

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = size.width / 3;
    final paint = Paint()
      ..color = creature.color
      ..style = PaintingStyle.fill;

    // Draw shadow
    final shadowPaint = Paint()
      ..color = Colors.black.withOpacity(0.05)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 10);
    canvas.drawCircle(Offset(center.dx, center.dy + radius * 0.8), radius, shadowPaint);

    final path = Path();
    final points = 8;
    for (int i = 0; i <= points; i++) {
      final angle = (i * 2 * pi) / points;
      // Wobble effect
      final wobble = sin(animationValue * 2 * pi + i) * (radius * 0.1);
      final r = radius + wobble;
      
      final x = center.dx + r * cos(angle);
      final y = center.dy + r * sin(angle);
      
      if (i == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }
    path.close();
    
    // Smooth the path (simplification)
    canvas.drawPath(path, paint);

    // Draw eyes
    final eyePaint = Paint()..color = Colors.white;
    final pupilPaint = Paint()..color = Colors.black87;
    
    final eyeOffset = radius * 0.3;
    final eyeY = center.dy - radius * 0.2;
    
    // Blink effect
    double eyeHeight = radius * 0.15;
    if (sin(animationValue * 10) > 0.95) eyeHeight = 2;

    canvas.drawOval(Rect.fromCenter(center: Offset(center.dx - eyeOffset, eyeY), width: radius * 0.15, height: eyeHeight), eyePaint);
    canvas.drawOval(Rect.fromCenter(center: Offset(center.dx + eyeOffset, eyeY), width: radius * 0.15, height: eyeHeight), eyePaint);
    
    if (eyeHeight > 2) {
      canvas.drawCircle(Offset(center.dx - eyeOffset, eyeY), radius * 0.05, pupilPaint);
      canvas.drawCircle(Offset(center.dx + eyeOffset, eyeY), radius * 0.05, pupilPaint);
    }

    // Draw pattern if any
    if (creature.genetics.pattern != PatternType.plain) {
      _drawPattern(canvas, center, radius);
    }
  }

  void _drawPattern(Canvas canvas, Offset center, double radius) {
    final patternPaint = Paint()..color = Colors.white.withOpacity(0.2);
    if (creature.genetics.pattern == PatternType.spots) {
      canvas.drawCircle(Offset(center.dx - radius * 0.4, center.dy + radius * 0.2), radius * 0.1, patternPaint);
      canvas.drawCircle(Offset(center.dx + radius * 0.3, center.dy + radius * 0.4), radius * 0.15, patternPaint);
      canvas.drawCircle(Offset(center.dx, center.dy - radius * 0.5), radius * 0.08, patternPaint);
    } else if (creature.genetics.pattern == PatternType.stripes) {
      canvas.drawRect(Rect.fromLTWH(center.dx - radius, center.dy, radius * 2, radius * 0.1), patternPaint);
      canvas.drawRect(Rect.fromLTWH(center.dx - radius, center.dy + radius * 0.3, radius * 2, radius * 0.1), patternPaint);
    }
  }

  @override
  bool shouldRepaint(covariant BlobPainter oldDelegate) => true;
}
