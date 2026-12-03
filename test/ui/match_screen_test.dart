import 'dart:typed_data';

import 'package:doodle_forge/game/doodle_forge_game.dart';
import 'package:doodle_forge/game/game_audio.dart';
import 'package:doodle_forge/game/game_session.dart';
import 'package:doodle_forge/game/map_layout.dart';
import 'package:doodle_forge/game/stroke_store.dart';
import 'package:doodle_forge/recognition/quickdraw_classifier.dart';
import 'package:doodle_forge/ui/match_screen.dart';
import 'package:flame/game.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const _circle = Prediction(label: 'circle', confidence: 0.91);
const _square = Prediction(label: 'square', confidence: 0.05);
const _triangle = Prediction(label: 'triangle', confidence: 0.02);
const _unmapped = Prediction(label: 'not_a_doodle', confidence: 0.40);

const _threeGuesses = [_circle, _square, _triangle];
const _pad = GridPoint(10, 3);

/// Stub classifier so widget tests never load TFLite.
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

/// Cubit that can be seeded into a known phase for layout tests.
class _SeededSessionCubit extends GameSessionCubit {
  _SeededSessionCubit({required GameSessionState initial, StrokeStore? strokes})
    : super(classifier: _FakeClassifier(), strokes: strokes ?? StrokeStore()) {
    emit(initial);
  }
}

