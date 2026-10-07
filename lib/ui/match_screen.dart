import 'dart:math' as math;

import 'package:flame/game.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../game/doodle_forge_game.dart';
import '../game/doodle_sprite_map.dart';
import '../game/game_session.dart';
import '../game/stroke_store.dart';
import '../recognition/quickdraw_classifier.dart';
import 'drawing_canvas.dart';

/// Playable match layout: Flame map + drawing zone side by side.
class MatchScreen extends StatelessWidget {
  const MatchScreen({super.key, this.sessionCubit});

  /// Optional cubit for tests; production creates one with the real classifier.
  final GameSessionCubit? sessionCubit;

  @override
  Widget build(BuildContext context) {
    final injected = sessionCubit;
    if (injected != null) {
      return BlocProvider.value(value: injected, child: const _MatchView());
    }

    return BlocProvider(
      create: (_) => GameSessionCubit(
        classifier: QuickDrawClassifier(),
        strokes: StrokeStore(),
      )..loadModel(),
      child: const _MatchView(),
    );
  }
}

class _MatchView extends StatefulWidget {
  const _MatchView();

  @override
  State<_MatchView> createState() => _MatchViewState();
}

class _MatchViewState extends State<_MatchView> {
  DoodleForgeGame? _game;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _game ??= DoodleForgeGame(sessionCubit: context.read<GameSessionCubit>());
  }

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<GameSessionCubit, GameSessionState>(
      builder: (context, state) {
        final cubit = context.read<GameSessionCubit>();
        final loading = state.phase == RoundPhase.loading;

        return Scaffold(
          backgroundColor: MatchPalette.mapBg,
          body: loading
              ? const Center(
                  child: CircularProgressIndicator(
                    color: MatchPalette.accent,
                    strokeWidth: 2.5,
                  ),
                )
              : LayoutBuilder(
                  builder: (context, constraints) {
                    final panelWidth = _panelWidth(constraints.maxWidth);
                    return Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.all(10),
                            child: Container(
                              key: const Key('match_map_panel'),
                              decoration: BoxDecoration(
                                color: MatchPalette.mapBg,
                                borderRadius: BorderRadius.circular(20),
                                border: Border.all(
                                  color: MatchPalette.mapPanelEdge,
                                  width: 1.5,
                                ),
                              ),
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(18.5),
                                child: GameWidget(
                                  game: _game!,
                                  key: const Key('match_map'),
                                ),
                              ),
                            ),
                          ),
                        ),
                        Container(
                          width: panelWidth,
                          decoration: const BoxDecoration(
                            color: MatchPalette.panelBg,
                            border: Border(
                              left: BorderSide(
                                color: MatchPalette.panelEdge,
                                width: 1.5,
                              ),
                            ),
                          ),
                          child: _DrawingPanel(
                            state: state,
                            store: cubit.strokes,
                            onStrokeStart: cubit.onStrokeStart,
                            onStrokeEnd: cubit.onStrokeEnd,
                          ),
                        ),
                      ],
                    );
                  },
                ),
        );
      },
    );
  }

  /// Right panel ~1/3 of width, clamped for phones and tablets.
  static double _panelWidth(double totalWidth) {
    return (totalWidth * 0.34).clamp(220.0, 360.0);
  }
}

class _DrawingPanel extends StatelessWidget {
  const _DrawingPanel({
    required this.state,
    required this.store,
    required this.onStrokeStart,
    required this.onStrokeEnd,
  });

  final GameSessionState state;
  final StrokeStore store;
  final VoidCallback onStrokeStart;
  final VoidCallback onStrokeEnd;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 16, 12, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final side = math.min(
                  constraints.maxWidth,
                  constraints.maxHeight,
                );
                final canvasSize = math.min(side, 280.0);
                return Center(
                  child: DrawingCanvas(
                    key: const Key('match_drawing_canvas'),
                    store: store,
                    onStrokeStart: onStrokeStart,
                    onStrokeEnd: onStrokeEnd,
                    size: canvasSize,
                  ),
                );
              },
            ),
          ),
          SizedBox(height: 108, child: _PredictionPicker(state: state)),
        ],
      ),
    );
  }
}

/// Top-3 idle guesses. Tap a mapped option to confirm it onto the map.
class _PredictionPicker extends StatelessWidget {
  const _PredictionPicker({required this.state});

  final GameSessionState state;

  @override
  Widget build(BuildContext context) {
    if (state.phase != RoundPhase.result || state.candidates.isEmpty) {
      return const SizedBox.shrink();
    }

    return Row(
      key: const Key('match_prediction_picker'),
      children: [
        for (var i = 0; i < state.candidates.length; i++) ...[
          if (i > 0) const SizedBox(width: 6),
          Expanded(
            child: _PredictionOption(
              index: i,
              prediction: state.candidates[i],
              selected: state.prediction?.label == state.candidates[i].label,
            ),
          ),
        ],
      ],
    );
  }
}

class _PredictionOption extends StatelessWidget {
  const _PredictionOption({
    required this.index,
    required this.prediction,
    required this.selected,
  });

  final int index;
  final Prediction prediction;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final entry = spriteEntryForLabel(prediction.label);
    final mapped = entry != null;

    return Material(
      color: Colors.transparent,
      child: InkWell(
        key: Key('match_picker_option_$index'),
        onTap: mapped
            ? () => context.read<GameSessionCubit>().selectCandidate(index)
            : null,
        borderRadius: BorderRadius.circular(10),
        child: Opacity(
          opacity: mapped ? 1 : 0.45,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 150),
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
            decoration: BoxDecoration(
              color: selected
                  ? const Color(0x33C4A574)
                  : const Color(0x221E2430),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: selected ? MatchPalette.accent : MatchPalette.panelEdge,
                width: selected ? 1.5 : 1,
              ),
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (entry != null)
                  entry.asset.image(
                    width: 40,
                    height: 40,
                    filterQuality: FilterQuality.none,
                    fit: BoxFit.contain,
                  )
                else
                  const SizedBox(
                    width: 40,
                    height: 40,
                    child: ColoredBox(color: MatchPalette.panelEdge),
                  ),
                const SizedBox(height: 4),
                Text(
                  _displayLabel(prediction.label),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: MatchPalette.textPrimary,
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Classifier ids are lowercase (`stop sign`); show them sentence-cased.
String _displayLabel(String label) {
  if (label.isEmpty) return label;
  return '${label[0].toUpperCase()}${label.substring(1)}';
}
