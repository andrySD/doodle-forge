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

  /// v1 map: 11x9 grid with one winding, curved enemy path and three
  /// tower pads.
  ///
  /// The route: entry (10,0) — the GREEN spot in the product vision, at
  /// the right corner of the diamond — runs west into wide hook #1 around
  /// pad (8,1) via (7,0)/(7,1)/(7,2), then down the lower-right edge
  /// (10,2)…(10,8), turning AT the bottom corner. Wide hook #2 around
  /// pad (9,7) — (9,8)/(8,8)/(8,7)/(8,6) — carries the second curve to
  /// the bottom corner so it cannot merge with hook #1 into a block. The
  /// west run (8,5)…(5,5) reaches the fork at (4,5), where the path
  /// loops around pad (3,5): route A swings north via (4,4)/(3,4)/(2,4),
  /// route B swings south via (4,6)/(3,6)/(2,6), and both rejoin at
  /// (2,5). The tail (1,5)…(1,8) reaches the exit/base (0,8) — the
  /// YELLOW spot enemies must reach, at the left corner.
  static const MapLayout v1 = MapLayout(
    cols: 11,
    rows: 9,
    towerPads: [GridPoint(8, 1), GridPoint(9, 7), GridPoint(3, 5)],
    routes: [
      // Route A (north side of the loop).
      [
        GridPoint(10, 0),
        GridPoint(9, 0),
        GridPoint(8, 0),
        GridPoint(7, 0),
        GridPoint(7, 1),
        GridPoint(7, 2),
        GridPoint(8, 2),
        GridPoint(9, 2),
        GridPoint(10, 2),
        GridPoint(10, 3),
        GridPoint(10, 4),
        GridPoint(10, 5),
        GridPoint(10, 6),
        GridPoint(10, 7),
        GridPoint(10, 8),
        GridPoint(9, 8),
        GridPoint(8, 8),
        GridPoint(8, 7),
        GridPoint(8, 6),
        GridPoint(8, 5),
        GridPoint(7, 5),
        GridPoint(6, 5),
        GridPoint(5, 5),
        GridPoint(4, 5),
        GridPoint(4, 4),
        GridPoint(3, 4),
        GridPoint(2, 4),
        GridPoint(2, 5),
        GridPoint(1, 5),
        GridPoint(1, 6),
        GridPoint(1, 7),
        GridPoint(1, 8),
        GridPoint(0, 8),
      ],
      // Route B (south side of the loop).
      [
        GridPoint(10, 0),
        GridPoint(9, 0),
        GridPoint(8, 0),
        GridPoint(7, 0),
        GridPoint(7, 1),
        GridPoint(7, 2),
        GridPoint(8, 2),
        GridPoint(9, 2),
        GridPoint(10, 2),
        GridPoint(10, 3),
        GridPoint(10, 4),
        GridPoint(10, 5),
        GridPoint(10, 6),
        GridPoint(10, 7),
        GridPoint(10, 8),
        GridPoint(9, 8),
        GridPoint(8, 8),
        GridPoint(8, 7),
        GridPoint(8, 6),
        GridPoint(8, 5),
        GridPoint(7, 5),
        GridPoint(6, 5),
        GridPoint(5, 5),
        GridPoint(4, 5),
        GridPoint(4, 6),
        GridPoint(3, 6),
        GridPoint(2, 6),
        GridPoint(2, 5),
        GridPoint(1, 5),
        GridPoint(1, 6),
        GridPoint(1, 7),
        GridPoint(1, 8),
        GridPoint(0, 8),
      ],
    ],
  );
}
