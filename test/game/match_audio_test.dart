import 'dart:typed_data';

import 'package:doodle_forge/game/doodle_forge_game.dart';
import 'package:doodle_forge/game/game_audio.dart';
import 'package:doodle_forge/game/game_session.dart';
import 'package:doodle_forge/game/stroke_store.dart';
import 'package:doodle_forge/recognition/quickdraw_classifier.dart';
import 'package:doodle_forge/ui/match_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeClassifier implements QuickDrawClassifier {
  @override
  bool get isLoaded => true;

  @override
  Future<void> load() async {}

  @override
  List<Prediction> predict(Float32List pixels, {int topK = 3}) {
    return const [
      Prediction(label: 'circle', confidence: 0.91),
    ].take(topK).toList(growable: false);
  }

  @override
  void dispose() {}
}

class _SeededSessionCubit extends GameSessionCubit {
  _SeededSessionCubit({required GameSessionState initial})
    : super(classifier: _FakeClassifier(), strokes: StrokeStore()) {
    emit(initial);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  /// Pumps a match with a silent backend and hands back both the game and the
  /// recorded audio calls.
  Future<(DoodleForgeGame, SilentGameAudio)> pumpMatch(
    WidgetTester tester, {
    required GameSessionCubit cubit,
  }) async {
    await tester.binding.setSurfaceSize(const Size(1280, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final audio = SilentGameAudio();
    final game = DoodleForgeGame(
      sessionCubit: cubit,
      audio: audio,
      withAmbientMotes: false,
    );

    await tester.pumpWidget(
      MaterialApp(
        home: MatchScreen(sessionCubit: cubit, game: game),
      ),
    );
    await tester.pump();
    // Sprite.load uses real async; the widget tester clock is fake.
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 200)),
    );
    await tester.pump();
    game.pauseEngine();
    return (game, audio);
  }

  testWidgets('a match starts looping music exactly once', (tester) async {
    final cubit = _SeededSessionCubit(
      initial: const GameSessionState(phase: RoundPhase.ready),
    );
    addTearDown(cubit.close);

    final (game, audio) = await pumpMatch(tester, cubit: cubit);
    expect(audio.startMusicCount, 1);

    // Nothing in a running match restarts the track on every frame.
    for (var i = 0; i < 30 * 30; i++) {
      game.update(1 / 30);
    }
    expect(audio.startMusicCount, 1);
    expect(audio.stopMusicCount, 0);
  });

  testWidgets('losing the match stops the music, a restart brings it back', (
    tester,
  ) async {
    final cubit = _SeededSessionCubit(
      initial: const GameSessionState(phase: RoundPhase.ready),
    );
    addTearDown(cubit.close);

    final (game, audio) = await pumpMatch(tester, cubit: cubit);
    expect(audio.startMusicCount, 1);

    // Five enemies reach the base: the match is lost.
    for (var i = 0; i < initialBaseLives; i++) {
      cubit.startWave();
      cubit.enemyReachedBase();
    }
    await tester.pump();
    game.update(0);

    expect(cubit.state.isLost, isTrue);
    expect(audio.stopMusicCount, 1);
    expect(find.byKey(const Key('match_defeat_banner')), findsOneWidget);

    await tester.tap(find.byKey(const Key('match_play_again')));
    await tester.pump();
    game.update(0);

    expect(cubit.state.isLost, isFalse);
    expect(audio.startMusicCount, 2, reason: 'a new run gets a fresh track');
  });

  testWidgets('a won match also stops the music', (tester) async {
    final cubit = _SeededSessionCubit(
      initial: const GameSessionState(
        phase: RoundPhase.ready,
        wave: defaultMatchWaves,
        waveActive: true,
      ),
    );
    addTearDown(cubit.close);

    final (game, audio) = await pumpMatch(tester, cubit: cubit);

    cubit.waveCleared();
    await tester.pump();
    game.update(0);

    expect(cubit.state.isWon, isTrue);
    expect(audio.stopMusicCount, 1);

    // The victory overlay is not a restart: the track stays stopped.
    for (var i = 0; i < 60; i++) {
      game.update(1 / 30);
    }
    expect(audio.startMusicCount, 1);
  });

  testWidgets('app lifecycle pauses and resumes the music', (tester) async {
    final cubit = _SeededSessionCubit(
      initial: const GameSessionState(phase: RoundPhase.ready),
    );
    addTearDown(cubit.close);
    addTearDown(
      () => tester.binding.handleAppLifecycleStateChanged(
        AppLifecycleState.resumed,
      ),
    );

    final (_, audio) = await pumpMatch(tester, cubit: cubit);
    expect(audio.pauseMusicCount, 0);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump();
    expect(audio.pauseMusicCount, 1);
    expect(audio.resumeMusicCount, 0);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    expect(audio.resumeMusicCount, 1);
  });

  testWidgets('the HUD mute control silences and restores audio', (
    tester,
  ) async {
    final cubit = _SeededSessionCubit(
      initial: const GameSessionState(phase: RoundPhase.ready),
    );
    addTearDown(cubit.close);

    final (_, audio) = await pumpMatch(tester, cubit: cubit);

    expect(find.byKey(const Key('match_mute')), findsOneWidget);
    expect(audio.isMuted, isFalse);
    expect(find.byIcon(Icons.volume_up), findsOneWidget);

    await tester.tap(find.byKey(const Key('match_mute')));
    await tester.pump();

    expect(audio.isMuted, isTrue);
    expect(find.byIcon(Icons.volume_off), findsOneWidget);

    await tester.tap(find.byKey(const Key('match_mute')));
    await tester.pump();

    expect(audio.isMuted, isFalse);
    expect(find.byIcon(Icons.volume_up), findsOneWidget);
  });

  testWidgets('leaving the match screen stops the track and frees the audio', (
    tester,
  ) async {
    final cubit = _SeededSessionCubit(
      initial: const GameSessionState(phase: RoundPhase.ready),
    );
    addTearDown(cubit.close);

    final (_, audio) = await pumpMatch(tester, cubit: cubit);
    expect(audio.disposeCount, 0);

    await tester.pumpWidget(const SizedBox());
    await tester.pump();

    expect(audio.stopMusicCount, greaterThanOrEqualTo(1));
    expect(audio.disposeCount, 1);
  });
}
