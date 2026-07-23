import 'package:flutter/material.dart';

import '../game/stroke_store.dart';

class DrawingCanvas extends StatelessWidget {
  const DrawingCanvas({
    super.key,
    required this.store,
    this.onStrokeStart,
    this.onStrokeEnd,
    this.size = 300,
  });

  final StrokeStore store;
  final VoidCallback? onStrokeStart;
  final VoidCallback? onStrokeEnd;
  final double size;

  @override
  Widget build(BuildContext context) {
    void finishStroke() {
      store.endStroke();
      onStrokeEnd?.call();
    }

    return GestureDetector(
      onPanStart: (details) {
        store.startStroke(details.localPosition);
        onStrokeStart?.call();
      },
      onPanUpdate: (details) => store.extendStroke(details.localPosition),
      onPanEnd: (_) => finishStroke(),
      onPanCancel: finishStroke,
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: Colors.white,
          border: Border.all(color: Colors.grey.shade400, width: 2),
          borderRadius: BorderRadius.circular(8),
        ),
        child: ValueListenableBuilder<StrokeSnapshot>(
          valueListenable: store,
          builder: (context, snapshot, _) {
            return CustomPaint(
              painter: _DrawingPainter(
                strokes: snapshot.strokes,
                currentStroke: snapshot.currentStroke,
              ),
              size: Size(size, size),
            );
          },
        ),
      ),
    );
  }
}

class _DrawingPainter extends CustomPainter {
  _DrawingPainter({required this.strokes, required this.currentStroke});

  final List<List<Offset>> strokes;
  final List<Offset> currentStroke;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = Colors.black
      ..strokeWidth = 5
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;

    for (final stroke in [
      ...strokes,
      if (currentStroke.isNotEmpty) currentStroke,
    ]) {
      if (stroke.length < 2) continue;
      final path = Path()..moveTo(stroke.first.dx, stroke.first.dy);
      for (var i = 1; i < stroke.length; i++) {
        path.lineTo(stroke[i].dx, stroke[i].dy);
      }
      canvas.drawPath(path, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _DrawingPainter oldDelegate) {
    return oldDelegate.strokes != strokes ||
        oldDelegate.currentStroke != currentStroke;
  }
}
