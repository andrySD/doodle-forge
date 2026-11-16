import 'dart:math' as math;

import 'package:flame/components.dart';
import 'package:flame/effects.dart';
import 'package:flame/events.dart';
import 'package:flame_bloc/flame_bloc.dart';
import 'package:flutter/animation.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';

import '../gen/assets.gen.dart';
import 'ambient_motes.dart';
import 'doodle_forge_game.dart';
import 'game_session.dart';
import 'map_decoration.dart';
import 'map_geometry.dart';
import 'map_layout.dart';
import 'map_terrain.dart';

/// Loads one decoration sprite by asset path.
///
/// Injectable so tests can prove the map still loads when decoration
/// assets are missing.
typedef DecorationSpriteLoader = Future<Sprite> Function(String assetPath);

/// Draw priority of the continuous terrain, behind every map child.
const int terrainPriority = -1000;

/// Draw priority of the ambient mote layer among the map's children.
///
/// Above every decoration and board entity: it is airborne dust.
/// Above every board child, including far-off scenery.
const int ambientMotePriority = 1000;

/// Vertical offset from the cell center to a decoration's feet, in world
/// units: a partial tile down, so sprites stand on the ground instead of
/// floating at the cell center.
const double decorationFootOffset = MapGeometry.tileSize * 0.24;

/// Decor marker drawn on a path endpoint: spawn pad or base tower top.
enum MapDecorKind { spawn, base }

/// Accent ring kind: spawn (entry), base (exit) or a tower pad.
enum MapAccentKind { spawn, base, towerPad }

