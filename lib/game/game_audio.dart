import 'dart:async';

import 'package:flame_audio/flame_audio.dart';

/// Everything the match needs from sound, behind one seam.
///
/// Gameplay code talks to this interface only, so tests can swap in
/// [SilentGameAudio] and never touch a platform plugin.
///
/// Music owns a single looping track: [startMusic] restarts it, [pauseMusic]
/// and [resumeMusic] keep its position, and [stopMusic] releases it. Playing
/// two tracks at once is unreachable by construction.
abstract class GameAudio {
  /// Starts (or restarts) the looping battlefield track.
  Future<void> startMusic();

  /// Pauses the track, keeping its position.
  Future<void> pauseMusic();

  /// Resumes a paused track; a stopped track stays silent.
  Future<void> resumeMusic();

  /// Stops the track and forgets it, so a later [resumeMusic] does nothing.
  Future<void> stopMusic();

  /// Plays one enemy footfall.
  void playEnemyStep();

  /// Plays one projectile impact on an enemy.
  void playEnemyHit();

  /// Plays one structure landing impact.
  void playStructureLand();

  /// Silences or restores music and sound effects immediately.
  Future<void> setMuted(bool muted);

  /// Whether audio is muted right now.
  bool get isMuted;

  /// Releases every player this instance owns.
  Future<void> dispose();
}

/// No-op [GameAudio]: the implementation tests run against.
///
/// It still records every call and tracks [isMuted], so the wiring and the HUD
/// toggle behave exactly as they do with a real backend. Production never
/// swaps it in: [FlameGameAudio] degrades to the same silence by itself.
class SilentGameAudio implements GameAudio {
  bool _muted = false;

  /// Music controls received, for tests that assert the wiring.
  int startMusicCount = 0;
  int pauseMusicCount = 0;
  int resumeMusicCount = 0;
  int stopMusicCount = 0;

  /// Effects played, for tests that assert the wiring.
  int enemyStepCount = 0;
  int enemyHitCount = 0;
  int structureLandCount = 0;
  int disposeCount = 0;

  @override
  bool get isMuted => _muted;

  @override
  Future<void> startMusic() async => startMusicCount++;

  @override
  Future<void> pauseMusic() async => pauseMusicCount++;

  @override
  Future<void> resumeMusic() async => resumeMusicCount++;

  @override
  Future<void> stopMusic() async => stopMusicCount++;

  @override
  void playEnemyStep() => enemyStepCount++;

  @override
  void playEnemyHit() => enemyHitCount++;

  @override
  void playStructureLand() => structureLandCount++;

  @override
  Future<void> setMuted(bool muted) async => _muted = muted;

  @override
  Future<void> dispose() async => disposeCount++;
}

/// Real [GameAudio], backed by `flame_audio` (and therefore `audioplayers`).
///
/// Every platform call is guarded: the first failure marks the instance broken
/// and every later call becomes a no-op. A device in silent mode, a missing
/// audio device or a plugin that is not registered must never surface an
/// exception into the game loop, and audio is never worth crashing a match.
class FlameGameAudio implements GameAudio {
  /// Asset paths, relative to Flame's `assets/audio/` prefix.
  static const String musicAsset = 'music/map_theme.mp3';
  static const String stepAsset = 'sfx/enemy_step.mp3';
  static const String hitAsset = 'sfx/enemy_hit.mp3';
  static const String landAsset = 'sfx/structure_land.mp3';

  /// Music sits under the effects so gameplay beats stay readable.
  static const double musicVolume = 0.35;
  static const double stepVolume = 0.45;
  static const double hitVolume = 0.55;
  static const double landVolume = 0.7;

  /// Caps how many of each effect can overlap.
  static const int stepVoices = 3;
  static const int hitVoices = 3;
  static const int landVoices = 2;

  /// Music must not steal focus from other apps, and the effects must not
  /// steal it from the music.
  static final AudioContext _mixContext = AudioContextConfig(
    focus: AudioContextConfigFocus.mixWithOthers,
  ).build();

  AudioPlayer? _music;
  Future<AudioPool?>? _steps;
  Future<AudioPool?>? _hits;
  Future<AudioPool?>? _lands;

  bool _muted = false;
  bool _broken = false;

  /// Whether music was started and not stopped since.
  bool _musicWanted = false;

  @override
  bool get isMuted => _muted;

