# Doodle Forge

[![CI](https://github.com/andrySD/doodle-forge/actions/workflows/pull_request.yml/badge.svg)](https://github.com/andrySD/doodle-forge/actions/workflows/pull_request.yml)
[![Flutter](https://img.shields.io/badge/Flutter-3.44.4-02569B?logo=flutter&logoColor=white)](.fvmrc)
[![License: Source Available](https://img.shields.io/badge/license-source--available%20%2F%20all--rights--reserved-red)](LICENSE)

> Draw your tower. Defend your base.

**Doodle Forge** is an experimental tower-defense game built with Flutter and Flame. Instead of selecting a tower from a conventional menu, players draw a shape and use an on-device machine-learning classifier to turn their doodle into a game unit.

The project combines a bundled TensorFlow Lite model, a deterministic gameplay core, an isometric battlefield, and a reproducible asset pipeline in a playable vertical slice.

**Project status:** Runnable gameplay prototype, not a finished commercial game.

**Source availability:** This repository is source-available for portfolio presentation and educational evaluation. It is not open source. See [LICENSE](LICENSE).

## At a glance

| Area | Implementation |
|---|---|
| Framework | Flutter 3.44.4 + Flame |
| Language | Dart 3.12.2 |
| State management | `flutter_bloc` + `flame_bloc` |
| Machine learning | TensorFlow Lite, on-device inference |
| Recognition | 25 Quick, Draw! categories |
| Battlefield | 15 × 13 isometric grid |
| Gameplay | 3 waves, 5 enemies per wave, 5 base lives |
| Combat | Data-driven enemy archetypes and tower targeting |
| Testing | 133 tests across 12 test files |
| CI | GitHub Actions: format, analyze, test |
| Platforms | Android and iOS project targets |

## Gameplay

<em>Draw → Recognize → Place → Defend.</em>

1. **Draw:** Sketch a shape on the drawing canvas.
2. **Recognize:** After 850 ms of inactivity, the app runs local inference and returns the three most likely Quick Draw categories.
3. **Choose a destination:** Select one of the three buildable tower pads.
4. **Build:** Confirm a prediction to place the corresponding tower.
5. **Defend:** Enemies spawn automatically and follow one of two routes toward the base.
6. **Win or lose:** Survive three waves without losing all five base lives.

Each pad maintains its own placement. Building on another pad preserves existing towers; building on an occupied pad replaces only that tower.

The current combat implementation supports two tower roles: `attack` and `defender`. Other mapped roles can be placed visually but do not yet have combat behavior.

## Architecture

The central design principle is **one authoritative gameplay state, with rendering components acting as projections of that state**.

`GameSessionCubit` owns the immutable match state. Flutter widgets and Flame components observe it through `flutter_bloc` and `flame_bloc`, avoiding duplicated gameplay state across the UI and game loop.

### System overview

```mermaid
flowchart TD
    Main["main.dart"] --> Screen["MatchScreen"]
    Screen --> Cubit["GameSessionCubit"]
    Screen --> Game["DoodleForgeGame"]
    Cubit --> Model["QuickDrawClassifier"]
    Cubit --> Strokes["StrokeStore"]
    Game --> Map["BattlefieldMap"]
    Game --> Towers["DoodleTowerLayer"]
    Game --> Waves["EnemyWaveLayer"]
    Game --> Combat["TowerCombatLayer"]
    Game --> Audio["GameAudio"]
    Map --> Terrain["MapTerrain"]
    Map --> Entities["Map entities and scenery"]
    Towers --> Entities
    Waves --> Entities
    Combat --> Entities
    Model -. Predictions .-> Cubit
    Strokes -. Stroke snapshots .-> Cubit
```

### Gameplay state

`GameSessionCubit` owns:

- Recognition phase and prediction candidates.
- Selected buildable cell and tower placements.
- Lives, current wave, and match outcome.
- A `run` generation identifier used to invalidate stale game components after a restart.

The only high-frequency input data outside the cubit is `StrokeStore`, a `ValueNotifier` that collects pointer samples without flooding the gameplay state stream.

Flame components subscribe to gameplay state and translate changes into visual and audio effects. They do not independently own the authoritative match rules.

### Isometric battlefield

The battlefield uses a 15 × 13 grid with 195 cells:

| Element | Value |
|---|---:|
| Grid cells | 195 |
| Path cells | 36 |
| Ground cells | 156 |
| Buildable tower pads | 3 |
| Enemy routes | 2 |
| Cells per route | 33 |

The routes fork and rejoin around the central tower pad.

`MapGeometry` provides shared forward and inverse isometric transformations for rendering, hit-testing, range calculations, and depth ordering.

Entities are sorted using their ground anchor rather than their sprite bounding boxes. This keeps tall structures and moving enemies correctly ordered as they cross the battlefield.

`MapTerrain` renders a continuous grass field and combines path-cell diamonds using `Path.combine(PathOperation.union, ...)`. This avoids visible tile seams and prevents nearby route branches from merging into a single shape.

Terrain is cached in two `ui.Picture` objects. Procedural decorations use fixed random seeds to keep the map reproducible across mounts and tests.

## Engineering decisions

The project focuses on practical engineering problems that emerge when machine learning, asynchronous operations, game simulation, and rendering share a single application.

### 1. Gameplay rules independent of the game loop

**Problem:** Rules implemented directly inside Flame components are difficult to test without mounting a game, loading assets, and running a simulation.

**Solution:** Extracted small rule-oriented units such as `PathFollower`, `nearestEnemyInRange`, `EnemyArchetype`, `MapLayout`, and `SoundThrottle`.

These can be tested without a running Flame game. Components handle synchronization and rendering while the cubit coordinates gameplay outcomes.

### 2. Deterministic asynchronous operations

**Problem:** Recognition and asset loading can complete after the player has already changed the game state.

**Solution:** Generation guards invalidate stale operations:

- `_recognizeGen` prevents an outdated prediction from overwriting newer input.
- Per-cell generation counters prevent stale tower sprite loads from adding replaced structures.
- `GameSessionState.run` invalidates enemies, projectiles, and other components from previous matches.

The tower drop animation also clamps each update step to `1/30` second, preventing cached asset loads or frame hitches from causing the animation to finish instantly.

### 3. Data-driven combat

**Problem:** Adding enemy types through conditional branches would spread balance parameters across the combat implementation.

**Solution:** `EnemyArchetype` defines enemy health, movement speed, base damage, damage reduction, sprite scale, tint, and sprite variant in a centralized data table.

All enemies use the same `WalkingEnemy.takeDamage()` path. It applies damage, handles defeat exactly once, and notifies the wave system.

The five archetypes are:

| Type | Health | Speed | Base damage | Damage reduction |
|---|---:|---:|---:|---:|
| Runner | 2 | 230 | 1 | 0 |
| Grunt | 4 | 140 | 1 | 0 |
| Brute | 9 | 85 | 1 | 0 |
| Armored | 6 | 120 | 1 | 1 |
| Elite | 18 | 65 | 2 | 0 |

Armored enemies always receive at least one damage per hit.

### 4. Consistent isometric range calculations

**Problem:** World-space distances are misleading on an isometric grid because horizontal and vertical cell steps have different projected lengths.

**Solution:** Tower range is calculated in fractional grid-cell coordinates instead of world units.

The default range is 2.2 cells. Target selection chooses the nearest living enemy within range and ignores enemies that have already completed their route.

### 5. Fault-isolated audio

**Problem:** Multiple simultaneous sound effects can create noise, while platform audio failures should never interrupt gameplay.

**Solution:** Audio is isolated behind a `GameAudio` interface with production and test implementations:

- `FlameGameAudio` manages music and pooled sound effects.
- `SilentGameAudio` supports deterministic tests without platform plugins.
- `SoundThrottle` limits repeated effects.
- Voice caps constrain simultaneous playback.
- Platform failures degrade to silence rather than propagating into the game loop.

Audio also responds to mute state, application lifecycle, match completion, and restart events.

### 6. Validated on-device model integration

**Problem:** A mismatch between training-time preprocessing and application input can produce incorrect predictions without an obvious runtime error.

**Solution:** The application validates the model contract before accepting the interpreter.

The preprocessing pipeline:

- Fits strokes into a 60 × 60 area inside a 64 × 64 image.
- Preserves a 4-pixel margin.
- Centers the drawing.
- Rasterizes strokes using Bresenham integer lines.
- Uses `0.0` for white background and `1.0` for black strokes.

The classifier validates the expected input shape `[1, 64, 64, 1]` and checks that the output class count matches `labels.txt`.

Model loading failures are represented as an application error state rather than leaving the UI indefinitely loading.

## Machine learning integration

The game uses a bundled TensorFlow Lite model trained on Google's [Quick, Draw! Dataset](https://github.com/googlecreativelab/quickdraw-dataset).

| Property | Value |
|---|---|
| Model format | TensorFlow Lite |
| Inference | On-device |
| Input tensor | `[1, 64, 64, 1]` |
| Input type | Float32 |
| Categories | 25 |
| Prediction output | Top 3 candidates |
| Model size | Approximately 99 MB |

The model and labels are included in the application repository, so running the game does not require a backend, network connection, or separate training step.

The training pipeline is maintained separately:

[andrySD/doodle-forge-training](https://github.com/andrySD/doodle-forge-training)

The application duplicates the small preprocessing contract instead of depending on the training repository at runtime. Tests protect that contract against accidental changes.

## Gameplay rules

The current vertical slice uses a deliberately constrained ruleset.

| Rule | Value |
|---|---|
| Initial wave delay | 5.0 seconds |
| Enemies per wave | 5 |
| Spawn interval | 1.3 seconds |
| Delay between waves | 6.0 seconds |
| Required waves | 3 |
| Initial base lives | 5 |
| Tower range | 2.2 grid cells |
| Tower fire interval | 1.0 second |
| Damage per shot | 2 |

Enemies alternate between the two documented routes. A wave resolves only after every spawned enemy has either been defeated or reached the base.

Attack and defender towers automatically target the nearest living enemy within range.

## Performance, reliability and privacy

### Rendering and performance

The implementation uses bounded, predictable work rather than claiming unmeasured performance improvements.

- Two cached `ui.Picture` objects render the static terrain.
- Procedural grass details and decorations are generated deterministically.
- The battlefield camera contain-fits the board.
- Combat is bounded by three tower pads and five enemies per wave.
- Audio pools cap simultaneous effects.
- Per-frame rendering does not rebuild the static terrain.

No benchmark numbers or frame-rate claims are published because no formal benchmark has been recorded.

### Reliability

- Invalid gameplay actions are ignored safely.
- Asynchronous operations use generation guards and mounted/closed checks.
- Missing decoration assets do not prevent the battlefield from loading.
- Model-loading errors are surfaced through application state.
- Audio failures degrade gracefully.
- Restart invalidates stale entities and asynchronous work.
- Timers and classifier resources are cleaned up when the cubit closes.

### Privacy

The gameplay implementation runs offline:

- No backend or HTTP client is required.
- No analytics or remote configuration is included.
- The bundled classifier performs local inference.
- Drawings and strokes remain in memory and are cleared after recognition.
- The application does not persist or transmit user drawings.
- No application API keys or credentials are required.

The Android main manifest does not declare network permission. The debug and profile manifests include `INTERNET` for Flutter development tooling.

## Testing and quality engineering

The repository includes **133 passing tests across 12 test files**, based on the recorded baseline from December 27, 2026.

| Test area | Tests | Coverage focus |
|---|---:|---|
| Canvas preprocessing | 1 | Input dimensions, margins, rasterization |
| Map layout | 12 | Grid bounds, routes, buildable cells |
| Battlefield map | 28 | Terrain, decorations, camera, hit-testing |
| Tower layer | 13 | Placement, replacement, animation guards |
| Enemy archetypes | 7 | Stats and composition invariants |
| Enemy health | 6 | Damage, armor, defeat behavior |
| Enemy waves | 13 | Spawning, movement, base damage, resolution |
| Tower combat | 9 | Range, targeting, damage, win conditions |
| Game session | 17 | State transitions, recognition, restart |
| Match audio | 6 | Lifecycle, mute, music synchronization |
| Game audio | 7 | Throttling, pools, audio wiring |
| Match screen | 14 | Layout, HUD, overlays, end-to-end flow |
| **Total** | **133** | **12 test files** |

### Test strategy

- **Unit tests:** Exercise gameplay rules without mounting a Flame game.
- **Widget and game tests:** Mount the real component tree using a fake classifier and silent audio implementation.
- **End-to-end slice tests:** Cover draw → recognize → place → wave → match result.
- **Determinism hooks:** Timing, wave composition, enemy speed, tower range, and decoration loading can be configured through constructors rather than production-only switches.

### Verification gaps

The project deliberately distinguishes automated coverage from manual verification:

- The real TFLite interpreter and bundled model are not executed in automated device tests.
- Real platform audio playback is not covered by integration tests.
- There are no golden/screenshot tests or `integration_test/` suite.
- No coverage percentage is measured.
- CI runs on pull requests, not pushes.
- Device builds, iOS signing, and release packaging are not automated.

The test suite verifies the application logic and integration seams, not every platform-specific behavior.

## Technology stack

| Layer | Technology |
|---|---|
| Language | Dart 3.12.2 |
| Framework | Flutter 3.44.4 |
| Game engine | Flame 1.38.0 |
| State management | `flutter_bloc` 9.1.1 |
| Flame integration | `flame_bloc` 1.12.24 |
| Machine learning | `tflite_flutter` 0.12.1 |
| Audio | `flame_audio` 2.12.2 |
| Asset generation | `flutter_gen`, `build_runner` |
| Testing | `flutter_test` |
| Static analysis | `flutter_lints` 6.0.0 |
| CI | GitHub Actions |
| Local SDK management | FVM |
| Asset tooling | Python, NumPy, FFmpeg, Blender |

Resolved dependency versions are committed in `pubspec.lock`. The Flutter SDK version is pinned through `.fvmrc`.

## Project structure

```text
.
├── .github/
│   ├── workflows/
│   └── ISSUE_TEMPLATE/
├── assets/
│   ├── audio/
│   ├── recognition_model/
│   └── sprites/
├── lib/
│   ├── ui/
│   │   ├── match_screen.dart
│   │   └── drawing_canvas.dart
│   ├── recognition/
│   │   ├── canvas_preprocessor.dart
│   │   ├── quickdraw_classifier.dart
│   │   └── doodle_label.dart
│   ├── game/
│   │   ├── game_session.dart
│   │   ├── stroke_store.dart
│   │   ├── doodle_forge_game.dart
│   │   ├── battlefield_map.dart
│   │   ├── map_layout.dart
│   │   ├── map_geometry.dart
│   │   ├── map_terrain.dart
│   │   ├── map_decoration.dart
│   │   ├── enemy_archetype.dart
│   │   ├── enemy_wave.dart
│   │   ├── tower_combat.dart
│   │   ├── game_audio.dart
│   │   └── doodle_sprite_map.dart
│   └── gen/
├── test/
├── tools/
│   ├── audio/
│   └── sprite_render/
├── pubspec.yaml
├── pubspec.lock
├── .fvmrc
├── CONTRIBUTING.md
├── CREDITS.md
└── LICENSE
```

## Getting started

### Prerequisites

- Flutter 3.44.4 stable.
- Dart 3.12.2.
- Android or iOS device/emulator.
- FVM is recommended but optional.

The model and assets are already included. No backend, environment variables, API keys, or training setup are required.

### Install and run

Using FVM:

```bash
fvm flutter pub get
fvm flutter run
```

Without FVM:

```bash
flutter pub get
flutter run
```

Ensure your local Flutter installation matches the version pinned in `.fvmrc`.

The game launches in landscape orientation.

### Run checks

Run the same checks used by CI:

```bash
fvm flutter pub get
fvm dart format . --output=none --set-exit-if-changed
fvm dart analyze --fatal-infos
fvm flutter test
```

### Regenerate assets

After changing declared Flutter assets:

```bash
fvm dart run build_runner build
```

The project also includes deterministic tooling for regenerating audio and rendering sprites. See the corresponding READMEs under `tools/`.

## Assets and attribution

Asset provenance and third-party license information are documented in [`CREDITS.md`](CREDITS.md) and [`assets/audio/CREDITS.md`](assets/audio/CREDITS.md).

| Asset | Origin | License / regeneration |
|---|---|---|
| Audio | Original procedural synthesis | Generated with `tools/audio/generate_audio.py` |
| Tower sprites | Kenney Tower Defense Kit GLB models | CC0 1.0; rendered locally with Blender |
| Recognition dataset | Google Quick, Draw! Dataset | CC BY 4.0 |
| Recognition model | Project training pipeline | Bundled TFLite artifact |
| Application source | This repository | All rights reserved |

Audio generation requires Python 3, NumPy, and FFmpeg with `libmp3lame`.

Sprite rendering requires Blender 4.x or 5.x and a local copy of the source models. The source GLBs are not committed.

See [`tools/audio/README.md`](tools/audio/README.md) and [`tools/sprite_render/README.md`](tools/sprite_render/README.md) for additional details.

## Limitations and roadmap

This is a focused vertical slice rather than a complete tower-defense game.

Current limitations include:

- **Incomplete tower behavior:** Only attack and defender roles have combat implementations. Other mapped roles remain visual placements.
- **Fixed progression:** Three waves, five enemies per wave, and a fixed composition. No economy, upgrades, or difficulty scaling.
- **Limited enemy behavior:** Archetypes vary by statistics, but do not yet have distinct AI or movement behaviors.
- **No tutorial or pause menu:** No guided onboarding or persistent settings.
- **Model maintenance:** The bundled model is approximately 99 MB. `tflite_flutter` is marked discontinued in favor of `flutter_litert`; migration remains future work.
- **Platform configuration:** Android and iOS identifiers still use Flutter template placeholders.
- **Release automation:** No signed release pipeline or automated device builds.
- **Testing gaps:** No real-device inference suite, audio plugin integration suite, or screenshot tests.

Related work is tracked in the repository's issues, including tower-role behavior, enemy behavior, economy, and progression.

## Contributing

Read [`CONTRIBUTING.md`](CONTRIBUTING.md) before proposing changes.

This repository is source-available under restrictive terms. Please open an issue to coordinate before submitting code. Contributions must respect [`LICENSE`](LICENSE) and [`CODE_OF_CONDUCT.md`](CODE_OF_CONDUCT.md).

## License

**Source-available, not open source.**

Copyright (c) 2026 the copyright holder named in [`LICENSE`](LICENSE). All rights reserved.

This repository and its contents are provided solely for portfolio presentation, educational review, and evaluation purposes. No license or other rights are granted to any person or entity to use, reproduce, copy, modify, adapt, distribute, publish, sublicense, sell, or otherwise exploit any part of this software, in whole or in part, without prior written permission from the copyright holder. Viewing the repository or its source code does not grant permission to reuse, incorporate, or create derivative works from the software, and commercial use is strictly prohibited without prior written authorization. The software is provided "AS IS", without warranty of any kind, express or implied. See [`LICENSE`](LICENSE) for the complete terms.

Third-party dependencies and assets retain their own licenses and attribution requirements. See [`CREDITS.md`](CREDITS.md) for details.
