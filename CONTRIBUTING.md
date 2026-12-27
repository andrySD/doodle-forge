# Contributing to Doodle Forge

Thanks for taking the time to review, test, or report a problem. This
repository is **source-available, not open source** — see [`LICENSE`](LICENSE)
and the notes below before sending code.

## License and contribution expectation

- The project is provided for portfolio presentation, educational review, and
  evaluation. No license is granted to copy, modify, distribute, or reuse the
  code or assets without prior written permission from the copyright holder.
- Issues and feedback are welcome: bug reports, reproduction steps, and
  documentation corrections help improve the project.
- Please **open an issue before preparing a code pull request**. Do not assume
  that an unsolicited code contribution is invited or licensed for reuse. If
  the maintainer wants a code change, coordinate the scope in an issue first.
- Any third-party asset you propose must have a compatible license and a clear
  provenance note for [`CREDITS.md`](CREDITS.md).

## Prerequisites

- Flutter **3.44.4** stable / Dart **3.12.2** (pinned by [`.fvmrc`](.fvmrc) and
  the SDK constraints in [`pubspec.yaml`](pubspec.yaml)).
- [FVM](https://fvm.app/) is optional; if installed, use the `fvm` prefix shown
  below so the pinned SDK is used.
- Android or iOS tooling if you want to run the app on a device or emulator.
- Python 3 with `numpy` and `ffmpeg` (`libmp3lame`) only when regenerating
  audio; Blender 4.x or 5.x only when regenerating sprites.

The Quick Draw model and labels are checked in under
`assets/recognition_model/`, so no training step is needed to run the game.
The training pipeline lives in
<https://github.com/andrySD/doodle-forge-training>; after training, copy
`quickdraw_model.tflite` and `labels.txt` into `assets/recognition_model/`.

## Setup and local checks

From the repository root:

```sh
fvm flutter pub get
fvm flutter run
```

Without FVM, use the same commands with `flutter` provided the SDK matches
`pubspec.yaml` (Flutter 3.44.4 / Dart 3.12.2):

```sh
flutter pub get
flutter run
```

Run the checks that match the CI workflow before opening a pull request:

```sh
fvm flutter pub get
fvm dart format . --output=none --set-exit-if-changed
fvm dart analyze --fatal-infos
fvm flutter test
```

The workflow in `.github/workflows/pull_request.yml` runs the same steps on
`ubuntu-latest` with Flutter 3.44.4 (`flutter pub get`, `dart format .`,
`dart analyze --fatal-infos`, `flutter test`).

After adding, removing, or renaming assets, regenerate the `flutter_gen`
references:

```sh
fvm dart run build_runner build
```

## Branch and commit flow

1. Open an issue (or comment on an existing one) describing the bug or change.
   Use the issue templates under `.github/ISSUE_TEMPLATE/` when they fit.
2. Wait for the maintainer to confirm the scope if the issue involves code.
3. Branch from the current default branch (`master`) with a descriptive name,
   for example `fix/audio-mute-toggle` or `docs/readme-setup`.
4. Keep commits focused and use Conventional Commit-style subjects, matching
   the existing history, for example:
   - `feat(gameplay): ...`
   - `fix(audio): ...`
   - `docs(readme): ...`
   - `chore(ci): ...`
5. Do not add `Co-Authored-By` or AI attribution lines to commits.
6. Open a pull request using the template, link the issue, and paste observed
   check results. CI runs `format`, `analyze`, and `test` on pull requests.

## Reporting bugs and security issues

- Include steps to reproduce, expected vs. actual behavior, the Flutter/Dart
  version, and the device or emulator used.
- Remove secrets, credentials, personal paths, and private device logs from
  pasted output before posting.
- For a suspected security issue, do not publish exploit details or secrets in
  a public issue; contact the maintainer through GitHub first.

## Asset regeneration and provenance

- Audio: see [`assets/audio/CREDITS.md`](assets/audio/CREDITS.md) and
  [`tools/audio/README.md`](tools/audio/README.md). Regenerate with
  `python3 tools/audio/generate_audio.py`.
- Sprites: see [`tools/sprite_render/README.md`](tools/sprite_render/README.md).
  Sprites are rendered from the Kenney Tower Defense Kit (CC0 1.0); source
  `.glb` files are not committed.
- Model and dataset: see [`CREDITS.md`](CREDITS.md). The Quick, Draw! dataset
  is CC BY 4.0; keep that attribution when changing the model or labels.

By participating in this project's issue tracker and pull requests, you agree
to follow [`CODE_OF_CONDUCT.md`](CODE_OF_CONDUCT.md).
