import 'package:doodle_forge/game/game_audio.dart';
import 'package:flame_audio/flame_audio.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('every declared audio asset is bundled', () async {
    // Flame's audio cache owns the `assets/audio/` prefix; both the music
    // player and the effect pools resolve through it.
    expect(FlameAudio.audioCache.prefix, 'assets/audio/');

    for (final asset in const [
      FlameGameAudio.musicAsset,
      FlameGameAudio.stepAsset,
      FlameGameAudio.hitAsset,
      FlameGameAudio.landAsset,
    ]) {
      final data = await rootBundle.load(
        '${FlameAudio.audioCache.prefix}$asset',
      );
      expect(
        data.lengthInBytes,
        greaterThan(1000),
        reason: '$asset is declared in pubspec but missing or empty',
      );
    }
  });

  group('SoundThrottle', () {
    test('lets the first play through', () {
      final throttle = SoundThrottle(minInterval: 0.12);
      expect(throttle.ready(0), isTrue);
    });

    test(
      'blocks plays inside the interval and allows the next one after it',
      () {
        final throttle = SoundThrottle(minInterval: 0.12);

        expect(throttle.ready(1.0), isTrue);
        expect(throttle.ready(1.05), isFalse);
        expect(throttle.ready(1.11), isFalse);
        expect(throttle.ready(1.12), isTrue);
        expect(throttle.ready(1.2), isFalse);
      },
    );

    test('reset forgets the last play', () {
      final throttle = SoundThrottle(minInterval: 1);

      expect(throttle.ready(10), isTrue);
      expect(throttle.ready(10.5), isFalse);

      throttle.reset();
      expect(throttle.ready(10.5), isTrue);
    });

    test('a blocked play does not push the next window forward', () {
      final throttle = SoundThrottle(minInterval: 0.1);

      expect(throttle.ready(0), isTrue);
      expect(throttle.ready(0.09), isFalse);
      // The rejected attempt must not count as the new reference point.
      expect(throttle.ready(0.1), isTrue);
    });
  });

  group('SilentGameAudio', () {
    test('records every call so tests can assert the wiring', () async {
      final audio = SilentGameAudio();

      await audio.startMusic();
      await audio.pauseMusic();
      await audio.resumeMusic();
      await audio.stopMusic();
      audio.playEnemyStep();
      audio.playEnemyHit();
      audio.playStructureLand();
      await audio.dispose();

      expect(audio.startMusicCount, 1);
      expect(audio.pauseMusicCount, 1);
      expect(audio.resumeMusicCount, 1);
      expect(audio.stopMusicCount, 1);
      expect(audio.enemyStepCount, 1);
      expect(audio.enemyHitCount, 1);
      expect(audio.structureLandCount, 1);
      expect(audio.disposeCount, 1);
    });

    test('tracks the mute flag without touching a plugin', () async {
      final audio = SilentGameAudio();
      expect(audio.isMuted, isFalse);

      await audio.setMuted(true);
      expect(audio.isMuted, isTrue);

      await audio.setMuted(false);
      expect(audio.isMuted, isFalse);
    });
  });
}
