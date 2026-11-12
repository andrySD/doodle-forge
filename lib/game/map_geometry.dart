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
