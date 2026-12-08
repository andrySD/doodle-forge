import 'dart:async';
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
  const MatchScreen({super.key, this.sessionCubit, this.game});

  /// Optional cubit for tests; production creates one with the real classifier.
  final GameSessionCubit? sessionCubit;

  /// Optional pre-built game for tests; production builds the default one.
  final DoodleForgeGame? game;

  @override
  Widget build(BuildContext context) {
    final injected = sessionCubit;
    if (injected != null) {
      return BlocProvider.value(
        value: injected,
        child: _MatchView(game: game),
      );
    }

    return BlocProvider(
      create: (_) => GameSessionCubit(
        classifier: QuickDrawClassifier(),
        strokes: StrokeStore(),
      )..loadModel(),
      child: _MatchView(game: game),
    );
  }
}

class _MatchView extends StatefulWidget {
  const _MatchView({this.game});

  final DoodleForgeGame? game;

  @override
  State<_MatchView> createState() => _MatchViewState();
}

class _MatchViewState extends State<_MatchView> with WidgetsBindingObserver {
  DoodleForgeGame? _game;
  bool _muted = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _muted = widget.game?.audio.isMuted ?? false;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _game ??=
        widget.game ??
        DoodleForgeGame(sessionCubit: context.read<GameSessionCubit>());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// Keeps the map theme from playing while the app is in the background.
  ///
  /// Only the music is touched: a wave walking behind the OS lock screen is
  /// still walking when the player comes back.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final audio = _game?.audio;
    if (audio == null) return;
    switch (state) {
      case AppLifecycleState.resumed:
        unawaited(audio.resumeMusic());
      case AppLifecycleState.inactive:
      case AppLifecycleState.hidden:
      case AppLifecycleState.paused:
      case AppLifecycleState.detached:
        unawaited(audio.pauseMusic());
    }
  }

  void _toggleMute() {
    final audio = _game?.audio;
    if (audio == null) return;
    final muted = !_muted;
    setState(() => _muted = muted);
    unawaited(audio.setMuted(muted));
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
                          child: Stack(
                            fit: StackFit.expand,
                            children: [
                              SizedBox.expand(
                                key: const Key('match_map_panel'),
                                // Edge to edge: the grass terrain must reach
                                // the screen edges (and under display
                                // cutouts), with no dark inset or rounded
                                // gutter around it.
                                child: GameWidget(
                                  game: _game!,
                                  key: const Key('match_map'),
                                ),
                              ),
                              if (state.isLost)
                                const _DefeatOverlay()
                              else if (state.isWon)
                                const _VictoryOverlay(),
                            ],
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
                            muted: _muted,
                            onToggleMute: _toggleMute,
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
    required this.muted,
    required this.onToggleMute,
    required this.onStrokeStart,
    required this.onStrokeEnd,
  });

  final GameSessionState state;
  final StrokeStore store;
  final bool muted;
  final VoidCallback onToggleMute;
  final VoidCallback onStrokeStart;
  final VoidCallback onStrokeEnd;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 16, 12, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _MatchHud(state: state, muted: muted, onToggleMute: onToggleMute),
          const SizedBox(height: 6),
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
          // Room for the placement hint plus the top-3 row, even when the
          // hint wraps on narrow panels or large text scales.
          SizedBox(height: 124, child: _PredictionPicker(state: state)),
        ],
      ),
    );
  }
}

/// Warm heart fill for remaining base lives.
const Color _lifeColor = Color(0xFFE06A5E);

/// Base lives plus the wave counter, always visible above the canvas.
///
/// Waves start and chain automatically; the HUD only reports progress.
class _MatchHud extends StatelessWidget {
  const _MatchHud({
    required this.state,
    required this.muted,
    required this.onToggleMute,
  });

  final GameSessionState state;
  final bool muted;
  final VoidCallback onToggleMute;

  @override
  Widget build(BuildContext context) {
    final label = state.isLost
        ? 'Base lost'
        : state.isWon
        ? 'Victory'
        : state.wave == 0
        ? 'Get ready'
        : 'Wave ${state.wave}';

    return Row(
      key: const Key('match_hud'),
      children: [
        for (var i = 0; i < initialBaseLives; i++)
          Icon(
            i < state.lives ? Icons.favorite : Icons.favorite_border,
            key: Key('match_life_$i'),
            size: 15,
            color: i < state.lives ? _lifeColor : MatchPalette.textMuted,
          ),
        const SizedBox(width: 8),
        Expanded(
          child: Align(
            alignment: Alignment.centerRight,
            child: Text(
              label,
              key: const Key('match_wave_label'),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: MatchPalette.textMuted,
                fontSize: 11,
                fontWeight: FontWeight.w600,
                letterSpacing: 0.3,
              ),
            ),
          ),
        ),
        const SizedBox(width: 4),
        _MuteButton(muted: muted, onPressed: onToggleMute),
      ],
    );
  }
}

