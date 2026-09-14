import 'dart:typed_data';

import 'package:doodle_forge/game/game_session.dart';
import 'package:doodle_forge/game/stroke_store.dart';
import 'package:doodle_forge/recognition/quickdraw_classifier.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeClassifier implements QuickDrawClassifier {
  _FakeClassifier({this.results = _defaultResults});

  static const _defaultResults = [
    Prediction(label: 'circle', confidence: 0.91),
    Prediction(label: 'square', confidence: 0.05),
    Prediction(label: 'triangle', confidence: 0.02),
  ];

  final List<Prediction> results;
  int? lastTopK;

  @override
  bool get isLoaded => true;

  @override
  Future<void> load() async {}

  @override
  List<Prediction> predict(Float32List pixels, {int topK = 3}) {
    lastTopK = topK;
    return results.take(topK).toList(growable: false);
  }

  @override
  void dispose() {}
}

void _paintStroke(StrokeStore strokes) {
  strokes.startStroke(const Offset(10, 10));
  strokes.extendStroke(const Offset(40, 40));
  strokes.endStroke();
}

void main() {
  test('recognize stores top-3 candidates without selecting', () async {
    final strokes = StrokeStore();
    final classifier = _FakeClassifier();
    final cubit = GameSessionCubit(classifier: classifier, strokes: strokes);
    addTearDown(cubit.close);
    await cubit.loadModel();

    _paintStroke(strokes);
    await cubit.recognize();

    expect(classifier.lastTopK, 3);
    expect(cubit.state.phase, RoundPhase.result);
    expect(cubit.state.candidates.map((c) => c.label), [
      'circle',
      'square',
      'triangle',
    ]);
    expect(cubit.state.prediction, isNull);
  });

  test('empty classifier results do not throw or auto-select', () async {
    final strokes = StrokeStore();
    final cubit = GameSessionCubit(
      classifier: _FakeClassifier(results: const []),
      strokes: strokes,
    );
    addTearDown(cubit.close);
    await cubit.loadModel();

    _paintStroke(strokes);
    await cubit.recognize();

    expect(cubit.state.phase, RoundPhase.result);
    expect(cubit.state.candidates, isEmpty);
    expect(cubit.state.prediction, isNull);
  });

  test('selectCandidate confirms a mapped option', () async {
    final strokes = StrokeStore();
    final cubit = GameSessionCubit(
      classifier: _FakeClassifier(),
      strokes: strokes,
    );
    addTearDown(cubit.close);
    await cubit.loadModel();

    _paintStroke(strokes);
    await cubit.recognize();
    cubit.selectCandidate(1);

    expect(cubit.state.prediction?.label, 'square');
    expect(cubit.state.candidates, hasLength(3));
  });

  test(
    'selectCandidate ignores invalid index, unmapped labels, and wrong phase',
    () async {
      final strokes = StrokeStore();
      final cubit = GameSessionCubit(
        classifier: _FakeClassifier(
          results: const [
            Prediction(label: 'circle', confidence: 0.80),
            Prediction(label: 'not_a_doodle', confidence: 0.15),
            Prediction(label: 'triangle', confidence: 0.05),
          ],
        ),
        strokes: strokes,
      );
      addTearDown(cubit.close);
      await cubit.loadModel();

      cubit.selectCandidate(0);
      expect(cubit.state.prediction, isNull);

      _paintStroke(strokes);
      await cubit.recognize();

      cubit.selectCandidate(-1);
      cubit.selectCandidate(99);
      cubit.selectCandidate(1);
      expect(cubit.state.prediction, isNull);

      cubit.selectCandidate(0);
      expect(cubit.state.prediction?.label, 'circle');
    },
  );

  test('onStrokeStart clears candidates and selection', () async {
    final strokes = StrokeStore();
    final cubit = GameSessionCubit(
      classifier: _FakeClassifier(),
      strokes: strokes,
    );
    addTearDown(cubit.close);
    await cubit.loadModel();

    _paintStroke(strokes);
    await cubit.recognize();
    cubit.selectCandidate(0);
    expect(cubit.state.prediction, isNotNull);

    cubit.onStrokeStart();

    expect(cubit.state.phase, RoundPhase.ready);
    expect(cubit.state.candidates, isEmpty);
    expect(cubit.state.prediction, isNull);
  });
}
