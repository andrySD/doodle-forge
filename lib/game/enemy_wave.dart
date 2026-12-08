import 'dart:math' as math;

import 'package:flame/components.dart';
import 'package:flame_bloc/flame_bloc.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';

import 'doodle_forge_game.dart';
import 'enemy_archetype.dart';
import 'game_audio.dart';
import 'game_session.dart';
import 'landing_dust.dart';
import 'map_geometry.dart';
import 'map_layout.dart';

/// Enemies released by one wave.
const int defaultWaveSize = 5;

/// Seconds between two enemies of the same wave.
const double defaultSpawnInterval = 1.3;

/// Delay after the battlefield mounts before the first wave walks in.
const double defaultFirstWaveDelay = 5.0;

/// Quiet time between a cleared wave and the next one.
const double defaultWaveInterval = 6.0;

/// Minimum spacing between two footfalls across the whole field.
///
/// A wave walks five enemies at once; without a global gate their steps would
/// stack into noise instead of reading as texture.
const double defaultFootstepInterval = 0.12;

/// Walks a polyline at a constant speed.
///
/// Engine-agnostic on purpose: the walking rule is unit-tested without a
/// Flame game, and the walking sprite only mirrors [position] each frame.
class PathFollower {
  PathFollower({required List<Vector2> points, required this.speed})
    : assert(points.length >= 2, 'a route needs at least two waypoints') {
    _points.addAll([for (final point in points) point.clone()]);
    var total = 0.0;
    for (var i = 0; i < _points.length - 1; i++) {
      total += _points[i].distanceTo(_points[i + 1]);
      _segmentEnds.add(total);
    }
    _totalLength = total;
    _finished = total <= 0;
  }

  /// Speed in world units per second.
  final double speed;

  final List<Vector2> _points = [];
  final List<double> _segmentEnds = [];
  late final double _totalLength;
  double _distance = 0;
  bool _finished = false;

  /// Waypoints of the walked route, in order.
  List<Vector2> get points => List.unmodifiable(_points);

  /// Total walked distance, in world units.
  double get totalLength => _totalLength;

  /// Distance walked as a ratio of [totalLength].
  double get progress =>
      _totalLength <= 0 ? 1 : (_distance / _totalLength).clamp(0.0, 1.0);

  /// Whether the last waypoint was reached.
  bool get isFinished => _finished;

  /// Current position on the route. Never overshoots the last waypoint.
  Vector2 get position => _pointAt(_distance);

  /// Walks [elapsed] seconds forward; true once the end is reached.
  bool advance(double elapsed) {
    if (_finished) return true;
    if (elapsed > 0) _distance += speed * elapsed;
    if (_distance >= _totalLength) {
      _distance = _totalLength;
      _finished = true;
    }
    return _finished;
  }

  Vector2 _pointAt(double distance) {
    if (distance <= 0) return _points.first.clone();

    var start = 0.0;
    for (var i = 0; i < _points.length - 1; i++) {
      final end = _segmentEnds[i];
      if (distance <= end) {
        final length = end - start;
        final t = length <= 0 ? 1.0 : (distance - start) / length;
        final from = _points[i];
        final to = _points[i + 1];
        return Vector2(
          from.x + (to.x - from.x) * t,
          from.y + (to.y - from.y) * t,
        );
      }
      start = end;
    }
    return _points.last.clone();
  }
}

