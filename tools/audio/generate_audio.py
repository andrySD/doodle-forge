#!/usr/bin/env python3
"""Synthesize the match audio assets for Doodle Forge.

Own work, no third-party samples: every sound is generated from sine
partials and seeded noise, so the files carry no attribution or license
obligation beyond this repository (see assets/audio/CREDITS.md).

The music loop is built on a harmonic grid whose resolution is 1 / duration,
so every partial completes a whole number of cycles over the loop and the
file repeats without a click.

Usage:
    python3 tools/audio/generate_audio.py

Requires numpy and ffmpeg with libmp3lame on PATH.
"""

from __future__ import annotations

import argparse
import math
import shutil
import subprocess
import tempfile
import wave
from pathlib import Path

import numpy as np

SAMPLE_RATE = 44_100
REPO_ROOT = Path(__file__).resolve().parents[2]
AUDIO_ROOT = REPO_ROOT / "assets" / "audio"

# Four bars of four seconds: the loop length drives the harmonic grid.
MUSIC_LOOP_SECONDS = 16.0
BARS = 4


def _snap(frequency: float, loop_seconds: float) -> float:
    """Snap [frequency] to a partial that is periodic over the loop."""
    periods = max(1, round(frequency * loop_seconds))
    return periods / loop_seconds


def _pad_bar(
    t: np.ndarray,
    frequencies: list[float],
    loop_seconds: float,
    bar_seconds: float,
) -> np.ndarray:
    """Soft sustained chord for one bar, with an attack/sustain/release shape."""
    out = np.zeros_like(t)
    for frequency in frequencies:
        snapped = _snap(frequency, loop_seconds)
        for harmonic, weight in ((1.0, 1.0), (2.0, 0.28), (3.0, 0.10)):
            phase = 2.0 * math.pi * snapped * harmonic * t
            out += weight * np.sin(phase)
    # Percussive-free envelope: slow swell that fades to silence exactly at the
    # bar seam, so the next chord always restarts from the same amplitude.
    attack = np.clip(t / (bar_seconds * 0.28), 0.0, 1.0)
    release = np.clip(1.0 - (t - bar_seconds * 0.60) / (bar_seconds * 0.40), 0.0, 1.0)
    return out * attack * release


def _pluck(
    t: np.ndarray,
    frequency: float,
    loop_seconds: float,
    decay: float = 0.34,
) -> np.ndarray:
    """Music-box style pluck: two partials with an exponential decay."""
    snapped = _snap(frequency, loop_seconds)
    tone = np.sin(2.0 * math.pi * snapped * t) + 0.35 * np.sin(
        2.0 * math.pi * snapped * 2.0 * t + 0.4
    )
    return tone * np.exp(-t / decay)


def _normalize(signal: np.ndarray, peak: float) -> np.ndarray:
    current = float(np.max(np.abs(signal)))
    if current <= 0.0:
        return signal
    return signal * (peak / current)


def build_music() -> np.ndarray:
    total = int(MUSIC_LOOP_SECONDS * SAMPLE_RATE)
    bar_samples = total // BARS
    t_all = np.arange(total, dtype=np.float64) / SAMPLE_RATE

    # A minor -> F major -> C major -> G major, low register for warmth.
    chords = [
        [110.00, 164.81, 220.00, 261.63],
        [87.31, 174.61, 220.00, 261.63],
        [130.81, 196.00, 261.63, 329.63],
        [98.00, 196.00, 246.94, 293.66],
    ]
    # A minor pentatonic, one note per eighth for a sparse, readable line.
    melody = [
        [440.00, 523.25, 659.25, 523.25, 440.00, 392.00, 440.00, 523.25],
        [349.23, 440.00, 523.25, 440.00, 349.23, 329.63, 349.23, 440.00],
        [523.25, 659.25, 783.99, 659.25, 523.25, 440.00, 523.25, 659.25],
        [392.00, 493.88, 587.33, 493.88, 392.00, 349.23, 392.00, 493.88],
    ]

    mix = np.zeros(total, dtype=np.float64)
    bar_seconds = MUSIC_LOOP_SECONDS / BARS

    for bar in range(BARS):
        t = t_all - bar * bar_seconds
        # Wrap the bar window so the release tail bleeds into the next bar
        # without breaking the loop period.
        local = np.mod(t, MUSIC_LOOP_SECONDS)
        window = (t >= -bar_seconds) & (t < bar_seconds)
        pad = _pad_bar(local, chords[bar], MUSIC_LOOP_SECONDS, bar_seconds)
        mix += np.where(window, pad, 0.0) * 0.16

        step = bar_samples // 8
        for note_index, frequency in enumerate(melody[bar]):
            start = bar * bar_samples + note_index * step
            length = min(step * 3, total - start)
            local_t = np.arange(length, dtype=np.float64) / SAMPLE_RATE
            note = _pluck(local_t, frequency, MUSIC_LOOP_SECONDS)
            mix[start : start + length] += note * 0.075

    # Gentle low-pass by averaging: keeps the pad from sounding brittle. The
    # kernel wraps around the buffer so the loop point keeps its period.
    kernel = np.ones(4, dtype=np.float64) / 4.0
    padded = np.concatenate([mix[-3:], mix, mix[:3]])
    mix = np.convolve(padded, kernel, mode="valid")
    return _normalize(mix, 0.42)


def _low_pass(noise: np.ndarray, alpha: float) -> np.ndarray:
    """One-pole low-pass over [noise]; small alpha cuts more highs."""
    filtered = np.zeros(len(noise), dtype=np.float64)
    for i in range(1, len(noise)):
        filtered[i] = filtered[i - 1] + alpha * (noise[i] - filtered[i - 1])
    return filtered


