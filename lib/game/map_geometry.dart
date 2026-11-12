import 'dart:ui';

import 'package:flame/components.dart';

import 'map_layout.dart';

/// Shared isometric geometry for the battlefield grid.
///
/// One place for tile size and cell projection so the terrain, path,
/// decorations and tests all agree on where a cell lives on screen.
class MapGeometry {
  const MapGeometry._();

  /// Width of one isometric tile in world units.
  static const double tileSize = 72;

  /// Half tile width: a column step in screen space.
  static const double isoHalfW = tileSize * 0.5;

  /// Half tile height: a row step in screen space.
  static const double isoHalfH = tileSize * 0.28;

  /// Map-local screen position of a cell center.
  static Vector2 cellCenter(GridPoint cell) => Vector2(
    (cell.col - cell.row) * isoHalfW,
    (cell.col + cell.row) * isoHalfH,
  );

  /// Grid cell under a map-local point, or null when the point falls
  /// outside the board.
  ///
  /// Inverse of [cellCenter]: rounding in the (col, row) space returns the
  /// diamond cell that contains the point.
  static GridPoint? cellAt(Vector2 mapLocal, MapLayout layout) {
    final diagonal = mapLocal.x / isoHalfW; // col - row
    final sum = mapLocal.y / isoHalfH; // col + row
    final col = ((diagonal + sum) / 2).round();
    final row = ((sum - diagonal) / 2).round();
    if (!layout.inBounds(col, row)) return null;
    return GridPoint(col, row);
  }

  /// World-space bounding size of the whole board, tile boxes included.
  static Vector2 boardExtent(MapLayout layout) => Vector2(
    (layout.cols + layout.rows - 2) * isoHalfW + tileSize,
    (layout.cols + layout.rows - 2) * isoHalfH + tileSize,
  );

  /// Map-local rectangle the board covers, sprite boxes included.
  static Rect boardRect(MapLayout layout) => Rect.fromLTRB(
    -(layout.rows - 1) * isoHalfW - tileSize / 2,
    -tileSize / 2,
    (layout.cols - 1) * isoHalfW + tileSize / 2,
    (layout.cols + layout.rows - 2) * isoHalfH + tileSize / 2,
  );

  /// Map-local center of the board.
  static Vector2 boardCenter(MapLayout layout) => Vector2(
    ((layout.cols - 1) - (layout.rows - 1)) / 2 * isoHalfW,
    ((layout.cols - 1) + (layout.rows - 1)) / 2 * isoHalfH,
  );
}
