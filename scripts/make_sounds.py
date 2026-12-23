#!/usr/bin/env python3
"""Synthesises Habiti's feedback sounds and their haptic patterns (spec section 8, FP5).

For each sound style (Marimba, Soft synth, Natural) and each feedback moment (early, normal,
partial, perfect day, milestone), this writes:

  Habiti/Feedback/Sounds/<style>-<moment>.wav   the sound (44.1 kHz, mono, 16-bit)
  Habiti/Feedback/Sounds/<style>-<moment>.ahap  the haptic pattern, which plays the sound too

Everything is made from sine waves and filtered noise, so nothing needs a licence. The haptic
timings are defined next to the notes, so sound and haptics always line up (HAP-01), and the app's
animations use the same timings (design Figure 3).

Run from the repository root:   python3 scripts/make_sounds.py
Optional: --preview DIR also writes every sound into one file per style, for listening on Windows.
Needs Python 3 and numpy only.
"""

import argparse
import json
import math
import os
import struct
import wave

import numpy as np

RATE = 44_100
OUT = os.path.join(os.path.dirname(__file__), "..", "Habiti", "Feedback", "Sounds")
MAX_SECONDS = 1.15  # HAP-04: every sound is under 1.2 seconds.
TARGET_RMS_DB = -16.0  # HAP-04: the same loudness for every sound.
PEAK_DB = -1.0


def note(name):
    """Frequency of a note such as 'C5' or 'F#4' (A4 = 440 Hz)."""
    names = {"C": -9, "D": -7, "E": -5, "F": -4, "G": -2, "A": 0, "B": 2}
    semitone = names[name[0]]
    rest = name[1:]
    if rest.startswith("#"):
        semitone += 1
        rest = rest[1:]
    octave = int(rest)
    return 440.0 * 2 ** ((semitone + (octave - 4) * 12) / 12)


def timeline(seconds):
    return np.arange(int(seconds * RATE)) / RATE


def one_pole_lowpass(signal, cutoff):
    """A gentle low-pass filter."""
    alpha = 1 - math.exp(-2 * math.pi * cutoff / RATE)
    out = np.empty_like(signal)
    acc = 0.0
    for i, x in enumerate(signal):
        acc += alpha * (x - acc)
        out[i] = acc
    return out


RNG = np.random.default_rng(7)


# ---- The three styles: each turns one note into a sound ----

def marimba(freq, length=0.9, velocity=1.0):
    """Warm, wooden: a struck bar with inharmonic partials that die away quickly, and a soft
    mallet click."""
    t = timeline(length)
    tone = (
        1.0 * np.sin(2 * np.pi * freq * t) * np.exp(-t * 6)
        + 0.35 * np.sin(2 * np.pi * freq * 3.93 * t) * np.exp(-t * 22)
        + 0.12 * np.sin(2 * np.pi * freq * 9.2 * t) * np.exp(-t * 45)
    )
    click = RNG.standard_normal(len(t)) * np.exp(-t * 400) * 0.15
    attack = np.minimum(t / 0.002, 1)
    return (tone + click) * attack * velocity


def soft_synth(freq, length=0.8, velocity=1.0):
    """Bright, electronic: two slightly detuned soft square-ish waves through a low-pass filter,
    with a quick attack and a smooth release."""
    t = timeline(length)
    def soft_square(f):
        # The first three odd harmonics: a rounded square wave.
        return np.sin(2 * np.pi * f * t) + np.sin(6 * np.pi * f * t) / 3 + np.sin(10 * np.pi * f * t) / 5
    raw = 0.5 * soft_square(freq * 1.003) + 0.5 * soft_square(freq * 0.997) + 0.4 * np.sin(4 * np.pi * freq * t)
    envelope = np.minimum(t / 0.008, 1) * np.exp(-t * 5.5)
    filtered = one_pole_lowpass(raw * envelope, 3_200)
    return filtered * velocity


def water_drop(freq, length=0.45, velocity=1.0):
    """A water drop: a sine that sweeps quickly upwards and fades."""
    t = timeline(length)
    sweep = freq * (1 + 1.2 * (1 - np.exp(-t * 60)))
    phase = 2 * np.pi * np.cumsum(sweep) / RATE
    return np.sin(phase) * np.exp(-t * 14) * np.minimum(t / 0.001, 1) * velocity


def chime(freq, length=1.1, velocity=1.0):
    """A small chime: inharmonic partials with long, gentle decays."""
    t = timeline(length)
    partials = [(1.0, 1.0, 3.2), (2.76, 0.45, 5), (5.4, 0.25, 8), (8.93, 0.12, 12)]
    tone = sum(a * np.sin(2 * np.pi * freq * r * t) * np.exp(-t * d) for r, a, d in partials)
    return tone * np.minimum(t / 0.003, 1) * velocity


