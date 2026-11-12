import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';

import '../recognition/canvas_preprocessor.dart';
import '../recognition/quickdraw_classifier.dart';
import 'doodle_sprite_map.dart';
import 'map_layout.dart';
import 'stroke_store.dart';

enum RoundPhase { loading, ready, recognizing, result }

class GameSessionState {
  const GameSessionState({
    this.phase = RoundPhase.loading,
    this.candidates = const [],
    this.prediction,
    this.selectedCell,
    this.placements = const {},
    this.error,
  });

  final RoundPhase phase;

  /// Ranked idle-recognition guesses (up to 3). Empty until a result lands.
  final List<Prediction> candidates;

  /// Player-confirmed pick from [candidates]. Null until they tap an option.
  final Prediction? prediction;

  /// Buildable map cell the next confirmed tower lands on. Null until the
  /// player taps a tower pad.
  final GridPoint? selectedCell;

  /// Towers standing on the board, keyed by cell.
  ///
  /// Confirming a prediction adds or replaces the tower of [selectedCell];
  /// placements survive new strokes and later picks.
  final Map<GridPoint, String> placements;
  final String? error;

  GameSessionState copyWith({
    RoundPhase? phase,
    List<Prediction>? candidates,
    Prediction? prediction,
    GridPoint? selectedCell,
    Map<GridPoint, String>? placements,
    String? error,
    bool clearCandidates = false,
    bool clearPrediction = false,
    bool clearSelectedCell = false,
    bool clearError = false,
  }) {
    return GameSessionState(
      phase: phase ?? this.phase,
      candidates: clearCandidates ? const [] : (candidates ?? this.candidates),
      prediction: clearPrediction ? null : (prediction ?? this.prediction),
      selectedCell: clearSelectedCell
          ? null
          : (selectedCell ?? this.selectedCell),
      placements: placements ?? this.placements,
      error: clearError ? null : (error ?? this.error),
    );
  }
}

class GameSessionCubit extends Cubit<GameSessionState> {
  GameSessionCubit({
    required this.classifier,
    required this.strokes,
    this.layout = MapLayout.v1,
    this.idleDelay = const Duration(milliseconds: 850),
  }) : super(const GameSessionState());

  final QuickDrawClassifier classifier;
  final StrokeStore strokes;

  /// Grid that decides which cells accept a tower.
  final MapLayout layout;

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

  /// Confirm a picker option. No-op when the index is out of range, unmapped,
  /// or no tower pad has been selected as the destination.
  ///
  /// The confirmed tower is committed to [GameSessionState.placements]:
  /// adding it to the board or replacing the tower already on that pad.
  void selectCandidate(int index) {
    if (state.phase != RoundPhase.result) return;
    final cell = state.selectedCell;
    if (cell == null) return;
    if (index < 0 || index >= state.candidates.length) return;

    final choice = state.candidates[index];
    if (spriteEntryForLabel(choice.label) == null) return;

    emit(
      state.copyWith(
        prediction: choice,
        placements: {...state.placements, cell: choice.label},
      ),
    );
  }

  /// Select the pad where the next confirmed tower lands.
  ///
  /// Non-buildable cells (path, ground, out of bounds, blocked) are ignored:
  /// only the designed tower pads accept a tower.
  void selectCell(GridPoint cell) {
    if (!layout.isBuildable(cell.col, cell.row)) return;
    if (state.selectedCell == cell) return;
    emit(state.copyWith(selectedCell: cell));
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
        state.copyWith(
          phase: RoundPhase.result,
          candidates: results.take(3).toList(growable: false),
        ),
      );
    } catch (e) {
      if (isClosed || gen != _recognizeGen) return;
      emit(
        state.copyWith(
          phase: RoundPhase.ready,
          clearCandidates: true,
          clearPrediction: true,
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
