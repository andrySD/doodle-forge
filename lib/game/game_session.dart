import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';

import '../recognition/canvas_preprocessor.dart';
import '../recognition/quickdraw_classifier.dart';
import 'stroke_store.dart';

enum RoundPhase { loading, ready, recognizing, result }

class GameSessionState {
  const GameSessionState({
    this.phase = RoundPhase.loading,
    this.prediction,
    this.error,
  });

  final RoundPhase phase;
  final Prediction? prediction;
  final String? error;

  GameSessionState copyWith({
    RoundPhase? phase,
    Prediction? prediction,
    String? error,
    bool clearPrediction = false,
    bool clearError = false,
  }) {
    return GameSessionState(
      phase: phase ?? this.phase,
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

  /// Idle timeout: run recognition, then clear strokes (prediction stays).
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
        clearPrediction: true,
        clearError: true,
      ),
    );

    try {
      final pixels = strokesToInput(strokes.allStrokes);
      final results = classifier.predict(pixels, topK: 1);
      if (isClosed || gen != _recognizeGen) return;

      emit(
        GameSessionState(phase: RoundPhase.result, prediction: results.first),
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
