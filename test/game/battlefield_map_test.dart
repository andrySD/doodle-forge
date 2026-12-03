import 'dart:math' as math;
import 'dart:typed_data';

import 'package:doodle_forge/game/ambient_motes.dart';
import 'package:doodle_forge/game/battlefield_map.dart';
import 'package:doodle_forge/game/doodle_forge_game.dart';
import 'package:doodle_forge/game/game_audio.dart';
import 'package:doodle_forge/game/game_session.dart';
import 'package:doodle_forge/game/map_decoration.dart';
import 'package:doodle_forge/game/map_geometry.dart';
import 'package:doodle_forge/game/map_layout.dart';
import 'package:doodle_forge/game/stroke_store.dart';
import 'package:doodle_forge/gen/assets.gen.dart';
import 'package:doodle_forge/recognition/quickdraw_classifier.dart';
import 'package:flame/components.dart' show Anchor, SpriteComponent, Vector2;
import 'package:flame/effects.dart' show ScaleEffect;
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
    DecorationSpriteLoader? decorationLoader,
    bool withAmbientMotes = true,
  }) async {
    await tester.binding.setSurfaceSize(surface);
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final cubit = _SeededSessionCubit();
    addTearDown(cubit.close);

    final game = DoodleForgeGame(
      sessionCubit: cubit,
      audio: SilentGameAudio(),
      decorationLoader: decorationLoader,
      withAmbientMotes: withAmbientMotes,
    );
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
        if (candidate != null && candidate.isReady) {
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

  testWidgets('map mounts a continuous grid-free terrain', (tester) async {
    final (_, map) = await pumpGame(tester);

    final terrain = map.terrain;
    expect(terrain, isNotNull);
    expect(terrain!.layout, same(layout));
    expect(terrain.fieldRect.width, greaterThan(5000));
    expect(terrain.fieldRect.contains(map.boardRect().center), isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('terrain covers the visible game panel at any aspect ratio', (
    tester,
  ) async {
    for (final surface in const [Size(500, 800), Size(1100, 900)]) {
      final (game, map) = await pumpGame(tester, surface: surface);

      final zoom = game.camera.viewfinder.zoom;
      expect(zoom, greaterThan(0));
      final visible = Rect.fromCenter(
        center: Offset(map.boardCenterLocal().x, map.boardCenterLocal().y),
        width: game.canvasSize.x / zoom,
        height: game.canvasSize.y / zoom,
      );
      final terrain = map.terrainRect();

      expect(terrain.left, lessThanOrEqualTo(visible.left));
      expect(terrain.top, lessThanOrEqualTo(visible.top));
      expect(terrain.right, greaterThanOrEqualTo(visible.right));
      expect(terrain.bottom, greaterThanOrEqualTo(visible.bottom));
    }
  });

  testWidgets('no ground tile sprites are mounted', (tester) async {
    final (_, map) = await pumpGame(tester);

    final sprites = map.children.whereType<SpriteComponent>().toList();
    expect(
      sprites,
      hasLength(
        map.accents.length + map.decorTiles.length + map.decorations.length,
      ),
      reason: 'only accents, endpoint decor and scenery may be sprites',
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

  testWidgets('tower pads breathe until a spot is picked', (tester) async {
    final (game, map) = await pumpGame(tester);
    final pads = map.accents
        .where((a) => a.kind == MapAccentKind.towerPad)
        .toList();
    expect(pads, hasLength(3));
    expect(pads.every((p) => p.attention), isTrue);

    game.update(0.45);
    for (final pad in pads) {
      expect(pad.scale.x, greaterThan(1.02));
    }

    map.selectCellAt(map.cellCenter(const GridPoint(10, 3)));
    game.update(0);
    await tester.pump();

    // Once a spot is picked the pads calm down; the gold ring marks the
    // chosen one instead.
    for (final pad in pads) {
      expect(pad.attention, isFalse);
      game.update(0.45);
      expect(pad.scale.x, 1);
      expect(pad.scale.y, 1);
    }
  });

  testWidgets('tapping a tower pad selects it and mounts the ring', (
    tester,
  ) async {
    final (game, map) = await pumpGame(tester);
    const pad = GridPoint(10, 3);

    map.selectCellAt(map.cellCenter(pad));
    game.update(0);
    await tester.pump();

    expect(game.sessionCubit.state.selectedCell, pad);
    expect(map.selection, isNotNull);
    expect(map.selection!.cell, pad);
    expect(map.selection!.position.x, closeTo(map.cellCenter(pad).x, 1e-4));
    expect(map.selection!.position.y, closeTo(map.cellCenter(pad).y, 1e-4));
    expect(
      map.selection!.priority,
      greaterThan(map.accents.firstWhere((a) => a.cell == pad).priority),
    );
    // The marker breathes so the player cannot miss the chosen spot.
    expect(map.selection!.children.whereType<ScaleEffect>(), isNotEmpty);
    expect(map.selection!.size.x, greaterThan(BattlefieldMap.tileSize));
  });

  testWidgets('taps on path, ground or off-board cells reject the placement', (
    tester,
  ) async {
    final (game, map) = await pumpGame(tester);

    map.selectCellAt(map.cellCenter(layout.spawn));
    map.selectCellAt(map.cellCenter(const GridPoint(0, 0)));
    map.selectCellAt(Vector2(-5000, -5000));
    game.update(0);
    await tester.pump();

    expect(game.sessionCubit.state.selectedCell, isNull);
    expect(map.selection, isNull);
    expect(tester.takeException(), isNull);
  });

  testWidgets('selection ring moves to the newly tapped pad', (tester) async {
    final (game, map) = await pumpGame(tester);

    map.selectCellAt(map.cellCenter(const GridPoint(10, 3)));
    game.update(0);
    await tester.pump();
    final first = map.selection;
    expect(first, isNotNull);

    map.selectCellAt(map.cellCenter(const GridPoint(5, 7)));
    game.update(0);
    await tester.pump();

    expect(map.selection, isNotNull);
    expect(map.selection!.cell, const GridPoint(5, 7));
    expect(map.selection, isNot(same(first)));
    expect(map.children.whereType<MapSelectionComponent>(), hasLength(1));
  });

  testWidgets('a real tap on a pad selects it', (tester) async {
    final (game, map) = await pumpGame(tester);
    const pad = GridPoint(10, 3);

    final canvasPoint = game.camera.localToGlobal(map.worldCellCenter(pad));
    await tester.tapAt(Offset(canvasPoint.x, canvasPoint.y));
    // Drain the multi-tap countdown timer created by the gesture detector.
    await tester.pump(const Duration(milliseconds: 400));
    game.update(0);
    await tester.pump();

    expect(game.sessionCubit.state.selectedCell, pad);
  });

  test('cellAt maps every cell center back to its cell', () {
    for (var row = 0; row < layout.rows; row++) {
      for (var col = 0; col < layout.cols; col++) {
        final cell = GridPoint(col, row);
        expect(MapGeometry.cellAt(MapGeometry.cellCenter(cell), layout), cell);
      }
    }
    expect(MapGeometry.cellAt(Vector2(-5000, -5000), layout), isNull);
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

    final spawnDecor = map.decorTiles.firstWhere(
      (t) => t.kind == MapDecorKind.spawn,
    );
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

  testWidgets('decoration is deterministic across mounts', (tester) async {
    final (_, first) = await pumpGame(tester);
    final (_, second) = await pumpGame(tester);

    List<String> signature(BattlefieldMap map) => [
      for (final decoration in map.decorations)
        '${decoration.spot.kind.name}@${decoration.spot.cell}:'
            '${decoration.priority}:'
            '${decoration.position.x},${decoration.position.y}',
    ];

    expect(first.decorations, isNotEmpty);
    expect(signature(first), signature(second));
  });

  testWidgets('decoration on board cells avoids gameplay cells', (
    tester,
  ) async {
    final (_, map) = await pumpGame(tester);

    final blocked = {...layout.pathCells, ...layout.towerPads};
    bool adjacentToBlocked(GridPoint cell) {
      for (var dc = -1; dc <= 1; dc++) {
        for (var dr = -1; dr <= 1; dr++) {
          if (blocked.contains(GridPoint(cell.col + dc, cell.row + dr))) {
            return true;
          }
        }
      }
      return false;
    }

    final onBoard = map.decorations.where(
      (d) => layout.inBounds(d.spot.cell.col, d.spot.cell.row),
    );
    expect(onBoard, isNotEmpty);

    for (final decoration in onBoard) {
      final cell = decoration.spot.cell;
      expect(
        layout.cellTypeAt(cell.col, cell.row),
        MapCellType.ground,
        reason: '$cell must be plain ground',
      );
      expect(
        adjacentToBlocked(cell),
        isFalse,
        reason: '$cell must be at least one cell away from path/pads',
      );
      expect(cell, isNot(layout.spawn));
      expect(cell, isNot(layout.base));
    }
  });

  testWidgets('decoration covers the board rim and the outer grass', (
    tester,
  ) async {
    final (_, map) = await pumpGame(tester);

    final onBoard = map.decorations.where(
      (d) => layout.inBounds(d.spot.cell.col, d.spot.cell.row),
    );
    final offBoard = map.decorations.where(
      (d) => !layout.inBounds(d.spot.cell.col, d.spot.cell.row),
    );

    expect(onBoard.length, greaterThan(20));
    expect(offBoard.length, greaterThanOrEqualTo(50));
  });

  testWidgets('trees are plentiful and range from saplings to big stands', (
    tester,
  ) async {
    final (_, map) = await pumpGame(tester);

    final treeSizes = [
      for (final decoration in map.decorations)
        if (decoration.spot.kind == MapDecorationKind.tree ||
            decoration.spot.kind == MapDecorationKind.treeCluster)
          decoration.size.x,
    ]..sort();

    expect(treeSizes.length, greaterThanOrEqualTo(60));
    // Small saplings and clearly larger stands must both exist.
    expect(treeSizes.first, lessThan(BattlefieldMap.tileSize * 1.1));
    expect(treeSizes.last, greaterThan(BattlefieldMap.tileSize * 1.7));
    expect(treeSizes.last / treeSizes.first, greaterThan(1.6));
  });

  testWidgets('trees spread across the board and the outer grass', (
    tester,
  ) async {
    final (_, map) = await pumpGame(tester);

    final treeCells = {
      for (final decoration in map.decorations)
        if (decoration.spot.kind == MapDecorationKind.tree ||
            decoration.spot.kind == MapDecorationKind.treeCluster)
          decoration.spot.cell,
    };
    final onBoard = treeCells
        .where((cell) => layout.inBounds(cell.col, cell.row))
        .length;
    final offBoard = treeCells.length - onBoard;

    expect(onBoard, greaterThanOrEqualTo(15));
    expect(offBoard, greaterThanOrEqualTo(40));
  });

  testWidgets('decoration draw priority follows its cell', (tester) async {
    final (_, map) = await pumpGame(tester);

    expect(map.decorations, hasLength(map.decorationLayout.spots.length));
    for (final decoration in map.decorations) {
      final cell = decoration.spot.cell;
      expect(
        decoration.priority,
        (cell.row + cell.col) * MapGeometry.depthPriorityStep + 1,
      );
    }
  });

  testWidgets('decoration anchors at its cell feet with the kind size', (
    tester,
  ) async {
    final (_, map) = await pumpGame(tester);

    for (final decoration in map.decorations) {
      final spot = decoration.spot;
      final center = map.cellCenter(spot.cell);
      expect(decoration.anchor, Anchor.bottomCenter);
      expect(
        decoration.position.x,
        closeTo(center.x + spot.offset.dx * BattlefieldMap.tileSize, 1e-4),
      );
      expect(
        decoration.position.y,
        closeTo(
          center.y +
              spot.offset.dy * BattlefieldMap.tileSize +
              decorationFootOffset,
          1e-4,
        ),
      );
      expect(
        decoration.size.x,
        closeTo(
          BattlefieldMap.tileSize * spot.kind.boxScale * spot.scale,
          1e-4,
        ),
      );
      expect(decoration.size.y, decoration.size.x);
    }
  });

  testWidgets('decoration sprites resolve to the rendered assets', (
    tester,
  ) async {
    final (game, map) = await pumpGame(tester);

    final kinds = {for (final d in map.decorations) d.spot.kind};
    expect(kinds, MapDecorationKind.values.toSet());
    for (final kind in kinds) {
      expect(
        game.images.fromCache(kind.assetPath),
        isNotNull,
        reason: '${kind.name} sprite must be in the image cache',
      );
    }
  });

  testWidgets('missing decoration sprites fail safely', (tester) async {
    final (_, map) = await pumpGame(
      tester,
      decorationLoader: (_) async => throw Exception('missing decoration'),
    );

    expect(map.terrain, isNotNull);
    expect(map.accents, hasLength(5));
    expect(map.decorTiles, hasLength(2));
    expect(map.decorations, isEmpty);
    expect(map.ambientMotes, isNotNull);
    expect(tester.takeException(), isNull);
  });

  testWidgets('ambient motes are bounded, deterministic and above scenery', (
    tester,
  ) async {
    final (_, map) = await pumpGame(tester);

    final motes = map.ambientMotes;
    expect(motes, isNotNull);
    expect(motes!.moteCount, ambientMoteCount);
    expect(motes.seed, ambientMoteSeed);

    final area = motes.area;
    expect(area.width, greaterThan(map.boardRect().width));
    expect(area.height, greaterThan(map.boardRect().height));
    for (final position in motes.positions) {
      expect(
        area.inflate(0.001).contains(position),
        isTrue,
        reason: '$position must stay inside the mote area $area',
      );
    }
    // Floating particles reach the grass beyond the board, not only cells.
    expect(
      motes.positions.any((position) => !map.boardRect().contains(position)),
      isTrue,
    );
    expect(motes.priority, ambientMotePriority);
    expect(
      motes.priority,
      greaterThan(map.decorations.map((d) => d.priority).reduce(math.max)),
    );
  });

  testWidgets('ambient motes drift inside the mote area', (tester) async {
    final (_, map) = await pumpGame(tester);

    final motes = map.ambientMotes!;
    final area = motes.area;
    final before = motes.positions;

    motes.update(1.5);

    final after = motes.positions;
    expect(after, isNot(before));
    for (final position in after) {
      expect(area.inflate(0.001).contains(position), isTrue);
    }
  });

  testWidgets('ambient motes vary in size', (tester) async {
    final (_, map) = await pumpGame(tester);

    final radii = map.ambientMotes!.radii..sort();
    expect(radii.length, ambientMoteCount);
    expect(radii.first, lessThan(1.6));
    expect(radii.last, greaterThan(2.6));
    expect(radii.last / radii.first, greaterThan(2));
  });

  testWidgets('ambient motes stop when the map is removed', (tester) async {
    final (game, map) = await pumpGame(tester);

    final motes = map.ambientMotes!;
    expect(motes.parent, same(map));

    map.removeFromParent();
    game.update(0);

    expect(game.world.descendants().whereType<AmbientMotes>(), isEmpty);
  });

  test('mote field is seeded, not random', () {
    final area = const Rect.fromLTWH(-100, -50, 300, 400);
    final first = AmbientMotes(area: area);
    final second = AmbientMotes(area: area);

    expect(first.positions, second.positions);
    expect(
      AmbientMotes(area: area, seed: ambientMoteSeed + 1).positions,
      isNot(first.positions),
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
