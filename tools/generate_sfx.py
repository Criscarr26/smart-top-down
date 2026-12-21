#!/usr/bin/env python3
"""Generates the game's sound effects by synthesis, into assets/*.wav

Why generate them instead of downloading them:
  - They depend on no download or connection; the project is cloned and
    makes sound.
  - There is no doubt about license or attribution, which matters given the
    license clause: they are 100% original and this script is the
    proof of how they were made.
  - They can be regenerated and tuned: change a number and run it again.

It only uses the standard library (wave, struct, math, random). Nothing needs
to be installed.

Usage:
    python tools/generate_sfx.py
"""

from __future__ import annotations

import math
import random
import struct
import wave
from pathlib import Path

SAMPLE_RATE = 44100
# Flat inside assets/, which is where AssetLibrary looks for them
# (AUDIO_DIR = "res://assets/"). It used to point to assets/audio/ and the generated
# WAVs ended up in a folder the game does not look at.
OUT_DIR = Path(__file__).resolve().parent.parent / "assets"


# --- Basic building blocks ---------------------------------------------------

def _n(duration: float) -> int:
    return int(SAMPLE_RATE * duration)


def square(freq_start: float, freq_end: float, duration: float,
           duty: float = 0.5) -> list[float]:
    """Square wave with a frequency sweep. The classic 8-bit timbre."""
    out = []
    phase = 0.0
    total = _n(duration)
    for i in range(total):
        t = i / total
        freq = freq_start + (freq_end - freq_start) * t
        phase += freq / SAMPLE_RATE
        out.append(1.0 if (phase % 1.0) < duty else -1.0)
    return out


def sine(freq_start: float, freq_end: float, duration: float) -> list[float]:
    out = []
    phase = 0.0
    total = _n(duration)
    for i in range(total):
        t = i / total
        freq = freq_start + (freq_end - freq_start) * t
        phase += freq / SAMPLE_RATE
        out.append(math.sin(phase * 2.0 * math.pi))
    return out


def noise(duration: float, rng: random.Random) -> list[float]:
    return [rng.uniform(-1.0, 1.0) for _ in range(_n(duration))]


def lowpass(samples: list[float], alpha: float) -> list[float]:
    """One-pole low-pass filter. It removes the brightness of white noise."""
    out = []
    prev = 0.0
    for s in samples:
        prev = prev + alpha * (s - prev)
        out.append(prev)
    return out


def envelope(samples: list[float], attack: float = 0.005,
             decay: float = 0.0, power: float = 1.0) -> list[float]:
    """Linear attack + exponential decay. `power` > 1 shortens the tail."""
    total = len(samples)
    a = max(1, int(SAMPLE_RATE * attack))
    out = []
    for i, s in enumerate(samples):
        if i < a:
            gain = i / a
        else:
            rest = (i - a) / max(1, total - a)
            gain = (1.0 - rest) ** power
        out.append(s * gain)
    if decay:  # tail silence so it does not click when cut
        for i in range(min(len(out), _n(decay))):
            out[-1 - i] *= i / max(1, _n(decay))
    return out


def mix(*tracks: list[float]) -> list[float]:
    length = max(len(t) for t in tracks)
    out = [0.0] * length
    for track in tracks:
        for i, s in enumerate(track):
            out[i] += s
    return out


def gain(samples: list[float], g: float) -> list[float]:
    return [s * g for s in samples]


def write_wav(name: str, samples: list[float]) -> None:
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    peak = max((abs(s) for s in samples), default=1.0) or 1.0
    # Normalizes to -3 dBFS: it leaves headroom so several sounds at once do not clip.
    scale = 0.707 / peak
    path = OUT_DIR / name
    with wave.open(str(path), "w") as f:
        f.setnchannels(1)
        f.setsampwidth(2)
        f.setframerate(SAMPLE_RATE)
        frames = b"".join(
            struct.pack("<h", int(max(-1.0, min(1.0, s * scale)) * 32767))
            for s in samples
        )
        f.writeframes(frames)
    print(f"  {path.name}  ({len(samples)/SAMPLE_RATE:.2f}s)")


# --- The game's sounds -------------------------------------------------------

def build_all() -> None:
    rng = random.Random(20260408)  # fixed seed: same WAVs on every run

    print("Generating effects in", OUT_DIR)

    # Player shot: descending sweep, bright.
    write_wav("shoot_player.wav",
              envelope(square(880, 180, 0.14, duty=0.35), power=2.5))

    # Enemy shot: deeper, to tell it apart by ear mid-fight.
    write_wav("shoot_enemy.wav",
              envelope(square(520, 120, 0.16, duty=0.5), power=2.2))

    # Melee: a whoosh of air. Filtered noise with a fast decay.
    write_wav("melee.wav",
              envelope(lowpass(noise(0.13, rng), 0.22), attack=0.002, power=3.0))

    # Hit: a deep body layer + a short noise layer.
    write_wav("hit.wav", mix(
        gain(envelope(sine(220, 70, 0.12), power=3.0), 0.8),
        gain(envelope(lowpass(noise(0.07, rng), 0.5), power=4.0), 0.5),
    ))

    # Death: a long, deep fall.
    write_wav("death.wav", mix(
        gain(envelope(square(300, 40, 0.5, duty=0.3), power=1.6), 0.7),
        gain(envelope(lowpass(noise(0.45, rng), 0.12), power=2.0), 0.6),
    ))

    # Potion: a rising three-note arpeggio (C-E-G).
    potion: list[float] = []
    for freq in (523.25, 659.25, 783.99):
        potion += envelope(sine(freq, freq, 0.09), attack=0.004, power=2.0)
    write_wav("potion.wav", potion)

    # Shield blocking: a metallic ping with two inharmonic partials.
    write_wav("shield_hit.wav", mix(
        gain(envelope(sine(1200, 900, 0.12), power=3.0), 0.6),
        gain(envelope(sine(1830, 1400, 0.12), power=4.0), 0.4),
    ))

    # Shield broken: a burst of noise with a tail.
    write_wav("shield_break.wav", mix(
        gain(envelope(lowpass(noise(0.35, rng), 0.65), power=1.8), 0.9),
        gain(envelope(square(700, 90, 0.3, duty=0.2), power=2.2), 0.5),
    ))

    # Spike: a sharp, dry stab.
    write_wav("spike.wav", mix(
        gain(envelope(square(1400, 200, 0.18, duty=0.15), power=3.0), 0.8),
        gain(envelope(lowpass(noise(0.12, rng), 0.8), power=3.5), 0.6),
    ))

    # Enemy detects you: a short rising blip. It gives the reading cue a fast
    # top-down game needs: you know you were seen without looking at the screen.
    write_wav("alert.wav",
              envelope(square(400, 900, 0.10, duty=0.5), attack=0.003, power=2.0))

    # Player dash: a longer, deeper whoosh than the melee, with a
    # descending pitch tail that gives the feeling of movement.
    # It goes last on purpose: the generator consumes an `rng` with a fixed seed, and
    # adding sounds at the end leaves the ones above untouched.
    write_wav("dash.wav", mix(
        gain(envelope(lowpass(noise(0.22, rng), 0.12), attack=0.004, power=2.2), 0.9),
        gain(envelope(sine(520, 160, 0.20), attack=0.005, power=2.6), 0.35),
    ))

    print("Done. Reimport them in Godot (they are picked up automatically when the editor opens).")


if __name__ == "__main__":
    build_all()
