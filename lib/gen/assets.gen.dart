// dart format width=80

/// GENERATED CODE - DO NOT MODIFY BY HAND
/// *****************************************************
///  FlutterGen
/// *****************************************************

// coverage:ignore-file
// ignore_for_file: type=lint
// ignore_for_file: deprecated_member_use,directives_ordering,implicit_dynamic_list_literal,unnecessary_import

import 'package:flutter/widgets.dart';

class $AssetsSpritesGen {
  const $AssetsSpritesGen();

  /// File path: assets/sprites/detail-crystal-large.png
  AssetGenImage get detailCrystalLarge =>
      const AssetGenImage('assets/sprites/detail-crystal-large.png');

  /// File path: assets/sprites/detail-crystal.png
  AssetGenImage get detailCrystal =>
      const AssetGenImage('assets/sprites/detail-crystal.png');

  /// File path: assets/sprites/detail-rocks-large.png
  AssetGenImage get detailRocksLarge =>
      const AssetGenImage('assets/sprites/detail-rocks-large.png');

  /// File path: assets/sprites/detail-rocks.png
  AssetGenImage get detailRocks =>
      const AssetGenImage('assets/sprites/detail-rocks.png');

  /// File path: assets/sprites/detail-tree-large.png
  AssetGenImage get detailTreeLarge =>
      const AssetGenImage('assets/sprites/detail-tree-large.png');

  /// File path: assets/sprites/detail-tree.png
  AssetGenImage get detailTree =>
      const AssetGenImage('assets/sprites/detail-tree.png');

  /// File path: assets/sprites/enemy-ufo-a-weapon.png
  AssetGenImage get enemyUfoAWeapon =>
      const AssetGenImage('assets/sprites/enemy-ufo-a-weapon.png');

  /// File path: assets/sprites/enemy-ufo-a.png
  AssetGenImage get enemyUfoA =>
      const AssetGenImage('assets/sprites/enemy-ufo-a.png');

  /// File path: assets/sprites/enemy-ufo-b.png
  AssetGenImage get enemyUfoB =>
      const AssetGenImage('assets/sprites/enemy-ufo-b.png');

  /// File path: assets/sprites/enemy-ufo-beam-burst.png
  AssetGenImage get enemyUfoBeamBurst =>
      const AssetGenImage('assets/sprites/enemy-ufo-beam-burst.png');

  /// File path: assets/sprites/enemy-ufo-beam.png
  AssetGenImage get enemyUfoBeam =>
      const AssetGenImage('assets/sprites/enemy-ufo-beam.png');

  /// File path: assets/sprites/enemy-ufo-c.png
  AssetGenImage get enemyUfoC =>
      const AssetGenImage('assets/sprites/enemy-ufo-c.png');

  /// File path: assets/sprites/enemy-ufo-d.png
  AssetGenImage get enemyUfoD =>
      const AssetGenImage('assets/sprites/enemy-ufo-d.png');

  /// File path: assets/sprites/selection-a.png
  AssetGenImage get selectionA =>
      const AssetGenImage('assets/sprites/selection-a.png');

  /// File path: assets/sprites/selection-b.png
  AssetGenImage get selectionB =>
      const AssetGenImage('assets/sprites/selection-b.png');

  /// File path: assets/sprites/snow-tile.png
  AssetGenImage get snowTile =>
      const AssetGenImage('assets/sprites/snow-tile.png');

  /// File path: assets/sprites/spawn-square.png
  AssetGenImage get spawnSquare =>
      const AssetGenImage('assets/sprites/spawn-square.png');

  /// File path: assets/sprites/tile-bump.png
  AssetGenImage get tileBump =>
      const AssetGenImage('assets/sprites/tile-bump.png');

  /// File path: assets/sprites/tile-crystal.png
  AssetGenImage get tileCrystal =>
      const AssetGenImage('assets/sprites/tile-crystal.png');

  /// File path: assets/sprites/tile-river-bridge.png
  AssetGenImage get tileRiverBridge =>
      const AssetGenImage('assets/sprites/tile-river-bridge.png');

  /// File path: assets/sprites/tile-split.png
  AssetGenImage get tileSplit =>
      const AssetGenImage('assets/sprites/tile-split.png');

  /// File path: assets/sprites/tile-straight.png
  AssetGenImage get tileStraight =>
      const AssetGenImage('assets/sprites/tile-straight.png');

  /// File path: assets/sprites/tower-round-crystals.png
  AssetGenImage get towerRoundCrystals =>
      const AssetGenImage('assets/sprites/tower-round-crystals.png');

