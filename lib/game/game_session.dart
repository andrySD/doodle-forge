import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';

import '../recognition/canvas_preprocessor.dart';
import '../recognition/quickdraw_classifier.dart';
import 'doodle_sprite_map.dart';
import 'stroke_store.dart';

enum RoundPhase { loading, ready, recognizing, result }

class GameSessionState {
  const GameSessionState({
    this.phase = RoundPhase.loading,
    this.candidates = const [],
    this.prediction,
    this.error,
  });

  final RoundPhase phase;

  /// Ranked idle-recognition guesses (up to 3). Empty until a result lands.
  final List<Prediction> candidates;

  /// Player-confirmed pick from [candidates]. Null until they tap an option.
  final Prediction? prediction;
  final String? error;

  GameSessionState copyWith({
    RoundPhase? phase,
    List<Prediction>? candidates,
    Prediction? prediction,
    String? error,
    bool clearCandidates = false,
    bool clearPrediction = false,
    bool clearError = false,
  }) {
    return GameSessionState(
      phase: phase ?? this.phase,
      candidates: clearCandidates ? const [] : (candidates ?? this.candidates),
      prediction: clearPrediction ? null : (prediction ?? this.prediction),
      error: clearError ? null : (error ?? this.error),
    );
  }
}

class GameSessionCubit extends Cubit<GameSessionState> {
  GameSessionCubit({
    required this.classifier,
    required this.strokes,
    this.idleDelay = const Duration(milliseconds: 850),
  }) : super(const GameSessionState());

  final QuickDrawClassifier classifier;
  final StrokeStore strokes;

  /// After this idle with no new paint: recognize, then wipe the canvas.
  final Duration idleDelay;

  Timer? _idleTimer;
  int _recognizeGen = 0;

  Future<void> loadModel() async {
    emit(const GameSessionState(phase: RoundPhase.loading));

    try {
      await classifier.load();
      if (isClosed) return;
      emit(const GameSessionState(phase: RoundPhase.ready));
    } catch (e) {
      if (isClosed) return;
      emit(
        GameSessionState(
          phase: RoundPhase.ready,
          error: 'Failed to load model: $e',
        ),
      );
    }
  }

  void onStrokeStart() {
    _idleTimer?.cancel();
    _recognizeGen++;
    if (state.phase == RoundPhase.loading) return;

    emit(
      state.copyWith(
        phase: RoundPhase.ready,
        clearCandidates: true,
        clearPrediction: true,
        clearError: true,
      ),
    );
  }

  void onStrokeEnd() {
    _idleTimer?.cancel();
    if (state.phase == RoundPhase.loading) return;
    _idleTimer = Timer(idleDelay, _recognizeThenClearCanvas);
  }

  /// Confirm a picker option. No-op when the index is out of range or unmapped.
  void selectCandidate(int index) {
    if (state.phase != RoundPhase.result) return;
    if (index < 0 || index >= state.candidates.length) return;

    final choice = state.candidates[index];
    if (spriteEntryForLabel(choice.label) == null) return;

    emit(state.copyWith(prediction: choice));
  }

  /// Idle timeout: run recognition, then clear strokes (candidates stay).
  Future<void> _recognizeThenClearCanvas() async {
    await recognize();
    if (isClosed) return;
    strokes.clear();
  }

  Future<void> recognize() async {
    if (!strokes.hasStrokes) return;
    if (state.phase == RoundPhase.recognizing ||
        state.phase == RoundPhase.loading) {
      return;
    }

    final gen = ++_recognizeGen;
    emit(
      state.copyWith(
        phase: RoundPhase.recognizing,
        clearCandidates: true,
        clearPrediction: true,
        clearError: true,
      ),
    );

    try {
      final pixels = strokesToInput(strokes.allStrokes);
      final results = classifier.predict(pixels, topK: 3);
      if (isClosed || gen != _recognizeGen) return;

      emit(
        GameSessionState(
          phase: RoundPhase.result,
          candidates: results.take(3).toList(growable: false),
        ),
      );
    } catch (e) {
      if (isClosed || gen != _recognizeGen) return;
      emit(
        GameSessionState(
          phase: RoundPhase.ready,
          error: 'Recognition failed: $e',
        ),
      );
    }
  }

  @override
  Future<void> close() {
    _idleTimer?.cancel();
    _recognizeGen++;
    classifier.dispose();
    strokes.dispose();
    return super.close();
  }
}
