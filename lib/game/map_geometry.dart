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

  /// Inverse of [cellCenter] without rounding: the fractional grid position
  /// of a map-local point.
  ///
  /// [Vector2.x] is the column axis and [Vector2.y] the row axis, so callers
  /// can measure distances in tiles instead of screen units — the isometric
  /// projection compresses rows to ~0.56 of a column step, which makes a
  /// world-unit radius cover far more cells than it looks.
  static Vector2 cellPosition(Vector2 mapLocal) {
    final diagonal = mapLocal.x / isoHalfW; // col - row
    final sum = mapLocal.y / isoHalfH; // col + row
    return Vector2((diagonal + sum) / 2, (sum - diagonal) / 2);
  }

  /// Grid cell under a map-local point, or null when the point falls
  /// outside the board.
  ///
  /// Inverse of [cellCenter]: rounding in the (col, row) space returns the
  /// diamond cell that contains the point.
  static GridPoint? cellAt(Vector2 mapLocal, MapLayout layout) {
    final position = cellPosition(mapLocal);
    final col = position.x.round();
    final row = position.y.round();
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

  /// Isometric depth of a map-local point: the (col + row) band it sits in.
  static int depthAt(Vector2 mapLocal) => (mapLocal.y / isoHalfH).round();

  /// Priority slots per depth band.
  ///
  /// Two slots per band leave room for flat ground decals (pad accent and
  /// selection ring) between two bands of standing entities.
  static const int depthPriorityStep = 2;

  /// Draw priority of something standing on a map-local point.
  ///
  /// Sorting is by the ground anchor, never by the sprite's bounding box:
  /// a tall tower whose art reaches lower on screen must not jump in front
  /// of an enemy that is really one cell closer to the viewer.
  static int depthPriority(Vector2 mapLocal) =>
      depthAt(mapLocal) * depthPriorityStep + 1;

  /// World-space position of a cell center.
  ///
  /// Only for code outside the battlefield subtree; children of the map
  /// (towers, walking enemies) use map-local [cellCenter] instead.
  static Vector2 worldCellCenter(GridPoint cell, MapLayout layout) =>
      cellCenter(cell) - boardCenter(layout);
}
