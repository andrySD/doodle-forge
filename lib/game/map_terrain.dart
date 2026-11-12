import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flame/components.dart';
import 'package:flutter/painting.dart';

import 'map_geometry.dart';
import 'map_layout.dart';

/// Continuous battlefield ground: one grid-free grass field with the dirt
/// path painted as the union of the path-cell diamonds from
/// [MapLayout.routes]. Branches stay separated, with no internal seams.
///
/// There is no per-cell tile here, so the old checkerboard/grid look is
/// gone. The field is painted once into cached pictures; each frame only
/// replays them.
class MapTerrain extends Component {
  MapTerrain({required this.layout, required this.fieldRect});

  /// Grid and enemy routes this terrain visualizes.
  final MapLayout layout;

  /// Map-local rectangle covered by the grass field (much larger than the
  /// board, so the game panel is filled edge to edge).
  final Rect fieldRect;

  /// Warm grass highlight (upper-left of the field).
  static const Color grassLight = Color(0xFF7FCB72);

  /// Main grass tone.
  static const Color grassBase = Color(0xFF5CB25B);

  /// Shaded grass tone.
  static const Color grassDark = Color(0xFF418B4A);

  /// Dark outline of the dirt road.
  static const Color pathEdge = Color(0xFF9A6134);

  /// Dirt road fill.
  static const Color pathFill = Color(0xFFD3945B);

  /// Lighter dirt speckles.
  static const Color pathSand = Color(0xFFE4B37E);

  static const int _seed = 17;
  static const int _mottleCount = 240;
  static const int _tuftCount = 220;

  /// Scene region that carries visible texture. Larger than any panel's
  /// visible world area, smaller than the field so painting stays cheap.
  static const double _sceneHalfExtent = 2100;

  late final ui.Picture _ground = _buildGround();
  late final ui.Picture _path = _buildPath();

  @override
  void render(Canvas canvas) {
    canvas.drawPicture(_ground);
    canvas.drawPicture(_path);
  }

  Rect get _sceneRect => Rect.fromCenter(
    center: fieldRect.center,
    width: _sceneHalfExtent * 2,
    height: _sceneHalfExtent * 2,
  );

  ui.Picture _buildGround() {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    final scene = _sceneRect;

    // Base field: soft diagonal gradient, no seams anywhere.
    canvas.drawRect(
      fieldRect,
      Paint()
        ..shader = ui.Gradient.linear(
          fieldRect.topLeft,
          fieldRect.bottomRight,
          [grassLight, grassBase, grassDark],
          [0.0, 0.55, 1.0],
        ),
    );

    final rng = math.Random(_seed);

    // Organic light/dark grass patches break the flat color.
    for (var i = 0; i < _mottleCount; i++) {
      final light = rng.nextBool();
      final radius = 70 + rng.nextDouble() * 230;
      final alpha = 0.05 + rng.nextDouble() * 0.07;
      canvas.drawOval(
        Rect.fromCenter(
          center: Offset(
            scene.left + rng.nextDouble() * scene.width,
            scene.top + rng.nextDouble() * scene.height,
          ),
          width: radius * (1.4 + rng.nextDouble()),
          height: radius,
        ),
        Paint()
          ..color = (light ? grassLight : grassDark).withValues(alpha: alpha),
      );
    }

    // Small grass tufts: three short blades each, deterministic.
    final tuftPaint = Paint()
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round;
    for (var i = 0; i < _tuftCount; i++) {
      final base = Offset(
        scene.left + rng.nextDouble() * scene.width,
        scene.top + rng.nextDouble() * scene.height,
      );
      final height = 5 + rng.nextDouble() * 7;
      final alpha = 0.20 + rng.nextDouble() * 0.25;
      tuftPaint.color = (rng.nextBool() ? grassDark : grassLight).withValues(
        alpha: alpha,
      );
      for (final lean in [-0.55, 0.0, 0.5]) {
        canvas.drawLine(
          base,
          base.translate(lean * height, -height),
          tuftPaint,
        );
      }
    }

    // Gentle vignette: the panel edges settle down without hiding scenery.
    canvas.drawRect(
      scene,
      Paint()
        ..shader = ui.Gradient.radial(
          scene.center,
          _sceneHalfExtent,
          [const Color(0x00000000), const Color(0x30000000)],
          [0.45, 1.0],
        ),
    );

    return recorder.endRecording();
  }

  ui.Picture _buildPath() {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);

    // Union of the path-cell diamonds: a continuous road with no internal
    // tile seams, and branches stay separated exactly like the grid.
    Path? union;
    for (final cell in layout.pathCells) {
      final center = MapGeometry.cellCenter(cell);
      final diamond = Path()
        ..moveTo(center.x, center.y - MapGeometry.isoHalfH)
        ..lineTo(center.x + MapGeometry.isoHalfW, center.y)
        ..lineTo(center.x, center.y + MapGeometry.isoHalfH)
        ..lineTo(center.x - MapGeometry.isoHalfW, center.y)
        ..close();
      union = union == null
          ? diamond
          : Path.combine(PathOperation.union, union, diamond);
    }
    final path = union;
    if (path == null) return recorder.endRecording();

    // Soft shadow so the road sits in the grass instead of floating.
    canvas.save();
    canvas.translate(0, 7);
    canvas.drawPath(
      path,
      Paint()
        ..color = const Color(0x38234526)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6),
    );
    canvas.restore();

    canvas.drawPath(path, Paint()..color = pathFill);
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 6
        ..strokeJoin = StrokeJoin.round
        ..color = pathEdge,
    );

    // Dirt speckles inside each path cell for texture.
    final rng = math.Random(_seed + 1);
    final specklePaint = Paint();
    for (final cell in layout.pathCells) {
      final center = MapGeometry.cellCenter(cell);
      for (var i = 0; i < 5; i++) {
        final u = (rng.nextDouble() * 2 - 1) * 0.55;
        final v = (rng.nextDouble() * 2 - 1) * 0.45;
        if (u.abs() + v.abs() > 0.95) continue;
        specklePaint.color = (rng.nextBool() ? pathEdge : pathSand).withValues(
          alpha: 0.16 + rng.nextDouble() * 0.2,
        );
        canvas.drawOval(
          Rect.fromCenter(
            center: Offset(
              center.x + u * MapGeometry.isoHalfW,
              center.y + v * MapGeometry.isoHalfH,
            ),
            width: 3 + rng.nextDouble() * 5,
            height: 2 + rng.nextDouble() * 3,
          ),
          specklePaint,
        );
      }
    }

    return recorder.endRecording();
  }
}
