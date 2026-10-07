import 'package:flame/components.dart';
import 'package:flutter/painting.dart';

import '../gen/assets.gen.dart';
import 'doodle_forge_game.dart';
import 'map_layout.dart';

/// Decor marker drawn on a path endpoint: spawn pad or base tower top.
enum MapDecorKind { spawn, base }

/// Accent ring kind: spawn (entry), base (exit) or a tower pad.
enum MapAccentKind { spawn, base, towerPad }

/// Static isometric grid rendered from a [MapLayout].
///
/// Purely visual: one snow tile per cell, tinted by [MapCellType], plus
/// accent rings (green entry, yellow exit, red tower pads) and decor
/// sprites on the spawn and base path endpoints. Painter's algorithm
/// stays `row + col`; accents and decor draw one priority above their
/// cell.
class BattlefieldMap extends PositionComponent
    with HasGameReference<DoodleForgeGame> {
  BattlefieldMap({required this.layout});

  /// The grid and enemy path this map renders.
  final MapLayout layout;

  static const double tileSize = 72;
  static const double isoHalfW = tileSize * 0.5;
  static const double isoHalfH = tileSize * 0.28;

  /// Dim modulate tint for ground tiles (the classic map look).
  static const Color groundTint = Color(0xFFB0B8C4);

  /// Warm sand tint so path cells read clearly against ground.
  static const Color pathTint = Color(0xFFD9B382);

  /// Warm red tint for tower pads — the sketch's red dots.
  static const Color towerPadTint = Color(0xFFD4574C);

  /// Green accent ring on the entry (spawn) cell.
  static const Color spawnAccentTint = Color(0xFF5CB85F);

  /// Yellow accent ring on the exit (base) cell.
  static const Color baseAccentTint = Color(0xFFE6C24A);

  /// Dark tint for permanently blocked cells (unused by v1).
  static const Color blockedTint = Color(0xFF39414F);

  final List<MapTileComponent> _tiles = [];
  final List<MapAccentComponent> _accents = [];
  final List<MapDecorComponent> _decorTiles = [];

  /// One base tile per grid cell, in row-major order.
  Iterable<MapTileComponent> get tiles => _tiles;

  /// Accent rings marking entry, exit and tower pads.
  Iterable<MapAccentComponent> get accents => _accents;

  /// Spawn/base decor tiles drawn above their cells.
  Iterable<MapDecorComponent> get decorTiles => _decorTiles;

  /// Iso screen position (map-local space) of a cell's center.
  Vector2 cellCenter(GridPoint cell) => Vector2(
    (cell.col - cell.row) * isoHalfW,
    (cell.col + cell.row) * isoHalfH,
  );

  /// World-space bounding size of the whole board, sprite boxes included.
  ///
  /// Used to contain-fit the camera: the box covers every tile sprite edge
  /// to edge, so fitting it never crops a tile.
  Vector2 boardExtent() => Vector2(
    (layout.cols + layout.rows - 2) * isoHalfW + tileSize,
    (layout.cols + layout.rows - 2) * isoHalfH + tileSize,
  );

  /// Modulate tint for a cell type.
  static Color tintFor(MapCellType type) {
    switch (type) {
      case MapCellType.ground:
        return groundTint;
      case MapCellType.path:
        return pathTint;
      case MapCellType.towerPad:
        return towerPadTint;
      case MapCellType.blocked:
        return blockedTint;
    }
  }

  @override
  Future<void> onLoad() async {
    // Load all sprites concurrently: while this component loads, Flame
    // stalls sibling mounting behind it, so the real-async wall time must
    // stay close to a single image decode.
    final sprites = await Future.wait([
      Sprite.load(Assets.sprites.snowTile.path, images: game.images),
      Sprite.load(Assets.sprites.spawnSquare.path, images: game.images),
      Sprite.load(Assets.sprites.towerSquareTopA.path, images: game.images),
      Sprite.load(Assets.sprites.selectionB.path, images: game.images),
    ]);
    final snow = sprites[0];
    final ring = sprites[3];

    final mapTiles = <MapTileComponent>[];
    for (var row = 0; row < layout.rows; row++) {
      for (var col = 0; col < layout.cols; col++) {
        final cell = GridPoint(col, row);
        final type = layout.cellTypeAt(col, row);
        mapTiles.add(
          MapTileComponent(
            cell: cell,
            type: type,
            tileTint: tintFor(type),
            sprite: snow,
            position: cellCenter(cell),
            priority: row + col,
          ),
        );
      }
    }
    _tiles.addAll(mapTiles);
    await addAll(mapTiles);

    // Accents first, then decor: both draw at cell priority + 1, so the
    // spawn/base decor stays on top of its accent ring.
    for (final pad in layout.towerPads) {
      await _addAccent(
        kind: MapAccentKind.towerPad,
        cell: pad,
        sprite: ring,
        ringTint: towerPadTint,
      );
    }
    await _addAccent(
      kind: MapAccentKind.spawn,
      cell: layout.spawn,
      sprite: ring,
      ringTint: spawnAccentTint,
    );
    await _addAccent(
      kind: MapAccentKind.base,
      cell: layout.base,
      sprite: ring,
      ringTint: baseAccentTint,
    );

    await _addDecor(
      kind: MapDecorKind.spawn,
      cell: layout.spawn,
      sprite: sprites[1],
    );
    await _addDecor(
      kind: MapDecorKind.base,
      cell: layout.base,
      sprite: sprites[2],
    );

    // Origin at viewport center; center the grid roughly under it.
    final centerCol = (layout.cols - 1) / 2;
    final centerRow = (layout.rows - 1) / 2;
    position = Vector2(
      -(centerCol - centerRow) * isoHalfW,
      -(centerCol + centerRow) * isoHalfH,
    );
  }

  Future<void> _addAccent({
    required MapAccentKind kind,
    required GridPoint cell,
    required Sprite sprite,
    required Color ringTint,
  }) async {
    final marker = MapAccentComponent(
      cell: cell,
      kind: kind,
      ringTint: ringTint,
      sprite: sprite,
      position: cellCenter(cell),
      priority: cell.row + cell.col + 1,
    );
    _accents.add(marker);
    await add(marker);
  }

  Future<void> _addDecor({
    required MapDecorKind kind,
    required GridPoint cell,
    required Sprite sprite,
  }) async {
    final tile = MapDecorComponent(
      cell: cell,
      kind: kind,
      sprite: sprite,
      position: cellCenter(cell),
      // One priority above its cell so the decor draws on top of it.
      priority: cell.row + cell.col + 1,
    );
    _decorTiles.add(tile);
    await add(tile);
  }
}

