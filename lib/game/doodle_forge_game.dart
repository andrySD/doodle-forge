import 'package:flame/components.dart';
import 'package:flame/game.dart';
import 'package:flame_bloc/flame_bloc.dart';
import 'package:flutter/painting.dart';

import '../gen/assets.gen.dart';
import 'doodle_sprite_map.dart';
import 'game_session.dart';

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

  SpriteComponent? _sprite;
  String? _shownLabel;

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

    final sprite = await Sprite.load(entry.asset.path, images: game.images);
    if (!isMounted) return;

    _clearSprite();
    _shownLabel = label;

    final component = SpriteComponent(
      sprite: sprite,
      size: Vector2.all(spriteSize),
      anchor: Anchor.center,
      // Slight lift so the unit sits on the center tile, not buried in it.
      position: Vector2(0, -18),
      paint: Paint()..filterQuality = FilterQuality.none,
      priority: 100,
    );
    _sprite = component;
    await add(component);
  }

  void _clearSprite() {
    _shownLabel = null;
    _sprite?.removeFromParent();
    _sprite = null;
  }
}
