/// Cell classification, derived from [MapLayout.routes],
/// [MapLayout.towerPads] and [MapLayout.blocked].
enum MapCellType { ground, path, towerPad, blocked }

/// Immutable zero-based grid coordinate (column, row).
class GridPoint {
  const GridPoint(this.col, this.row);

  final int col;
  final int row;

  @override
  bool operator ==(Object other) =>
      other is GridPoint && other.col == col && other.row == row;

  @override
  int get hashCode => Object.hash(col, row);

  @override
  String toString() => 'GridPoint($col, $row)';
}

/// Static battle map: a fixed grid with one winding, documented enemy
/// route set and dedicated tower pads.
///
/// Cell types are derived from [routes], [towerPads] and [blocked]; there
/// is no redundant per-cell grid data to keep in sync.
class MapLayout {
  const MapLayout({
    required this.cols,
    required this.rows,
    required this.routes,
    this.towerPads = const [],
    this.blocked = const {},
  });

  final int cols;
  final int rows;

  /// THE documented enemy routes: each one is a full spawn→base chain.
  ///
  /// Routes may share trunk, fork and rejoin cells; where they split, the
  /// walkable path forms a loop so an enemy could take either side.
  final List<List<GridPoint>> routes;

  /// Cells where user-drawn towers can be placed — the sketch's red dots.
  ///
  /// Never overlaps [pathCells]; these are the only buildable cells.
  final List<GridPoint> towerPads;

  /// Cells that can never be built on or walked (unused by v1).
  final Set<GridPoint> blocked;

  /// First cell of every route: where enemies enter the map.
  GridPoint get spawn => routes.first.first;

  /// Last cell of every route: the base enemies must reach.
  GridPoint get base => routes.first.last;

  /// Union of every route cell; shared trunk/fork/rejoin cells appear once.
  Set<GridPoint> get pathCells => {for (final route in routes) ...route};

  /// Whether [col]/[row] lies inside the grid.
  bool inBounds(int col, int row) =>
      col >= 0 && col < cols && row >= 0 && row < rows;

  /// Cell classification, derived from [routes], [towerPads] and
  /// [blocked]: blocked > path > towerPad > ground.
  MapCellType cellTypeAt(int col, int row) {
    final cell = GridPoint(col, row);
    if (blocked.contains(cell)) return MapCellType.blocked;
    if (pathCells.contains(cell)) return MapCellType.path;
    if (towerPads.contains(cell)) return MapCellType.towerPad;
    return MapCellType.ground;
  }

  /// Whether towers can be placed at [col]/[row] — only tower pads.
  bool isBuildable(int col, int row) =>
      inBounds(col, row) && cellTypeAt(col, row) == MapCellType.towerPad;

  /// v1 map: 15x13 grid with one winding, curved enemy path and three
  /// tower pads.
  ///
  /// The route is intentionally inset 2 tiles from the board border so
  /// grey ground surrounds it on all sides — the canvas for later
  /// decoration (trees, rocks, particles).
  ///
  /// The route: entry (12,2) — the GREEN spot in the product vision —
  /// runs west into wide hook #1 around pad (10,3) via (9,2)/(9,3)/(9,4),
  /// then down the right side (12,4)…(12,10), turning at (12,10). Wide
  /// hook #2 around pad (11,9) — (11,10)/(10,10)/(10,9)/(10,8) — keeps
  /// the second curve readable. The west run (10,7)…(6,7) reaches the
  /// fork at (6,7), where the path loops around pad (5,7): route A swings
  /// north via (6,6)/(5,6)/(4,6), route B swings south via (6,8)/(5,8)/
  /// (4,8), and both rejoin at (4,7). The tail (3,7)…(3,10) reaches the
  /// exit/base (2,10) — the YELLOW spot enemies must reach.
  static const MapLayout v1 = MapLayout(
    cols: 15,
    rows: 13,
    towerPads: [GridPoint(10, 3), GridPoint(11, 9), GridPoint(5, 7)],
    routes: [
      // Route A (north side of the loop).
      [
        GridPoint(12, 2),
        GridPoint(11, 2),
        GridPoint(10, 2),
        GridPoint(9, 2),
        GridPoint(9, 3),
        GridPoint(9, 4),
        GridPoint(10, 4),
        GridPoint(11, 4),
        GridPoint(12, 4),
        GridPoint(12, 5),
        GridPoint(12, 6),
        GridPoint(12, 7),
        GridPoint(12, 8),
        GridPoint(12, 9),
        GridPoint(12, 10),
        GridPoint(11, 10),
        GridPoint(10, 10),
        GridPoint(10, 9),
        GridPoint(10, 8),
        GridPoint(10, 7),
        GridPoint(9, 7),
        GridPoint(8, 7),
        GridPoint(7, 7),
        GridPoint(6, 7),
        GridPoint(6, 6),
        GridPoint(5, 6),
        GridPoint(4, 6),
        GridPoint(4, 7),
        GridPoint(3, 7),
        GridPoint(3, 8),
        GridPoint(3, 9),
        GridPoint(3, 10),
        GridPoint(2, 10),
      ],
      // Route B (south side of the loop).
      [
        GridPoint(12, 2),
        GridPoint(11, 2),
        GridPoint(10, 2),
        GridPoint(9, 2),
        GridPoint(9, 3),
        GridPoint(9, 4),
        GridPoint(10, 4),
        GridPoint(11, 4),
        GridPoint(12, 4),
        GridPoint(12, 5),
        GridPoint(12, 6),
        GridPoint(12, 7),
        GridPoint(12, 8),
        GridPoint(12, 9),
        GridPoint(12, 10),
        GridPoint(11, 10),
        GridPoint(10, 10),
        GridPoint(10, 9),
        GridPoint(10, 8),
        GridPoint(10, 7),
        GridPoint(9, 7),
        GridPoint(8, 7),
        GridPoint(7, 7),
        GridPoint(6, 7),
        GridPoint(6, 8),
        GridPoint(5, 8),
        GridPoint(4, 8),
        GridPoint(4, 7),
        GridPoint(3, 7),
        GridPoint(3, 8),
        GridPoint(3, 9),
        GridPoint(3, 10),
        GridPoint(2, 10),
      ],
    ],
  );
}
