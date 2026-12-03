import 'dart:math' as math;
import 'dart:typed_data';

import 'package:doodle_forge/game/battlefield_map.dart';
import 'package:doodle_forge/game/doodle_forge_game.dart';
import 'package:doodle_forge/game/enemy_archetype.dart';
import 'package:doodle_forge/game/enemy_wave.dart';
import 'package:doodle_forge/game/game_audio.dart';
import 'package:doodle_forge/game/game_session.dart';
import 'package:doodle_forge/game/map_geometry.dart';
import 'package:doodle_forge/game/map_layout.dart';
import 'package:doodle_forge/game/stroke_store.dart';
import 'package:doodle_forge/game/tower_combat.dart';
import 'package:doodle_forge/recognition/quickdraw_classifier.dart';
import 'package:flame/game.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeClassifier implements QuickDrawClassifier {
  @override
  bool get isLoaded => true;

  @override
  Future<void> load() async {}

  @override
  List<Prediction> predict(Float32List pixels, {int topK = 3}) {
    return const [
      Prediction(label: 'circle', confidence: 0.91),
    ].take(topK).toList(growable: false);
  }

  @override
  void dispose() {}
}

class _SeededSessionCubit extends GameSessionCubit {
  _SeededSessionCubit({
    GameSessionState initial = const GameSessionState(),
    super.matchWaves = defaultMatchWaves,
  }) : super(classifier: _FakeClassifier(), strokes: StrokeStore()) {
    emit(initial);
  }
}

BattlefieldMap _mapOf(DoodleForgeGame game) =>
    game.world.descendants().whereType<BattlefieldMap>().single;

