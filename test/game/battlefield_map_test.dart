import 'dart:typed_data';

import 'package:doodle_forge/game/battlefield_map.dart';
import 'package:doodle_forge/game/doodle_forge_game.dart';
import 'package:doodle_forge/game/game_session.dart';
import 'package:doodle_forge/game/map_layout.dart';
import 'package:doodle_forge/game/stroke_store.dart';
import 'package:doodle_forge/gen/assets.gen.dart';
import 'package:doodle_forge/recognition/quickdraw_classifier.dart';
import 'package:flame/game.dart';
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
  _SeededSessionCubit()
    : super(classifier: _FakeClassifier(), strokes: StrokeStore()) {
    emit(const GameSessionState());
  }
}

BattlefieldMap? _mapOf(DoodleForgeGame game) {
  final found = game.world.descendants().whereType<BattlefieldMap>();
  return found.isEmpty ? null : found.single;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final layout = MapLayout.v1;

  Future<(DoodleForgeGame, BattlefieldMap)> pumpGame(
    WidgetTester tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(800, 400));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final cubit = _SeededSessionCubit();
    addTearDown(cubit.close);

    final game = DoodleForgeGame(sessionCubit: cubit);
    await tester.pumpWidget(MaterialApp(home: GameWidget(game: game)));
    await tester.pump();
    // Sprite.load uses real async; the widget tester clock is fake.
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 200)),
    );
    await tester.pump();
    game.pauseEngine();

    // Sibling mounting stalls behind this map's sprite loads, so drive the
    // lifecycle and wait for real async work until the map is fully built.
    BattlefieldMap? map;
    await tester.runAsync(() async {
      for (var i = 0; i < 40; i++) {
        game.update(0);
        final candidate = _mapOf(game);
        if (candidate != null &&
            candidate.tiles.isNotEmpty &&
            candidate.decorTiles.length == 2) {
          map = candidate;
          return;
        }
        await Future<void>.delayed(const Duration(milliseconds: 16));
      }
    });
    game.update(0);
    await tester.pump();
    expect(map, isNotNull, reason: 'battlefield map never mounted');
    return (game, map!);
  }

  testWidgets('map renders one tile per v1 cell', (tester) async {
    final (_, map) = await pumpGame(tester);

    expect(map.tiles, hasLength(layout.cols * layout.rows));
    expect(tester.takeException(), isNull);
  });

  testWidgets('fourteen tiles are path and the rest buildable', (tester) async {
    final (_, map) = await pumpGame(tester);

    final pathTiles = map.tiles.where((t) => t.type == MapCellType.path);
    final buildableTiles = map.tiles.where(
      (t) => t.type == MapCellType.buildable,
    );
    expect(pathTiles, hasLength(14));
    expect(buildableTiles, hasLength(layout.cols * layout.rows - 14));
  });

  testWidgets('path tiles are visually distinct from buildable tiles', (
    tester,
  ) async {
    final (_, map) = await pumpGame(tester);

    final pathTile = map.tiles.firstWhere((t) => t.type == MapCellType.path);
    final buildableTile = map.tiles.firstWhere(
      (t) => t.type == MapCellType.buildable,
    );

    expect(pathTile.tileTint, BattlefieldMap.pathTint);
    expect(buildableTile.tileTint, BattlefieldMap.buildableTint);
    expect(pathTile.tileTint, isNot(buildableTile.tileTint));
    expect(
      pathTile.paint.colorFilter,
      isNot(buildableTile.paint.colorFilter),
      reason: 'path and buildable tiles must paint with different tints',
    );
  });

  testWidgets('spawn and base decor render at the path endpoints', (
    tester,
  ) async {
    final (game, map) = await pumpGame(tester);

    final spawn = map.decorTiles.firstWhere(
      (t) => t.kind == MapDecorKind.spawn,
    );
    final base = map.decorTiles.firstWhere((t) => t.kind == MapDecorKind.base);

    expect(spawn.cell, layout.spawn);
    expect(base.cell, layout.base);
    expect(
      spawn.sprite!.image,
      same(game.images.fromCache(Assets.sprites.spawnSquare.path)),
    );
    expect(
      base.sprite!.image,
      same(game.images.fromCache(Assets.sprites.towerSquareTopA.path)),
    );
  });

  testWidgets('cellCenter matches the spawn tile position', (tester) async {
    final (_, map) = await pumpGame(tester);

    final spawnTile = map.tiles.firstWhere((t) => t.cell == layout.spawn);
    final spawnDecor = map.decorTiles.firstWhere(
      (t) => t.kind == MapDecorKind.spawn,
    );

    expect(map.cellCenter(layout.spawn), spawnTile.position);
    expect(map.cellCenter(layout.spawn), spawnDecor.position);

    final baseCenter = map.cellCenter(layout.base);
    // Flame's Vector2 stores 32-bit floats, so allow float32 rounding.
    expect(baseCenter.x, closeTo((5 - 4) * BattlefieldMap.isoHalfW, 1e-4));
    expect(baseCenter.y, closeTo((5 + 4) * BattlefieldMap.isoHalfH, 1e-4));
  });
}