  /// File path: assets/sprites/tower-square-top-a.png
  AssetGenImage get towerSquareTopA =>
      const AssetGenImage('assets/sprites/tower-square-top-a.png');

  /// File path: assets/sprites/weapon-ammo-arrow.png
  AssetGenImage get weaponAmmoArrow =>
      const AssetGenImage('assets/sprites/weapon-ammo-arrow.png');

  /// File path: assets/sprites/weapon-ammo-boulder.png
  AssetGenImage get weaponAmmoBoulder =>
      const AssetGenImage('assets/sprites/weapon-ammo-boulder.png');

  /// File path: assets/sprites/weapon-ammo-cannonball.png
  AssetGenImage get weaponAmmoCannonball =>
      const AssetGenImage('assets/sprites/weapon-ammo-cannonball.png');

  /// File path: assets/sprites/weapon-ballista.png
  AssetGenImage get weaponBallista =>
      const AssetGenImage('assets/sprites/weapon-ballista.png');

  /// File path: assets/sprites/weapon-cannon.png
  AssetGenImage get weaponCannon =>
      const AssetGenImage('assets/sprites/weapon-cannon.png');

  /// File path: assets/sprites/wood-structure.png
  AssetGenImage get woodStructure =>
      const AssetGenImage('assets/sprites/wood-structure.png');

  /// List of all assets
  List<AssetGenImage> get values => [
    detailCrystalLarge,
    detailCrystal,
    detailRocksLarge,
    detailRocks,
    detailTreeLarge,
    detailTree,
    enemyUfoAWeapon,
    enemyUfoA,
    enemyUfoB,
    enemyUfoBeamBurst,
    enemyUfoBeam,
    enemyUfoC,
    enemyUfoD,
    selectionA,
    selectionB,
    snowTile,
    spawnSquare,
    tileBump,
    tileCrystal,
    tileRiverBridge,
    tileSplit,
    tileStraight,
    towerRoundCrystals,
    towerSquareTopA,
    weaponAmmoArrow,
    weaponAmmoBoulder,
    weaponAmmoCannonball,
    weaponBallista,
    weaponCannon,
    woodStructure,
  ];
}

abstract final class Assets {
  static const $AssetsSpritesGen sprites = $AssetsSpritesGen();
}

class AssetGenImage {
  const AssetGenImage(
    this._assetName, {
    this.size,
    this.flavors = const {},
    this.animation,
  });

  final String _assetName;

  final Size? size;
  final Set<String> flavors;
  final AssetGenImageAnimation? animation;

  Image image({
    Key? key,
    AssetBundle? bundle,
    ImageFrameBuilder? frameBuilder,
    ImageErrorWidgetBuilder? errorBuilder,
    String? semanticLabel,
    bool excludeFromSemantics = false,
    double? scale,
    double? width,
    double? height,
    Color? color,
    Animation<double>? opacity,
    BlendMode? colorBlendMode,
    BoxFit? fit,
    AlignmentGeometry alignment = Alignment.center,
    ImageRepeat repeat = ImageRepeat.noRepeat,
    Rect? centerSlice,
    bool matchTextDirection = false,
    bool gaplessPlayback = true,
    bool isAntiAlias = false,
    String? package,
    FilterQuality filterQuality = FilterQuality.medium,
    int? cacheWidth,
    int? cacheHeight,
  }) {
    return Image.asset(
      _assetName,
      key: key,
      bundle: bundle,
      frameBuilder: frameBuilder,
      errorBuilder: errorBuilder,
      semanticLabel: semanticLabel,
      excludeFromSemantics: excludeFromSemantics,
      scale: scale,
      width: width,
      height: height,
      color: color,
      opacity: opacity,
      colorBlendMode: colorBlendMode,
      fit: fit,
      alignment: alignment,
      repeat: repeat,
      centerSlice: centerSlice,
      matchTextDirection: matchTextDirection,
      gaplessPlayback: gaplessPlayback,
      isAntiAlias: isAntiAlias,
      package: package,
      filterQuality: filterQuality,
      cacheWidth: cacheWidth,
      cacheHeight: cacheHeight,
    );
  }

  ImageProvider provider({AssetBundle? bundle, String? package}) {
    return AssetImage(_assetName, bundle: bundle, package: package);
  }

  String get path => _assetName;

  String get keyName => _assetName;
}

class AssetGenImageAnimation {
  const AssetGenImageAnimation({
    required this.isAnimation,
    required this.duration,
    required this.frames,
  });

  final bool isAnimation;
  final Duration duration;
  final int frames;
}