def natural(freq, length=0.9, velocity=1.0, kind="drop"):
    return water_drop(freq, min(length, 0.5), velocity) if kind == "drop" else chime(freq, length, velocity)


STYLES = {
    "marimba": lambda f, l, v, k: marimba(f, l, v),
    "synth": lambda f, l, v, k: soft_synth(f, l, v),
    "natural": lambda f, l, v, k: natural(f, l, v, k),
}


# ---- The five moments: notes and haptics on one timeline (design 2.3, Figure 3) ----
#
# Notes are (time, note, length, velocity, natural kind). Haptics are transients
# (time, intensity, sharpness) and continuous events (time, duration, intensity, sharpness),
# with an optional intensity curve for continuous events: [(time, value), ...].
#
# The strengths here are before HAPTIC_STRENGTH, which makes every haptic stronger (HAP-05).

HAPTIC_STRENGTH = 2.0
# iOS allows no single haptic above 1. What is left over plays as a second one at the same moment; under
# a tap that is a short buzz of this many seconds, which makes the tap feel fuller.
TAP_BODY_SECONDS = 0.04

MOMENTS = {
    # Partial log: a quiet single note and a soft, short tap.
    "partial": {
        "notes": [(0.0, "E5", 0.6, 0.55, "drop")],
        "transients": [(0.0, 0.45, 0.25)],
        "continuous": [],
    },
    # Normal completion (ring burst): light ticks rising in strength as the ring closes, one
    # sharp tap at the burst, then faint taps as the dots fade.
    "normal": {
        "notes": [(0.0, "G5", 0.5, 0.6, "drop"), (0.2, "C6", 0.8, 1.0, "chime")],
        "transients": [(0.0, 0.25, 0.4), (0.05, 0.32, 0.4), (0.1, 0.4, 0.45), (0.15, 0.5, 0.5),
                       (0.2, 1.0, 0.85), (0.34, 0.3, 0.5), (0.48, 0.2, 0.5), (0.62, 0.12, 0.5)],
        "continuous": [],
    },
    # Early completion (glass ripple): a brighter two-note variant. One crisp tap as the droplet
    # lands, then softer pulses fading out with each ripple.
    "early": {
        "notes": [(0.0, "E6", 0.5, 0.75, "drop"), (0.12, "A6", 0.8, 0.9, "chime")],
        "transients": [(0.0, 1.0, 0.95), (0.18, 0.55, 0.6), (0.34, 0.38, 0.5), (0.5, 0.24, 0.4), (0.66, 0.12, 0.35)],
        "continuous": [],
    },
    # Perfect day (larger ring burst): a short phrase and a richer pattern of about 1 second.
    "perfectDay": {
        "notes": [(0.0, "C5", 0.5, 0.6, "drop"), (0.12, "E5", 0.5, 0.65, "drop"),
                  (0.24, "G5", 0.6, 0.75, "drop"), (0.36, "C6", 0.75, 1.0, "chime"), (0.36, "E6", 0.75, 0.5, "chime")],
        "transients": [(0.0, 0.35, 0.4), (0.12, 0.45, 0.45), (0.24, 0.6, 0.5), (0.36, 1.0, 0.9),
                       (0.5, 0.45, 0.5), (0.64, 0.32, 0.45), (0.78, 0.2, 0.4), (0.92, 0.1, 0.35)],
        "continuous": [(0.36, 0.5, 0.35, 0.3, [(0.0, 1.0), (0.5, 0.0)])],
    },
    # Streak milestone (rising streak): a continuous rising buzz under the wave of colour, a tap
    # as each digit rolls, a strong tap on the new number, and a special phrase.
    "milestone": {
        "notes": [(0.0, "G4", 0.4, 0.45, "drop"), (0.15, "C5", 0.4, 0.5, "drop"), (0.3, "E5", 0.4, 0.55, "drop"),
                  (0.45, "G5", 0.4, 0.6, "drop"), (0.75, "C6", 0.4, 1.0, "chime"), (0.75, "E6", 0.4, 0.6, "chime"),
                  (0.75, "G6", 0.4, 0.4, "chime")],
        "transients": [(0.15, 0.4, 0.5), (0.3, 0.5, 0.5), (0.45, 0.6, 0.55), (0.6, 0.7, 0.6),
                       (0.75, 1.0, 1.0), (0.95, 0.35, 0.5)],
        "continuous": [(0.0, 0.75, 0.6, 0.25, [(0.0, 0.15), (0.75, 1.0)])],
    },
}