  @override
  Future<void> startMusic() async {
    _musicWanted = true;
    if (_broken) return;

    // Flame's cache owns the `assets/audio/` prefix; the default
    // audioplayers cache would look for `assets/music/...` and fail.
    final player = _music ??= (AudioPlayer()
      ..audioCache = FlameAudio.audioCache);
    await _guard(() async {
      await player.setReleaseMode(ReleaseMode.loop);
      await player.setAudioContext(_mixContext);
      await player.setVolume(_muted ? 0 : musicVolume);
      await player.setSource(AssetSource(musicAsset));
      await player.resume();
    });
  }

  @override
  Future<void> pauseMusic() async {
    if (_broken) return;
    await _guard(() async {
      await _music?.pause();
    });
  }

  @override
  Future<void> resumeMusic() async {
    if (_broken || !_musicWanted) return;
    await _guard(() async {
      await _music?.resume();
    });
  }

  @override
  Future<void> stopMusic() async {
    _musicWanted = false;
    if (_broken) return;
    await _guard(() async {
      await _music?.stop();
    });
  }

  @override
  void playEnemyStep() {
    _playEffect(
      pool: _steps ??= _createPool(stepAsset, stepVoices),
      volume: stepVolume,
    );
  }

  @override
  void playEnemyHit() {
    _playEffect(
      pool: _hits ??= _createPool(hitAsset, hitVoices),
      volume: hitVolume,
    );
  }

  @override
  void playStructureLand() {
    _playEffect(
      pool: _lands ??= _createPool(landAsset, landVoices),
      volume: landVolume,
    );
  }

  @override
  Future<void> setMuted(bool muted) async {
    _muted = muted;
    if (_broken) return;
    await _guard(() async {
      await _music?.setVolume(muted ? 0 : musicVolume);
    });
    // Releasing the pools is the only way to cut sounds already in flight;
    // they are recreated lazily on the next unmuted effect.
    if (muted) await _releaseEffects();
  }

  @override
  Future<void> dispose() async {
    final music = _music;
    final steps = _steps;
    final hits = _hits;
    final lands = _lands;
    _music = null;
    _steps = null;
    _hits = null;
    _lands = null;
    _musicWanted = false;
    if (_broken) return;

    await _guard(() async {
      await music?.dispose();
      await _disposePool(steps);
      await _disposePool(hits);
      await _disposePool(lands);
    });
  }

  void _playEffect({required Future<AudioPool?> pool, required double volume}) {
    if (_broken || _muted) return;
    unawaited(
      pool
          .then((AudioPool? value) async {
            if (value == null || _muted) return;
            await value.start(volume: volume);
          })
          .catchError((Object _) {}),
    );
  }

  Future<AudioPool?> _createPool(String asset, int maxPlayers) async {
    if (_broken) return null;
    try {
      return await AudioPool.create(
        source: AssetSource(asset),
        audioCache: FlameAudio.audioCache,
        maxPlayers: maxPlayers,
        audioContext: _mixContext,
      );
    } catch (_) {
      _broken = true;
      return null;
    }
  }

  Future<void> _releaseEffects() async {
    final steps = _steps;
    final hits = _hits;
    final lands = _lands;
    _steps = null;
    _hits = null;
    _lands = null;
    await _guard(() async {
      await _disposePool(steps);
      await _disposePool(hits);
      await _disposePool(lands);
    });
  }

  Future<void> _disposePool(Future<AudioPool?>? pool) async {
    final value = await pool;
    await value?.dispose();
  }

  /// Runs one platform operation, turning the first failure into silence.
  Future<void> _guard(Future<void> Function() operation) async {
    try {
      await operation();
    } catch (_) {
      _broken = true;
    }
  }
}

/// Lets a sound through only once its minimum spacing elapsed.
///
/// Pure and engine-agnostic: the caller owns the clock, so the rule can be
/// unit-tested without a game loop.
class SoundThrottle {
  SoundThrottle({required this.minInterval});

  /// Seconds that must pass between two allowed plays.
  final double minInterval;

  double _lastPlayed = double.negativeInfinity;

  /// Whether a play is allowed at [now]; records the play when it is.
  bool ready(double now) {
    if (now - _lastPlayed < minInterval) return false;
    _lastPlayed = now;
    return true;
  }

  /// Forgets the last play, so the next [ready] passes.
  void reset() => _lastPlayed = double.negativeInfinity;
}
