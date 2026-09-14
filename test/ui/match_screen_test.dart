import 'dart:typed_data';

import 'package:doodle_forge/game/game_session.dart';
import 'package:doodle_forge/game/stroke_store.dart';
import 'package:doodle_forge/recognition/quickdraw_classifier.dart';
import 'package:doodle_forge/ui/match_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Stub classifier so widget tests never load TFLite.
class _FakeClassifier implements QuickDrawClassifier {
  @override
  bool get isLoaded => true;

  @override
  Future<void> load() async {}

  @override
  List<Prediction> predict(Float32List pixels, {int topK = 3}) {
    return const [Prediction(label: 'circle', confidence: 0.91)];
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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<void> pumpMatch(
    WidgetTester tester, {
    required Size surface,
    required GameSessionCubit cubit,
  }) async {
    await tester.binding.setSurfaceSize(surface);
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      MaterialApp(home: MatchScreen(sessionCubit: cubit)),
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
  });

  testWidgets('tablet landscape renders prediction only', (tester) async {
    final cubit = _SeededSessionCubit(
      initial: const GameSessionState(
        phase: RoundPhase.result,
        prediction: Prediction(label: 'circle', confidence: 0.91),
      ),
    );
    addTearDown(cubit.close);

    await pumpMatch(tester, surface: const Size(1280, 800), cubit: cubit);

    expect(tester.takeException(), isNull);
    expect(find.byKey(const Key('match_hud_prediction')), findsOneWidget);
    expect(find.textContaining('circle'), findsOneWidget);
    expect(find.textContaining('91%'), findsOneWidget);
    expect(find.text('Bomb'), findsNothing);
    expect(find.textContaining('Lives'), findsNothing);
  });

  testWidgets('idle 850ms recognizes then clears canvas, keeps prediction', (
    tester,
  ) async {
    final strokes = StrokeStore();
    final cubit = GameSessionCubit(
      classifier: _FakeClassifier(),
      strokes: strokes,
    );
    addTearDown(cubit.close);
    // Skip loading — seed ready directly via a stub load.
    await cubit.loadModel();

    strokes.startStroke(const Offset(10, 10));
    strokes.extendStroke(const Offset(40, 40));
    strokes.endStroke();
    cubit.onStrokeEnd();

    expect(strokes.hasStrokes, isTrue);

    await tester.pump(const Duration(milliseconds: 850));
    await tester.pump(); // flush recognize microtasks

    expect(cubit.state.phase, RoundPhase.result);
    expect(cubit.state.prediction?.label, 'circle');
    expect(strokes.hasStrokes, isFalse);
  });
}
