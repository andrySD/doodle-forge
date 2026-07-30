import 'package:flame/game.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../game/doodle_forge_game.dart';
import '../game/game_session.dart';
import '../game/doodle_sprite_map.dart';
import '../game/stroke_store.dart';
import '../recognition/quickdraw_classifier.dart';
import 'drawing_canvas.dart';

class DoodlePocScreen extends StatelessWidget {
  const DoodlePocScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocProvider(
      create: (_) => GameSessionCubit(
        classifier: QuickDrawClassifier(),
        strokes: StrokeStore(),
      )..loadModel(),
      child: const _DoodlePocView(),
    );
  }
}

class _DoodlePocView extends StatefulWidget {
  const _DoodlePocView();

  @override
  State<_DoodlePocView> createState() => _DoodlePocViewState();
}

class _DoodlePocViewState extends State<_DoodlePocView> {
  DoodleForgeGame? _game;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _game ??= DoodleForgeGame(
      sessionCubit: context.read<GameSessionCubit>(),
    );
  }

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<GameSessionCubit, GameSessionState>(
      builder: (context, state) {
        final cubit = context.read<GameSessionCubit>();
        final loading = state.phase == RoundPhase.loading;
        final recognizing = state.phase == RoundPhase.recognizing;
        final entry = state.prediction == null
            ? null
            : spriteEntryForLabel(state.prediction!.label);

        return Scaffold(
          appBar: AppBar(
            title: const Text('Doodle Forge'),
            actions: [
              TextButton(
                onPressed: loading ? null : cubit.clear,
                child: const Text('Clear'),
              ),
            ],
          ),
          body: loading
              ? const Center(child: CircularProgressIndicator())
              : Center(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        DrawingCanvas(
                          store: cubit.strokes,
                          onStrokeStart: cubit.onStrokeStart,
                          onStrokeEnd: cubit.onStrokeEnd,
                        ),
                        const SizedBox(height: 16),
                        if (recognizing)
                          const SizedBox(
                            height: 48,
                            child: Center(
                              child: SizedBox(
                                height: 24,
                                width: 24,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              ),
                            ),
                          )
                        else if (state.error != null)
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 24),
                            child: Text(
                              state.error!,
                              style: TextStyle(
                                color: Theme.of(context).colorScheme.error,
                              ),
                              textAlign: TextAlign.center,
                            ),
                          )
                        else if (state.prediction != null)
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 24),
                            child: Column(
                              children: [
                                Text(
                                  '${state.prediction!.label}  '
                                  '${(state.prediction!.confidence * 100).toStringAsFixed(0)}%',
                                  style: const TextStyle(
                                    fontSize: 20,
                                    fontWeight: FontWeight.w600,
                                  ),
                                  textAlign: TextAlign.center,
                                ),
                                if (entry != null) ...[
                                  const SizedBox(height: 4),
                                  Text(
                                    entry.role.displayName,
                                    style: TextStyle(
                                      fontSize: 14,
                                      color: Theme.of(context)
                                          .colorScheme
                                          .onSurfaceVariant,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          )
                        else
                          const SizedBox(height: 48),
                        const SizedBox(height: 16),
                        SizedBox(
                          width: 300,
                          height: 180,
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(8),
                            child: GameWidget(game: _game!),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
        );
      },
    );
  }
}