/// Releases enemy waves and walks them along the documented map routes.
///
/// Gameplay truth stays in [GameSessionCubit]: this layer only spawns the
/// walkers a wave asks for, reports every enemy reaching the base or dying
/// on the path, and clears the field when the match ends or restarts.
///
/// Walkers are children of [BattlefieldMap], so their isometric depth
/// priority sorts them against scenery and towers instead of a fixed layer.
class EnemyWaveLayer extends PositionComponent
    with
        HasGameReference<DoodleForgeGame>,
        FlameBlocListenable<GameSessionCubit, GameSessionState> {
  EnemyWaveLayer({
    required this.layout,
    this.waveSize = defaultWaveSize,
    this.spawnInterval = defaultSpawnInterval,
    this.firstWaveDelay = defaultFirstWaveDelay,
    this.waveInterval = defaultWaveInterval,
    this.composition = defaultWaveComposition,
    this.speed,
    this.footstepInterval = defaultFootstepInterval,
  }) : _untilNextWave = firstWaveDelay;

  /// Grid and routes the enemies walk.
  final MapLayout layout;

  /// Enemies released per wave.
  final int waveSize;

  /// Seconds between two enemies of the same wave.
  final double spawnInterval;

  /// Archetype ids spawned in order; the table owns the real numbers.
  final List<String> composition;

  /// Optional override of every archetype's walk speed.
  ///
  /// Null in the real game: speed comes from the archetype table. Tests use
  /// it to run the walk clock fast without changing gameplay data.
  final double? speed;

  /// Delay after mounting before the first wave starts.
  final double firstWaveDelay;

  /// Quiet time between a cleared wave and the next one.
  final double waveInterval;

  /// Minimum seconds between two footfalls across every living enemy.
  final double footstepInterval;

  final Set<WalkingEnemy> _alive = {};

  int _run = 0;
  int _wave = 0;
  int _spawned = 0;
  int _resolved = 0;
  double _untilNextSpawn = 0;
  double _untilNextWave;

  /// Layer clock, used only to space footfalls.
  double _clock = 0;

  late final SoundThrottle _footsteps = SoundThrottle(
    minInterval: footstepInterval,
  );

  /// Enemies currently walking the path.
  Iterable<WalkingEnemy> get enemies => List.unmodifiable(_alive);

  @override
  bool listenWhen(GameSessionState previousState, GameSessionState newState) =>
      previousState.run != newState.run ||
      previousState.wave != newState.wave ||
      previousState.waveActive != newState.waveActive ||
      previousState.lives != newState.lives;

  @override
  void onInitialState(GameSessionState state) => _sync(state);

  @override
  void onNewState(GameSessionState state) => _sync(state);

  void _sync(GameSessionState state) {
    if (state.run != _run) {
      _run = state.run;
      _clearField();
      _spawned = 0;
      _resolved = 0;
      _untilNextSpawn = 0;
      _untilNextWave = firstWaveDelay;
    }
    if (state.isOver) _clearField();
  }

  @override
  void update(double dt) {
    super.update(dt);
    _clock += dt;
    final state = game.sessionCubit.state;
    if (state.isOver) return;

    // A new wave number resets the spawn bookkeeping synchronously, before
    // any enemy of it is released (the bloc listener is async).
    if (state.wave != _wave) {
      _wave = state.wave;
      _spawned = 0;
      _resolved = 0;
      _untilNextSpawn = 0;
    }

    // No wave walking: count down to the next automatic one.
    if (!state.waveActive) {
      _untilNextWave -= dt;
      if (_untilNextWave <= 0) {
        _untilNextWave = waveInterval;
        game.sessionCubit.startWave();
      }
      return;
    }

    if (_spawned >= waveSize) return;
    _untilNextSpawn -= dt;
    while (_untilNextSpawn <= 0 && _spawned < waveSize) {
      _spawnEnemy();
      _untilNextSpawn += spawnInterval;
    }
  }

  void _spawnEnemy() {
    // v1 documents two full spawn→base routes that fork and rejoin: enemies
    // alternate sides so the loop reads as a real choice of paths.
    final route = layout.routes[_spawned % layout.routes.length];
    // The composition decides the type; every number comes from the table.
    final archetype = enemyArchetypeById(
      composition[_spawned % composition.length],
    );
    // Map-local points: the walker lives inside the battlefield subtree.
    final follower = PathFollower(
      points: [for (final cell in route) MapGeometry.cellCenter(cell)],
      speed: speed ?? archetype.walkSpeed,
    );

    late final WalkingEnemy enemy;
    enemy = WalkingEnemy(
      follower: follower,
      archetype: archetype,
      onReachedBase: () => _onReachedBase(enemy),
      // Damage is the only kill entry point: the enemy reports its own
      // death and this layer only resolves the wave around it.
      onDied: (_) => _onEnemyDied(enemy),
      onStep: () => _onFootstep(enemy),
    );
    _spawned++;
    _alive.add(enemy);
    game.battlefield.add(enemy);
  }

  void _onReachedBase(WalkingEnemy enemy) {
    if (!_alive.remove(enemy)) return;
    _resolved++;

    final cubit = game.sessionCubit;
    cubit.enemyReachedBase(damage: enemy.archetype.baseDamage);
    if (_resolved >= waveSize) cubit.waveCleared();
  }

  /// Reacts when an enemy's health reached zero and it left the field.
  ///
  /// Mirrors [_onReachedBase]: the wave is resolved once every enemy of it
  /// was killed or reached the base, so the base losing no lives at all
  /// still counts as a cleared wave. Combat never calls this directly; the
  /// enemy reports its own death after applying damage.
  void _onEnemyDied(WalkingEnemy enemy) {
    if (!_alive.remove(enemy)) return;
    _resolved++;

    final at = enemy.position.clone();
    final burst = landingDust(position: at);
    burst.priority = enemy.priority + 1;
    game.battlefield.add(burst);

    if (_resolved >= waveSize) game.sessionCubit.waveCleared();
  }

  void _clearField() {
    if (_alive.isEmpty) return;
    for (final enemy in _alive.toList()) {
      enemy.removeFromParent();
    }
    _alive.clear();
  }

  /// One footfall from [enemy], gated globally so a full wave stays readable.
  ///
  /// An enemy dropped by a restart or a lost match is no longer alive: its
  /// last queued step must not leak into the new run.
  void _onFootstep(WalkingEnemy enemy) {
    if (!_alive.contains(enemy)) return;
    if (!_footsteps.ready(_clock)) return;
    game.audio.playEnemyStep();
  }
}

