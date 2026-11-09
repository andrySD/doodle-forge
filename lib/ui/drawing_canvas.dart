import 'package:flutter/material.dart';

import '../game/stroke_store.dart';

/// Shared forge palette for the match UI (dark slate + warm parchment).
abstract final class MatchPalette {
  static const mapBg = Color(0xFF1E2430);
  static const panelBg = Color(0xFF252B38);
  static const panelEdge = Color(0xFF3A4254);
  static const metal = Color(0xFF8B7355);
  static const metalLight = Color(0xFFB8956C);
  static const parchment = Color(0xFFF0EBE1);
  static const parchmentEdge = Color(0xFFD4CBB8);
  static const ink = Color(0xFF2A3142);
  static const inkSoft = Color(0x552A3142);
  static const textPrimary = Color(0xFFE8ECF4);
  static const textMuted = Color(0xFF9AA3B5);
  static const accent = Color(0xFFC4A574);

  /// Warm hairline for the map panel: [accent] at low opacity.
  static const mapPanelEdge = Color(0x59C4A574);
}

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

  static const _framePad = 4.0;

  @override
  Widget build(BuildContext context) {
    void finishStroke() {
      store.endStroke();
      onStrokeEnd?.call();
    }

    final inner = size - _framePad * 2;

    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            MatchPalette.metalLight,
            MatchPalette.metal,
            Color(0xFF6E5A42),
          ],
        ),
        boxShadow: const [
          BoxShadow(
            color: Color(0x66000000),
            blurRadius: 12,
            offset: Offset(0, 4),
          ),
        ],
      ),
      padding: const EdgeInsets.all(_framePad),
      child: Container(
        decoration: BoxDecoration(
          color: MatchPalette.parchment,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: MatchPalette.parchmentEdge, width: 1.5),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(8.5),
          // Gestures on the parchment only — metal frame is decoration.
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onPanStart: (details) {
              store.startStroke(details.localPosition);
              onStrokeStart?.call();
            },
            onPanUpdate: (details) => store.extendStroke(details.localPosition),
            onPanEnd: (_) => finishStroke(),
            onPanCancel: finishStroke,
            child: ValueListenableBuilder<StrokeSnapshot>(
              valueListenable: store,
              builder: (context, snapshot, _) {
                return CustomPaint(
                  painter: _DrawingPainter(
                    strokes: snapshot.strokes,
                    currentStroke: snapshot.currentStroke,
                  ),
                  size: Size(inner, inner),
                );
              },
            ),
          ),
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
    // Soft outer pass — gentle ink bloom, not a neon glow.
    final soft = Paint()
      ..color = MatchPalette.inkSoft
      ..strokeWidth = 7.5
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 1.2);

    final ink = Paint()
      ..color = MatchPalette.ink
      ..strokeWidth = 4.2
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke;

    for (final stroke in [
      ...strokes,
      if (currentStroke.isNotEmpty) currentStroke,
    ]) {
      if (stroke.length < 2) continue;
      final path = _smoothPath(stroke);
      canvas.drawPath(path, soft);
      canvas.drawPath(path, ink);
    }
  }

  /// Quadratic mid-point smoothing so freehand lines feel less jagged.
  Path _smoothPath(List<Offset> points) {
    final path = Path()..moveTo(points.first.dx, points.first.dy);
    if (points.length == 2) {
      path.lineTo(points[1].dx, points[1].dy);
      return path;
    }

    for (var i = 1; i < points.length - 1; i++) {
      final mid = Offset.lerp(points[i], points[i + 1], 0.5)!;
      path.quadraticBezierTo(points[i].dx, points[i].dy, mid.dx, mid.dy);
    }
    path.lineTo(points.last.dx, points.last.dy);
    return path;
  }

  @override
  bool shouldRepaint(covariant _DrawingPainter oldDelegate) {
    return oldDelegate.strokes != strokes ||
        oldDelegate.currentStroke != currentStroke;
  }
}
