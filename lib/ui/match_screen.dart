import 'dart:math' as math;

import 'package:flame/game.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../game/doodle_forge_game.dart';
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
                          child: GameWidget(
                            game: _game!,
                            key: const Key('match_map'),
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
          SizedBox(height: 72, child: _PredictionHud(state: state)),
        ],
      ),
    );
  }
}

/// Informative model output only (label + confidence).
class _PredictionHud extends StatelessWidget {
  const _PredictionHud({required this.state});

  final GameSessionState state;

  @override
  Widget build(BuildContext context) {
    final prediction = state.prediction;
    if (prediction == null) {
      return const SizedBox.shrink();
    }

    return Center(
      child: Text(
        key: const Key('match_hud_prediction'),
        '${prediction.label}  '
        '${(prediction.confidence * 100).toStringAsFixed(0)}%',
        style: const TextStyle(
          color: MatchPalette.textPrimary,
          fontSize: 16,
          fontWeight: FontWeight.w600,
        ),
        textAlign: TextAlign.center,
      ),
    );
  }
}