/// A small ink doodle that walks the route: stubby legs, swinging arms and
/// an angry face, drawn procedurally so no extra 3D asset is needed.
class WalkingEnemy extends PositionComponent {
  WalkingEnemy({
    required this.follower,
    required this.onReachedBase,
    this.onDied,
    this.onStep,
    EnemyArchetype? archetype,
  }) : archetype = archetype ?? gruntArchetype,
       _health = (archetype ?? gruntArchetype).maxHealth,
       super(
         size: _sizeFor(archetype ?? gruntArchetype),
         // Feet on the path, not the sprite center.
         anchor: Anchor.bottomCenter,
         position: follower.position,
         // Draw order follows the ground anchor under its feet.
         priority: MapGeometry.depthPriority(follower.position),
       );

  /// Size of the shared doodle for [archetype], including its scale.
  static Vector2 _sizeFor(EnemyArchetype archetype) => Vector2(
    MapGeometry.tileSize * widthFactor * archetype.spriteScale,
    MapGeometry.tileSize * heightFactor * archetype.spriteScale,
  );

  /// Sprite width relative to one isometric tile.
  static const double widthFactor = 0.56;

  /// Sprite height relative to one isometric tile.
  static const double heightFactor = 0.78;

  /// World distance covered by one full walk cycle.
  static const double strideLength = 56;

  /// World distance between two footfalls: one per half walk cycle.
  static const double footfallDistance = strideLength / 2;

  /// Seconds the body flashes white after a hit lands.
  static const double hitFlashDuration = 0.12;

  /// Ink body color — the same pen tone as the map outlines.
  static const Color ink = enemyInk;

  /// Parchment belly, matching the drawing canvas.
  static const Color paper = Color(0xFFF0EBE1);

  /// Eye white.
  static const Color eyeWhite = Color(0xFFF7F4EC);

  /// Route walker that owns the enemy's position rule.
  final PathFollower follower;

  /// Called exactly once, when the base is reached.
  final VoidCallback onReachedBase;

  /// Called exactly once, after damage took health to zero.
  ///
  /// The wave layer owns the resolution bookkeeping; the walker only reports
  /// that it died.
  final void Function(WalkingEnemy enemy)? onDied;

  /// Called once per footfall, in sync with the walk cycle.
  final VoidCallback? onStep;

  /// Type that owns this enemy's stats and look.
  final EnemyArchetype archetype;

  int _health;
  double _walked = 0;
  int _footfalls = 0;
  bool _arrived = false;
  bool _defeated = false;
  double _hitFlash = 0;

