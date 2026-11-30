import 'dart:math' as math;

import 'package:flame/components.dart';
import 'package:flame/effects.dart';
import 'package:flame/game.dart';
import 'package:flame_bloc/flame_bloc.dart';
import 'package:flutter/animation.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';

import 'battlefield_map.dart';
import 'doodle_sprite_map.dart';
import 'enemy_archetype.dart';
import 'enemy_wave.dart';
import 'game_session.dart';
import 'landing_dust.dart';
import 'map_geometry.dart';
import 'map_layout.dart';
import 'map_terrain.dart';
import 'tower_combat.dart';

class DoodleForgeGame extends FlameGame {
  DoodleForgeGame({
    required this.sessionCubit,
    this.decorationLoader,
    this.withAmbientMotes = true,
    this.waveSize = defaultWaveSize,
    this.spawnInterval = defaultSpawnInterval,
    this.firstWaveDelay = defaultFirstWaveDelay,
    this.waveInterval = defaultWaveInterval,
    this.enemySpeed,
    this.waveComposition = defaultWaveComposition,
    this.towerRangeCells = defaultTowerRangeCells,
    this.towerFireInterval = defaultFireInterval,
    this.towerShotDamage = defaultShotDamage,
  });

  final GameSessionCubit sessionCubit;

  /// Optional decoration sprite loader, forwarded to the map (tests only).
  final DecorationSpriteLoader? decorationLoader;

  /// Whether the map mounts its ambient mote layer.
  final bool withAmbientMotes;

  /// Enemies released per wave.
  final int waveSize;

  /// Seconds between two enemies of the same wave.
  final double spawnInterval;

  /// Delay after mounting before the first wave starts.
  final double firstWaveDelay;

  /// Quiet time between a cleared wave and the next one.
  final double waveInterval;

  /// Optional override of every archetype's walking speed.
  ///
  /// Null in the real game: the archetype table owns the speed. Tests set it
  /// to run the walk clock fast without changing gameplay data.
  final double? enemySpeed;

  /// Archetype ids spawned per wave, in order.
  final List<String> waveComposition;

  /// Grid-cell distance every placed attack tower reaches.
  final double towerRangeCells;

  /// Seconds an attack tower waits between two shots.
  final double towerFireInterval;

  /// Damage each landed tower shot applies.
  final int towerShotDamage;

  /// The map board. Held as a field so the camera can fit to it before the
  /// component tree is mounted.
  late final BattlefieldMap _battlefield = BattlefieldMap(
    layout: MapLayout.v1,
    decorationLoader: decorationLoader,
    withAmbientMotes: withAmbientMotes,
  );

  /// Board that owns the iso-sorted tree: map scenery, towers and enemies
  /// are all its children so depth decides what covers what.
  BattlefieldMap get battlefield => _battlefield;

  /// Walks every released wave along the map routes.
  late final EnemyWaveLayer _enemyWave = EnemyWaveLayer(
    layout: sessionCubit.layout,
    waveSize: waveSize,
    spawnInterval: spawnInterval,
    firstWaveDelay: firstWaveDelay,
    waveInterval: waveInterval,
    composition: waveComposition,
    speed: enemySpeed,
  );

  /// Shoots at enemies in range from every placed attack tower.
  late final TowerCombatLayer _towerCombat = TowerCombatLayer(
    rangeCells: towerRangeCells,
    fireInterval: towerFireInterval,
    shotDamage: towerShotDamage,
  );

  /// Layer that owns enemy spawning and resolution.
  EnemyWaveLayer get enemyWave => _enemyWave;

  /// Layer that fires from placed attack towers.
  TowerCombatLayer get towerCombat => _towerCombat;

  @override
  Color backgroundColor() => MapTerrain.grassBase;

  @override
  void onGameResize(Vector2 size) {
    super.onGameResize(size);
    _fitCameraToBoard(size);
  }

  /// Contain-fits the board into the game area, centered.
  ///
  /// Only the camera zoom changes: world coordinates stay untouched, so the
  /// map and the [DoodleTowerLayer] drop VFX scale together.
  void _fitCameraToBoard(Vector2 canvas) {
    final extent = _battlefield.boardExtent();
    if (canvas.x <= 0 || canvas.y <= 0) return;
    if (extent.x <= 0 || extent.y <= 0) return;
    final zoom = math.min(canvas.x / extent.x, canvas.y / extent.y);
    if (!zoom.isFinite || zoom <= 0) return;
    camera.viewfinder.zoom = zoom;
  }

  @override
  Future<void> onLoad() async {
    // flutter_gen paths are full asset paths (e.g. assets/sprites/...).
    images.prefix = '';

    await world.add(
      FlameBlocProvider<GameSessionCubit, GameSessionState>.value(
        value: sessionCubit,
        children: [_battlefield, DoodleTowerLayer(), _enemyWave, _towerCombat],
      ),
    );
  }
}

