import 'package:flame/components.dart';
import 'package:flame/game.dart';
import 'package:flame_bloc/flame_bloc.dart';
import 'package:flutter/painting.dart';

import 'doodle_sprite_map.dart';
import 'game_session.dart';

class DoodleForgeGame extends FlameGame {
  DoodleForgeGame({required this.sessionCubit});

  final GameSessionCubit sessionCubit;

  @override
  Color backgroundColor() => const Color(0xFF2A2F3A);

  @override
  Future<void> onLoad() async {
    // flutter_gen paths are full asset paths (e.g. assets/sprites/...).
    images.prefix = '';

    await world.add(
      FlameBlocProvider<GameSessionCubit, GameSessionState>.value(
        value: sessionCubit,
        children: [DoodleSpriteSlot()],
      ),
    );
  }
}

class DoodleSpriteSlot extends PositionComponent
    with
        HasGameReference<DoodleForgeGame>,
        FlameBlocListenable<GameSessionCubit, GameSessionState> {
  static const double spriteSize = 64;

  SpriteComponent? _sprite;
  String? _shownLabel;

  @override
  bool listenWhen(
    GameSessionState previousState,
    GameSessionState newState,
  ) {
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

    // Camera viewfinder defaults to world origin at viewport center.
    // Native sprites are 64×64; nearest-neighbor keeps edges crisp at 1:1.
    final component = SpriteComponent(
      sprite: sprite,
      size: Vector2.all(spriteSize),
      anchor: Anchor.center,
      position: Vector2.zero(),
      paint: Paint()..filterQuality = FilterQuality.none,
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
