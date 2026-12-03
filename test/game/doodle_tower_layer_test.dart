import 'dart:typed_data';

import 'package:doodle_forge/game/battlefield_map.dart';
import 'package:doodle_forge/game/doodle_forge_game.dart';
import 'package:doodle_forge/game/game_audio.dart';
import 'package:doodle_forge/game/game_session.dart';
import 'package:doodle_forge/game/landing_dust.dart';
import 'package:doodle_forge/game/map_geometry.dart';
import 'package:doodle_forge/game/map_layout.dart';
import 'package:doodle_forge/game/stroke_store.dart';
import 'package:doodle_forge/recognition/quickdraw_classifier.dart';
import 'package:flame/game.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const _circle = Prediction(label: 'circle', confidence: 0.91);
const _square = Prediction(label: 'square', confidence: 0.05);
const _triangle = Prediction(label: 'triangle', confidence: 0.02);

const _threeGuesses = [_circle, _square, _triangle];
const _pad = GridPoint(10, 3);
const _otherPad = GridPoint(11, 9);

class _FakeClassifier implements QuickDrawClassifier {
  @override
  bool get isLoaded => true;

  @override
  Future<void> load() async {}

  @override
  List<Prediction> predict(Float32List pixels, {int topK = 3}) {
    return _threeGuesses.take(topK).toList(growable: false);
  }

  @override
  void dispose() {}
}

class _SeededSessionCubit extends GameSessionCubit {
  _SeededSessionCubit({required GameSessionState initial})
    : super(classifier: _FakeClassifier(), strokes: StrokeStore()) {
    emit(initial);
  }
}

DoodleTowerLayer _layerOf(DoodleForgeGame game) {
  return game.world.descendants().whereType<DoodleTowerLayer>().single;
}

BattlefieldMap _mapOf(DoodleForgeGame game) {
  return game.world.descendants().whereType<BattlefieldMap>().single;
}

