import 'dart:math' as math;

import 'package:flame/components.dart';
import 'package:flutter/painting.dart';

/// Number of ambient motes drawn over the board and its grass margins.
///
/// Bounded on purpose: this is scenery, so the cost stays a fixed handful
/// of circles per frame regardless of board size or session length.
const int ambientMoteCount = 44;

/// Seeded so the mote field is identical on every mount (stable
/// screenshots and tests).
const int ambientMoteSeed = 23;

/// Subtle, persistent floating motes over the battlefield.
///
/// Purely visual and cheap: one filled circle per mote (plus a soft halo
/// for the larger ones), no sprites, no input handling, no timers. Each
/// mote drifts upward and sways with a sine, wrapping to the bottom of
/// [area]. Because this component lives as a child of `BattlefieldMap`,
/// its lifecycle (and every mote) ends when the map is removed.
class AmbientMotes extends Component {
  AmbientMotes({
    required this.area,
    this.seed = ambientMoteSeed,
    int count = ambientMoteCount,
  }) : _motes = List<AmbientMote>.generate(
         count,
         (index) => AmbientMote._generate(math.Random(seed + index), area),
         growable: false,
       );

  /// Map-local rectangle the motes live in (the board plus its visible
  /// grass margins).
  final Rect area;

  /// Seed for the deterministic mote field.
  final int seed;

  final List<AmbientMote> _motes;

  double _elapsed = 0;

  /// Number of motes currently drawn.
  int get moteCount => _motes.length;

  /// Radius of every mote, for tests and capture tooling.
  List<double> get radii => [for (final mote in _motes) mote.radius];

  /// Seconds elapsed since the map mounted.
  double get elapsed => _elapsed;

  /// Current on-screen positions, in map-local coordinates.
  List<Offset> get positions => [
    for (final mote in _motes) mote.offsetAt(_elapsed),
  ];

  @override
  void update(double dt) {
    _elapsed += dt;
    final span = area.height;
    if (span <= 0) return;
    for (final mote in _motes) {
      mote.y -= mote.riseSpeed * dt;
      if (mote.y < area.top) {
        mote.y += span;
        if (mote.y > area.bottom) mote.y = area.bottom;
      }
    }
  }

  @override
  void render(Canvas canvas) {
    for (final mote in _motes) {
      final position = mote.offsetAt(_elapsed);
      final halo = mote.haloPaint;
      if (halo != null) {
        canvas.drawCircle(position, mote.radius * 2.4, halo);
      }
      canvas.drawCircle(position, mote.radius, mote.paint);
    }
  }
}

/// One drifting mote: a tiny pale circle with a slow sine sway.
class AmbientMote {
  AmbientMote._({
    required this.x,
    required this.y,
    required this.riseSpeed,
    required this.swayAmplitude,
    required this.swaySpeed,
    required this.phase,
    required this.radius,
    required this.paint,
    required this.haloPaint,
  });

  factory AmbientMote._generate(math.Random rng, Rect area) {
    // Soft ice/white tints: visible over the grass, never louder than the
    // path or units. Alpha stays low so nothing is obscured.
    final tint = switch (rng.nextInt(4)) {
      0 => const Color(0xFFE8F4FF),
      1 => const Color(0xFFCFE6FA),
      2 => const Color(0xFFFFFFFF),
      _ => const Color(0xFFF2FFE4),
    };
    final alpha = 70 + rng.nextInt(80);
    // Roughly a third of the motes are bigger glowing pollen; the rest stay
    // tiny specks, so the field never reads as uniform dots.
    final large = rng.nextDouble() < 0.36;
    final radius = large
        ? 2.4 + rng.nextDouble() * 1.5
        : 1.0 + rng.nextDouble() * 1.1;
    final swayAmplitude = 4 + rng.nextDouble() * 8;
    // Inset the resting x by the sway so a mote never leaves [area].
    final minX = area.left + swayAmplitude;
    final maxX = math.max(minX, area.right - swayAmplitude);
    final color = tint.withValues(alpha: alpha / 255);
    return AmbientMote._(
      x: minX + rng.nextDouble() * (maxX - minX),
      y: area.top + rng.nextDouble() * area.height,
      riseSpeed: 4 + rng.nextDouble() * 10,
      swayAmplitude: swayAmplitude,
      swaySpeed: 0.35 + rng.nextDouble() * 0.6,
      phase: rng.nextDouble() * math.pi * 2,
      radius: radius,
      paint: Paint()
        ..color = color
        ..isAntiAlias = true,
      haloPaint: large
          ? (Paint()
              ..color = tint.withValues(alpha: (alpha * 0.22) / 255)
              ..isAntiAlias = true)
          : null,
    );
  }

  /// Resting x position before the sway is applied.
  final double x;

  /// Current y position, advanced upward every tick.
  double y;

  /// Upward drift in map-local pixels per second.
  final double riseSpeed;

  /// Horizontal sway half-width in pixels.
  final double swayAmplitude;

  /// Sway angular speed in radians per second.
  final double swaySpeed;

  /// Sway phase offset so motes never move in sync.
  final double phase;

  /// Circle radius in pixels.
  final double radius;

  /// Pre-built paint: no per-frame allocation.
  final Paint paint;

  /// Soft outer glow for the larger motes, or null for tiny specks.
  final Paint? haloPaint;

  /// Position at [elapsed] seconds, sway included.
  Offset offsetAt(double elapsed) =>
      Offset(x + math.sin(elapsed * swaySpeed + phase) * swayAmplitude, y);
}
