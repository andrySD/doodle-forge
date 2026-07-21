import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

/// Model input side length in pixels (Quick Draw bitmap is always 28×28).
const _size = 28;

/// Empty border (in pixels) kept around the drawing inside the 28×28 grid.
const _margin = 2.0;

/// Turns finger strokes into the flat `28*28` float buffer the TFLite model expects.
///
/// Pipeline:
/// 1. **bbox** (bounding box) — find the min/max of all points
/// 2. Scale + center that box into 28×28 with a [_margin] border
/// 3. Resample points ~1px apart so lines are continuous
/// 4. Rasterize with Bresenham (integer line algorithm → 1px black strokes)
/// 5. Convert uint8 bitmap → float (`0.0` = white, `1.0` = black)
Future<Float32List> strokesToInput(List<List<Offset>> strokes) async {
  if (strokes.every((stroke) => stroke.isEmpty)) {
    throw ArgumentError('No strokes to preprocess');
  }

  final normalized = _normalizeStrokesTo28(strokes);
  final resampled = normalized
      .map((stroke) => _resampleStroke(stroke, 1.0))
      .where((stroke) => stroke.length >= 2)
      .toList();
  final bitmap = _rasterizeStrokes(resampled);
  return _bitmapToFloat(bitmap);
}

/// Synthetic centered circle used to smoke-test the model.
Float32List generateTestCircleInput() {
  final bitmap = Uint8List(_size * _size);
  _drawCircle(bitmap, 14, 14, 10, strokeValue: 255);
  return _bitmapToFloat(bitmap);
}

/// Flips every float pixel (`v` → `1-v`). Useful to check black/white polarity bugs.
Float32List invertInput(Float32List pixels) {
  return Float32List.fromList(pixels.map((value) => 1.0 - value).toList());
}

/// Fits strokes into 28×28: scale by the larger bbox side, then center with margin.
List<List<Offset>> _normalizeStrokesTo28(List<List<Offset>> strokes) {
  final allPoints = strokes.expand((stroke) => stroke);
  var minX = allPoints.first.dx;
  var maxX = minX;
  var minY = allPoints.first.dy;
  var maxY = minY;

  for (final point in allPoints) {
    minX = math.min(minX, point.dx);
    maxX = math.max(maxX, point.dx);
    minY = math.min(minY, point.dy);
    maxY = math.max(maxY, point.dy);
  }

  // bbox = bounding box of the drawing in canvas coordinates.
  final bboxWidth = maxX - minX;
  final bboxHeight = maxY - minY;
  final maxDim = math.max(bboxWidth, bboxHeight);
  final safeDim = maxDim < 1 ? 1.0 : maxDim;

  final drawSize = _size - 2 * _margin;
  final scale = drawSize / safeDim;
  final scaledWidth = bboxWidth * scale;
  final scaledHeight = bboxHeight * scale;
  final offsetX = _margin + (drawSize - scaledWidth) / 2;
  final offsetY = _margin + (drawSize - scaledHeight) / 2;

  return strokes
      .map(
        (stroke) => stroke
            .map(
              (point) => Offset(
                offsetX + (point.dx - minX) * scale,
                offsetY + (point.dy - minY) * scale,
              ),
            )
            .toList(),
      )
      .where((stroke) => stroke.length >= 2)
      .toList();
}

/// Paints strokes into a uint8 (unsigned 8-bit) grid: `0` white, `255` black.
Uint8List _rasterizeStrokes(List<List<Offset>> strokes) {
  final pixels = Uint8List(_size * _size);

  for (final stroke in strokes) {
    for (var i = 1; i < stroke.length; i++) {
      _drawLine(
        pixels,
        stroke[i - 1].dx.round(),
        stroke[i - 1].dy.round(),
        stroke[i].dx.round(),
        stroke[i].dy.round(),
        strokeValue: 255,
      );
    }
  }

  return pixels;
}

/// Bresenham line algorithm: walks integer pixels from (x0,y0) to (x1,y1).
void _drawLine(
  Uint8List pixels,
  int x0,
  int y0,
  int x1,
  int y1, {
  int strokeValue = 255,
}) {
  var x = x0;
  var y = y0;
  final dx = (x1 - x0).abs();
  final dy = (y1 - y0).abs();
  final sx = x0 < x1 ? 1 : -1;
  final sy = y0 < y1 ? 1 : -1;
  var err = dx - dy;

  while (true) {
    _setPixel(pixels, x, y, strokeValue);
    if (x == x1 && y == y1) break;
    final e2 = 2 * err;
    if (e2 > -dy) {
      err -= dy;
      x += sx;
    }
    if (e2 < dx) {
      err += dx;
      y += sy;
    }
  }
}

/// Midpoint circle algorithm: outlines a circle by symmetry of octants.
void _drawCircle(
  Uint8List pixels,
  int cx,
  int cy,
  int radius, {
  int strokeValue = 255,
}) {
  var x = radius;
  var y = 0;
  var err = 0;

  while (x >= y) {
    _setPixel(pixels, cx + x, cy + y, strokeValue);
    _setPixel(pixels, cx + y, cy + x, strokeValue);
    _setPixel(pixels, cx - y, cy + x, strokeValue);
    _setPixel(pixels, cx - x, cy + y, strokeValue);
    _setPixel(pixels, cx - x, cy - y, strokeValue);
    _setPixel(pixels, cx - y, cy - x, strokeValue);
    _setPixel(pixels, cx + y, cy - x, strokeValue);
    _setPixel(pixels, cx + x, cy - y, strokeValue);

    y += 1;
    err += 1 + 2 * y;
    if (2 * (err - x) + 1 > 0) {
      x -= 1;
      err += 1 - 2 * x;
    }
  }
}

/// Row-major index: `y * width + x`. Ignores points outside the 28×28 grid.
void _setPixel(Uint8List pixels, int x, int y, int value) {
  if (x < 0 || x >= _size || y < 0 || y >= _size) return;
  pixels[y * _size + x] = value;
}

/// uint8 `0..255` → float `0.0..1.0` (white→black), matching Quick Draw training.
Float32List _bitmapToFloat(Uint8List bitmap) {
  final pixels = Float32List(_size * _size);
  for (var i = 0; i < bitmap.length; i++) {
    pixels[i] = bitmap[i] / 255.0;
  }
  return pixels;
}

/// Inserts points along each segment so consecutive samples are ~[spacing] px apart.
List<Offset> _resampleStroke(List<Offset> stroke, double spacing) {
  if (stroke.length < 2) return stroke;

  final result = <Offset>[stroke.first];
  var carry = 0.0;

  for (var i = 1; i < stroke.length; i++) {
    final start = stroke[i - 1];
    final end = stroke[i];
    final delta = end - start;
    final segmentLength = delta.distance;
    if (segmentLength == 0) continue;

    var distance = spacing - carry;
    while (distance <= segmentLength) {
      final t = distance / segmentLength;
      result.add(start + delta * t);
      distance += spacing;
    }
    carry = segmentLength - (distance - spacing);
  }

  final last = stroke.last;
  if (result.last != last) {
    result.add(last);
  }

  return result;
}

/// 28×28 bool grid for UI previews (`true` = stroke / black pixel).
List<List<bool>> floatInputToPreview(Float32List pixels) {
  return List.generate(_size, (y) {
    return List.generate(_size, (x) {
      return pixels[y * _size + x] > 0.5;
    });
  });
}