/// Stub classifier whose top pick is a cannon (an attack tower).
class _CannonClassifier extends _FakeClassifier {
  @override
  List<Prediction> predict(Float32List pixels, {int topK = 3}) {
    return const [
      Prediction(label: 'cannon', confidence: 0.92),
      Prediction(label: 'sword', confidence: 0.05),
      Prediction(label: 'circle', confidence: 0.02),
    ].take(topK).toList(growable: false);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<void> pumpMatch(
    WidgetTester tester, {
    required Size surface,
    required GameSessionCubit cubit,
    DoodleForgeGame? game,
  }) async {
    await tester.binding.setSurfaceSize(surface);
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      MaterialApp(
        home: MatchScreen(
          sessionCubit: cubit,
          // Tests never touch a real audio plugin: the map mounts with a
          // silent backend unless a test brings its own game.
          game:
              game ??
              DoodleForgeGame(sessionCubit: cubit, audio: SilentGameAudio()),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
  }

  testWidgets('phone landscape shows map and drawing zone together', (
    tester,
  ) async {
    final cubit = _SeededSessionCubit(
      initial: const GameSessionState(phase: RoundPhase.ready),
    );
    addTearDown(cubit.close);

    await pumpMatch(tester, surface: const Size(800, 360), cubit: cubit);

    expect(tester.takeException(), isNull);
    expect(find.byKey(const Key('match_map')), findsOneWidget);
    expect(find.byKey(const Key('match_drawing_canvas')), findsOneWidget);
    expect(find.byKey(const Key('match_clear')), findsNothing);
    expect(find.text('Forge'), findsNothing);
    expect(find.byKey(const Key('match_hud_hint')), findsNothing);
    expect(find.byKey(const Key('match_prediction_picker')), findsNothing);
    expect(find.byKey(const Key('match_place_hint')), findsOneWidget);
  });

  testWidgets('tablet landscape renders top-3 prediction picker', (
    tester,
  ) async {
    final cubit = _SeededSessionCubit(
      initial: const GameSessionState(
        phase: RoundPhase.result,
        candidates: _threeGuesses,
      ),
    );
    addTearDown(cubit.close);

    await pumpMatch(tester, surface: const Size(1280, 800), cubit: cubit);

    expect(tester.takeException(), isNull);
    expect(find.byKey(const Key('match_prediction_picker')), findsOneWidget);
    expect(find.byKey(const Key('match_picker_option_0')), findsOneWidget);
    expect(find.byKey(const Key('match_picker_option_1')), findsOneWidget);
    expect(find.byKey(const Key('match_picker_option_2')), findsOneWidget);
    expect(find.text('Circle'), findsOneWidget);
    expect(find.text('Square'), findsOneWidget);
    expect(find.text('Triangle'), findsOneWidget);
    expect(find.textContaining('%'), findsNothing);
    expect(find.text('Bomb'), findsNothing);
    expect(find.textContaining('Lives'), findsNothing);
  });

  testWidgets('tapping a mapped option confirms the selection', (tester) async {
    final cubit = _SeededSessionCubit(
      initial: const GameSessionState(
        phase: RoundPhase.result,
        candidates: _threeGuesses,
        selectedCell: _pad,
      ),
    );
    addTearDown(cubit.close);

    await pumpMatch(tester, surface: const Size(1280, 800), cubit: cubit);

    await tester.tap(find.byKey(const Key('match_picker_option_1')));
    await tester.pump();

    expect(cubit.state.prediction?.label, 'square');
    expect(find.byKey(const Key('match_prediction_picker')), findsOneWidget);
  });

  testWidgets('tapping an unmapped option does not select it', (tester) async {
    final cubit = _SeededSessionCubit(
      initial: const GameSessionState(
        phase: RoundPhase.result,
        candidates: [_circle, _unmapped, _triangle],
        selectedCell: _pad,
      ),
    );
    addTearDown(cubit.close);

    await pumpMatch(tester, surface: const Size(1280, 800), cubit: cubit);

    await tester.tap(find.byKey(const Key('match_picker_option_1')));
    await tester.pump();
    expect(cubit.state.prediction, isNull);

    await tester.tap(find.byKey(const Key('match_picker_option_0')));
    await tester.pump();
    expect(cubit.state.prediction?.label, 'circle');
  });

  testWidgets('map fills its whole panel edge to edge', (tester) async {
    final cubit = _SeededSessionCubit(
      initial: const GameSessionState(phase: RoundPhase.ready),
    );
    addTearDown(cubit.close);

    await pumpMatch(tester, surface: const Size(1280, 800), cubit: cubit);

    final panelRect = tester.getRect(find.byKey(const Key('match_map_panel')));
    final mapRect = tester.getRect(find.byKey(const Key('match_map')));

    expect(mapRect, panelRect);
    // No dark gutter: the grass reaches the top-left screen edges, and the
    // panel runs full height up to the drawing panel.
    expect(mapRect.left, 0);
    expect(mapRect.top, 0);
    expect(mapRect.bottom, 800);
    expect(mapRect.right, 1280 - 360);
  });

  testWidgets('picker waits for a pad before confirming', (tester) async {
    final cubit = _SeededSessionCubit(
      initial: const GameSessionState(
        phase: RoundPhase.result,
        candidates: _threeGuesses,
      ),
    );
    addTearDown(cubit.close);

    await pumpMatch(tester, surface: const Size(1280, 800), cubit: cubit);

    expect(find.byKey(const Key('match_place_hint')), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.tap(find.byKey(const Key('match_picker_option_0')));
    await tester.pump();
    expect(cubit.state.prediction, isNull);
  });

  testWidgets('selecting a pad hides the hint and enables the picker', (
    tester,
  ) async {
    final cubit = _SeededSessionCubit(
      initial: const GameSessionState(
        phase: RoundPhase.result,
        candidates: _threeGuesses,
      ),
    );
    addTearDown(cubit.close);

    await pumpMatch(tester, surface: const Size(1280, 800), cubit: cubit);
    expect(find.byKey(const Key('match_place_hint')), findsOneWidget);

    cubit.selectCell(_pad);
    await tester.pump();

    expect(find.byKey(const Key('match_place_hint')), findsNothing);

    await tester.tap(find.byKey(const Key('match_picker_option_0')));
    await tester.pump();
    expect(cubit.state.prediction?.label, 'circle');
  });

  testWidgets('new stroke dismisses the picker', (tester) async {
    final cubit = _SeededSessionCubit(
      initial: const GameSessionState(
        phase: RoundPhase.result,
        candidates: _threeGuesses,
        prediction: _circle,
      ),
    );
    addTearDown(cubit.close);

    await pumpMatch(tester, surface: const Size(1280, 800), cubit: cubit);
    expect(find.byKey(const Key('match_prediction_picker')), findsOneWidget);

    cubit.onStrokeStart();
    await tester.pump();

    expect(find.byKey(const Key('match_prediction_picker')), findsNothing);
    expect(cubit.state.candidates, isEmpty);
    expect(cubit.state.prediction, isNull);
  });

  testWidgets('HUD shows one heart per remaining base life', (tester) async {
    final cubit = _SeededSessionCubit(
      initial: const GameSessionState(phase: RoundPhase.ready, lives: 3),
    );
    addTearDown(cubit.close);

    await pumpMatch(tester, surface: const Size(800, 360), cubit: cubit);

    expect(find.byKey(const Key('match_hud')), findsOneWidget);
    for (var i = 0; i < initialBaseLives; i++) {
      final icon = tester.widget<Icon>(find.byKey(Key('match_life_$i')));
      expect(
        icon.icon,
        i < 3 ? Icons.favorite : Icons.favorite_border,
        reason: 'heart $i must match the remaining lives',
      );
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('HUD fits the narrowest panel without overflow', (tester) async {
    final cubit = _SeededSessionCubit(
      initial: const GameSessionState(
        phase: RoundPhase.ready,
        lives: 2,
        wave: 7,
        waveActive: true,
      ),
    );
    addTearDown(cubit.close);

    await pumpMatch(tester, surface: const Size(640, 360), cubit: cubit);

    expect(tester.takeException(), isNull);
    expect(find.byKey(const Key('match_hud')), findsOneWidget);
    expect(find.byKey(const Key('match_life_4')), findsOneWidget);
    expect(find.text('Wave 7'), findsOneWidget);
  });

  testWidgets('zero lives shows the defeat banner and play again resets', (
    tester,
  ) async {
    final cubit = _SeededSessionCubit(
      initial: const GameSessionState(phase: RoundPhase.ready, lives: 0),
    );
    addTearDown(cubit.close);

    await pumpMatch(tester, surface: const Size(800, 360), cubit: cubit);

    expect(find.byKey(const Key('match_defeat_banner')), findsOneWidget);
    expect(find.text('Base lost'), findsOneWidget);

    await tester.tap(find.byKey(const Key('match_play_again')));
    await tester.pump();

    expect(cubit.state.lives, initialBaseLives);
    expect(cubit.state.isLost, isFalse);
    expect(find.byKey(const Key('match_defeat_banner')), findsNothing);
  });

  testWidgets('a won match shows the victory banner and play again resets', (
    tester,
  ) async {
    final cubit = _SeededSessionCubit(
      initial: const GameSessionState(
        phase: RoundPhase.ready,
        wave: 1,
        won: true,
      ),
    );
    addTearDown(cubit.close);

    await pumpMatch(tester, surface: const Size(800, 360), cubit: cubit);

    expect(find.byKey(const Key('match_victory_banner')), findsOneWidget);
    expect(find.text('Victory'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.tap(find.byKey(const Key('match_play_again_win')));
    await tester.pump();

    expect(cubit.state.isWon, isFalse);
    expect(cubit.state.wave, 0);
    expect(find.byKey(const Key('match_victory_banner')), findsNothing);
  });

  testWidgets('idle 850ms recognizes then clears canvas, keeps candidates', (
    tester,
  ) async {
    final strokes = StrokeStore();
    final cubit = GameSessionCubit(
      classifier: _FakeClassifier(),
      strokes: strokes,
    );
    addTearDown(cubit.close);
    await cubit.loadModel();

    strokes.startStroke(const Offset(10, 10));
    strokes.extendStroke(const Offset(40, 40));
    strokes.endStroke();
    cubit.onStrokeEnd();

    expect(strokes.hasStrokes, isTrue);

    await tester.pump(const Duration(milliseconds: 850));
    await tester.pump(); // flush recognize microtasks

    expect(cubit.state.phase, RoundPhase.result);
    expect(cubit.state.candidates.map((c) => c.label), [
      'circle',
      'square',
      'triangle',
    ]);
    expect(cubit.state.prediction, isNull);
    expect(strokes.hasStrokes, isFalse);
  });

  testWidgets('slice works end to end: draw, place, wave, result', (
    tester,
  ) async {
    final cubit = GameSessionCubit(
      classifier: _CannonClassifier(),
      strokes: StrokeStore(),
      matchWaves: 1,
    );
    addTearDown(cubit.close);
    await cubit.loadModel();

    // Fast, simple wave so the slice is exercised, not the balance curve.
    final game = DoodleForgeGame(
      sessionCubit: cubit,
      audio: SilentGameAudio(),
      waveComposition: const ['grunt'],
      towerFireInterval: 0.2,
      withAmbientMotes: false,
    );

    await pumpMatch(
      tester,
      surface: const Size(800, 360),
      cubit: cubit,
      game: game,
    );

    // Draw a doodle and let the idle timer recognize it.
    cubit.strokes.startStroke(const Offset(10, 10));
    cubit.strokes.extendStroke(const Offset(60, 60));
    cubit.strokes.endStroke();
    cubit.onStrokeEnd();
    await tester.pump(const Duration(milliseconds: 900));
    await tester.pump();
    expect(cubit.state.phase, RoundPhase.result);

    // Pick the pad, then confirm the cannon on it.
    cubit.selectCell(_pad);
    await tester.pump();
    await tester.tap(find.byKey(const Key('match_picker_option_0')));
    await tester.pump();
    expect(cubit.state.placements[_pad], 'cannon');

    expect(
      tester.widget<GameWidget>(find.byKey(const Key('match_map'))).game,
      same(game),
    );
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 300)),
    );
    await tester.pump();
    game.pauseEngine();
    game.update(0);

    expect(game.towerCombat.towerCells, contains(_pad));

    // Run the match clock: the automatic wave walks into the cannon.
    var sawShot = false;
    for (var i = 0; i < 30 * 30 && !cubit.state.isOver; i++) {
      game.update(1 / 30);
      if (game.towerCombat.projectiles.isNotEmpty) sawShot = true;
    }
    await tester.pump();

    expect(sawShot, isTrue, reason: 'the cannon never fired');
    expect(cubit.state.lives, initialBaseLives);
    expect(cubit.state.isWon, isTrue);
    expect(find.byKey(const Key('match_victory_banner')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
