import 'dart:math' as math;

import 'package:flame/components.dart';
import 'package:flame/effects.dart';
import 'package:flame/game.dart';
import 'package:flame_bloc/flame_bloc.dart';
import 'package:flutter/animation.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';

import '../gen/assets.gen.dart';
import 'doodle_sprite_map.dart';
import 'game_session.dart';
import 'landing_dust.dart';

class DoodleForgeGame extends FlameGame {
  DoodleForgeGame({required this.sessionCubit});

  final GameSessionCubit sessionCubit;

  @override
  Color backgroundColor() => const Color(0xFF1E2430);

  @override
  Future<void> onLoad() async {
    // flutter_gen paths are full asset paths (e.g. assets/sprites/...).
    images.prefix = '';

    await world.add(
      FlameBlocProvider<GameSessionCubit, GameSessionState>.value(
        value: sessionCubit,
        children: [BattlefieldMap(), DoodleSpriteSlot()],
      ),
    );
  }
}

/// Static isometric snow-tile grid — visual map only (no pathfinding).
class BattlefieldMap extends PositionComponent
    with HasGameReference<DoodleForgeGame> {
  static const int cols = 5;
  static const int rows = 4;
  static const double tileSize = 72;
  static const double isoHalfW = tileSize * 0.5;
  static const double isoHalfH = tileSize * 0.28;

  @override
  Future<void> onLoad() async {
    final sprite = await Sprite.load(
      Assets.sprites.snowTile.path,
      images: game.images,
    );

    // Origin at viewport center; build a small diamond grid behind the unit.
    for (var row = 0; row < rows; row++) {
      for (var col = 0; col < cols; col++) {
        final x = (col - row) * isoHalfW;
        final y = (col + row) * isoHalfH;
        await add(
          SpriteComponent(
            sprite: sprite,
            size: Vector2.all(tileSize),
            anchor: Anchor.center,
            position: Vector2(x, y),
            // Paint tiles slightly dimmer so the summoned unit reads on top.
            paint: Paint()
              ..filterQuality = FilterQuality.none
              ..colorFilter = const ColorFilter.mode(
                Color(0xFFB0B8C4),
                BlendMode.modulate,
              ),
            priority: row + col,
          ),
        );
      }
    }

    // Center the grid roughly under the camera origin.
    final centerCol = (cols - 1) / 2;
    final centerRow = (rows - 1) / 2;
    position = Vector2(
      -(centerCol - centerRow) * isoHalfW,
      -(centerCol + centerRow) * isoHalfH,
    );
  }
}

class DoodleSpriteSlot extends PositionComponent
    with
        HasGameReference<DoodleForgeGame>,
        FlameBlocListenable<GameSessionCubit, GameSessionState> {
  static const double spriteSize = 96;

  /// Rest pose: slight lift so the unit sits on the center tile.
  static Vector2 get restOffset => Vector2(0, -18);

  static const double dropHeight = 160;
  static const double dropDuration = 0.38;

  /// Caps a single tick so a hitch (cached reload + picker rebuild) cannot
  /// swallow the whole fall. 30 fps still looks like one frame, not a teleport.
  static const double maxStep = 1 / 30;

  /// Puff origin near the sprite's feet, not its center.
  static Vector2 get dustOffset => Vector2(0, 16);

  SpriteComponent? _sprite;
  String? _shownLabel;
  int _dropGen = 0;

  @visibleForTesting
  SpriteComponent? get placedSprite => _sprite;

  @visibleForTesting
  Iterable<ParticleSystemComponent> get dustPuffs =>
      children.whereType<ParticleSystemComponent>();

  @override
  Future<void> onLoad() async {
    // Draw above the tile grid.
    priority = 100;
  }

  @override
  bool listenWhen(GameSessionState previousState, GameSessionState newState) {
    // [prediction] is the confirmed picker choice, not the raw top-1 guess.
    return previousState.prediction?.label != newState.prediction?.label ||
        previousState.phase != newState.phase;
  }

  @override
  void onInitialState(GameSessionState state) => _applyState(state);

  @override
  void onNewState(GameSessionState state) => _applyState(state);

  void _applyState(GameSessionState state) {
    final prediction = state.prediction;
    if (prediction == null || state.phase != RoundPhase.result) {
      _clearSprite();
      return;
    }
    _showLabel(prediction.label);
  }

  Future<void> _showLabel(String label) async {
    if (_shownLabel == label && _sprite != null) return;

    final entry = spriteEntryForLabel(label);
    if (entry == null) {
      _clearSprite();
      return;
    }

    _clearSprite();
    final gen = _dropGen;
    _shownLabel = label;

    final sprite = await Sprite.load(entry.asset.path, images: game.images);
    if (!isMounted || gen != _dropGen) return;

    final component = _DropInSprite(
      sprite: sprite,
      onLanded: () => _onLanded(gen),
    );
    _sprite = component;
    await add(component);
    if (!isMounted || gen != _dropGen) {
      component.removeFromParent();
      if (identical(_sprite, component)) {
        _sprite = null;
      }
    }
  }

  void _onLanded(int gen) {
    if (gen != _dropGen || !isMounted) return;
    final sprite = _sprite;
    if (sprite == null) return;

    sprite.add(
      ScaleEffect.by(
        Vector2(1.12, 0.88),
        EffectController(duration: 0.08, reverseDuration: 0.12),
      ),
    );
    add(landingDust(position: dustOffset));
  }

  void _clearSprite() {
    _dropGen++;
    _shownLabel = null;
    _sprite?.removeFromParent();
    _sprite = null;
    for (final puff in dustPuffs.toList()) {
      puff.removeFromParent();
    }
  }
}

/// Falls from [DoodleSpriteSlot.dropHeight] onto the rest pose.
///
/// [MoveEffect] uses the raw frame `dt`. After the first pick, `Sprite.load`
/// is cached and the picker rebuilds in the same frame, so that `dt` can be
/// hundreds of milliseconds and the fall teleports. This clamps each tick.
class _DropInSprite extends SpriteComponent {
  _DropInSprite({required Sprite sprite, required this.onLanded})
    : super(
        sprite: sprite,
        size: Vector2.all(DoodleSpriteSlot.spriteSize),
        anchor: Anchor.center,
        position: Vector2(
          DoodleSpriteSlot.restOffset.x,
          DoodleSpriteSlot.restOffset.y - DoodleSpriteSlot.dropHeight,
        ),
        paint: Paint()..filterQuality = FilterQuality.none,
        priority: 100,
      );

  final VoidCallback onLanded;
  double _elapsed = 0;
  bool _landed = false;

  @override
  void update(double dt) {
    super.update(dt);
    if (_landed) return;

    _elapsed += math.min(dt, DoodleSpriteSlot.maxStep);
    final t = (_elapsed / DoodleSpriteSlot.dropDuration).clamp(0.0, 1.0);
    final startY = DoodleSpriteSlot.restOffset.y - DoodleSpriteSlot.dropHeight;
    y =
        startY +
        (DoodleSpriteSlot.restOffset.y - startY) * Curves.easeIn.transform(t);

    if (t >= 1) {
      _landed = true;
      position = DoodleSpriteSlot.restOffset;
      onLanded();
    }
  }
}