/// Mutes and unmutes music and sound effects in one tap.
class _MuteButton extends StatelessWidget {
  const _MuteButton({required this.muted, required this.onPressed});

  final bool muted;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      key: const Key('match_mute'),
      onPressed: onPressed,
      iconSize: 16,
      padding: EdgeInsets.zero,
      visualDensity: VisualDensity.compact,
      constraints: const BoxConstraints.tightFor(width: 26, height: 26),
      tooltip: muted ? 'Unmute' : 'Mute',
      icon: Icon(
        muted ? Icons.volume_off : Icons.volume_up,
        color: muted ? MatchPalette.textMuted : MatchPalette.accent,
      ),
    );
  }
}

/// Covers the battlefield once the base falls; the match is over until the
/// player starts a new one.
class _DefeatOverlay extends StatelessWidget {
  const _DefeatOverlay();

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: const Color(0xB31E2430),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'Base destroyed',
              key: Key('match_defeat_banner'),
              style: TextStyle(
                color: MatchPalette.textPrimary,
                fontSize: 22,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.4,
              ),
            ),
            const SizedBox(height: 10),
            ElevatedButton(
              key: const Key('match_play_again'),
              onPressed: context.read<GameSessionCubit>().restartMatch,
              style: ElevatedButton.styleFrom(
                backgroundColor: MatchPalette.accent,
                foregroundColor: MatchPalette.ink,
                textStyle: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
              child: const Text('Play again'),
            ),
          ],
        ),
      ),
    );
  }
}

/// Covers the battlefield once the last wave is cleared; the match is over
/// until the player starts a new one.
class _VictoryOverlay extends StatelessWidget {
  const _VictoryOverlay();

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: const Color(0xB31E2430),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'Wave cleared',
              key: Key('match_victory_banner'),
              style: TextStyle(
                color: MatchPalette.textPrimary,
                fontSize: 22,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.4,
              ),
            ),
            const SizedBox(height: 10),
            ElevatedButton(
              key: const Key('match_play_again_win'),
              onPressed: context.read<GameSessionCubit>().restartMatch,
              style: ElevatedButton.styleFrom(
                backgroundColor: MatchPalette.accent,
                foregroundColor: MatchPalette.ink,
                textStyle: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
              child: const Text('Play again'),
            ),
          ],
        ),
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
      if (state.phase == RoundPhase.loading || state.selectedCell != null) {
        return const SizedBox.shrink();
      }
      return const _PlacementHint();
    }

    final needsPad = state.selectedCell == null;

    return Column(
      key: const Key('match_prediction_picker'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (needsPad) ...[const _PlacementHint(), const SizedBox(height: 6)],
        Row(
          children: [
            for (var i = 0; i < state.candidates.length; i++) ...[
              if (i > 0) const SizedBox(width: 6),
              Expanded(
                child: _PredictionOption(
                  index: i,
                  prediction: state.candidates[i],
                  selected:
                      state.prediction?.label == state.candidates[i].label,
                  enabled: !needsPad,
                ),
              ),
            ],
          ],
        ),
      ],
    );
  }
}

/// Prompts the player to pick the destination pad before confirming a tower.
///
/// The player selects the spot first; without it there is nowhere to drop
/// the confirmed sprite.
class _PlacementHint extends StatelessWidget {
  const _PlacementHint();

  @override
  Widget build(BuildContext context) {
    return const Center(
      child: Text(
        'Select where to place a defense',
        key: Key('match_place_hint'),
        textAlign: TextAlign.center,
        style: TextStyle(
          color: MatchPalette.textMuted,
          fontSize: 11,
          fontWeight: FontWeight.w500,
        ),
      ),
    );
  }
}

class _PredictionOption extends StatelessWidget {
  const _PredictionOption({
    required this.index,
    required this.prediction,
    required this.selected,
    required this.enabled,
  });

  final int index;
  final Prediction prediction;
  final bool selected;

  /// Whether a destination pad has been selected.
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final entry = spriteEntryForLabel(prediction.label);
    final mapped = entry != null;
    final tappable = mapped && enabled;

    return Material(
      color: Colors.transparent,
      child: InkWell(
        key: Key('match_picker_option_$index'),
        onTap: tappable
            ? () => context.read<GameSessionCubit>().selectCandidate(index)
            : null,
        borderRadius: BorderRadius.circular(10),
        child: Opacity(
          opacity: tappable ? 1 : (mapped ? 0.55 : 0.45),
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
