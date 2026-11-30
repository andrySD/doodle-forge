import 'package:doodle_forge/game/enemy_wave.dart';
import 'package:doodle_forge/game/tower_combat.dart';
import 'package:flame/components.dart';
import 'package:flutter_test/flutter_test.dart';

WalkingEnemy _enemy({int maxHealth = defaultEnemyMaxHealth, void Function(WalkingEnemy)? onDied}) {
  return WalkingEnemy(
    follower: PathFollower(
      points: [Vector2.zero(), Vector2(10, 0)],
      speed: 0,
    ),
    onReachedBase: () {},
    onDied: onDied,
    maxHealth: maxHealth,
  );
}

void main() {
  group('enemy health', () {
    test('a baseline enemy survives one default shot and dies on the second', () {
      final enemy = _enemy();

      expect(enemy.maxHealth, defaultEnemyMaxHealth);
      expect(enemy.health, defaultEnemyMaxHealth);
      expect(
        defaultEnemyMaxHealth,
        greaterThan(defaultShotDamage),
        reason: 'the baseline enemy must need more than one shot',
      );

      expect(enemy.takeDamage(defaultShotDamage), defaultShotDamage);
      expect(enemy.isDone, isFalse);
      expect(enemy.health, defaultEnemyMaxHealth - defaultShotDamage);
      expect(enemy.isDamaged, isTrue);

      expect(enemy.takeDamage(defaultShotDamage), defaultShotDamage);
      expect(enemy.health, 0);
      expect(enemy.isDone, isTrue);
    });

    test('damage never drops health below zero and a dead enemy ignores hits', () {
      final enemy = _enemy(maxHealth: 3);

      expect(enemy.takeDamage(2), 2);
      expect(enemy.isDone, isFalse);
      expect(enemy.health, 1);

      // A big hit only deals the remaining health.
      expect(enemy.takeDamage(10), 1);
      expect(enemy.health, 0);
      expect(enemy.isDone, isTrue);

      expect(enemy.takeDamage(5), 0);
      expect(enemy.health, 0);
    });

    test('no death while health stays above zero', () {
      final enemy = _enemy(maxHealth: 5);

      var hits = 0;
      while (enemy.health > 1) {
        enemy.takeDamage(1);
        hits++;
        expect(enemy.isDone, isFalse);
        expect(enemy.health, greaterThan(0));
      }
      expect(hits, 4);

      enemy.takeDamage(1);
      expect(enemy.health, 0);
      expect(enemy.isDone, isTrue);
    });

    test('onDied fires exactly once when health reaches zero', () {
      var deaths = 0;
      final enemy = _enemy(maxHealth: 2, onDied: (_) => deaths++);

      enemy.takeDamage(1);
      expect(deaths, 0);

      enemy.takeDamage(1);
      expect(deaths, 1);

      enemy.takeDamage(99);
      expect(deaths, 1);
    });

    test('health feedback appears only after damage', () {
      final enemy = _enemy(maxHealth: 4);

      expect(enemy.isDamaged, isFalse);
      expect(enemy.healthFraction, 1);

      enemy.takeDamage(1);
      expect(enemy.isDamaged, isTrue);
      expect(enemy.healthFraction, closeTo(0.75, 1e-9));
    });
  });
}
