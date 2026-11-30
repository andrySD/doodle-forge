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

  test('startWave begins a wave once and ignores repeat starts', () {
    final cubit = GameSessionCubit(
      classifier: _FakeClassifier(),
      strokes: StrokeStore(),
    );
    addTearDown(cubit.close);

    expect(cubit.state.wave, 0);
    expect(cubit.state.waveActive, isFalse);
    expect(cubit.state.lives, initialBaseLives);

    cubit.startWave();
    expect(cubit.state.wave, 1);
    expect(cubit.state.waveActive, isTrue);

    cubit.startWave();
    expect(cubit.state.wave, 1);
  });

  test('enemyReachedBase costs one life per enemy while a wave runs', () {
    final cubit = GameSessionCubit(
      classifier: _FakeClassifier(),
      strokes: StrokeStore(),
    );
    addTearDown(cubit.close);

    // No wave yet: a stray report must not touch the base.
    cubit.enemyReachedBase();
    expect(cubit.state.lives, initialBaseLives);

    cubit.startWave();
    cubit.enemyReachedBase();
    expect(cubit.state.lives, initialBaseLives - 1);
    expect(cubit.state.isLost, isFalse);

    for (var i = 1; i < initialBaseLives; i++) {
      cubit.enemyReachedBase();
    }
    expect(cubit.state.lives, 0);
    expect(cubit.state.isLost, isTrue);
    expect(cubit.state.waveActive, isFalse);
  });

  test('an enemy reaching the base can cost more than one life', () {
    final cubit = GameSessionCubit(
      classifier: _FakeClassifier(),
      strokes: StrokeStore(),
    );
    addTearDown(cubit.close);

    cubit.startWave();
    cubit.enemyReachedBase(damage: 2);
    expect(cubit.state.lives, initialBaseLives - 2);
    expect(cubit.state.waveActive, isTrue);

    // The blow that empties the base ends the wave but never goes negative.
    cubit.enemyReachedBase(damage: 9);
    expect(cubit.state.lives, 0);
    expect(cubit.state.isLost, isTrue);
    expect(cubit.state.waveActive, isFalse);
  });

  test('lives never drop below zero', () {
    final cubit = GameSessionCubit(
      classifier: _FakeClassifier(),
      strokes: StrokeStore(),
    );
    addTearDown(cubit.close);

    cubit.startWave();
    for (var i = 0; i < initialBaseLives + 3; i++) {
      cubit.enemyReachedBase();
    }
    expect(cubit.state.lives, 0);
  });

  test('waveCleared ends the wave and allows the next one', () {
    final cubit = GameSessionCubit(
      classifier: _FakeClassifier(),
      strokes: StrokeStore(),
      matchWaves: 2,
    );
    addTearDown(cubit.close);

    cubit.startWave();
    cubit.waveCleared();

    expect(cubit.state.waveActive, isFalse);
    expect(cubit.state.lives, initialBaseLives);
    expect(cubit.state.isWon, isFalse);

    cubit.startWave();
    expect(cubit.state.wave, 2);
  });

  test('clearing the last wave wins the match', () {
    final cubit = GameSessionCubit(
      classifier: _FakeClassifier(),
      strokes: StrokeStore(),
    );
    addTearDown(cubit.close);

    expect(cubit.state.isWon, isFalse);
    expect(defaultMatchWaves, greaterThan(1));

    // A short assault: clear every required wave.
    for (var i = 0; i < defaultMatchWaves - 1; i++) {
      cubit.startWave();
      cubit.waveCleared();
      expect(cubit.state.isWon, isFalse, reason: 'wave ${cubit.state.wave}');
    }

    cubit.startWave();
    cubit.waveCleared();

    expect(cubit.state.isWon, isTrue);
    expect(cubit.state.isOver, isTrue);
    expect(cubit.state.waveActive, isFalse);
    expect(cubit.state.lives, initialBaseLives);

    // A won match never spawns another wave and cannot lose lives.
    final wonWave = cubit.state.wave;
    cubit.startWave();
    expect(cubit.state.wave, wonWave);
    cubit.enemyReachedBase();
    expect(cubit.state.lives, initialBaseLives);
  });

  test('restartMatch clears a won match', () {
    final cubit = GameSessionCubit(
      classifier: _FakeClassifier(),
      strokes: StrokeStore(),
    );
    addTearDown(cubit.close);

    for (var i = 0; i < defaultMatchWaves; i++) {
      cubit.startWave();
      cubit.waveCleared();
    }
    expect(cubit.state.isWon, isTrue);

    cubit.restartMatch();

    expect(cubit.state.isWon, isFalse);
    expect(cubit.state.isOver, isFalse);
    expect(cubit.state.wave, 0);
    expect(cubit.state.lives, initialBaseLives);
  });

  test('restartMatch restores lives and clears the board', () async {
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

    cubit.startWave();
    for (var i = 0; i < initialBaseLives; i++) {
      cubit.enemyReachedBase();
    }
    expect(cubit.state.isLost, isTrue);

    cubit.restartMatch();

    expect(cubit.state.lives, initialBaseLives);
    expect(cubit.state.isLost, isFalse);
    expect(cubit.state.wave, 0);
    expect(cubit.state.waveActive, isFalse);
    expect(cubit.state.placements, isEmpty);
    expect(cubit.state.selectedCell, isNull);
    expect(cubit.state.run, 1);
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