/// One snow tile of the battlefield grid, tinted by [MapCellType].
class MapTileComponent extends SpriteComponent {
  MapTileComponent({
    required this.cell,
    required this.type,
    required this.tileTint,
    required Sprite sprite,
    required Vector2 position,
    required int priority,
  }) : super(
         sprite: sprite,
         size: Vector2.all(BattlefieldMap.tileSize),
         anchor: Anchor.center,
         position: position,
         priority: priority,
         paint: Paint()
           ..filterQuality = FilterQuality.none
           ..colorFilter = ColorFilter.mode(tileTint, BlendMode.modulate),
       );

  /// Grid coordinates of this tile.
  final GridPoint cell;

  /// Cell classification this tile visually encodes.
  final MapCellType type;

  /// Modulate tint applied to the shared snow sprite.
  ///
  /// Named [tileTint] because [HasPaint] already declares a `tint` method.
  final Color tileTint;
}

/// Spawn pad or base tower-top sprite drawn above a path endpoint cell.
class MapDecorComponent extends SpriteComponent {
  MapDecorComponent({
    required this.cell,
    required this.kind,
    required Sprite sprite,
    required Vector2 position,
    required int priority,
  }) : super(
         sprite: sprite,
         size: Vector2.all(BattlefieldMap.tileSize),
         anchor: Anchor.center,
         position: position,
         priority: priority,
         paint: Paint()..filterQuality = FilterQuality.none,
       );

  /// Grid coordinates of the decorated cell.
  final GridPoint cell;

  /// Which path endpoint this decor marks.
  final MapDecorKind kind;
}

/// Accent ring marking the entry, the exit or a tower pad — the product
/// sketch's green, yellow and red spots.
class MapAccentComponent extends SpriteComponent {
  MapAccentComponent({
    required this.cell,
    required this.kind,
    required this.ringTint,
    required Sprite sprite,
    required Vector2 position,
    required int priority,
  }) : super(
         sprite: sprite,
         size: Vector2.all(BattlefieldMap.tileSize),
         anchor: Anchor.center,
         position: position,
         priority: priority,
         // srcATop keeps the ring silhouette but flattens it to the marker
         // color (modulate would keep the sprite's gold shading).
         paint: Paint()
           ..filterQuality = FilterQuality.none
           ..colorFilter = ColorFilter.mode(ringTint, BlendMode.srcATop),
       );

  /// Grid coordinates of the marked cell.
  final GridPoint cell;

  /// Which marker this accent is.
  final MapAccentKind kind;

  /// Flat marker color applied over the shared ring sprite.
  ///
  /// Named [ringTint] because [HasPaint] already declares a `tint` method.
  final Color ringTint;
}
