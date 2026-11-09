import 'dart:math' as math;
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
    WidgetTester tester, {
    Size surface = const Size(800, 400),
  }) async {
    await tester.binding.setSurfaceSize(surface);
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
            candidate.accents.length == 5 &&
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

    expect(map.tiles, hasLength(195));
    expect(tester.takeException(), isNull);
  });

  testWidgets('thirty-six tiles are path, three pads, rest ground', (
    tester,
  ) async {
    final (_, map) = await pumpGame(tester);

    expect(map.tiles.where((t) => t.type == MapCellType.path), hasLength(36));
    expect(
      map.tiles.where((t) => t.type == MapCellType.towerPad),
      hasLength(3),
    );
    expect(
      map.tiles.where((t) => t.type == MapCellType.ground),
      hasLength(156),
    );
  });

  testWidgets('path, pad and ground tiles are visually distinct', (
    tester,
  ) async {
    final (_, map) = await pumpGame(tester);

    final pathTile = map.tiles.firstWhere((t) => t.type == MapCellType.path);
    final padTile = map.tiles.firstWhere((t) => t.type == MapCellType.towerPad);
    final groundTile = map.tiles.firstWhere(
      (t) => t.type == MapCellType.ground,
    );

    expect(pathTile.tileTint, BattlefieldMap.pathTint);
    expect(padTile.tileTint, BattlefieldMap.towerPadTint);
    expect(groundTile.tileTint, BattlefieldMap.groundTint);
    expect(
      {pathTile.tileTint, padTile.tileTint, groundTile.tileTint},
      hasLength(3),
      reason: 'all three cell tints must differ',
    );
    expect(
      padTile.paint.colorFilter,
      isNot(pathTile.paint.colorFilter),
      reason: 'pad tiles must paint differently from path tiles',
    );
    expect(
      padTile.paint.colorFilter,
      isNot(groundTile.paint.colorFilter),
      reason: 'pad tiles must paint differently from ground tiles',
    );
  });

  testWidgets('tower pads render red accent markers', (tester) async {
    final (_, map) = await pumpGame(tester);

    final padAccents = map.accents
        .where((t) => t.kind == MapAccentKind.towerPad)
        .toList();
    expect(padAccents, hasLength(3));
    expect(padAccents.map((t) => t.cell), unorderedEquals(layout.towerPads));
    for (final accent in padAccents) {
      expect(accent.ringTint, BattlefieldMap.towerPadTint);
    }
  });

  testWidgets('entry decor has a green accent and base a yellow one', (
    tester,
  ) async {
    final (game, map) = await pumpGame(tester);

    final spawn = map.decorTiles.firstWhere(
      (t) => t.kind == MapDecorKind.spawn,
    );
    final base = map.decorTiles.firstWhere((t) => t.kind == MapDecorKind.base);

    expect(spawn.cell, const GridPoint(12, 2));
    expect(base.cell, const GridPoint(2, 10));
    expect(
      spawn.sprite!.image,
      same(game.images.fromCache(Assets.sprites.spawnSquare.path)),
    );
    expect(
      base.sprite!.image,
      same(game.images.fromCache(Assets.sprites.towerSquareTopA.path)),
    );

    final spawnAccent = map.accents.firstWhere(
      (t) => t.kind == MapAccentKind.spawn,
    );
    final baseAccent = map.accents.firstWhere(
      (t) => t.kind == MapAccentKind.base,
    );
    expect(spawnAccent.cell, const GridPoint(12, 2));
    expect(spawnAccent.ringTint, BattlefieldMap.spawnAccentTint);
    expect(baseAccent.cell, const GridPoint(2, 10));
    expect(baseAccent.ringTint, BattlefieldMap.baseAccentTint);
    expect(spawnAccent.ringTint, isNot(baseAccent.ringTint));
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
    expect(
      baseCenter.x,
      closeTo(
        (layout.base.col - layout.base.row) * BattlefieldMap.isoHalfW,
        1e-4,
      ),
    );
    expect(
      baseCenter.y,
      closeTo(
        (layout.base.col + layout.base.row) * BattlefieldMap.isoHalfH,
        1e-4,
      ),
    );
  });

  testWidgets('camera zoom contain-fits the board in the game area', (
    tester,
  ) async {
    final (game, map) = await pumpGame(tester);

    final zoom = game.camera.viewfinder.zoom;
    expect(zoom, greaterThan(0));

    // Projected board must fit the canvas without cropping.
    final canvas = game.canvasSize;
    final extent = map.boardExtent();
    expect(extent.x * zoom, lessThanOrEqualTo(canvas.x + 1e-3));
    expect(extent.y * zoom, lessThanOrEqualTo(canvas.y + 1e-3));

    // Contain-fit is tight: one axis exactly fills the available space.
    final fill = math.max(
      extent.x * zoom / canvas.x,
      extent.y * zoom / canvas.y,
    );
    expect(fill, closeTo(1, 1e-3));
  });

  testWidgets('camera zoom adapts to different surface sizes', (tester) async {
    final (gameSmall, mapSmall) = await pumpGame(
      tester,
      surface: const Size(800, 400),
    );
    final zoomSmall = gameSmall.camera.viewfinder.zoom;
    final canvasSmall = gameSmall.canvasSize;

    final (gameLarge, mapLarge) = await pumpGame(
      tester,
      surface: const Size(1200, 700),
    );
    final zoomLarge = gameLarge.camera.viewfinder.zoom;
    final canvasLarge = gameLarge.canvasSize;

    expect(zoomSmall, greaterThan(0));
    expect(zoomLarge, greaterThan(0));
    expect(
      zoomSmall,
      isNot(closeTo(zoomLarge, 1e-6)),
      reason: 'zoom must respond to the available canvas size',
    );

    // Both mounts stay contain-fit and tight on one axis.
    for (final (map, zoom, canvas) in [
      (mapSmall, zoomSmall, canvasSmall),
      (mapLarge, zoomLarge, canvasLarge),
    ]) {
      final extent = map.boardExtent();
      expect(extent.x * zoom, lessThanOrEqualTo(canvas.x + 1e-3));
      expect(extent.y * zoom, lessThanOrEqualTo(canvas.y + 1e-3));
      final fill = math.max(
        extent.x * zoom / canvas.x,
        extent.y * zoom / canvas.y,
      );
      expect(fill, closeTo(1, 1e-3));
    }
  });
}
