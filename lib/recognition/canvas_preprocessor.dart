import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

/// Model input side length in pixels (Quick Draw bitmap is always 28×28).
const _inputSize = 28;

/// Empty border kept around the drawing inside the 28×28 grid.
const _margin = 2.0;

/// Black stroke value written into the float buffer (`0.0` = white background).
const _strokeValue = 1.0;

/// Turns finger strokes into the flat `28*28` float buffer the TFLite model expects.
///
/// Pipeline:
/// 1. Scale + center strokes into 28×28 with a [_margin] border
/// 2. Rasterize with Bresenham (integer line algorithm → 1px black strokes)
Float32List strokesToInput(List<List<Offset>> strokes) {
  final drawable = strokes.where((stroke) => stroke.length >= 2).toList();
  if (drawable.isEmpty) {
    throw ArgumentError('No drawable strokes to preprocess');
  }

  final fitted = _fitStrokesToGrid(drawable);
  return _rasterizeStrokes(fitted);
}

/// Fits strokes into 28×28: scale by the larger bounds side, then center with margin.
List<List<Offset>> _fitStrokesToGrid(List<List<Offset>> strokes) {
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

  final boundsWidth = maxX - minX;
  final boundsHeight = maxY - minY;
  final maxDim = math.max(boundsWidth, boundsHeight);
  final safeDim = maxDim < 1 ? 1.0 : maxDim;

  final drawSize = _inputSize - 2 * _margin;
  final scale = drawSize / safeDim;
  final scaledWidth = boundsWidth * scale;
  final scaledHeight = boundsHeight * scale;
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
      .toList();
}

/// Paints strokes into a float grid: `0.0` white, `1.0` black.
Float32List _rasterizeStrokes(List<List<Offset>> strokes) {
  final pixels = Float32List(_inputSize * _inputSize);

  for (final stroke in strokes) {
    for (var i = 1; i < stroke.length; i++) {
      _drawLine(
        pixels,
        stroke[i - 1].dx.round(),
        stroke[i - 1].dy.round(),
        stroke[i].dx.round(),
        stroke[i].dy.round(),
      );
    }
  }

  return pixels;
}

/// Bresenham line algorithm: walks integer pixels from (x0,y0) to (x1,y1).
void _drawLine(Float32List pixels, int x0, int y0, int x1, int y1) {
  var x = x0;
  var y = y0;
  final dx = (x1 - x0).abs();
  final dy = (y1 - y0).abs();
  final sx = x0 < x1 ? 1 : -1;
  final sy = y0 < y1 ? 1 : -1;
  var err = dx - dy;

  while (true) {
    _setPixel(pixels, x, y);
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

/// Row-major index: `y * width + x`. Ignores points outside the 28×28 grid.
void _setPixel(Float32List pixels, int x, int y) {
  if (x < 0 || x >= _inputSize || y < 0 || y >= _inputSize) return;
  pixels[y * _inputSize + x] = _strokeValue;
}
