import 'dart:math' as math;
import 'dart:ui';

import '../gen/assets.gen.dart';
import 'map_layout.dart';

/// Purely visual decoration kinds drawn on the grass field.
///
/// Environmental decoration is presentation only: it never feeds
/// gameplay state and never occupies a path, pad, spawn or base cell.
enum MapDecorationKind {
  /// A single leafy tree.
  tree,

  /// A denser stand of trees.
  treeCluster,

  /// A small rock.
  rocks,

  /// A wide rock slab.
  rockSlab,

  /// A small purple crystal.
  crystal,

  /// A cluster of purple crystals.
  crystalCluster,
}

/// Sprite asset and visual metrics for each [MapDecorationKind].
extension MapDecorationKindSpec on MapDecorationKind {
  /// Rendered isometric PNG for this decoration.
  String get assetPath => switch (this) {
    MapDecorationKind.tree => Assets.sprites.detailTree.path,
    MapDecorationKind.treeCluster => Assets.sprites.detailTreeLarge.path,
    MapDecorationKind.rocks => Assets.sprites.detailRocks.path,
    MapDecorationKind.rockSlab => Assets.sprites.detailRocksLarge.path,
    MapDecorationKind.crystal => Assets.sprites.detailCrystal.path,
    MapDecorationKind.crystalCluster => Assets.sprites.detailCrystalLarge.path,
  };

  /// Sprite box side as a fraction of a map tile.
  ///
  /// The rendered PNGs carry a wide transparent margin (the tree fills
  /// roughly half the 256px box), so these run larger than the visible
  /// silhouette; per-spot [MapDecorationSpot.scale] then spreads each kind
  /// from small saplings to big stands.
  double get boxScale => switch (this) {
    MapDecorationKind.tree => 1.25,
    MapDecorationKind.treeCluster => 1.45,
    MapDecorationKind.rocks => 0.72,
    MapDecorationKind.rockSlab => 0.95,
    MapDecorationKind.crystal => 0.68,
    MapDecorationKind.crystalCluster => 0.92,
  };
}

/// One authored decoration placed on a cell.
class MapDecorationSpot {
  const MapDecorationSpot({
    required this.kind,
    required this.cell,
    this.offset = Offset.zero,
    this.scale = 1,
  });

  /// Which sprite and size this spot uses.
  final MapDecorationKind kind;

  /// Grid cell the decoration stands on.
  final GridPoint cell;

  /// Nudge inside the cell, in tile units: x screen-right, y screen-down.
  ///
  /// Breaks the grid regularity without moving the decoration off its
  /// cell.
  final Offset offset;

  /// Per-spot multiplier on the kind's [MapDecorationKindSpec.boxScale].
  final double scale;

  @override
  String toString() => 'MapDecorationSpot(${kind.name} @ $cell)';
}

/// Deterministic environmental decoration layout.
///
/// Three layers, all reproducible on every launch (no unseeded randomness):
///
/// * [v1] — hand-authored scenery framing the playable board. Every spot
///   sits on a ground cell at least two cells away (Chebyshev) from any
///   path, tower pad, spawn or base cell, so gameplay stays readable.
/// * Seeded in-board fill — a handful of trees and rocks in the open grass
///   pockets inside the board, so the field around the route feels alive.
/// * Seeded outer scatter — trees, rocks and crystals spread across the
///   surrounding grass so the field never looks empty, no matter how much
///   of it the panel shows.
class MapDecorationLayout {
  const MapDecorationLayout({required this.spots});

  /// Decorations to draw, in no particular order (draw priority comes from
  /// the cell, not the list).
  final List<MapDecorationSpot> spots;

  /// Seed for the in-board fill and the outer decoration scatter.
  static const int fieldSeed = 41;

  /// How far beyond the board the outer scatter reaches, in cells.
  static const int fieldSpread = 16;

  /// Number of outer decorations.
  static const int fieldDecorationCount = 110;

  /// Number of extra decorations inside the board's open grass pockets.
  static const int boardFillCount = 8;

  /// Complete grass-map layout: authored board framing plus the seeded
  /// in-board and outer field scatter.
  static MapDecorationLayout grass(MapLayout layout) => MapDecorationLayout(
    spots: [
      ...v1.spots,
      ..._boardSpots(layout, fieldSeed),
      ..._fieldSpots(layout, fieldSeed),
    ],
  );

  /// Deterministic fill of the open grass pockets inside the board.
  ///
  /// Candidates are plain ground cells at least two cells away (Chebyshev)
  /// from every gameplay cell, and not adjacent to an authored [v1] spot
  /// so the framing scenery keeps its breathing room.
  static List<MapDecorationSpot> _boardSpots(MapLayout layout, int seed) {
    final rng = math.Random(seed + 7);
    final candidates = <GridPoint>[];
    for (var row = 0; row < layout.rows; row++) {
      for (var col = 0; col < layout.cols; col++) {
        final cell = GridPoint(col, row);
        if (!_isOpenGround(layout, cell)) continue;
        if (v1.spots.any((spot) => _adjacent(spot.cell, cell))) continue;
        candidates.add(cell);
      }
    }
    candidates.shuffle(rng);

    return [
      for (final cell in candidates.take(boardFillCount)) _spot(cell, rng),
    ];
  }