/// Shortest distance from [point] to the polyline [points].
double _distanceToRoute(Vector2 point, List<Vector2> points) {
  var best = double.infinity;
  for (var i = 0; i < points.length - 1; i++) {
    final a = points[i];
    final b = points[i + 1];
    final ab = b - a;
    final lengthSquared = ab.x * ab.x + ab.y * ab.y;
    final t = lengthSquared == 0
        ? 0.0
        : (((point.x - a.x) * ab.x + (point.y - a.y) * ab.y) / lengthSquared)
              .clamp(0.0, 1.0);
    final closest = Vector2(a.x + ab.x * t, a.y + ab.y * t);
    final dx = point.x - closest.x;
    final dy = point.y - closest.y;
    best = math.min(best, math.sqrt(dx * dx + dy * dy));
  }
  return best;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final layout = MapLayout.v1;

  group('PathFollower', () {
    test('moves at constant speed across every segment', () {
      final follower = PathFollower(
        points: [Vector2.zero(), Vector2(30, 0), Vector2(30, 40)],
        speed: 10,
      );

      expect(follower.totalLength, closeTo(70, 1e-9));
      expect(follower.progress, 0);
      expect(follower.position.x, 0);
      expect(follower.position.y, 0);

      expect(follower.advance(1), isFalse);
      expect(follower.position.x, closeTo(10, 1e-9));
      expect(follower.position.y, closeTo(0, 1e-9));

      // 2.5s more: 35 units walked, 5 of them into the vertical segment.
      expect(follower.advance(2.5), isFalse);
      expect(follower.position.x, closeTo(30, 1e-9));
      expect(follower.position.y, closeTo(5, 1e-9));
    });

    test('stops exactly at the last waypoint and stays there', () {
      final follower = PathFollower(
        points: [Vector2(0, 0), Vector2(0, 40)],
        speed: 25,
      );

      expect(follower.advance(2), isTrue);
      expect(follower.isFinished, isTrue);
      expect(follower.progress, 1);
      expect(follower.position.x, closeTo(0, 1e-9));
      expect(follower.position.y, closeTo(40, 1e-9));

      expect(follower.advance(10), isTrue);
      expect(follower.position.y, closeTo(40, 1e-9));
    });
  });

  Future<(DoodleForgeGame, EnemyWaveLayer)> pumpGame(
    WidgetTester tester, {
    required GameSessionCubit cubit,
    double? speed = 600,
    double spawnInterval = 0,
    int waveSize = 1,
    double firstWaveDelay = 2.0,
    double waveInterval = 4.0,
    List<String> composition = defaultWaveComposition,
  }) async {
    await tester.binding.setSurfaceSize(const Size(800, 400));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final game = DoodleForgeGame(
      sessionCubit: cubit,
      audio: SilentGameAudio(),
      enemySpeed: speed,
      spawnInterval: spawnInterval,
      waveSize: waveSize,
      firstWaveDelay: firstWaveDelay,
      waveInterval: waveInterval,
      waveComposition: composition,
      withAmbientMotes: false,
    );
    await tester.pumpWidget(MaterialApp(home: GameWidget(game: game)));
    await tester.pump();
    // Sprite.load uses real async; the widget tester clock is fake.
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 200)),
    );
    await tester.pump();
    game.pauseEngine();

    EnemyWaveLayer? layer;
    await tester.runAsync(() async {
      for (var i = 0; i < 40; i++) {
        game.update(0);
        final found = game.world
            .descendants()
            .whereType<EnemyWaveLayer>()
            .toList();
        if (found.isNotEmpty) {
          layer = found.single;
          return;
        }
        await Future<void>.delayed(const Duration(milliseconds: 16));
      }
    });
    game.update(0);
    await tester.pump();
    expect(layer, isNotNull, reason: 'enemy wave layer never mounted');
    return (game, layer!);
  }

  /// Runs the game clock in small steps so no frame jump skips the walk.
  void advance(DoodleForgeGame game, double seconds) {
    var remaining = seconds;
    while (remaining > 1e-9) {
      final step = math.min(remaining, 1 / 30);
      game.update(step);
      remaining -= step;
    }
  }

  testWidgets('a wave spawns an enemy at the path start', (tester) async {
    final cubit = _SeededSessionCubit(
      initial: const GameSessionState(phase: RoundPhase.ready, lives: 3),
    );
    addTearDown(cubit.close);
    final (game, layer) = await pumpGame(tester, cubit: cubit);
    final map = _mapOf(game);

    cubit.startWave();
    await tester.pump();
    game.update(0);

    expect(layer.enemies, hasLength(1));
    final enemy = layer.enemies.single;
    final start = MapGeometry.cellCenter(layout.spawn);
    expect(enemy.position.x, closeTo(start.x, 1e-6));
    expect(enemy.position.y, closeTo(start.y, 1e-6));
    // The walker lives in the board tree, sorted by iso depth.
    expect(enemy.parent, same(map));
    expect(enemy.priority, MapGeometry.depthPriority(start));
    expect(tester.takeException(), isNull);
  });

  testWidgets('enemies follow the documented route at constant speed', (
    tester,
  ) async {
    final cubit = _SeededSessionCubit(
      initial: const GameSessionState(phase: RoundPhase.ready),
    );
    addTearDown(cubit.close);
    final (game, layer) = await pumpGame(tester, cubit: cubit, speed: 120);

    cubit.startWave();
    await tester.pump();
    game.update(0);

    final enemy = layer.enemies.single;
    final points = enemy.follower.points;
    final spawn = MapGeometry.cellCenter(layout.spawn);
    final base = MapGeometry.cellCenter(layout.base);
    expect(points.first.x, closeTo(spawn.x, 1e-6));
    expect(points.first.y, closeTo(spawn.y, 1e-6));
    expect(points.last.x, closeTo(base.x, 1e-6));
    expect(points.last.y, closeTo(base.y, 1e-6));

    advance(game, 2);
    expect(_distanceToRoute(enemy.position, points), lessThan(4.0));
    expect(enemy.follower.progress, greaterThan(0.1));
    // The walker animates: its cycle advances with the distance walked.
    expect(enemy.walkedDistance, greaterThan(0));
    expect(enemy.walkPhase, isNot(0));
    // Depth priority keeps tracking the feet so occlusion stays correct.
    for (var i = 0; i < 4; i++) {
      advance(game, 0.4);
      expect(enemy.priority, MapGeometry.depthPriority(enemy.position));
    }
  });

  testWidgets('reaching the base costs a life and removes the enemy', (
    tester,
  ) async {
    final cubit = _SeededSessionCubit(
      initial: const GameSessionState(phase: RoundPhase.ready, lives: 3),
    );
    addTearDown(cubit.close);
    final (game, layer) = await pumpGame(tester, cubit: cubit);

    cubit.startWave();
    await tester.pump();
    game.update(0);
    final enemy = layer.enemies.single;
    final walkTime = enemy.follower.totalLength / 600 + 0.2;

    advance(game, walkTime);
    game.update(0);

    expect(cubit.state.lives, 2);
    expect(layer.enemies, isEmpty);
    expect(cubit.state.waveActive, isFalse);
  });

  testWidgets('waves start and chain automatically', (tester) async {
    final cubit = _SeededSessionCubit(
      initial: const GameSessionState(phase: RoundPhase.ready),
      matchWaves: 2,
    );
    addTearDown(cubit.close);
    final (game, layer) = await pumpGame(
      tester,
      cubit: cubit,
      waveSize: 1,
      speed: 400,
      firstWaveDelay: 0.5,
      waveInterval: 0.5,
    );

    expect(cubit.state.waveActive, isFalse);
    advance(game, 0.6);
    await tester.pump();
    expect(cubit.state.waveActive, isTrue);
    expect(cubit.state.wave, 1);
    game.update(0);
    expect(layer.enemies, hasLength(1));

    // Clearing the wave queues the next one with no player action.
    cubit.waveCleared();
    await tester.pump();
    advance(game, 0.6);
    await tester.pump();
    expect(cubit.state.wave, 2);
    expect(cubit.state.waveActive, isTrue);
  });

  testWidgets('losing the base clears the remaining enemies', (tester) async {
    final cubit = _SeededSessionCubit(
      initial: const GameSessionState(phase: RoundPhase.ready, lives: 1),
    );
    addTearDown(cubit.close);
    final (game, layer) = await pumpGame(tester, cubit: cubit, waveSize: 3);

    cubit.startWave();
    await tester.pump();
    game.update(0);
    expect(layer.enemies, hasLength(3));

    cubit.enemyReachedBase();
    await tester.pump();
    game.update(0);

    expect(cubit.state.isLost, isTrue);
    expect(layer.enemies, isEmpty);

    // No respawn while the base is down.
    advance(game, 1);
    expect(layer.enemies, isEmpty);
  });

  testWidgets('spawned enemies take their stats from the archetype table', (
    tester,
  ) async {
    final cubit = _SeededSessionCubit(
      initial: const GameSessionState(phase: RoundPhase.ready),
    );
    addTearDown(cubit.close);
    final (game, layer) = await pumpGame(
      tester,
      cubit: cubit,
      waveSize: 2,
      composition: const ['brute', 'runner'],
    );

    cubit.startWave();
    await tester.pump();
    game.update(0);

    final enemies = layer.enemies.toList();
    expect(enemies, hasLength(2));
    expect(enemies[0].archetype, same(bruteArchetype));
    expect(enemies[0].maxHealth, bruteArchetype.maxHealth);
    expect(enemies[1].archetype, same(runnerArchetype));
    expect(enemies[1].maxHealth, runnerArchetype.maxHealth);
  });

  testWidgets('a spawned walker takes its walk speed from the archetype', (
    tester,
  ) async {
    final cubit = _SeededSessionCubit(
      initial: const GameSessionState(phase: RoundPhase.ready),
    );
    addTearDown(cubit.close);
    // No speed override: the table must drive the speed.
    final (game, layer) = await pumpGame(
      tester,
      cubit: cubit,
      speed: null,
      waveSize: 1,
      composition: const ['brute'],
    );

    cubit.startWave();
    await tester.pump();
    game.update(0);

    final enemy = layer.enemies.single;
    expect(enemy.archetype, same(bruteArchetype));
    expect(enemy.follower.speed, bruteArchetype.walkSpeed);
  });

  testWidgets('a wave resolves only when an enemy really dies', (tester) async {
    final cubit = _SeededSessionCubit(
      initial: const GameSessionState(phase: RoundPhase.ready, lives: 3),
    );
    addTearDown(cubit.close);
    final (game, layer) = await pumpGame(
      tester,
      cubit: cubit,
      waveSize: 1,
      composition: const ['grunt'],
    );

    cubit.startWave();
    await tester.pump();
    game.update(0);
    final enemy = layer.enemies.single;

    // A non-lethal hit must not remove the enemy nor resolve the wave.
    enemy.takeDamage(defaultShotDamage);
    await tester.pump();
    game.update(0);
    expect(enemy.isDone, isFalse);
    expect(enemy.health, greaterThan(0));
    expect(layer.enemies, hasLength(1));
    expect(cubit.state.waveActive, isTrue);

    // The killing hit resolves the wave through the real death path.
    enemy.takeDamage(defaultShotDamage);
    await tester.pump();
    game.update(0);
    expect(enemy.isDone, isTrue);
    expect(layer.enemies, isEmpty);
    expect(cubit.state.waveActive, isFalse);
  });

  group('footsteps', () {
    testWidgets('one footfall per half walk cycle', (tester) async {
      final cubit = _SeededSessionCubit(
        initial: const GameSessionState(phase: RoundPhase.ready, lives: 3),
      );
      addTearDown(cubit.close);
      final (game, layer) = await pumpGame(tester, cubit: cubit, speed: 100);

      cubit.startWave();
      await tester.pump();
      game.update(0);
      final enemy = layer.enemies.single;
      expect(enemy.footfallCount, 0);

      // 30 units walked: just past the first half stride (28).
      advance(game, 0.3);
      expect(enemy.footfallCount, 1);
      expect(enemy.walkedDistance, closeTo(30, 0.5));

      // 60 units walked: the second footfall.
      advance(game, 0.3);
      expect(enemy.footfallCount, 2);
    });

    testWidgets('footsteps reach the audio service, throttled', (tester) async {
      final cubit = _SeededSessionCubit(
        initial: const GameSessionState(phase: RoundPhase.ready, lives: 5),
      );
      addTearDown(cubit.close);
      final (game, layer) = await pumpGame(
        tester,
        cubit: cubit,
        speed: 300,
        waveSize: 4,
        spawnInterval: 0,
      );
      final audio = game.audio as SilentGameAudio;

      cubit.startWave();
      await tester.pump();
      game.update(0);
      expect(layer.enemies, hasLength(4));
      expect(audio.enemyStepCount, 0);

      const runSeconds = 0.6;
      advance(game, runSeconds);

      expect(audio.enemyStepCount, greaterThan(0));
      // Four walkers would step far more often than this without the gate.
      expect(
        audio.enemyStepCount,
        lessThanOrEqualTo((runSeconds / defaultFootstepInterval).ceil() + 1),
      );
      expect(
        layer.enemies
            .map((enemy) => enemy.footfallCount)
            .reduce((a, b) => a + b),
        greaterThan(audio.enemyStepCount),
        reason: 'the gate must drop steps, not mute the walkers',
      );
    });

    testWidgets('a cleared field leaves no footsteps behind', (tester) async {
      final cubit = _SeededSessionCubit(
        initial: const GameSessionState(phase: RoundPhase.ready, lives: 5),
      );
      addTearDown(cubit.close);
      final (game, layer) = await pumpGame(
        tester,
        cubit: cubit,
        speed: 300,
        waveSize: 3,
        spawnInterval: 0,
      );
      final audio = game.audio as SilentGameAudio;

      cubit.startWave();
      await tester.pump();
      game.update(0);
      advance(game, 0.4);
      expect(audio.enemyStepCount, greaterThan(0));

      // A restart drops every walker of the previous run.
      cubit.restartMatch();
      await tester.pump();
      game.update(0);
      expect(layer.enemies, isEmpty);

      final afterRestart = audio.enemyStepCount;
      advance(game, 1.0);
      expect(audio.enemyStepCount, afterRestart);
    });
  });
}
