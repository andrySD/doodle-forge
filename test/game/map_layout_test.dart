import 'package:doodle_forge/game/map_layout.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const layout = MapLayout.v1;

  test('v1 grid is exactly 6x5 with a 14-cell path', () {
    expect(layout.cols, 6);
    expect(layout.rows, 5);
    expect(layout.path, hasLength(14));
  });

  test('v1 path is a single chain of 4-neighbor steps', () {
    for (var i = 1; i < layout.path.length; i++) {
      final prev = layout.path[i - 1];
      final curr = layout.path[i];
      final distance =
          (curr.col - prev.col).abs() + (curr.row - prev.row).abs();
      expect(
        distance,
        1,
        reason: 'path[$i] $curr must be 4-adjacent to path[${i - 1}] $prev',
      );
    }
  });

  test('v1 path has no duplicate cells', () {
    expect(layout.path.toSet(), hasLength(layout.path.length));
  });

  test('every path cell is in bounds with spawn first and base last', () {
    for (final cell in layout.path) {
      expect(
        layout.inBounds(cell.col, cell.row),
        isTrue,
        reason: 'path cell $cell must be inside the grid',
      );
    }
    expect(layout.spawn, layout.path.first);
    expect(layout.base, layout.path.last);
  });

  test('v1 path does not intersect blocked cells', () {
    expect(layout.path.toSet().intersection(layout.blocked), isEmpty);
  });

  test('cellTypeAt classifies path, spawn/base, and buildable cells', () {
    for (final cell in layout.path) {
      expect(
        layout.cellTypeAt(cell.col, cell.row),
        MapCellType.path,
        reason: 'path cell $cell must report MapCellType.path',
      );
    }
    expect(
      layout.cellTypeAt(layout.spawn.col, layout.spawn.row),
      MapCellType.path,
    );
    expect(
      layout.cellTypeAt(layout.base.col, layout.base.row),
      MapCellType.path,
    );

    final pathCells = layout.path.toSet();
    var buildableCount = 0;
    for (var row = 0; row < layout.rows; row++) {
      for (var col = 0; col < layout.cols; col++) {
        if (pathCells.contains(GridPoint(col, row))) continue;
        expect(
          layout.cellTypeAt(col, row),
          MapCellType.buildable,
          reason: 'non-path cell ($col, $row) must be buildable in v1',
        );
        expect(layout.isBuildable(col, row), isTrue);
        buildableCount++;
      }
    }
    expect(buildableCount, 6 * 5 - 14);
  });
}
