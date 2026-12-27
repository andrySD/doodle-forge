## Summary

Describe what changed and why. Link the issue coordinated before the change
(see [CONTRIBUTING.md](../CONTRIBUTING.md)).

## Checks

Run the same commands as `.github/workflows/pull_request.yml`:

- [ ] `fvm dart format . --output=none --set-exit-if-changed` (or `dart format` with Flutter 3.44.4)
- [ ] `fvm dart analyze --fatal-infos`
- [ ] `fvm flutter test`

Paste observed results or note any check you could not run.

## Screenshots or notes

Optional visual evidence for UI, map, sprite, or audio changes.

## License and assets

- [ ] I have read [`LICENSE`](../LICENSE) and understand this repository is
      source-available with all rights reserved.
- [ ] Any changed or added asset has its source and license recorded in
      [`CREDITS.md`](../CREDITS.md) (and
      [`assets/audio/CREDITS.md`](../assets/audio/CREDITS.md) if applicable).
- [ ] I did not add `Co-Authored-By` or AI attribution lines to commits.