def render(style, moment):
    spec = MOMENTS[moment]
    total = np.zeros(int(MAX_SECONDS * RATE))
    for start, name, length, velocity, kind in spec["notes"]:
        sound = STYLES[style](note(name), length, velocity, kind)
        begin = int(start * RATE)
        end = min(begin + len(sound), len(total))
        total[begin:end] += sound[: end - begin]
    # A short fade at the end, so nothing clicks.
    fade = int(0.08 * RATE)
    total[-fade:] *= np.linspace(1, 0, fade)
    # Trim silence at the end.
    loud = np.nonzero(np.abs(total) > 1e-4)[0]
    if len(loud):
        total = total[: loud[-1] + 1]
    return normalise(total)


def normalise(signal):
    """Brings the sound to the same loudness as every other (HAP-04), measured as the RMS of the
    loudest 300 ms, and keeps peaks below -1 dBFS."""
    window = int(0.3 * RATE)
    squares = np.convolve(signal ** 2, np.ones(window) / window, mode="valid") if len(signal) > window else [np.mean(signal ** 2)]
    rms = math.sqrt(max(np.max(squares), 1e-12))
    gain = 10 ** (TARGET_RMS_DB / 20) / rms
    signal = signal * gain
    peak = np.max(np.abs(signal))
    limit = 10 ** (PEAK_DB / 20)
    if peak > limit:
        signal = signal * (limit / peak)
    return signal


def write_wav(path, signal):
    data = np.clip(signal, -1, 1)
    pcm = (data * 32_767).astype("<i2").tobytes()
    with wave.open(path, "wb") as f:
        f.setnchannels(1)
        f.setsampwidth(2)
        f.setframerate(RATE)
        f.writeframes(pcm)


def layers(intensity):
    """The strength of one haptic after HAPTIC_STRENGTH, split into what one event can hold and the rest."""
    strength = intensity * HAPTIC_STRENGTH
    return round(min(strength, 1.0), 2), round(max(strength - 1.0, 0.0), 2)


def haptic(kind, time, duration, intensity, sharpness):
    event = {"Time": time, "EventType": kind}
    if duration is not None:
        event["EventDuration"] = duration
    event["EventParameters"] = [
        {"ParameterID": "HapticIntensity", "ParameterValue": intensity},
        {"ParameterID": "HapticSharpness", "ParameterValue": sharpness},
    ]
    return {"Event": event}


def ahap(style, moment):
    """The haptic pattern for one moment, with the sound as an audio event at time 0."""
    spec = MOMENTS[moment]
    pattern = [{
        "Event": {
            "Time": 0.0,
            "EventType": "AudioCustom",
            "EventWaveformPath": f"{style}-{moment}.wav",
            "EventParameters": [{"ParameterID": "AudioVolume", "ParameterValue": 1.0}],
        }
    }]
    for time, intensity, sharpness in spec["transients"]:
        first, rest = layers(intensity)
        pattern.append(haptic("HapticTransient", time, None, first, sharpness))
        if rest:
            pattern.append(haptic("HapticContinuous", time, TAP_BODY_SECONDS, rest, sharpness))
    for time, duration, intensity, sharpness, curve in spec["continuous"]:
        for layer in layers(intensity):
            if layer:
                pattern.append(haptic("HapticContinuous", time, duration, layer, sharpness))
        if curve:
            pattern.append({"ParameterCurve": {
                "ParameterID": "HapticIntensityControl",
                "Time": time,
                "ParameterCurveControlPoints": [{"Time": t, "ParameterValue": v} for t, v in curve],
            }})
    return {"Version": 1.0, "Metadata": {"Project": "Habiti", "Created": "scripts/make_sounds.py"}, "Pattern": pattern}


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--preview", help="also write one preview file per style into this folder")
    args = parser.parse_args()

    os.makedirs(OUT, exist_ok=True)
    order = ["partial", "normal", "early", "perfectDay", "milestone"]
    for style in STYLES:
        previews = []
        for moment in order:
            sound = render(style, moment)
            assert len(sound) / RATE < 1.2, f"{style}-{moment} is too long"
            write_wav(os.path.join(OUT, f"{style}-{moment}.wav"), sound)
            with open(os.path.join(OUT, f"{style}-{moment}.ahap"), "w") as f:
                json.dump(ahap(style, moment), f, indent=2)
                f.write("\n")
            previews.append(sound)
            print(f"{style}-{moment}: {len(sound) / RATE:.2f} s")
        if args.preview:
            os.makedirs(args.preview, exist_ok=True)
            gap = np.zeros(int(0.7 * RATE))
            joined = np.concatenate([part for sound in previews for part in (sound, gap)])
            write_wav(os.path.join(args.preview, f"Habiti sounds - {style}.wav"), joined)


if __name__ == "__main__":
    main()
