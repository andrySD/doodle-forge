import 'package:doodle_forge/game/map_layout.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const layout = MapLayout.v1;
  const fork = GridPoint(6, 7);
  const rejoin = GridPoint(4, 7);

  test('v1 grid is exactly 15x13 with two 33-cell routes', () {
    expect(layout.cols, 15);
    expect(layout.rows, 13);
    expect(layout.routes, hasLength(2));
    for (final route in layout.routes) {
      expect(route, hasLength(33), reason: 'each route runs spawn to base');
    }
  });

  test('each route is a contiguous chain of 4-neighbor steps', () {
    for (final route in layout.routes) {
      for (var i = 1; i < route.length; i++) {
        final prev = route[i - 1];
        final curr = route[i];
        final distance =
            (curr.col - prev.col).abs() + (curr.row - prev.row).abs();
        expect(
          distance,
          1,
          reason: 'route cell $curr must be 4-adjacent to $prev',
        );
      }
    }
  });

  test('no route contains duplicate cells', () {
    for (final route in layout.routes) {
      expect(route.toSet(), hasLength(route.length));
    }
  });

  test('routes share entry (12,2) and base (2,10)', () {
    for (final route in layout.routes) {
      expect(route.first, const GridPoint(12, 2));
      expect(route.last, const GridPoint(2, 10));
    }
    expect(layout.spawn, const GridPoint(12, 2));
    expect(layout.base, const GridPoint(2, 10));
    expect(layout.spawn, layout.routes.first.first);
    expect(layout.base, layout.routes.first.last);
  });

  test('fork (6,7) and rejoin (4,7) belong to both routes', () {
    for (final route in layout.routes) {
      expect(route, contains(fork));
      expect(route, contains(rejoin));
    }
  });

  test('loop branches are disjoint outside the shared trunk and tail', () {
    final routeA = layout.routes[0].toSet();
    final routeB = layout.routes[1].toSet();

    expect(routeA.intersection(routeB), hasLength(30));
    expect(routeA.intersection(routeB), containsAll([fork, rejoin]));
    expect(routeA.difference(routeB), {
      const GridPoint(6, 6),
      const GridPoint(5, 6),
      const GridPoint(4, 6),
    });
    expect(routeB.difference(routeA), {
      const GridPoint(6, 8),
      const GridPoint(5, 8),
      const GridPoint(4, 8),
    });
  });

  test('v1 has 36 path cells, 3 pads, 156 ground, 195 total', () {
    expect(layout.pathCells, hasLength(36));
    expect(layout.towerPads, hasLength(3));
    expect(layout.cols * layout.rows, 195);

    var ground = 0;
    for (var row = 0; row < layout.rows; row++) {
      for (var col = 0; col < layout.cols; col++) {
        if (layout.cellTypeAt(col, row) == MapCellType.ground) ground++;
      }
    }
    expect(ground, 156);
  });

  test('tower pads never overlap the path', () {
    expect(layout.pathCells.intersection(layout.towerPads.toSet()), isEmpty);
  });

  test('tower pads sit in curves with at least 3 path neighbors', () {
    // GridPoint overrides ==, so this map can't be const.
    final pathNeighborCount = <GridPoint, int>{
      const GridPoint(10, 3): 3,
      const GridPoint(11, 9): 3,
      const GridPoint(5, 7): 4,
    };
    for (final pad in layout.towerPads) {
      final neighbors = [
        GridPoint(pad.col - 1, pad.row),
        GridPoint(pad.col + 1, pad.row),
        GridPoint(pad.col, pad.row - 1),
        GridPoint(pad.col, pad.row + 1),
      ];
      final pathNeighbors = neighbors.where(layout.pathCells.contains).length;
      expect(
        pathNeighbors,
        pathNeighborCount[pad],
        reason: 'pad $pad must tuck into its curve',
      );
      expect(pathNeighbors, greaterThanOrEqualTo(3));
    }
  });

  test('cellTypeAt classifies path, pad and ground cells consistently', () {
    for (final cell in layout.pathCells) {
      expect(
        layout.cellTypeAt(cell.col, cell.row),
        MapCellType.path,
        reason: 'path cell $cell must report MapCellType.path',
      );
      expect(layout.isBuildable(cell.col, cell.row), isFalse);
    }
    for (final pad in layout.towerPads) {
      expect(
        layout.cellTypeAt(pad.col, pad.row),
        MapCellType.towerPad,
        reason: 'pad $pad must report MapCellType.towerPad',
      );
      expect(layout.isBuildable(pad.col, pad.row), isTrue);
    }

    final special = {...layout.pathCells, ...layout.towerPads};
    var groundCount = 0;
    for (var row = 0; row < layout.rows; row++) {
      for (var col = 0; col < layout.cols; col++) {
        if (special.contains(GridPoint(col, row))) continue;
        expect(
          layout.cellTypeAt(col, row),
          MapCellType.ground,
          reason: 'plain cell ($col, $row) must be ground in v1',
        );
        expect(layout.isBuildable(col, row), isFalse);
        groundCount++;
      }
    }
    expect(groundCount, 156);
  });

  test('every path cell and pad is in bounds', () {
    for (final cell in [...layout.pathCells, ...layout.towerPads]) {
      expect(
        layout.inBounds(cell.col, cell.row),
        isTrue,
        reason: 'cell $cell must be inside the grid',
      );
    }
  });

  test('path and pads are inset at least 2 tiles from every border', () {
    for (final cell in [...layout.pathCells, ...layout.towerPads]) {
      expect(
        cell.col,
        greaterThanOrEqualTo(2),
        reason: 'cell $cell must clear the left border',
      );
      expect(
        cell.col,
        lessThanOrEqualTo(layout.cols - 3),
        reason: 'cell $cell must clear the right border',
      );
      expect(
        cell.row,
        greaterThanOrEqualTo(2),
        reason: 'cell $cell must clear the top border',
      );
      expect(
        cell.row,
        lessThanOrEqualTo(layout.rows - 3),
        reason: 'cell $cell must clear the bottom border',
      );
    }
  });
}
