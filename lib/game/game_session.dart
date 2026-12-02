import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';

import '../recognition/canvas_preprocessor.dart';
import '../recognition/quickdraw_classifier.dart';
import 'doodle_sprite_map.dart';
import 'map_layout.dart';
import 'stroke_store.dart';

enum RoundPhase { loading, ready, recognizing, result }

/// Base lives a fresh match starts with.
const int initialBaseLives = 5;

/// Waves a fresh match must clear to win.
///
/// A short assault: three waves of [defaultWaveSize] enemies, with the
/// documented quiet time between them so the player can draw and place.
const int defaultMatchWaves = 3;

class GameSessionState {
  const GameSessionState({
    this.phase = RoundPhase.loading,
    this.candidates = const [],
    this.prediction,
    this.selectedCell,
    this.placements = const {},
    this.lives = initialBaseLives,
    this.wave = 0,
    this.waveActive = false,
    this.won = false,
    this.run = 0,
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

  /// Base lives left. Every enemy reaching the base costs one.
  final int lives;

  /// 1-based counter of the current or last started wave; 0 before the
  /// first wave.
  final int wave;

  /// Whether a wave is spawning or walking towards the base.
  final bool waveActive;

  /// Whether the last required wave was cleared while the base still stood.
  ///
  /// The match is over on a win; only [GameSessionCubit.restartMatch] puts the
  /// board back in play.
  final bool won;

  /// Match generation. Bumped by a restart so the board can drop every
  /// enemy of the previous run.
  final int run;
  final String? error;

  /// Whether the base fell; the match is over until a restart.
  bool get isLost => lives <= 0;

  /// Whether the last required wave was cleared.
  bool get isWon => won;

  /// Whether the match is over, won or lost.
  bool get isOver => won || isLost;

  GameSessionState copyWith({
    RoundPhase? phase,
    List<Prediction>? candidates,
    Prediction? prediction,
    GridPoint? selectedCell,
    Map<GridPoint, String>? placements,
    int? lives,
    int? wave,
    bool? waveActive,
    bool? won,
    int? run,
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
      lives: lives ?? this.lives,
      wave: wave ?? this.wave,
      waveActive: waveActive ?? this.waveActive,
      won: won ?? this.won,
      run: run ?? this.run,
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
    this.matchWaves = defaultMatchWaves,
  }) : super(const GameSessionState());

  final QuickDrawClassifier classifier;
  final StrokeStore strokes;

  /// Grid that decides which cells accept a tower.
  final MapLayout layout;

  /// Waves cleared with the base still standing win the match.
  final int matchWaves;

  /// After this idle with no new paint: recognize, then wipe the canvas.
  final Duration idleDelay;

  Timer? _idleTimer;
  int _recognizeGen = 0;

  Future<void> loadModel() async {
    emit(state.copyWith(phase: RoundPhase.loading));

    try {
      await classifier.load();
      if (isClosed) return;
      emit(state.copyWith(phase: RoundPhase.ready));
    } catch (e) {
      if (isClosed) return;
      emit(
        state.copyWith(
          phase: RoundPhase.ready,
          error: 'Failed to load model: $e',
        ),
      );
    }
  }

  /// Releases the next enemy wave. Ignored while a wave runs or after the
  /// match is over.
  void startWave() {
    if (state.isOver || state.waveActive) return;
    emit(state.copyWith(wave: state.wave + 1, waveActive: true));
  }

  /// An enemy reached the base: cost [damage] lives (one for most types, more
  /// for an elite). At zero lives the wave stops and the match is lost.
  void enemyReachedBase({int damage = 1}) {
    if (!state.waveActive || state.isLost) return;
    final cost = damage < 1 ? 1 : damage;
    final lives = state.lives - cost;
    emit(state.copyWith(lives: lives < 0 ? 0 : lives, waveActive: lives > 0));
  }

  /// Every enemy of the wave is gone and the base still stands.
  ///
  /// Clearing the last required wave wins the match; earlier waves just end
  /// so the wave layer can chain the next one.
  void waveCleared() {
    if (!state.waveActive || state.isOver) return;
    emit(state.copyWith(waveActive: false, won: state.wave >= matchWaves));
  }

  /// Resets the match: full base, no waves, empty board. The run counter
  /// bumps so the battlefield drops any enemy still alive.
  void restartMatch() {
    emit(
      state.copyWith(
        lives: initialBaseLives,
        wave: 0,
        waveActive: false,
        won: false,
        run: state.run + 1,
        placements: const {},
        clearSelectedCell: true,
      ),
    );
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