  /// Hit points this enemy starts with, from its archetype.
  int get maxHealth => archetype.maxHealth;

  /// Hit points left; an enemy dies exactly at zero.
  int get health => _health;

  /// Whether the enemy already took damage, i.e. shows health feedback.
  bool get isDamaged => _health < maxHealth;

  /// Remaining health as a fraction of [maxHealth], for the health bar.
  double get healthFraction => maxHealth <= 0 ? 0 : _health / maxHealth;

  /// Distance walked so far, in world units; drives the walk cycle.
  @visibleForTesting
  double get walkedDistance => _walked;

  /// Footfalls reported so far, one per half walk cycle.
  @visibleForTesting
  int get footfallCount => _footfalls;

  /// Whether the enemy left the field, by reaching the base or by dying.
  bool get isDone => _arrived || _defeated;

  /// Current walk-cycle phase, in radians.
  @visibleForTesting
  double get walkPhase => _walked / strideLength * math.pi * 2;

  /// Applies [amount] damage through the enemy's only kill path.
  ///
  /// Returns the health actually removed. Damage never goes below zero, a
  /// dead enemy ignores further hits, and the enemy reports its own death:
  /// no other component removes it or ends its walk directly.
  int takeDamage(int amount) {
    if (isDone || amount <= 0) return 0;

    final applied = archetype.damageTakenFrom(amount);
    final dealt = math.min(_health, applied);
    _health -= dealt;
    _hitFlash = hitFlashDuration;

    if (_health <= 0) {
      _defeated = true;
      onDied?.call(this);
      removeFromParent();
    }
    return dealt;
  }

  @override
  void update(double dt) {
    super.update(dt);
    if (_hitFlash > 0) _hitFlash = math.max(0, _hitFlash - dt);
    if (isDone) return;

    final arrived = follower.advance(dt);
    _walked += dt * follower.speed;
    final at = follower.position;
    position = at;

    // One footfall per half cycle: the phase crosses a step boundary exactly
    // when the walked distance covers another half stride.
    final footfall = (_walked / footfallDistance).floor();
    if (footfall != _footfalls) {
      _footfalls = footfall;
      onStep?.call();
    }

    // Keep the iso depth in sync while it walks: an enemy moving towards the
    // viewer must draw in front of the scenery it covers.
    final depth = MapGeometry.depthPriority(at);
    if (depth != priority) priority = depth;

    if (arrived) {
      _arrived = true;
      onReachedBase();
      removeFromParent();
    }
  }

