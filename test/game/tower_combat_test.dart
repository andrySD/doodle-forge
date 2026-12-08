import 'dart:math' as math;
import 'dart:typed_data';

import 'package:doodle_forge/game/battlefield_map.dart';
import 'package:doodle_forge/game/doodle_forge_game.dart';
import 'package:doodle_forge/game/enemy_wave.dart';
import 'package:doodle_forge/game/game_audio.dart';
import 'package:doodle_forge/game/game_session.dart';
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
      Prediction(label: 'cannon', confidence: 0.91),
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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final layout = MapLayout.v1;

  group('nearestEnemyInRange', () {
    WalkingEnemy enemyAt(Vector2 position) {
      final follower = PathFollower(
        points: [position.clone(), position.clone() + Vector2(1, 0)],
        speed: 0,
      );
      return WalkingEnemy(follower: follower, onReachedBase: () {});
    }

    test('picks the closest enemy inside the range', () {
      final far = enemyAt(Vector2(40, 0));
      final near = enemyAt(Vector2(20, 0));

      final target = nearestEnemyInRange(Vector2.zero(), [far, near], 50);

      expect(target, same(near));
    });

    test('ignores enemies outside the range', () {
      final outside = enemyAt(Vector2(200, 0));

      expect(nearestEnemyInRange(Vector2.zero(), [outside], 50), isNull);
    });

    test('ignores defeated enemies', () {
      final dead = enemyAt(Vector2(10, 0))..takeDamage(999);

      expect(nearestEnemyInRange(Vector2.zero(), [dead], 50), isNull);
    });
  });

  group('tower range', () {
    Vector2 at(int col, int row) => Vector2(col.toDouble(), row.toDouble());

    test('no pad reaches the spawn cell', () {
      final spawn = at(layout.spawn.col, layout.spawn.row);
      for (final pad in layout.towerPads) {
        expect(
          at(pad.col, pad.row).distanceTo(spawn),
          greaterThan(defaultTowerRangeCells),
          reason: 'pad $pad must not shoot enemies the moment they spawn',
        );
      }
    });

    test('every pad covers only a local stretch of the route', () {
      for (final pad in layout.towerPads) {
        final covered = layout.pathCells.where(
          (cell) =>
              at(pad.col, pad.row).distanceTo(at(cell.col, cell.row)) <=
              defaultTowerRangeCells,
        );
        expect(covered, isNotEmpty, reason: 'pad $pad must guard a bend');
        expect(
          covered.length,
          lessThan(layout.pathCells.length / 3),
          reason: 'pad $pad must not cover a third of the route',
        );
      }
    });
  });

  Future<(DoodleForgeGame, EnemyWaveLayer)> pumpGame(
    WidgetTester tester, {
    required GameSessionCubit cubit,
    double speed = 120,
    double spawnInterval = 0,
    int waveSize = 1,
    double firstWaveDelay = 2.0,
    double towerRangeCells = defaultTowerRangeCells,
    double fireInterval = defaultFireInterval,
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
      towerRangeCells: towerRangeCells,
      towerFireInterval: fireInterval,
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

  testWidgets('a placed attack tower kills the wave and wins the match', (
    tester,
  ) async {
    final cubit = _SeededSessionCubit(
      initial: GameSessionState(
        phase: RoundPhase.ready,
        lives: 3,
        placements: {const GridPoint(10, 3): 'cannon'},
      ),
      matchWaves: 1,
    );
    addTearDown(cubit.close);
    final (game, layer) = await pumpGame(
      tester,
      cubit: cubit,
      waveSize: 2,
      fireInterval: 0.2,
    );
    expect(_mapOf(game).isReady, isTrue);

    cubit.startWave();
    await tester.pump();
    game.update(0);
    expect(layer.enemies, hasLength(2));

    advance(game, 6);
    await tester.pump();

    expect(layer.enemies, isEmpty);
    expect(cubit.state.lives, 3, reason: 'no enemy may reach the base');
    expect(cubit.state.waveActive, isFalse);
    expect(cubit.state.isWon, isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a landed shot plays one impact sound', (tester) async {
    final cubit = _SeededSessionCubit(
      initial: GameSessionState(
        phase: RoundPhase.ready,
        lives: 3,
        placements: {const GridPoint(10, 3): 'cannon'},
      ),
    );
    addTearDown(cubit.close);
    final (game, layer) = await pumpGame(
      tester,
      cubit: cubit,
      waveSize: 1,
      fireInterval: 0.2,
    );
    final audio = game.audio as SilentGameAudio;
    expect(audio.enemyHitCount, 0);

    cubit.startWave();
    await tester.pump();
    game.update(0);
    expect(layer.enemies, hasLength(1));

    // Long enough for several shots: the first ones fly, then land.
    const seconds = 3.0;
    advance(game, seconds);

    expect(audio.enemyHitCount, greaterThan(0));
    // The gate spaces impacts instead of stacking every frame.
    expect(
      audio.enemyHitCount,
      lessThanOrEqualTo((seconds / defaultHitSoundInterval).ceil() + 1),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('a tower without an attack role never fires', (tester) async {
    final cubit = _SeededSessionCubit(
      initial: GameSessionState(
        phase: RoundPhase.ready,
        lives: 3,
        // Square maps to the wall role: it must not shoot.
        placements: {const GridPoint(10, 3): 'square'},
      ),
    );
    addTearDown(cubit.close);
    final (game, layer) = await pumpGame(
      tester,
      cubit: cubit,
      waveSize: 1,
      speed: 600,
    );

    cubit.startWave();
    await tester.pump();
    game.update(0);
    final enemy = layer.enemies.single;
    final walkTime = enemy.follower.totalLength / 600 + 0.4;

    advance(game, walkTime);
    await tester.pump();

    expect(cubit.state.lives, 2, reason: 'the enemy reached the base');
    expect(layer.enemies, isEmpty);
    expect(
      game.towerCombat.towerCells,
      isEmpty,
      reason: 'a wall has no attack role and must not be registered',
    );
  });

  testWidgets('a tower out of range never fires', (tester) async {
    final cubit = _SeededSessionCubit(
      initial: GameSessionState(
        phase: RoundPhase.ready,
        lives: 3,
        placements: {const GridPoint(10, 3): 'cannon'},
      ),
    );
    addTearDown(cubit.close);
    final (game, layer) = await pumpGame(
      tester,
      cubit: cubit,
      waveSize: 1,
      speed: 600,
      towerRangeCells: 0.2,
    );

    cubit.startWave();
    await tester.pump();
    game.update(0);
    final enemy = layer.enemies.single;
    final walkTime = enemy.follower.totalLength / 600 + 0.4;

    // Halfway down the route the enemy is still walking: range 1 never
    // reaches the path, so no shot may land.
    advance(game, walkTime / 2);
    expect(layer.enemies, hasLength(1));
    expect(enemy.isDone, isFalse);
    expect(game.towerCombat.towerCells, isNotEmpty);

    advance(game, walkTime / 2 + 0.4);
    await tester.pump();

    expect(cubit.state.lives, 2, reason: 'the enemy reached the base');
  });
}
