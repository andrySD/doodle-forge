import '../gen/assets.gen.dart';
import '../recognition/doodle_label.dart';

/// Tower-defense role for a recognized doodle label.
enum DoodleRole {
  bomb,
  wall,
  trap,
  powerUp,
  areaDamage,
  slowStop,
  blockPath,
  attack,
  defender,
  healBase,
  electricBarrier,
}

extension DoodleRoleDisplay on DoodleRole {
  String get displayName => switch (this) {
    DoodleRole.bomb => 'Bomb',
    DoodleRole.wall => 'Wall',
    DoodleRole.trap => 'Trap',
    DoodleRole.powerUp => 'Power-up',
    DoodleRole.areaDamage => 'Area damage',
    DoodleRole.slowStop => 'Slow / stop',
    DoodleRole.blockPath => 'Block path',
    DoodleRole.attack => 'Attack',
    DoodleRole.defender => 'Defender',
    DoodleRole.healBase => 'Heal base',
    DoodleRole.electricBarrier => 'Electric barrier',
  };
}

class DoodleSpriteEntry {
  const DoodleSpriteEntry({
    required this.role,
    required this.asset,
  });

  final DoodleRole role;
  final AssetGenImage asset;
}

/// Maps Quick Draw labels to TD role + sprite asset (flutter_gen).
final Map<DoodleLabel, DoodleSpriteEntry> doodleSpriteMap = {
  // Bomb / wall / trap
  DoodleLabel.circle: DoodleSpriteEntry(
    role: DoodleRole.bomb,
    asset: Assets.sprites.weaponAmmoCannonball,
  ),
  DoodleLabel.square: DoodleSpriteEntry(
    role: DoodleRole.wall,
    asset: Assets.sprites.spawnSquare,
  ),
  DoodleLabel.triangle: DoodleSpriteEntry(
    role: DoodleRole.trap,
    asset: Assets.sprites.tileBump,
  ),

  // Power-up / buff
  DoodleLabel.star: DoodleSpriteEntry(
    role: DoodleRole.powerUp,
    asset: Assets.sprites.towerRoundCrystals,
  ),
  DoodleLabel.diamond: DoodleSpriteEntry(
    role: DoodleRole.powerUp,
    asset: Assets.sprites.detailCrystal,
  ),

  // Area damage
  DoodleLabel.lightning: DoodleSpriteEntry(
    role: DoodleRole.areaDamage,
    asset: Assets.sprites.enemyUfoBeam,
  ),
  DoodleLabel.tornado: DoodleSpriteEntry(
    role: DoodleRole.areaDamage,
    asset: Assets.sprites.enemyUfoBeamBurst,
  ),
  DoodleLabel.campfire: DoodleSpriteEntry(
    role: DoodleRole.areaDamage,
    asset: Assets.sprites.tileCrystal, // weak proxy
  ),

  // Slow / stop
  DoodleLabel.snowflake: DoodleSpriteEntry(
    role: DoodleRole.slowStop,
    asset: Assets.sprites.snowTile,
  ),
  DoodleLabel.stopSign: DoodleSpriteEntry(
    role: DoodleRole.slowStop,
    asset: Assets.sprites.selectionB,
  ),

  // Block path
  DoodleLabel.fence: DoodleSpriteEntry(
    role: DoodleRole.blockPath,
    asset: Assets.sprites.woodStructure,
  ),
  DoodleLabel.castle: DoodleSpriteEntry(
    role: DoodleRole.blockPath,
    asset: Assets.sprites.towerSquareTopA,
  ),
  DoodleLabel.bridge: DoodleSpriteEntry(
    role: DoodleRole.blockPath,
    asset: Assets.sprites.tileRiverBridge,
  ),

  // Attack / projectiles
  DoodleLabel.sword: DoodleSpriteEntry(
    role: DoodleRole.attack,
    asset: Assets.sprites.weaponBallista,
  ),
  DoodleLabel.cannon: DoodleSpriteEntry(
    role: DoodleRole.attack,
    asset: Assets.sprites.weaponCannon,
  ),
  DoodleLabel.boomerang: DoodleSpriteEntry(
    role: DoodleRole.attack,
    asset: Assets.sprites.weaponAmmoArrow,
  ),
  DoodleLabel.anvil: DoodleSpriteEntry(
    role: DoodleRole.attack,
    asset: Assets.sprites.weaponAmmoBoulder,
  ),

  // Defending units
  DoodleLabel.dog: DoodleSpriteEntry(
    role: DoodleRole.defender,
    asset: Assets.sprites.enemyUfoB,
  ),
  DoodleLabel.bee: DoodleSpriteEntry(
    role: DoodleRole.defender,
    asset: Assets.sprites.enemyUfoC,
  ),
  DoodleLabel.spider: DoodleSpriteEntry(
    role: DoodleRole.defender,
    asset: Assets.sprites.enemyUfoAWeapon,
  ),
  DoodleLabel.dragon: DoodleSpriteEntry(
    role: DoodleRole.defender,
    asset: Assets.sprites.enemyUfoD,
  ),
  DoodleLabel.helicopter: DoodleSpriteEntry(
    role: DoodleRole.defender,
    asset: Assets.sprites.enemyUfoA,
  ),

  // Heal base
  DoodleLabel.bandage: DoodleSpriteEntry(
    role: DoodleRole.healBase,
    asset: Assets.sprites.selectionA, // weak proxy
  ),

  // Electric wall / barrier
  DoodleLabel.line: DoodleSpriteEntry(
    role: DoodleRole.electricBarrier,
    asset: Assets.sprites.tileStraight,
  ),
  DoodleLabel.zigzag: DoodleSpriteEntry(
    role: DoodleRole.electricBarrier,
    asset: Assets.sprites.tileSplit,
  ),
};

DoodleSpriteEntry? spriteEntryForLabel(String label) {
  final key = DoodleLabel.tryParse(label);
  if (key == null) return null;
  return doodleSpriteMap[key];
}