/// Isometric battlefield rendered from a [MapLayout].
///
/// Purely visual and grid-free: a continuous grass field with a dirt path
/// ribbon, accent rings (green entry, yellow exit, red tower pads), decor
/// sprites on the spawn and base endpoints, deterministic environmental
/// decoration across the field, and subtle ambient motes.
///
/// Also the touch surface for placing towers: a tap on a buildable pad asks
/// the session cubit to select that cell. Gameplay truth stays in
/// `GameSessionCubit`: nothing here decides placement on its own.
class BattlefieldMap extends PositionComponent
    with
        HasGameReference<DoodleForgeGame>,
        FlameBlocListenable<GameSessionCubit, GameSessionState>,
        TapCallbacks {
  BattlefieldMap({
    required this.layout,
    MapDecorationLayout? decorationLayout,
    this.decorationLoader,
    this.withAmbientMotes = true,
  }) : decorationLayout = decorationLayout ?? MapDecorationLayout.grass(layout);

  /// The grid and enemy path this map renders.
  final MapLayout layout;

  /// Deterministic decoration spots drawn across the grass.
  final MapDecorationLayout decorationLayout;

  /// Optional sprite loader override (tests only); defaults to
  /// [Sprite.load] through the game image cache.
  final DecorationSpriteLoader? decorationLoader;

  /// Whether the ambient mote layer mounts with the map.
  final bool withAmbientMotes;

  /// Width of one isometric tile in world units.
  static const double tileSize = MapGeometry.tileSize;
  static const double isoHalfW = MapGeometry.isoHalfW;
  static const double isoHalfH = MapGeometry.isoHalfH;

  /// Half side of the grass field, in world units: much larger than the
  /// board, so the game panel is filled edge to edge.
  static const double terrainHalfExtent = 3000;

  /// Green accent ring on the entry (spawn) cell.
  static const Color spawnAccentTint = Color(0xFF5CB85F);

  /// Yellow accent ring on the exit (base) cell.
  static const Color baseAccentTint = Color(0xFFE6C24A);

  /// Warm red tint for tower pads — the sketch's red dots.
  static const Color towerPadTint = Color(0xFFD4574C);

  final List<MapAccentComponent> _accents = [];
  final List<MapDecorComponent> _decorTiles = [];
  final List<MapDecorationComponent> _decorations = [];
  MapTerrain? _terrain;
  AmbientMotes? _ambientMotes;
  Sprite? _selectionRing;
  GridPoint? _selectionCell;
  MapSelectionComponent? _selection;
  bool _ready = false;

  /// Accent rings marking entry, exit and tower pads.
  Iterable<MapAccentComponent> get accents => _accents;

  /// Spawn/base decor tiles drawn above their cells.
  Iterable<MapDecorComponent> get decorTiles => _decorTiles;

  /// Environmental decoration drawn across the field.
  Iterable<MapDecorationComponent> get decorations => _decorations;

  /// Continuous grass field and dirt path.
  MapTerrain? get terrain => _terrain;

  /// Ambient floating motes, or null when disabled or not loaded yet.
  AmbientMotes? get ambientMotes => _ambientMotes;

  /// Gold ring on the pad the player selected, or null when none is selected.
  ///
  /// Drawn just above the pad accent and below any entity on the cell.
  MapSelectionComponent? get selection => _selection;

  /// Whether every layer is mounted.
  bool get isReady => _ready;

  /// Iso screen position (map-local space) of a cell's center.
  Vector2 cellCenter(GridPoint cell) => MapGeometry.cellCenter(cell);

  /// World-space position of a cell's center.
  ///
  /// The map is offset so the board sits under the viewport origin; anything
  /// outside this component's subtree (the tower slot) must use this.
  Vector2 worldCellCenter(GridPoint cell) =>
      Vector2(position.x + cellCenter(cell).x, position.y + cellCenter(cell).y);

  /// World-space bounding size of the whole board.
  Vector2 boardExtent() => MapGeometry.boardExtent(layout);

  /// Map-local rectangle the board covers.
  Rect boardRect() => MapGeometry.boardRect(layout);

  /// Map-local center of the board.
  Vector2 boardCenterLocal() => MapGeometry.boardCenter(layout);

  /// Resolves a tap in map-local coordinates to a buildable pad and asks the
  /// session to select it.
  ///
  /// Exposed so tests can exercise the hit test without synthesizing Flame
  /// pointer events; [onTapDown] delegates here.
  @visibleForTesting
  void selectCellAt(Vector2 mapLocal) {
    final cell = MapGeometry.cellAt(mapLocal, layout);
    if (cell == null) return;
    game.sessionCubit.selectCell(cell);
  }

  @override
  bool containsLocalPoint(Vector2 point) =>
      boardRect().inflate(tileSize * 0.5).contains(Offset(point.x, point.y));

  @override
  void onTapDown(TapDownEvent event) => selectCellAt(event.localPosition);

  /// Map-local rectangle covered by the grass field.
  Rect terrainRect() {
    final center = boardCenterLocal();
    return Rect.fromCenter(
      center: Offset(center.x, center.y),
      width: terrainHalfExtent * 2,
      height: terrainHalfExtent * 2,
    );
  }

  /// Map-local foot position of a decoration: its cell center nudged by
  /// the spot offset and by [decorationFootOffset].
  Vector2 decorationAnchor(MapDecorationSpot spot) {
    final base = cellCenter(spot.cell);
    return Vector2(
      base.x + spot.offset.dx * tileSize,
      base.y + spot.offset.dy * tileSize + decorationFootOffset,
    );
  }

  @override
  Future<void> onLoad() async {
    // Load all sprites concurrently: while this component loads, Flame
    // stalls sibling mounting behind it, so the real-async wall time must
    // stay close to a single image decode. Decoration sprites join the
    // same batch and fail independently (see _loadDecorationSprites).
    final baseSprites = Future.wait([
      Sprite.load(Assets.sprites.spawnSquare.path, images: game.images),
      Sprite.load(Assets.sprites.towerSquareTopA.path, images: game.images),
      Sprite.load(Assets.sprites.selectionB.path, images: game.images),
      Sprite.load(Assets.sprites.selectionA.path, images: game.images),
    ]);
    final decorationSprites = _loadDecorationSprites();
    final sprites = await baseSprites;
    final ring = sprites[2];
    _selectionRing = sprites[3];

    // Continuous grass field + dirt path first: everything else draws on
    // top, and no per-cell tile is ever rendered.
    final terrain = MapTerrain(layout: layout, fieldRect: terrainRect())
      ..priority = terrainPriority;
    _terrain = terrain;
    await add(terrain);

    // Accents first (flat decals), then decor: the spawn/base decor stands
    // on its cell and draws above the accent ring.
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
      sprite: sprites[0],
    );
    await _addDecor(
      kind: MapDecorKind.base,
      cell: layout.base,
      sprite: sprites[1],
    );

    // Environmental decoration: only kinds whose sprite actually loaded.
    // A missing asset drops that scenery, never the map.
    final decorative = await decorationSprites;
    for (final spot in decorationLayout.spots) {
      final sprite = decorative[spot.kind];
      if (sprite == null) continue;
      await _addDecoration(spot: spot, sprite: sprite);
    }

    if (withAmbientMotes) {
      // The camera contain-fits the board, so the visible grass reaches a
      // few tiles beyond it: spread the motes across that whole band.
      final motes = AmbientMotes(area: boardRect().inflate(tileSize * 4))
        ..priority = ambientMotePriority;
      _ambientMotes = motes;
      await add(motes);
    }

    // Center the board under the viewport origin.
    final center = MapGeometry.boardCenter(layout);
    position = Vector2(-center.x, -center.y);
    _syncPadAttention();
    _syncSelectionMarker();
    _ready = true;
  }

  @override
  bool listenWhen(GameSessionState previousState, GameSessionState newState) =>
      previousState.selectedCell != newState.selectedCell;

  @override
  void onInitialState(GameSessionState state) =>
      _applySelection(state.selectedCell);

  @override
  void onNewState(GameSessionState state) =>
      _applySelection(state.selectedCell);

  void _applySelection(GridPoint? cell) {
    if (_selectionCell == cell) return;
    _selectionCell = cell;
    _syncPadAttention();
    _syncSelectionMarker();
  }

  /// While no destination is picked, the three tower pads breathe so the
  /// player sees where a defense can go. Once one is picked they calm down
  /// and the gold selection ring takes over.
  void _syncPadAttention() {
    final idle = _selectionCell == null;
    for (final pad in _accents) {
      if (pad.kind != MapAccentKind.towerPad) continue;
      pad.attention = idle;
    }
  }

  /// Keeps the gold ring on [_selectionCell], adding or moving it as needed.
  void _syncSelectionMarker() {
    final marker = _selection;
    if (marker != null && marker.cell != _selectionCell) {
      marker.removeFromParent();
      _selection = null;
    }

    final sprite = _selectionRing;
    final cell = _selectionCell;
    if (cell == null || sprite == null || _selection != null) return;

    final selectionRing = MapSelectionComponent(
      cell: cell,
      sprite: sprite,
      position: cellCenter(cell),
      // Above the pad accent, still below any entity on the cell.
      priority: (cell.row + cell.col) * MapGeometry.depthPriorityStep,
    );
    _selection = selectionRing;
    add(selectionRing);
    // Breathing pulse: the player must spot exactly where the defense will
    // land, even on a small phone map.
    selectionRing.add(
      ScaleEffect.to(
        Vector2.all(1.18),
        EffectController(
          duration: 0.75,
          alternate: true,
          infinite: true,
          curve: Curves.easeInOut,
        ),
      ),
    );
  }

  /// Loads one sprite per decoration kind, concurrently and fail-safe.
  ///
  /// Decoration is optional scenery: any load failure (missing asset,
  /// decode error) is swallowed for that kind so the map still loads.
  Future<Map<MapDecorationKind, Sprite>> _loadDecorationSprites() async {
    final kinds = {for (final spot in decorationLayout.spots) spot.kind};
    final entries = await Future.wait(
      kinds.map((kind) async {
        try {
          final sprite =
              await (decorationLoader?.call(kind.assetPath) ??
                  Sprite.load(kind.assetPath, images: game.images));
          return MapEntry(kind, sprite);
        } catch (_) {
          return null;
        }
      }),
    );
    return {
      for (final entry in entries)
        if (entry != null) entry.key: entry.value,
    };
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
      // Flat decal: one slot below anything standing on its cell.
      priority: (cell.row + cell.col) * MapGeometry.depthPriorityStep - 1,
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
      // One priority above its cell so the decor draws on top of the path.
      priority: (cell.row + cell.col) * MapGeometry.depthPriorityStep + 1,
    );
    _decorTiles.add(tile);
    await add(tile);
  }

  Future<void> _addDecoration({
    required MapDecorationSpot spot,
    required Sprite sprite,
  }) async {
    final decoration = MapDecorationComponent(
      spot: spot,
      sprite: sprite,
      position: decorationAnchor(spot),
      // Sorted by its ground anchor, like every other standing entity.
      priority:
          (spot.cell.row + spot.cell.col) * MapGeometry.depthPriorityStep + 1,
    );
    _decorations.add(decoration);
    await add(decoration);
  }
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

  /// Whether this marker breathes to invite the player's attention.
  ///
  /// Only the tower pads turn it on while no destination is selected.
  bool attention = false;

  /// Peak extra scale of the breathing pulse.
  static const double _attentionAmplitude = 0.14;

  /// Seconds per full breath.
  static const double _attentionPeriod = 1.8;

  double _attentionTime = 0;

  @override
  void update(double dt) {
    super.update(dt);
    if (!attention) {
      if (scale.x != 1 || scale.y != 1) {
        scale = Vector2.all(1);
      }
      return;
    }
    _attentionTime += dt;
    final phase =
        0.5 - 0.5 * math.cos(_attentionTime / _attentionPeriod * 2 * math.pi);
    scale = Vector2.all(1 + _attentionAmplitude * phase);
  }
}

