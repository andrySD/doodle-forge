import 'dart:typed_data';

import 'package:doodle_forge/game/game_session.dart';
import 'package:doodle_forge/game/map_layout.dart';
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

  test(
    'selectCandidate confirms a mapped option on the selected pad',
    () async {
      final strokes = StrokeStore();
      final cubit = GameSessionCubit(
        classifier: _FakeClassifier(),
        strokes: strokes,
      );
      addTearDown(cubit.close);
      await cubit.loadModel();

      _paintStroke(strokes);
      await cubit.recognize();
      cubit.selectCell(const GridPoint(10, 3));
      cubit.selectCandidate(1);

      expect(cubit.state.prediction?.label, 'square');
      expect(cubit.state.placements[const GridPoint(10, 3)], 'square');
      expect(cubit.state.candidates, hasLength(3));
    },
  );

  test('selectCandidate without a selected pad is ignored', () async {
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

    expect(cubit.state.prediction, isNull);
  });

  test('selectCell accepts only buildable tower pads', () async {
    final cubit = GameSessionCubit(
      classifier: _FakeClassifier(),
      strokes: StrokeStore(),
    );
    addTearDown(cubit.close);

    // Path cell, ground cell and out-of-bounds cell all reject.
    cubit.selectCell(MapLayout.v1.spawn);
    expect(cubit.state.selectedCell, isNull);

    cubit.selectCell(const GridPoint(0, 0));
    expect(cubit.state.selectedCell, isNull);

    cubit.selectCell(const GridPoint(99, 99));
    expect(cubit.state.selectedCell, isNull);

    cubit.selectCell(MapLayout.v1.towerPads.first);
    expect(cubit.state.selectedCell, MapLayout.v1.towerPads.first);

    cubit.selectCell(MapLayout.v1.towerPads.last);
    expect(cubit.state.selectedCell, MapLayout.v1.towerPads.last);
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

      cubit.selectCell(const GridPoint(10, 3));

      cubit.selectCandidate(-1);
      cubit.selectCandidate(99);
      cubit.selectCandidate(1);
      expect(cubit.state.prediction, isNull);

      cubit.selectCandidate(0);
      expect(cubit.state.prediction?.label, 'circle');
    },
  );

  test('onStrokeStart clears candidates and the confirmed pick', () async {
    final strokes = StrokeStore();
    final cubit = GameSessionCubit(
      classifier: _FakeClassifier(),
      strokes: strokes,
    );
    addTearDown(cubit.close);
    await cubit.loadModel();

    _paintStroke(strokes);
    await cubit.recognize();
    cubit.selectCell(const GridPoint(10, 3));
    cubit.selectCandidate(0);
    expect(cubit.state.prediction, isNotNull);

    cubit.onStrokeStart();

    expect(cubit.state.phase, RoundPhase.ready);
    expect(cubit.state.candidates, isEmpty);
    expect(cubit.state.prediction, isNull);
    // Towers already placed survive the new stroke.
    expect(cubit.state.placements[const GridPoint(10, 3)], 'circle');
    // The pad stays selected: the player picked the spot before drawing.
    expect(cubit.state.selectedCell, const GridPoint(10, 3));
  });

  test('placements accumulate and replace only their own cell', () async {
    final strokes = StrokeStore();
    final cubit = GameSessionCubit(
      classifier: _FakeClassifier(),
      strokes: strokes,
    );
    addTearDown(cubit.close);
    await cubit.loadModel();

    _paintStroke(strokes);
    await cubit.recognize();

    cubit.selectCell(const GridPoint(10, 3));
    cubit.selectCandidate(0);
    expect(cubit.state.placements, hasLength(1));

    cubit.selectCell(const GridPoint(11, 9));
    cubit.selectCandidate(1);
    expect(cubit.state.placements, hasLength(2));
    expect(cubit.state.placements[const GridPoint(11, 9)], 'square');
    expect(cubit.state.placements[const GridPoint(10, 3)], 'circle');

    // Confirming on an occupied pad replaces only that pad's tower.
    cubit.selectCell(const GridPoint(10, 3));
    cubit.selectCandidate(2);
    expect(cubit.state.placements, hasLength(2));
    expect(cubit.state.placements[const GridPoint(10, 3)], 'triangle');
    expect(cubit.state.placements[const GridPoint(11, 9)], 'square');
  });

  test('recognition keeps the selected pad and placed towers', () async {
    final strokes = StrokeStore();
    final cubit = GameSessionCubit(
      classifier: _FakeClassifier(),
      strokes: strokes,
    );
    addTearDown(cubit.close);
    await cubit.loadModel();

    _paintStroke(strokes);
    await cubit.recognize();
    cubit.selectCell(const GridPoint(10, 3));
    cubit.selectCandidate(0);

    _paintStroke(strokes);
    await cubit.recognize();

    expect(cubit.state.selectedCell, const GridPoint(10, 3));
    expect(cubit.state.placements[const GridPoint(10, 3)], 'circle');
  });
}
