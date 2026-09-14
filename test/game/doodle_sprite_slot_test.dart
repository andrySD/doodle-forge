import 'dart:typed_data';

import 'package:doodle_forge/game/doodle_forge_game.dart';
import 'package:doodle_forge/game/game_session.dart';
import 'package:doodle_forge/game/landing_dust.dart';
import 'package:doodle_forge/game/stroke_store.dart';
import 'package:doodle_forge/recognition/quickdraw_classifier.dart';
import 'package:flame/game.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const _circle = Prediction(label: 'circle', confidence: 0.91);
const _square = Prediction(label: 'square', confidence: 0.05);
const _triangle = Prediction(label: 'triangle', confidence: 0.02);
const _unmapped = Prediction(label: 'not_a_doodle', confidence: 0.40);

const _threeGuesses = [_circle, _square, _triangle];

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

DoodleSpriteSlot _slotOf(DoodleForgeGame game) {
  return game.world.descendants().whereType<DoodleSpriteSlot>().single;
}

void _advance(DoodleForgeGame game, double seconds) {
  var remaining = seconds;
  while (remaining > 1e-9) {
    final step = remaining > DoodleSpriteSlot.maxStep
        ? DoodleSpriteSlot.maxStep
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

    final game = DoodleForgeGame(sessionCubit: cubit);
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

  Future<void> waitForSprite(
    WidgetTester tester,
    DoodleForgeGame game,
    DoodleSpriteSlot slot,
  ) async {
    await tester.runAsync(() async {
      for (var i = 0; i < 40; i++) {
        if (slot.placedSprite != null) return;
        await Future<void>.delayed(const Duration(milliseconds: 16));
      }
    });
    game.update(0);
    await tester.pump();
    expect(
      slot.placedSprite,
      isNotNull,
      reason: 'placed sprite never appeared',
    );
  }

  testWidgets('confirmed pick starts above the rest pose', (tester) async {
    final cubit = _SeededSessionCubit(
      initial: const GameSessionState(
        phase: RoundPhase.result,
        candidates: _threeGuesses,
      ),
    );
    addTearDown(cubit.close);

    final game = await pumpGame(tester, cubit: cubit);
    cubit.selectCandidate(0);
    final slot = _slotOf(game);
    await waitForSprite(tester, game, slot);

    expect(
      slot.placedSprite!.position.y,
      lessThan(DoodleSpriteSlot.restOffset.y - 50),
    );
    expect(slot.dustPuffs, isEmpty);
  });

  testWidgets('drop lands at rest and spawns a dust puff', (tester) async {
    final cubit = _SeededSessionCubit(
      initial: const GameSessionState(
        phase: RoundPhase.result,
        candidates: _threeGuesses,
      ),
    );
    addTearDown(cubit.close);

    final game = await pumpGame(tester, cubit: cubit);
    cubit.selectCandidate(1);
    final slot = _slotOf(game);
    await waitForSprite(tester, game, slot);

    _advance(game, DoodleSpriteSlot.dropDuration);
    // Landing add() is queued until the next lifecycle pass.
    game.update(0);
    await tester.pump();

    expect(
      slot.placedSprite!.position.y,
      closeTo(DoodleSpriteSlot.restOffset.y, 1.5),
    );
    expect(slot.dustPuffs, isNotEmpty);

    _advance(game, landingDustLifespan + 0.05);
    game.update(0);
    await tester.pump();
    expect(slot.dustPuffs, isEmpty);
  });

  testWidgets('clear mid-drop removes sprite and dust', (tester) async {
    final cubit = _SeededSessionCubit(
      initial: const GameSessionState(
        phase: RoundPhase.result,
        candidates: _threeGuesses,
      ),
    );
    addTearDown(cubit.close);

    final game = await pumpGame(tester, cubit: cubit);
    cubit.selectCandidate(0);
    final slot = _slotOf(game);
    await waitForSprite(tester, game, slot);

    _advance(game, DoodleSpriteSlot.dropDuration / 2);
    await tester.pump();
    expect(slot.placedSprite, isNotNull);

    cubit.onStrokeStart();
    game.update(0);
    await tester.pump();

    expect(slot.placedSprite, isNull);
    expect(slot.dustPuffs, isEmpty);
  });

  testWidgets('second drop after idle still takes the full duration', (
    tester,
  ) async {
    final cubit = _SeededSessionCubit(
      initial: const GameSessionState(
        phase: RoundPhase.result,
        candidates: _threeGuesses,
      ),
    );
    addTearDown(cubit.close);

    final game = await pumpGame(tester, cubit: cubit);
    final slot = _slotOf(game);

    cubit.selectCandidate(0);
    await waitForSprite(tester, game, slot);
    _advance(game, DoodleSpriteSlot.dropDuration);
    game.update(0);
    await tester.pump();

    _advance(game, 2);

    cubit.selectCandidate(1);
    await waitForSprite(tester, game, slot);
    expect(
      slot.placedSprite!.position.y,
      lessThan(DoodleSpriteSlot.restOffset.y - 50),
    );

    _advance(game, 0.05);
    expect(
      slot.placedSprite!.position.y,
      lessThan(DoodleSpriteSlot.restOffset.y - 50),
    );

    _advance(game, DoodleSpriteSlot.dropDuration);
    game.update(0);
    await tester.pump();
    expect(
      slot.placedSprite!.position.y,
      closeTo(DoodleSpriteSlot.restOffset.y, 1.5),
    );
  });

  testWidgets('a hitch frame does not finish the drop', (tester) async {
    final cubit = _SeededSessionCubit(
      initial: const GameSessionState(
        phase: RoundPhase.result,
        candidates: _threeGuesses,
      ),
    );
    addTearDown(cubit.close);

    final game = await pumpGame(tester, cubit: cubit);
    cubit.selectCandidate(0);
    final slot = _slotOf(game);
    await waitForSprite(tester, game, slot);

    game.update(2);
    expect(
      slot.placedSprite!.position.y,
      lessThan(DoodleSpriteSlot.restOffset.y - 50),
    );
  });

  testWidgets('unmapped prediction does not spawn a sprite', (tester) async {
    final cubit = _SeededSessionCubit(
      initial: const GameSessionState(
        phase: RoundPhase.result,
        candidates: [_unmapped],
        prediction: _unmapped,
      ),
    );
    addTearDown(cubit.close);

    final game = await pumpGame(tester, cubit: cubit);
    game.update(0);
    await tester.pump();

    expect(tester.takeException(), isNull);
    expect(_slotOf(game).placedSprite, isNull);
    expect(_slotOf(game).dustPuffs, isEmpty);
  });

  testWidgets('null prediction leaves the slot empty', (tester) async {
    final cubit = _SeededSessionCubit(
      initial: const GameSessionState(
        phase: RoundPhase.result,
        candidates: _threeGuesses,
      ),
    );
    addTearDown(cubit.close);

    final game = await pumpGame(tester, cubit: cubit);
    expect(_slotOf(game).placedSprite, isNull);
    expect(tester.takeException(), isNull);
  });
}
