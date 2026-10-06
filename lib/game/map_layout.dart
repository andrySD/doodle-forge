/// Cell classification, derived from [MapLayout.path] and [MapLayout.blocked].
enum MapCellType { buildable, path, blocked }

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

/// Static battle map: a fixed grid with exactly one documented enemy path.
///
/// Cell types are derived from [path] and [blocked]; there is no redundant
/// per-cell grid data to keep in sync.
class MapLayout {
  const MapLayout({
    required this.cols,
    required this.rows,
    required this.path,
    this.blocked = const {},
  });

  final int cols;
  final int rows;

  /// THE single documented enemy path: spawn = first, base = last.
  final List<GridPoint> path;

  /// Cells that can never be built on or walked (unused by v1).
  final Set<GridPoint> blocked;

  /// First path cell: where enemies enter the map.
  GridPoint get spawn => path.first;

  /// Last path cell: the base enemies must reach.
  GridPoint get base => path.last;

  /// Whether [col]/[row] lies inside the grid.
  bool inBounds(int col, int row) =>
      col >= 0 && col < cols && row >= 0 && row < rows;

  /// Cell classification, derived from [path] and [blocked]:
  /// blocked > path > buildable.
  MapCellType cellTypeAt(int col, int row) {
    final cell = GridPoint(col, row);
    if (blocked.contains(cell)) return MapCellType.blocked;
    if (path.contains(cell)) return MapCellType.path;
    return MapCellType.buildable;
  }

  /// Whether towers can be placed at [col]/[row].
  bool isBuildable(int col, int row) =>
      inBounds(col, row) && cellTypeAt(col, row) == MapCellType.buildable;

  /// v1 map: 6x5 grid with a single snaking enemy path and no blocked cells.
  ///
  /// The route, cell by cell: spawn at (0,0), east to (3,0), south to
  /// (3,2), west to (1,2), south to (1,4), east to base (5,4).
  static const MapLayout v1 = MapLayout(
    cols: 6,
    rows: 5,
    path: [
      GridPoint(0, 0),
      GridPoint(1, 0),
      GridPoint(2, 0),
      GridPoint(3, 0),
      GridPoint(3, 1),
      GridPoint(3, 2),
      GridPoint(2, 2),
      GridPoint(1, 2),
      GridPoint(1, 3),
      GridPoint(1, 4),
      GridPoint(2, 4),
      GridPoint(3, 4),
      GridPoint(4, 4),
      GridPoint(5, 4),
    ],
  );
}
