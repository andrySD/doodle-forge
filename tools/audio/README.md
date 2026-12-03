# Audio assets

`assets/audio/` holds the three sounds the match plays: a looping map theme,
an enemy footstep, and a tower landing impact. Every file is synthesized by
`generate_audio.py` — nothing is downloaded, so there is no third-party license
to track (see `../CREDITS.md`).

## Regenerate

```sh
python3 tools/audio/generate_audio.py            # all three files
python3 tools/audio/generate_audio.py --skip-music  # only the short SFX
```

Requires Python 3 with `numpy`, and `ffmpeg` with `libmp3lame` on `PATH`.
The output is deterministic, so re-running it should leave the checked-in files
byte-identical.

## What each sound is

- `music/map_theme.mp3` — 16 s, four bars of four seconds (A minor, F, C, G).
  Pads are sine partials snapped to a `1 / 16 s` grid, so the file loops without
  a click; a sparse pentatonic line sits on top.
- `sfx/enemy_step.mp3` — 0.16 s low-passed noise burst over a 92 Hz thump.
- `sfx/structure_land.mp3` — 0.6 s pitch-dropping thud with a dust crack.

## Tuning levels

Perceived loudness is set at playback, not in the files: `FlameGameAudio` in
`lib/game/game_audio.dart` owns the music and SFX volumes. Keep the files at
their generated peaks and adjust the mix there.