void _advance(DoodleForgeGame game, double seconds) {
  var remaining = seconds;
  while (remaining > 1e-9) {
    final step = remaining > DoodleTowerLayer.maxStep
        ? DoodleTowerLayer.maxStep
        : remaining;
    game.update(step);
    remaining -= step;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<DoodleForgeGame> pumpGame(
    WidgetTester tester, {
    required GameSessionCubit cubit,
  }) async {
    await tester.binding.setSurfaceSize(const Size(800, 400));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final game = DoodleForgeGame(sessionCubit: cubit, audio: SilentGameAudio());
    await tester.pumpWidget(MaterialApp(home: GameWidget(game: game)));
    await tester.pump();
    // Sprite.load uses real async; the widget tester clock is fake.
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 200)),
    );
    await tester.pump();
    game.pauseEngine();
    return game;
  }

  /// Confirms a pick and lets the bloc stream reach the Flame layer.
  Future<void> confirm(
    WidgetTester tester,
    GameSessionCubit cubit,
    int index,
  ) async {
    cubit.selectCandidate(index);
    await tester.pump();
  }

  Future<void> waitForTower(
    WidgetTester tester,
    DoodleForgeGame game,
    DoodleTowerLayer layer,
    GridPoint cell,
  ) async {
    await tester.runAsync(() async {
      for (var i = 0; i < 40; i++) {
        if (layer.spriteAt(cell) != null) return;
        await Future<void>.delayed(const Duration(milliseconds: 16));
      }
    });
    game.update(0);
    await tester.pump();
    expect(
      layer.spriteAt(cell),
      isNotNull,
      reason: 'tower never appeared at $cell',
    );
  }

  testWidgets('confirmed tower lands on the selected pad', (tester) async {
    final cubit = _SeededSessionCubit(
      initial: const GameSessionState(
        phase: RoundPhase.result,
        candidates: _threeGuesses,
        selectedCell: _pad,
      ),
    );
    addTearDown(cubit.close);

    final game = await pumpGame(tester, cubit: cubit);
    await confirm(tester, cubit, 0);
    final layer = _layerOf(game);
    await waitForTower(tester, game, layer, _pad);

    final map = _mapOf(game);
    final rest = map.cellCenter(_pad) + DoodleTowerLayer.restOffset;
    // Tower sprites live in the board tree so iso depth sorts them.
    expect(layer.spriteAt(_pad)!.parent, same(map));
    expect(layer.spriteAt(_pad)!.position.x, closeTo(rest.x, 1e-3));

    _advance(game, DoodleTowerLayer.dropDuration);
    game.update(0);
    await tester.pump();

    expect(layer.spriteAt(_pad)!.position.y, closeTo(rest.y, 1.5));
    expect(
      layer.spriteAt(_pad)!.priority,
      (_pad.row + _pad.col) * MapGeometry.depthPriorityStep + 1,
    );
  });

  testWidgets('placing on another pad keeps the previous tower', (
    tester,
  ) async {
    final cubit = _SeededSessionCubit(
      initial: GameSessionState(
        phase: RoundPhase.result,
        candidates: _threeGuesses,
        selectedCell: _pad,
        placements: {_pad: 'circle'},
      ),
    );
    addTearDown(cubit.close);

    final game = await pumpGame(tester, cubit: cubit);
    final layer = _layerOf(game);
    await waitForTower(tester, game, layer, _pad);
    _advance(game, DoodleTowerLayer.dropDuration);
    game.update(0);
    await tester.pump();

    cubit.selectCell(_otherPad);
    await confirm(tester, cubit, 1);
    await waitForTower(tester, game, layer, _otherPad);

    final map = _mapOf(game);
    expect(layer.placedSprites, hasLength(2));
    expect(layer.spriteAt(_pad), isNotNull);
    expect(layer.spriteAt(_otherPad), isNotNull);
    // The first tower is untouched.
    expect(
      layer.spriteAt(_pad)!.position.y,
      closeTo(map.cellCenter(_pad).y + DoodleTowerLayer.restOffset.y, 1.5),
    );
    expect(
      layer.spriteAt(_otherPad)!.position.y,
      lessThan(
        map.cellCenter(_otherPad).y + DoodleTowerLayer.restOffset.y - 50,
      ),
      reason: 'the new tower drops from above',
    );
  });

  testWidgets('placing on an occupied pad replaces only that tower', (
    tester,
  ) async {
    final cubit = _SeededSessionCubit(
      initial: GameSessionState(
        phase: RoundPhase.result,
        candidates: _threeGuesses,
        selectedCell: _pad,
        placements: {_pad: 'circle'},
      ),
    );
    addTearDown(cubit.close);

    final game = await pumpGame(tester, cubit: cubit);
    final layer = _layerOf(game);
    await waitForTower(tester, game, layer, _pad);
    final previous = layer.spriteAt(_pad);

    await confirm(tester, cubit, 1);
    await waitForTower(tester, game, layer, _pad);

    expect(layer.placedSprites, hasLength(1));
    expect(layer.spriteAt(_pad), isNot(same(previous)));
    expect(cubit.state.placements[_pad], 'square');
  });

  testWidgets('new stroke keeps placed towers', (tester) async {
    final cubit = _SeededSessionCubit(
      initial: const GameSessionState(
        phase: RoundPhase.result,
        candidates: _threeGuesses,
        selectedCell: _pad,
      ),
    );
    addTearDown(cubit.close);

    final game = await pumpGame(tester, cubit: cubit);
    await confirm(tester, cubit, 0);
    final layer = _layerOf(game);
    await waitForTower(tester, game, layer, _pad);

    cubit.onStrokeStart();
    game.update(0);
    await tester.pump();

    expect(layer.spriteAt(_pad), isNotNull);
    expect(cubit.state.prediction, isNull);
    expect(cubit.state.placements[_pad], 'circle');
  });

  testWidgets('confirmed pick starts above the rest pose', (tester) async {
    final cubit = _SeededSessionCubit(
      initial: const GameSessionState(
        phase: RoundPhase.result,
        candidates: _threeGuesses,
        selectedCell: _pad,
      ),
    );
    addTearDown(cubit.close);

    final game = await pumpGame(tester, cubit: cubit);
    await confirm(tester, cubit, 0);
    final layer = _layerOf(game);
    await waitForTower(tester, game, layer, _pad);

    final rest = _mapOf(game).cellCenter(_pad) + DoodleTowerLayer.restOffset;
    expect(layer.spriteAt(_pad)!.position.y, lessThan(rest.y - 50));
    expect(layer.dustPuffs, isEmpty);
  });

  testWidgets('drop lands at rest and spawns a dust puff', (tester) async {
    final cubit = _SeededSessionCubit(
      initial: const GameSessionState(
        phase: RoundPhase.result,
        candidates: _threeGuesses,
        selectedCell: _pad,
      ),
    );
    addTearDown(cubit.close);

    final game = await pumpGame(tester, cubit: cubit);
    await confirm(tester, cubit, 1);
    final layer = _layerOf(game);
    await waitForTower(tester, game, layer, _pad);

    _advance(game, DoodleTowerLayer.dropDuration);
    // Landing add() is queued until the next lifecycle pass.
    game.update(0);
    await tester.pump();

    final rest = _mapOf(game).cellCenter(_pad) + DoodleTowerLayer.restOffset;
    expect(layer.spriteAt(_pad)!.position.y, closeTo(rest.y, 1.5));
    expect(layer.dustPuffs, isNotEmpty);

    _advance(game, landingDustLifespan + 0.05);
    game.update(0);
    await tester.pump();
    expect(layer.dustPuffs, isEmpty);
  });

  testWidgets('replacing mid-drop removes the old sprite', (tester) async {
    final cubit = _SeededSessionCubit(
      initial: const GameSessionState(
        phase: RoundPhase.result,
        candidates: _threeGuesses,
        selectedCell: _pad,
      ),
    );
    addTearDown(cubit.close);

    final game = await pumpGame(tester, cubit: cubit);
    await confirm(tester, cubit, 0);
    final layer = _layerOf(game);
    await waitForTower(tester, game, layer, _pad);

    _advance(game, DoodleTowerLayer.dropDuration / 2);
    await tester.pump();
    expect(layer.spriteAt(_pad), isNotNull);

    await confirm(tester, cubit, 1);
    await waitForTower(tester, game, layer, _pad);

    expect(layer.placedSprites, hasLength(1));
  });

  testWidgets('second drop after idle still takes the full duration', (
    tester,
  ) async {
    final cubit = _SeededSessionCubit(
      initial: const GameSessionState(
        phase: RoundPhase.result,
        candidates: _threeGuesses,
        selectedCell: _pad,
      ),
    );
    addTearDown(cubit.close);

    final game = await pumpGame(tester, cubit: cubit);
    final layer = _layerOf(game);

    await confirm(tester, cubit, 0);
    await waitForTower(tester, game, layer, _pad);
    _advance(game, DoodleTowerLayer.dropDuration);
    game.update(0);
    await tester.pump();

    _advance(game, 2);

    await confirm(tester, cubit, 1);
    await waitForTower(tester, game, layer, _pad);
    final rest = _mapOf(game).cellCenter(_pad) + DoodleTowerLayer.restOffset;
    expect(layer.spriteAt(_pad)!.position.y, lessThan(rest.y - 50));

    _advance(game, 0.05);
    expect(layer.spriteAt(_pad)!.position.y, lessThan(rest.y - 50));

    _advance(game, DoodleTowerLayer.dropDuration);
    game.update(0);
    await tester.pump();
    expect(layer.spriteAt(_pad)!.position.y, closeTo(rest.y, 1.5));
  });

  testWidgets('a hitch frame does not finish the drop', (tester) async {
    final cubit = _SeededSessionCubit(
      initial: const GameSessionState(
        phase: RoundPhase.result,
        candidates: _threeGuesses,
        selectedCell: _pad,
      ),
    );
    addTearDown(cubit.close);

    final game = await pumpGame(tester, cubit: cubit);
    await confirm(tester, cubit, 0);
    final layer = _layerOf(game);
    await waitForTower(tester, game, layer, _pad);

    game.update(2);
    final rest = _mapOf(game).cellCenter(_pad) + DoodleTowerLayer.restOffset;
    expect(layer.spriteAt(_pad)!.position.y, lessThan(rest.y - 50));
  });

  testWidgets('empty placements leave the layer empty', (tester) async {
    final cubit = _SeededSessionCubit(
      initial: const GameSessionState(
        phase: RoundPhase.result,
        candidates: _threeGuesses,
        selectedCell: _pad,
      ),
    );
    addTearDown(cubit.close);

    final game = await pumpGame(tester, cubit: cubit);
    game.update(0);
    await tester.pump();

    expect(_layerOf(game).placedSprites, isEmpty);
    expect(tester.takeException(), isNull);
  });

  group('landing impact', () {
    testWidgets('a finished drop plays one impact with the dust', (
      tester,
    ) async {
      final cubit = _SeededSessionCubit(
        initial: const GameSessionState(
          phase: RoundPhase.result,
          candidates: _threeGuesses,
          selectedCell: _pad,
        ),
      );
      addTearDown(cubit.close);

      final game = await pumpGame(tester, cubit: cubit);
      final audio = game.audio as SilentGameAudio;
      final layer = _layerOf(game);

      await confirm(tester, cubit, 0);
      await waitForTower(tester, game, layer, _pad);
      expect(audio.structureLandCount, 0, reason: 'still falling');

      _advance(game, DoodleTowerLayer.dropDuration);
      game.update(0);
      await tester.pump();

      expect(layer.dustPuffs, isNotEmpty);
      expect(audio.structureLandCount, 1);
    });

    testWidgets('a stale drop that never lands stays silent', (tester) async {
      final cubit = _SeededSessionCubit(
        initial: const GameSessionState(
          phase: RoundPhase.result,
          candidates: _threeGuesses,
          selectedCell: _pad,
        ),
      );
      addTearDown(cubit.close);

      final game = await pumpGame(tester, cubit: cubit);
      final audio = game.audio as SilentGameAudio;
      final layer = _layerOf(game);

      await confirm(tester, cubit, 0);
      await waitForTower(tester, game, layer, _pad);
      _advance(game, DoodleTowerLayer.dropDuration / 2);

      // The pad is replaced mid-drop: only the second tower reaches the floor.
      await confirm(tester, cubit, 1);
      await waitForTower(tester, game, layer, _pad);
      _advance(game, DoodleTowerLayer.dropDuration);
      game.update(0);
      await tester.pump();

      expect(layer.placedSprites, hasLength(1));
      expect(audio.structureLandCount, 1);
    });

    testWidgets('towers landing on the same frame cap to one impact', (
      tester,
    ) async {
      final cubit = _SeededSessionCubit(
        initial: GameSessionState(
          phase: RoundPhase.ready,
          placements: {_pad: 'circle', _otherPad: 'square'},
        ),
      );
      addTearDown(cubit.close);

      final game = await pumpGame(tester, cubit: cubit);
      final audio = game.audio as SilentGameAudio;
      final layer = _layerOf(game);

      await waitForTower(tester, game, layer, _pad);
      await waitForTower(tester, game, layer, _otherPad);
      _advance(game, DoodleTowerLayer.dropDuration);
      game.update(0);
      await tester.pump();

      expect(layer.placedSprites, hasLength(2));
      expect(
        audio.structureLandCount,
        1,
        reason: 'two identical impacts on one frame would clip the mix',
      );
    });
  });
}
