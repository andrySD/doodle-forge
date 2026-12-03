import 'package:flame/components.dart';
import 'package:flame_bloc/flame_bloc.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';

import 'doodle_forge_game.dart';
import 'doodle_sprite_map.dart';
import 'enemy_wave.dart';
import 'game_audio.dart';
import 'game_session.dart';
import 'map_geometry.dart';
import 'map_layout.dart';

/// Reach of an attack tower, measured in grid cells.
///
/// Deliberately a cell distance and not world units: the isometric
/// projection compresses rows, so a world-unit radius silently covers a
/// huge stretch of the route. 2.2 tiles keeps each pad on its own bend —
/// about 7 path cells, never the spawn from across the board.
const double defaultTowerRangeCells = 2.2;

/// Seconds an attack tower waits between two shots.
const double defaultFireInterval = 1.0;

/// World units per second a tower projectile flies.
const double defaultProjectileSpeed = 320;

/// Damage every attack tower deals per shot.
///
/// A single default value for all towers in this slice; it must stay below
/// the baseline enemy health so one shot cannot remove an enemy.
const int defaultShotDamage = 2;

/// Minimum spacing between two impact sounds.
///
/// Several towers can land shots on the same frame; without a gate the mix
/// stacks identical transients and clips.
const double defaultHitSoundInterval = 0.06;

/// Roles that shoot at enemies walking the path.
bool roleAttacks(DoodleRole role) =>
    role == DoodleRole.attack || role == DoodleRole.defender;

/// The closest live enemy within [range] of [from], or null.
///
/// Engine-agnostic on purpose: target selection is unit-tested without a
/// Flame game. [from] and [positionOf] must share a coordinate space; the
/// tower layer measures both in grid cells.
WalkingEnemy? nearestEnemyInRange(
  Vector2 from,
  Iterable<WalkingEnemy> enemies,
  double range, {
  Vector2 Function(WalkingEnemy enemy)? positionOf,
}) {
  final position = positionOf ?? (enemy) => enemy.position;
  WalkingEnemy? best;
  var bestDistance = double.infinity;
  for (final enemy in enemies) {
    if (enemy.isDone) continue;
    final distance = from.distanceTo(position(enemy));
    if (distance > range || distance >= bestDistance) continue;
    best = enemy;
    bestDistance = distance;
  }
  return best;
}

/// Fires projectiles from every placed tower with an attack role.
///
/// Gameplay truth stays in [GameSessionCubit]: this layer only reads
/// [GameSessionState.placements], picks the nearest enemy in range and asks
/// the enemy wave to defeat the target on impact.
class TowerCombatLayer extends PositionComponent
    with
        HasGameReference<DoodleForgeGame>,
        FlameBlocListenable<GameSessionCubit, GameSessionState> {
  TowerCombatLayer({
    this.rangeCells = defaultTowerRangeCells,
    this.fireInterval = defaultFireInterval,
    this.projectileSpeed = defaultProjectileSpeed,
    this.shotDamage = defaultShotDamage,
    this.hitSoundInterval = defaultHitSoundInterval,
  });

  /// Grid-cell distance every attack tower reaches.
  final double rangeCells;

  /// Seconds between two shots of the same tower.
  final double fireInterval;

  /// Flight speed of a projectile, in world units per second.
  final double projectileSpeed;

  /// Damage each landed shot applies to its target.
  final int shotDamage;

  /// Minimum seconds between two impact sounds across the whole field.
  final double hitSoundInterval;

  /// Placed towers that can shoot, keyed by pad cell.
  final Map<GridPoint, DoodleRole> _towers = {};

  /// Seconds until each tower may fire again.
  final Map<GridPoint, double> _cooldowns = {};

  final Set<TowerProjectile> _inFlight = {};

  int _run = 0;

  /// Layer clock, used only to space impact sounds.
  double _clock = 0;

  late final SoundThrottle _hits = SoundThrottle(minInterval: hitSoundInterval);

  /// Pads with a tower that can shoot.
  @visibleForTesting
  Iterable<GridPoint> get towerCells => _towers.keys;

  /// Projectiles still flying towards an enemy.
  @visibleForTesting
  Iterable<TowerProjectile> get projectiles => _inFlight;

  @override
  bool listenWhen(GameSessionState previousState, GameSessionState newState) =>
      previousState.placements != newState.placements ||
      previousState.run != newState.run;

  @override
  void onInitialState(GameSessionState state) => _applyPlacements(state);

  @override
  void onNewState(GameSessionState state) => _applyPlacements(state);

  void _applyPlacements(GameSessionState state) {
    final towers = <GridPoint, DoodleRole>{};
    for (final entry in state.placements.entries) {
      final role = spriteEntryForLabel(entry.value)?.role;
      if (role == null || !roleAttacks(role)) continue;
      towers[entry.key] = role;
    }

    for (final cell in _towers.keys.toList()) {
      if (towers.containsKey(cell)) continue;
      _towers.remove(cell);
      _cooldowns.remove(cell);
    }
    for (final entry in towers.entries) {
      _towers[entry.key] = entry.value;
      _cooldowns.putIfAbsent(entry.key, () => 0);
    }

    if (state.run != _run) {
      _run = state.run;
      _clearProjectiles();
      _resetCooldowns();
    }
  }

  @override
  void update(double dt) {
    super.update(dt);
    _clock += dt;
    final state = game.sessionCubit.state;
    if (state.isOver) {
      _clearProjectiles();
      return;
    }
    if (!game.battlefield.isReady) return;

    _inFlight.removeWhere((projectile) => projectile.isSpent);

    final enemies = game.enemyWave.enemies;
    if (enemies.isEmpty) {
      _resetCooldowns();
      return;
    }

    for (final cell in _towers.keys.toList()) {
      final cooldown = (_cooldowns[cell] ?? 0) - dt;
      if (cooldown > 0) {
        _cooldowns[cell] = cooldown;
        continue;
      }

      final from = Vector2(cell.col.toDouble(), cell.row.toDouble());
      final target = nearestEnemyInRange(
        from,
        enemies,
        rangeCells,
        positionOf: (enemy) => MapGeometry.cellPosition(enemy.position),
      );
      if (target == null) {
        _cooldowns[cell] = 0;
        continue;
      }

      _cooldowns[cell] = fireInterval;
      _fire(game.battlefield.cellCenter(cell), target);
    }
  }

  void _fire(Vector2 from, WalkingEnemy target) {
    final projectile = TowerProjectile(
      from: from,
      target: target,
      speed: projectileSpeed,
      // Damage is the only kill entry point: the shot removes health, and
      // the enemy reports its own death to the wave layer.
      onHit: () => _onProjectileHit(target),
    );
    _inFlight.add(projectile);
    game.battlefield.add(projectile);
  }

  /// A shot reached its target: apply the damage, then voice the impact.
  ///
  /// The gate is global so a volley landing on one frame reads as one hit.
  void _onProjectileHit(WalkingEnemy target) {
    target.takeDamage(shotDamage);
    if (_hits.ready(_clock)) game.audio.playEnemyHit();
  }

  void _resetCooldowns() {
    for (final cell in _cooldowns.keys) {
      _cooldowns[cell] = 0;
    }
  }

  void _clearProjectiles() {
    if (_inFlight.isEmpty) return;
    for (final projectile in _inFlight.toList()) {
      projectile.removeFromParent();
    }
    _inFlight.clear();
  }
}

