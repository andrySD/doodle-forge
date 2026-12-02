import 'package:doodle_forge/game/enemy_archetype.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('enemy archetype table', () {
    test('holds five types with distinct ids and walk speeds', () {
      expect(enemyArchetypes, hasLength(5));
      expect(
        enemyArchetypes.map((archetype) => archetype.id).toSet(),
        hasLength(5),
      );
      expect(
        enemyArchetypes.map((archetype) => archetype.walkSpeed).toSet(),
        hasLength(5),
        reason: 'each type must have its own speed',
      );
      expect(
        enemyArchetypes.map((archetype) => archetype.maxHealth).toSet().length,
        greaterThan(1),
        reason: 'types must not all share one health value',
      );
    });

    test('every default composition id resolves to a table entry', () {
      expect(defaultWaveComposition, isNotEmpty);
      for (final id in defaultWaveComposition) {
        expect(enemyArchetypeById(id).id, id);
      }
    });

    test('lookup by id returns the matching entry and rejects unknown ids', () {
      expect(enemyArchetypeById('brute'), same(bruteArchetype));
      expect(() => enemyArchetypeById('dragon'), throwsArgumentError);
    });

    test('runner is frail and fast, brute is tough and slow', () {
      expect(runnerArchetype.maxHealth, lessThan(gruntArchetype.maxHealth));
      expect(runnerArchetype.walkSpeed, greaterThan(gruntArchetype.walkSpeed));
      expect(bruteArchetype.maxHealth, greaterThan(gruntArchetype.maxHealth));
      expect(bruteArchetype.walkSpeed, lessThan(gruntArchetype.walkSpeed));
    });

    test('armored carries flat damage reduction', () {
      expect(armoredArchetype.damageReduction, greaterThan(0));
      expect(
        armoredArchetype.damageTakenFrom(2),
        lessThan(gruntArchetype.damageTakenFrom(2)),
      );
    });

    test('elite costs more than one life at the base', () {
      expect(eliteArchetype.baseDamage, greaterThan(1));
      for (final archetype in enemyArchetypes) {
        if (identical(archetype, eliteArchetype)) continue;
        expect(archetype.baseDamage, 1);
      }
    });

    test('every type renders with the shared doodle variant for now', () {
      for (final archetype in enemyArchetypes) {
        expect(archetype.spriteVariant, EnemySpriteVariant.doodle);
      }
    });
  });
}
