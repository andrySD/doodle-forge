import 'dart:ui' show Color;

/// Ink color shared by the procedural doodle and the archetype table.
const Color enemyInk = Color(0xFF2A3142);

/// Smallest amount of damage any hit applies after flat reduction.
///
/// A flat reduction can never make an enemy invulnerable.
const int minimumDamagePerHit = 1;

/// Render variants a walking enemy can use.
///
/// The procedural doodle is the only one implemented in this slice; the enum
/// is the single swap point for per-type art, so combat code never changes.
enum EnemySpriteVariant { doodle }

/// One enemy type: its stats and how it is drawn.
///
/// Engine-agnostic on purpose: no Flame imports, so the whole table is unit-
/// tested and survives changes to the map and structure systems. Behavior
/// differences are fields here, never `if (type == ...)` branches in combat.
class EnemyArchetype {
  const EnemyArchetype({
    required this.id,
    required this.displayName,
    required this.maxHealth,
    required this.walkSpeed,
    required this.baseDamage,
    this.damageReduction = 0,
    this.spriteScale = 1,
    this.tint = enemyInk,
    this.spriteVariant = EnemySpriteVariant.doodle,
  }) : assert(maxHealth > 0, 'health must be positive'),
       assert(walkSpeed > 0, 'walk speed must be positive'),
       assert(baseDamage > 0, 'base damage must be positive'),
       assert(damageReduction >= 0, 'damage reduction cannot be negative'),
       assert(spriteScale > 0, 'sprite scale must be positive');

  /// Stable id used by wave composition.
  final String id;

  /// Name shown to players.
  final String displayName;

  /// Hit points this type starts with.
  final int maxHealth;

  /// Walking speed along the route, in world units per second.
  final double walkSpeed;

  /// Lives the base loses when this type reaches it.
  final int baseDamage;

  /// Flat damage removed from every hit before it lands.
  final int damageReduction;

  /// Size multiplier applied to the shared doodle.
  final double spriteScale;

  /// Body ink tint, so types read apart without per-type art.
  final Color tint;

  /// Which renderer draws this type.
  final EnemySpriteVariant spriteVariant;

  /// Damage [amount] actually deals after flat reduction.
  ///
  /// Keeps a floor of [minimumDamagePerHit], so armor lowers damage but
  /// never makes an enemy unkillable.
  int damageTakenFrom(int amount) {
    if (amount <= 0) return 0;
    final reduced = amount - damageReduction;
    return reduced < minimumDamagePerHit ? minimumDamagePerHit : reduced;
  }
}

/// Fast and frail: dies to a single default shot but closes the route fast.
const EnemyArchetype runnerArchetype = EnemyArchetype(
  id: 'runner',
  displayName: 'Runner',
  maxHealth: 2,
  walkSpeed: 230,
  baseDamage: 1,
  spriteScale: 0.85,
  tint: Color(0xFF3E7C59),
);

/// Baseline: the original enemy, two default shots.
const EnemyArchetype gruntArchetype = EnemyArchetype(
  id: 'grunt',
  displayName: 'Grunt',
  maxHealth: 4,
  walkSpeed: 140,
  baseDamage: 1,
);

/// High health, slow: a wall that soaks several shots.
const EnemyArchetype bruteArchetype = EnemyArchetype(
  id: 'brute',
  displayName: 'Brute',
  maxHealth: 9,
  walkSpeed: 85,
  baseDamage: 1,
  spriteScale: 1.22,
  tint: Color(0xFF6B4A3A),
);

/// Moderate health and flat damage reduction: weak shots barely scratch it.
const EnemyArchetype armoredArchetype = EnemyArchetype(
  id: 'armored',
  displayName: 'Armored',
  maxHealth: 6,
  walkSpeed: 120,
  baseDamage: 1,
  damageReduction: 1,
  spriteScale: 1.05,
  tint: Color(0xFF455A64),
);

/// Boss-tier: very high health, slow, and costs more than one life at the base.
const EnemyArchetype eliteArchetype = EnemyArchetype(
  id: 'elite',
  displayName: 'Elite',
  maxHealth: 18,
  walkSpeed: 65,
  baseDamage: 2,
  spriteScale: 1.4,
  tint: Color(0xFF5E3A87),
);

/// Every enemy type, in display order.
const List<EnemyArchetype> enemyArchetypes = [
  runnerArchetype,
  gruntArchetype,
  bruteArchetype,
  armoredArchetype,
  eliteArchetype,
];

/// The archetype table keyed by id.
const Map<String, EnemyArchetype> enemyArchetypesById = {
  'runner': runnerArchetype,
  'grunt': gruntArchetype,
  'brute': bruteArchetype,
  'armored': armoredArchetype,
  'elite': eliteArchetype,
};

/// Resolves [id] to its archetype, throwing on an unknown id.
EnemyArchetype enemyArchetypeById(String id) {
  final archetype = enemyArchetypesById[id];
  if (archetype == null) {
    throw ArgumentError.value(id, 'id', 'Unknown enemy archetype');
  }
  return archetype;
}

/// Archetype ids spawned per wave, in order.
///
/// Tuning is a one-line edit here or in the table above; neither the wave
/// layer nor the combat code hardcodes a type.
const List<String> defaultWaveComposition = [
  'grunt',
  'runner',
  'brute',
  'armored',
  'elite',
];