/// Drops every tower committed to [GameSessionState.placements] onto the
/// board.
///
/// The sprites themselves are children of [BattlefieldMap], not of this
/// layer, so they share the map's isometric draw order with scenery and
/// walking enemies. Placements are persistent: a new stroke or a different
/// pad never removes one. Confirming a doodle on an occupied pad replaces
/// only that pad's tower.
class DoodleTowerLayer extends PositionComponent
    with
        HasGameReference<DoodleForgeGame>,
        FlameBlocListenable<GameSessionCubit, GameSessionState> {
  static const double spriteSize = 96;

  /// Rest pose: slight lift so the unit sits on the center tile.
  static Vector2 get restOffset => Vector2(0, -18);

  static const double dropHeight = 160;
  static const double dropDuration = 0.38;

  /// Caps a single tick so a hitch (cached reload + picker rebuild) cannot
  /// swallow the whole fall. 30 fps still looks like one frame, not a teleport.
  static const double maxStep = 1 / 30;

  /// Puff origin near the sprite's feet, not its center.
  static Vector2 get dustOffset => Vector2(0, 16);

  /// Label currently rendered per cell, including ones still loading.
  final Map<GridPoint, String> _shown = {};

  /// Guards in-flight sprite loads against a later replacement of the cell.
  final Map<GridPoint, int> _gens = {};

  final Map<GridPoint, SpriteComponent> _towers = {};

  @visibleForTesting
  SpriteComponent? spriteAt(GridPoint cell) => _towers[cell];

  @visibleForTesting
  Iterable<SpriteComponent> get placedSprites => _towers.values;

  @visibleForTesting
  Iterable<ParticleSystemComponent> get dustPuffs =>
      game.battlefield.children.whereType<ParticleSystemComponent>();

  @override
  bool listenWhen(GameSessionState previousState, GameSessionState newState) =>
      previousState.placements != newState.placements;

  @override
  void onInitialState(GameSessionState state) => _applyPlacements(state);

  @override
  void onNewState(GameSessionState state) => _applyPlacements(state);

  void _applyPlacements(GameSessionState state) {
    final placements = state.placements;

    for (final cell in _shown.keys.toList()) {
      if (!placements.containsKey(cell)) _removeTower(cell);
    }

    for (final MapEntry(key: cell, value: label) in placements.entries) {
      if (_shown[cell] == label) continue;
      _removeTower(cell);
      _dropTower(cell, label);
    }
  }

  /// Map-local position of a cell center: tower sprites live inside the
  /// battlefield subtree so iso depth sorts them with the rest of the board.
  Vector2 _boardCellCenter(GridPoint cell) => game.battlefield.cellCenter(cell);

  void _dropTower(GridPoint cell, String label) {
    final entry = spriteEntryForLabel(label);
    if (entry == null) return;

    _shown[cell] = label;
    final gen = (_gens[cell] ?? 0) + 1;
    _gens[cell] = gen;

    _dropWhenLoaded(cell, entry, gen);
  }

  Future<void> _dropWhenLoaded(
    GridPoint cell,
    DoodleSpriteEntry entry,
    int gen,
  ) async {
    final sprite = await Sprite.load(entry.asset.path, images: game.images);
    if (!isMounted || _gens[cell] != gen) return;

    final restPosition = _boardCellCenter(cell) + restOffset;
    final component = _DropInSprite(
      sprite: sprite,
      restPosition: restPosition,
      // Sorted by its pad cell, one slot above the cell's flat ring
      // markers. The sprite's tall art never inflates its depth.
      priority: (cell.row + cell.col) * MapGeometry.depthPriorityStep + 1,
      onLanded: () => _onLanded(cell, gen),
    );
    _towers[cell] = component;
    await game.battlefield.add(component);
    if (!isMounted || _gens[cell] != gen) {
      component.removeFromParent();
      if (identical(_towers[cell], component)) {
        _towers.remove(cell);
      }
    }
  }

  void _onLanded(GridPoint cell, int gen) {
    if (_gens[cell] != gen || !isMounted) return;
    final sprite = _towers[cell];
    if (sprite == null) return;

    sprite.add(
      ScaleEffect.by(
        Vector2(1.12, 0.88),
        EffectController(duration: 0.08, reverseDuration: 0.12),
      ),
    );
    final dust = landingDust(position: _boardCellCenter(cell) + dustOffset);
    // Same iso depth as the tower it belongs to.
    dust.priority = cell.row + cell.col + 2;
    game.battlefield.add(dust);
  }

  void _removeTower(GridPoint cell) {
    _gens[cell] = (_gens[cell] ?? 0) + 1;
    _shown.remove(cell);
    _towers.remove(cell)?.removeFromParent();
  }
}

/// Falls from [DoodleTowerLayer.dropHeight] onto its rest position.
///
/// [MoveEffect] uses the raw frame `dt`. After the first pick, `Sprite.load`
/// is cached and the picker rebuilds in the same frame, so that `dt` can be
/// hundreds of milliseconds and the fall teleports. This clamps each tick.
class _DropInSprite extends SpriteComponent {
  _DropInSprite({
    required Sprite sprite,
    required Vector2 restPosition,
    required int priority,
    required this.onLanded,
  }) : _restPosition = restPosition.clone(),
       super(
         sprite: sprite,
         size: Vector2.all(DoodleTowerLayer.spriteSize),
         anchor: Anchor.center,
         position: Vector2(
           restPosition.x,
           restPosition.y - DoodleTowerLayer.dropHeight,
         ),
         paint: Paint()..filterQuality = FilterQuality.none,
         priority: priority,
       );

  final Vector2 _restPosition;
  final VoidCallback onLanded;
  double _elapsed = 0;
  bool _landed = false;

  @override
  void update(double dt) {
    super.update(dt);
    if (_landed) return;

    _elapsed += math.min(dt, DoodleTowerLayer.maxStep);
    final t = (_elapsed / DoodleTowerLayer.dropDuration).clamp(0.0, 1.0);
    final startY = _restPosition.y - DoodleTowerLayer.dropHeight;
    y = startY + (_restPosition.y - startY) * Curves.easeIn.transform(t);

    if (t >= 1) {
      _landed = true;
      position = _restPosition;
      onLanded();
    }
  }
}