  @override
  void render(Canvas canvas) {
    final w = size.x;
    final h = size.y;
    final cx = w / 2;

    final phase = walkPhase;
    final swing = math.sin(phase);
    final leftLift = math.max(0.0, math.sin(phase)) * h * 0.045;
    final rightLift = math.max(0.0, -math.sin(phase)) * h * 0.045;

    final inkFill = Paint()..color = ink;
    // Hit feedback: the body flashes to paper for a few frames.
    final bodyFill = Paint()..color = _hitFlash > 0 ? eyeWhite : archetype.tint;
    final limbPaint = Paint()
      ..color = ink
      ..strokeWidth = w * 0.11
      ..strokeCap = StrokeCap.round;

    // Ground shadow keeps the walker on the road instead of floating.
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(cx, h - w * 0.03),
        width: w * 0.70,
        height: h * 0.08,
      ),
      Paint()..color = const Color(0x33000000),
    );

    final hipY = h * 0.60;
    final footY = h - w * 0.05;
    final step = w * 0.15;

    // Back arm and back leg first: they read behind the body.
    _drawLimb(
      canvas,
      limbPaint,
      Offset(cx - w * 0.20, h * 0.34),
      Offset(cx - w * 0.34 - swing * step, h * 0.52),
    );
    _drawLeg(
      canvas,
      limbPaint,
      inkFill,
      Offset(cx - w * 0.13, hipY),
      Offset(cx - w * 0.13 - swing * step, footY - leftLift),
    );

    // Body: a rounded ink blob with horns.
    final body = RRect.fromRectAndRadius(
      Rect.fromCenter(
        center: Offset(cx, h * 0.37),
        width: w * 0.62,
        height: h * 0.46,
      ),
      Radius.circular(w * 0.20),
    );
    canvas.drawRRect(body, bodyFill);

    final hornLeft = Path()
      ..moveTo(cx - w * 0.22, h * 0.17)
      ..lineTo(cx - w * 0.10, h * 0.15)
      ..lineTo(cx - w * 0.18, h * 0.02)
      ..close();
    final hornRight = Path()
      ..moveTo(cx + w * 0.22, h * 0.17)
      ..lineTo(cx + w * 0.10, h * 0.15)
      ..lineTo(cx + w * 0.18, h * 0.02)
      ..close();
    canvas.drawPath(hornLeft, inkFill);
    canvas.drawPath(hornRight, inkFill);

    // Parchment belly.
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(cx, h * 0.50),
        width: w * 0.30,
        height: h * 0.13,
      ),
      Paint()..color = paper,
    );

    // Front leg over the body edge.
    _drawLeg(
      canvas,
      limbPaint,
      inkFill,
      Offset(cx + w * 0.13, hipY),
      Offset(cx + w * 0.13 + swing * step, footY - rightLift),
    );

    // Angry eyes.
    for (final side in const [-1.0, 1.0]) {
      canvas.drawOval(
        Rect.fromCenter(
          center: Offset(cx + side * w * 0.13, h * 0.30),
          width: w * 0.17,
          height: h * 0.12,
        ),
        Paint()..color = eyeWhite,
      );
      canvas.drawCircle(
        Offset(cx + side * w * 0.13, h * 0.305),
        w * 0.045,
        Paint()..color = ink,
      );
    }

    // Slanted brows and a flat mouth.
    final browPaint = Paint()
      ..color = ink
      ..strokeWidth = w * 0.045
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(
      Offset(cx - w * 0.21, h * 0.245),
      Offset(cx - w * 0.05, h * 0.275),
      browPaint,
    );
    canvas.drawLine(
      Offset(cx + w * 0.21, h * 0.245),
      Offset(cx + w * 0.05, h * 0.275),
      browPaint,
    );

    // Front arm over everything.
    _drawLimb(
      canvas,
      limbPaint,
      Offset(cx + w * 0.20, h * 0.34),
      Offset(cx + w * 0.34 + swing * step, h * 0.52),
    );

    // Health feedback: a bar above the head only once damage landed, so a
    // full-health enemy stays a clean doodle.
    if (isDamaged) {
      final barWidth = w * 0.62;
      final barHeight = h * 0.055;
      final left = cx - barWidth / 2;
      final top = h * 0.005;
      final radius = Radius.circular(barHeight);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(left, top, barWidth, barHeight),
          radius,
        ),
        Paint()..color = const Color(0xCC2A3142),
      );
      final fillWidth = barWidth * healthFraction;
      if (fillWidth > 0) {
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(left, top, fillWidth, barHeight),
            radius,
          ),
          Paint()..color = _healthColor,
        );
      }
    }
  }

  /// Bar color by remaining fraction: green, amber, then red.
  Color get _healthColor {
    if (healthFraction > 0.5) return const Color(0xFF7CB342);
    if (healthFraction > 0.25) return const Color(0xFFF9A825);
    return const Color(0xFFC62828);
  }

  void _drawLimb(Canvas canvas, Paint paint, Offset from, Offset to) {
    canvas.drawLine(from, to, paint);
    canvas.drawCircle(to, paint.strokeWidth * 0.55, Paint()..color = ink);
  }

  void _drawLeg(
    Canvas canvas,
    Paint limbPaint,
    Paint fillPaint,
    Offset hip,
    Offset foot,
  ) {
    final knee = Offset((hip.dx + foot.dx) / 2, (hip.dy + foot.dy) / 2);
    final leg = Path()
      ..moveTo(hip.dx, hip.dy)
      ..lineTo(knee.dx, knee.dy)
      ..lineTo(foot.dx, foot.dy);
    canvas.drawPath(leg, limbPaint..style = PaintingStyle.stroke);
    // Stubby foot pointing forward.
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(foot.dx + size.x * 0.05, foot.dy),
        width: size.x * 0.22,
        height: size.x * 0.11,
      ),
      fillPaint,
    );
  }
}