/// Ink cannonball homing on one walking enemy.
///
/// It lives inside the battlefield subtree so it draws with the board; it
/// only removes itself when it hits, when the target is gone, or when the
/// match ends.
///
/// The shot is deliberately oversized and leaves an ink trail: in world
/// units one tile is only 72, so a physically small ball reads as nothing
/// on a phone screen.
class TowerProjectile extends PositionComponent {
  TowerProjectile({
    required Vector2 from,
    required this.target,
    required this.speed,
    required this.onHit,
  }) : super(
         position: from.clone(),
         size: Vector2.all(radius * 2),
         anchor: Anchor.center,
         // Airborne shot: above the board, below the ambient motes.
         priority: projectilePriority,
       );

  /// Draw priority of every shot, above scenery and board entities.
  static const int projectilePriority = 900;

  /// Radius of the ball, in world units.
  static const double radius = 6.5;

  /// Length of the ink trail left behind the ball, in world units.
  static const double trailLength = 18;

  final WalkingEnemy target;

  /// World units per second.
  final double speed;

  /// Called once when the shot lands.
  final VoidCallback onHit;

  bool _spent = false;

  /// Flight direction, kept for the trail.
  Vector2 _direction = Vector2(1, 0);

  /// Whether the shot already landed or fizzled and left the tree.
  bool get isSpent => _spent;

  @override
  void update(double dt) {
    super.update(dt);
    if (_spent) return;

    // The target died, left the field or reached the base first.
    if (target.isDone) {
      _spent = true;
      removeFromParent();
      return;
    }

    final delta = target.position - position;
    final distance = delta.length;
    final step = speed * dt;

    if (distance <= radius + step) {
      position = target.position.clone();
      _spent = true;
      onHit();
      removeFromParent();
      return;
    }

    _direction = delta / distance;
    position += _direction * step;
    priority = projectilePriority;
  }

  @override
  void render(Canvas canvas) {
    final center = Offset(size.x / 2, size.y / 2);
    final tail =
        center - Offset(_direction.x, _direction.y) * (radius + trailLength);

    // Ink trail, so the shot reads as a flight and not a dot.
    canvas.drawLine(
      tail,
      center,
      Paint()
        ..color = const Color(0x802A3142)
        ..strokeWidth = radius * 0.9
        ..strokeCap = StrokeCap.round,
    );

    // Parchment ball with an ink outline: high contrast on the grass.
    canvas.drawCircle(center, radius, Paint()..color = WalkingEnemy.paper);
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..color = WalkingEnemy.ink
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.2,
    );
  }
}