/// Gold ring marking the pad the player picked as the next tower spot.
class MapSelectionComponent extends SpriteComponent {
  MapSelectionComponent({
    required this.cell,
    required Sprite sprite,
    required Vector2 position,
    required int priority,
  }) : super(
         sprite: sprite,
         // A little larger than the tile so the highlight reads as a marker
         // instead of blending into the pad accent underneath.
         size: Vector2.all(BattlefieldMap.tileSize * 1.15),
         anchor: Anchor.center,
         position: position,
         priority: priority,
         paint: Paint()..filterQuality = FilterQuality.none,
       );

  /// Grid coordinates of the selected cell.
  final GridPoint cell;
}

/// Environmental decoration standing on the grass.
///
/// Anchored at its feet (a partial tile below the cell center) so trees,
/// rocks and crystals sit on the ground instead of floating.
class MapDecorationComponent extends SpriteComponent {
  MapDecorationComponent({
    required this.spot,
    required Sprite sprite,
    required Vector2 position,
    required int priority,
  }) : super(
         sprite: sprite,
         size: Vector2.all(
           BattlefieldMap.tileSize * spot.kind.boxScale * spot.scale,
         ),
         anchor: Anchor.bottomCenter,
         position: position,
         priority: priority,
         paint: Paint()..filterQuality = FilterQuality.none,
       );

  /// Authored decoration this sprite renders.
  final MapDecorationSpot spot;
}