  /// Deterministic outer scatter across the grass around the board.
  ///
  /// Cells inside the board are skipped: those are covered by [v1] and the
  /// in-board fill, which respect the gameplay readability constraints.
  static List<MapDecorationSpot> _fieldSpots(MapLayout layout, int seed) {
    final rng = math.Random(seed);
    final candidates = <GridPoint>[];
    for (var row = -fieldSpread; row < layout.rows + fieldSpread; row++) {
      for (var col = -fieldSpread; col < layout.cols + fieldSpread; col++) {
        if (layout.inBounds(col, row)) continue;
        candidates.add(GridPoint(col, row));
      }
    }
    candidates.shuffle(rng);

    final spots = <MapDecorationSpot>[];
    final used = <GridPoint>[];
    for (final cell in candidates) {
      if (spots.length >= fieldDecorationCount) break;
      final tooClose = used.any((other) => _adjacent(other, cell));
      if (tooClose) continue;

      used.add(cell);
      spots.add(_spot(cell, rng));
    }
    return spots;
  }

  /// One seeded spot on [cell]: kind, in-cell nudge and size all vary.
  static MapDecorationSpot _spot(GridPoint cell, math.Random rng) {
    final kind = _fieldKind(rng.nextDouble());
    return MapDecorationSpot(
      kind: kind,
      cell: cell,
      offset: Offset(
        (rng.nextDouble() - 0.5) * 0.28,
        (rng.nextDouble() - 0.5) * 0.2,
      ),
      scale: _scaleFor(kind, rng.nextDouble()),
    );
  }

  /// Per-spot scale range: trees span saplings to big stands, rocks and
  /// crystals stay closer to their base size.
  static double _scaleFor(MapDecorationKind kind, double roll) {
    final (min, max) = switch (kind) {
      MapDecorationKind.tree => (0.75, 1.70),
      MapDecorationKind.treeCluster => (0.85, 1.60),
      MapDecorationKind.rocks => (0.90, 1.50),
      MapDecorationKind.rockSlab => (0.90, 1.40),
      MapDecorationKind.crystal => (0.90, 1.50),
      MapDecorationKind.crystalCluster => (0.90, 1.40),
    };
    return min + roll * (max - min);
  }

  static MapDecorationKind _fieldKind(double roll) {
    if (roll < 0.50) return MapDecorationKind.tree;
    if (roll < 0.64) return MapDecorationKind.treeCluster;
    if (roll < 0.78) return MapDecorationKind.rocks;
    if (roll < 0.88) return MapDecorationKind.rockSlab;
    if (roll < 0.96) return MapDecorationKind.crystal;
    return MapDecorationKind.crystalCluster;
  }

  /// Plain ground at least two cells away (Chebyshev) from every path,
  /// pad, spawn or base cell.
  static bool _isOpenGround(MapLayout layout, GridPoint cell) {
    if (!layout.inBounds(cell.col, cell.row)) return false;
    if (layout.cellTypeAt(cell.col, cell.row) != MapCellType.ground) {
      return false;
    }
    for (var dc = -1; dc <= 1; dc++) {
      for (var dr = -1; dr <= 1; dr++) {
        if (layout.cellTypeAt(cell.col + dc, cell.row + dr) !=
            MapCellType.ground) {
          return false;
        }
      }
    }
    return true;
  }

  /// Chebyshev adjacency between two cells.
  static bool _adjacent(GridPoint a, GridPoint b) =>
      (a.col - b.col).abs() <= 1 && (a.row - b.row).abs() <= 1;

