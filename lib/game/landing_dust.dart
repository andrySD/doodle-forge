import 'dart:math';
import 'dart:ui';

import 'package:flame/components.dart';
import 'package:flame/particles.dart';

/// Seconds the landing puff stays visible before Flame removes it.
const double landingDustLifespan = 0.3;

const int landingDustCount = 14;

/// Pale ice/dust burst for the snow map. Procedural — no extra sprite assets.
ParticleSystemComponent landingDust({
  required Vector2 position,
  Random? random,
}) {
  final rng = random ?? Random();
  return ParticleSystemComponent(
    position: position.clone(),
    priority: 110,
    particle: Particle.generate(
      count: landingDustCount,
      lifespan: landingDustLifespan,
      generator: (i) {
        final spread = (i / landingDustCount) * pi;
        final speed = 40 + rng.nextDouble() * 50;
        final vx = cos(spread) * speed * (i.isEven ? 1 : -1);
        final vy = -28 - rng.nextDouble() * 36;
        final gray = 210 + rng.nextInt(35);
        return AcceleratedParticle(
          speed: Vector2(vx, vy),
          acceleration: Vector2(0, 220),
          child: ScalingParticle(
            to: 0.15,
            child: CircleParticle(
              radius: 2.5 + rng.nextDouble() * 3,
              paint: Paint()..color = Color.fromARGB(170, gray, gray, gray + 8),
            ),
          ),
        );
      },
    ),
  );
}
