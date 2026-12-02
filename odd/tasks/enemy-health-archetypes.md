# Enemy health and data-driven archetypes

Objective: give enemies real hit points and a single engine-agnostic archetype table with five types, so combat applies damage instead of killing on impact (issue #31).
Branch: `feat-gameplay-enemy-health-and-data-driven-enemy`. Delivery: single PR. Test runner: `fvm flutter test`.

## Specs

- S1: The enemy has `maxHealth`, `health`, and `takeDamage(amount)`; it is dead when `health <= 0`.
- S2: Tower projectiles apply damage on impact; the existing enemy survives at least two default shots and dies exactly when health reaches 0.
- S3: `defeatEnemy` is not called by combat; damage is the only kill entry point and the wave layer reacts when an enemy actually dies.
- S4: Wave resolution keeps its rule: a wave is resolved when every enemy was killed or reached the base.
- S5: Health loss is visible on the battlefield.
- S6: One `EnemyArchetype` table (engine-agnostic, no Flame imports) holds id, display name, `maxHealth`, `walkSpeed`, sprite variant, scale, tint, base damage, and flat damage reduction. Five types: runner, grunt, brute, armored, elite/boss.
- S7: `WalkingEnemy` and the wave spawner take an archetype; no `if (type == ...)` in combat logic.
- S8: Wave composition references archetype ids; changing a table number changes gameplay without editing combat logic.
- S9: `nearestEnemyInRange` ignores dead enemies and no enemy leaves before health reaches 0.
- S10: An elite costs more than one life at the base.
- S11: `flutter analyze` and `flutter test` pass.

## Tasks

- [x] T1 — Phase 1 health model in `WalkingEnemy` (`maxHealth`, `health`, `takeDamage`, death callback), S1/S3/S4/S5. Route: inline. Commit: bb2e118.
- [x] T2 — Projectiles apply damage; `defaultShotDamage`, `TowerCombatLayer.shotDamage`, wave layer reacts to real deaths; base damage stays 1. S2/S3/S4. Route: inline. Commit: bb2e118.
- [x] T3 — Phase 1 tests: damage accumulation, no death above zero, two-shot grunt. S1/S2/S9. Route: inline. Commit: bb2e118.
- [x] T4 — `EnemyArchetype` table + five types + default composition + lookup. S6/S10. Route: inline. Commit: phase 2 slice.
- [x] T5 — Archetype-driven spawner, visuals (tint/scale/health bar), base damage per type, game wiring. S5/S6/S7/S8/S10. Route: inline. Commit: phase 2 slice.
- [x] T6 — Phase 2 tests: table values, spawned archetype applied, wave resolution only on real defeats. S7/S8/S9. Route: inline. Commit: phase 2 slice.
- [x] T7 — `flutter analyze` + `flutter test`, commit slices. S11. Route: inline. Commit: phase 2 slice.

## Log

L1: "https://github.com/andrySD/doodle-forge/issues/31 trabaja en esto"
L2: Issue #31 asks phase 1 (enemy health) now and phase 2 (five data-driven archetypes); acceptance requires visible health loss, archetype ids in wave composition, and passing analyze/test.
L3: Chosen shot damage 2 and grunt health 4 so the baseline enemy needs exactly two default shots; armored has flat reduction 1 with a minimum of 1 damage per hit so it can never be invulnerable.
L4: Verified phase 1: `flutter analyze` clean, 20 targeted tests green; commit bb2e118.
L5: Phase 2 added the engine-agnostic table, archetype-driven spawner, tint/scale/health bar, and per-type base damage. The end-to-end match test now injects a fast test game (`waveComposition: ['grunt']`, fire interval 0.2) so it exercises the slice pipeline instead of the tougher default balance.
L6: Verified phase 2: `flutter analyze` clean, full suite 113 tests green.
L7: Native review (lineage review-40df5685c0d5d995, reliability lens) approved and was acknowledged; authority burned. Seven advisory findings were informational only (empty composition guard, health-bar/onHit test coverage, base-damage clamp, doc wording, MatchScreen injection footgun); none blocks delivery.