  /// v1 authored layout: scenery along the four board edges, with a few
  /// crystal accents and a small southern pocket cluster.
  static const MapDecorationLayout v1 = MapDecorationLayout(
    spots: [
      // Back-right edge (row 0).
      MapDecorationSpot(
        kind: MapDecorationKind.tree,
        cell: GridPoint(1, 0),
        offset: Offset(0.10, -0.04),
        scale: 1.55,
      ),
      MapDecorationSpot(
        kind: MapDecorationKind.rocks,
        cell: GridPoint(3, 0),
        offset: Offset(-0.12, 0.02),
      ),
      MapDecorationSpot(
        kind: MapDecorationKind.treeCluster,
        cell: GridPoint(5, 0),
        offset: Offset(0.04, -0.02),
        scale: 1.30,
      ),
      MapDecorationSpot(
        kind: MapDecorationKind.crystal,
        cell: GridPoint(7, 0),
        offset: Offset(0.02, 0.02),
      ),
      MapDecorationSpot(
        kind: MapDecorationKind.tree,
        cell: GridPoint(9, 0),
        offset: Offset(-0.08, -0.02),
        scale: 0.78,
      ),
      MapDecorationSpot(
        kind: MapDecorationKind.rockSlab,
        cell: GridPoint(11, 0),
        offset: Offset(0.06, 0.02),
        scale: 0.92,
      ),
      MapDecorationSpot(
        kind: MapDecorationKind.tree,
        cell: GridPoint(13, 0),
        offset: Offset(0, -0.04),
        scale: 1.15,
      ),
      // Back-left edge (column 0).
      MapDecorationSpot(
        kind: MapDecorationKind.tree,
        cell: GridPoint(0, 2),
        offset: Offset(0.08, -0.02),
        scale: 0.82,
      ),
      MapDecorationSpot(
        kind: MapDecorationKind.rocks,
        cell: GridPoint(0, 3),
        offset: Offset(0.04, 0.02),
      ),
      MapDecorationSpot(
        kind: MapDecorationKind.treeCluster,
        cell: GridPoint(0, 5),
        offset: Offset(0.06, -0.02),
        scale: 1.28,
      ),
      MapDecorationSpot(
        kind: MapDecorationKind.crystal,
        cell: GridPoint(0, 7),
        offset: Offset(0.02, 0.02),
      ),
      MapDecorationSpot(
        kind: MapDecorationKind.tree,
        cell: GridPoint(0, 9),
        offset: Offset(0.06, -0.02),
        scale: 1.45,
      ),
      MapDecorationSpot(
        kind: MapDecorationKind.rocks,
        cell: GridPoint(0, 11),
        offset: Offset(0.04, 0.02),
        scale: 1.05,
      ),
      // Front-right edge (column 14).
      MapDecorationSpot(
        kind: MapDecorationKind.tree,
        cell: GridPoint(14, 1),
        offset: Offset(-0.06, -0.02),
        scale: 0.86,
      ),
      MapDecorationSpot(
        kind: MapDecorationKind.treeCluster,
        cell: GridPoint(14, 3),
        offset: Offset(-0.02, -0.02),
        scale: 1.20,
      ),
      MapDecorationSpot(
        kind: MapDecorationKind.crystalCluster,
        cell: GridPoint(14, 5),
        offset: Offset(0, 0),
      ),
      MapDecorationSpot(
        kind: MapDecorationKind.tree,
        cell: GridPoint(14, 7),
        offset: Offset(-0.04, -0.02),
        scale: 1.35,
      ),
      MapDecorationSpot(
        kind: MapDecorationKind.rockSlab,
        cell: GridPoint(14, 9),
        offset: Offset(0.02, 0.02),
      ),
      MapDecorationSpot(
        kind: MapDecorationKind.tree,
        cell: GridPoint(14, 11),
        offset: Offset(-0.04, -0.04),
        scale: 0.92,
      ),
      // Front-left edge (row 12).
      MapDecorationSpot(
        kind: MapDecorationKind.tree,
        cell: GridPoint(2, 12),
        offset: Offset(0, -0.02),
        scale: 1.40,
      ),
      MapDecorationSpot(
        kind: MapDecorationKind.rocks,
        cell: GridPoint(4, 12),
        offset: Offset(0.06, 0.02),
      ),
      MapDecorationSpot(
        kind: MapDecorationKind.treeCluster,
        cell: GridPoint(6, 12),
        offset: Offset(0, 0),
        scale: 0.88,
      ),
      MapDecorationSpot(
        kind: MapDecorationKind.crystal,
        cell: GridPoint(8, 12),
        offset: Offset(-0.06, 0.02),
        scale: 1.05,
      ),
      MapDecorationSpot(
        kind: MapDecorationKind.tree,
        cell: GridPoint(10, 12),
        offset: Offset(0.06, -0.02),
        scale: 0.80,
      ),
      MapDecorationSpot(
        kind: MapDecorationKind.rockSlab,
        cell: GridPoint(12, 12),
        offset: Offset(0, 0.02),
        scale: 0.90,
      ),
      MapDecorationSpot(
        kind: MapDecorationKind.tree,
        cell: GridPoint(14, 12),
        offset: Offset(-0.04, -0.04),
        scale: 1.25,
      ),
      // Southern pocket, in front of the west path tail.
      MapDecorationSpot(
        kind: MapDecorationKind.tree,
        cell: GridPoint(5, 11),
        offset: Offset(0.02, -0.02),
        scale: 1.25,
      ),
      MapDecorationSpot(
        kind: MapDecorationKind.rocks,
        cell: GridPoint(8, 11),
        offset: Offset(-0.06, 0.02),
        scale: 1.10,
      ),
      MapDecorationSpot(
        kind: MapDecorationKind.crystalCluster,
        cell: GridPoint(7, 10),
        offset: Offset(0, 0),
        scale: 1.10,
      ),
      // Single safe cell east of the loop.
      MapDecorationSpot(
        kind: MapDecorationKind.crystal,
        cell: GridPoint(8, 9),
        offset: Offset(0.04, 0.02),
        scale: 1.05,
      ),
    ],
  );
}