def build_enemy_step() -> np.ndarray:
    """Soft settled footfall: weight first, no sharp transient.

    An earlier version used a 20 ms noise crack, which read as a gunshot in a
    wave. The body now leads, the scuff is heavily low-passed and quiet, and
    nothing snaps.
    """
    length = int(0.22 * SAMPLE_RATE)
    t = np.arange(length, dtype=np.float64) / SAMPLE_RATE
    rng = np.random.default_rng(11)

    # Rounded attack: the foot lands, it does not detonate.
    attack = 1.0 - np.exp(-t / 0.014)
    body = np.sin(2.0 * math.pi * 66.0 * t) * attack * np.exp(-t / 0.085)
    body += (
        0.22
        * np.sin(2.0 * math.pi * 132.0 * t)
        * attack
        * np.exp(-t / 0.045)
    )

    # Scuff: heavily low-passed noise under the body, never on top of it.
    noise = rng.standard_normal(length)
    scuff = (
        _low_pass(noise, 0.05)
        * (1.0 - np.exp(-t / 0.025))
        * np.exp(-t / 0.075)
        * 0.22
    )

    return _normalize(body + scuff, 0.45)


def build_enemy_hit() -> np.ndarray:
    """Ink splat on impact: mid noise burst plus a short downward punch.

    Sits above the footfall and below the structure landing, so a firefight is
    audible without drowning the walkers.
    """
    length = int(0.2 * SAMPLE_RATE)
    t = np.arange(length, dtype=np.float64) / SAMPLE_RATE
    rng = np.random.default_rng(33)

    noise = rng.standard_normal(length)
    splat = (
        _low_pass(noise, 0.45)
        * (1.0 - np.exp(-t / 0.003))
        * np.exp(-t / 0.040)
    )

    sweep = 240.0 - 90.0 * np.clip(t / 0.05, 0.0, 1.0)
    phase = 2.0 * math.pi * np.cumsum(sweep) / SAMPLE_RATE
    punch = (
        np.sin(phase) * (1.0 - np.exp(-t / 0.004)) * np.exp(-t / 0.065) * 0.7
    )

    return _normalize(splat + punch, 0.68)


def build_structure_land() -> np.ndarray:
    length = int(0.6 * SAMPLE_RATE)
    t = np.arange(length, dtype=np.float64) / SAMPLE_RATE
    rng = np.random.default_rng(21)

    # Pitch-dropping thud: 78 Hz down to 44 Hz over the first 140 ms.
    sweep = 78.0 - 34.0 * np.clip(t / 0.14, 0.0, 1.0)
    phase = 2.0 * math.pi * np.cumsum(sweep) / SAMPLE_RATE
    thud = np.sin(phase) * np.exp(-t / 0.13)

    body = np.sin(2.0 * math.pi * 132.0 * t) * np.exp(-t / 0.085) * 0.45

    noise = rng.standard_normal(length)
    filtered = np.zeros(length, dtype=np.float64)
    alpha = 0.12
    for i in range(1, length):
        filtered[i] = filtered[i - 1] + alpha * (noise[i] - filtered[i - 1])
    crack = filtered * np.exp(-t / 0.035) * 1.2
    tail = filtered * np.exp(-t / 0.22) * 0.18

    signal = thud * 0.9 + body + crack + tail
    return _normalize(signal, 0.80)


def write_wav(path: Path, signal: np.ndarray) -> None:
    # Short fade in/out only where the file is not meant to loop; the music
    # loop is left untouched so its period stays exact.
    pcm = np.clip(signal, -1.0, 1.0)
    samples = (pcm * 32767.0).astype("<i2")
    with wave.open(str(path), "wb") as handle:
        handle.setnchannels(1)
        handle.setsampwidth(2)
        handle.setframerate(SAMPLE_RATE)
        handle.writeframes(samples.tobytes())


def encode(wav: Path, destination: Path, bitrate: str) -> None:
    ffmpeg = shutil.which("ffmpeg")
    if ffmpeg is None:
        raise SystemExit("ffmpeg not found on PATH; install it to encode audio.")
    destination.parent.mkdir(parents=True, exist_ok=True)
    subprocess.run(
        [
            ffmpeg,
            "-hide_banner",
            "-loglevel",
            "error",
            "-y",
            "-i",
            str(wav),
            "-ac",
            "1",
            "-c:a",
            "libmp3lame",
            "-b:a",
            bitrate,
            str(destination),
        ],
        check=True,
    )


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--skip-music",
        action="store_true",
        help="regenerate only the short sound effects",
    )
    args = parser.parse_args()

    with tempfile.TemporaryDirectory() as tmp:
        tmp_root = Path(tmp)
        jobs = [
            ("music/map_theme.mp3", build_music, "112k"),
            ("sfx/enemy_step.mp3", build_enemy_step, "128k"),
            ("sfx/enemy_hit.mp3", build_enemy_hit, "128k"),
            ("sfx/structure_land.mp3", build_structure_land, "128k"),
        ]
        for relative, builder, bitrate in jobs:
            if args.skip_music and relative.startswith("music/"):
                continue
            destination = AUDIO_ROOT / relative
            wav = tmp_root / (destination.stem + ".wav")
            write_wav(wav, builder())
            encode(wav, destination, bitrate)
            size = destination.stat().st_size
            print(f"wrote {destination.relative_to(REPO_ROOT)} ({size // 1024} KiB)")


if __name__ == "__main__":
    main()
