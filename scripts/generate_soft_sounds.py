"""Generates ultra-soft, natural card-paper and wooden-table WAV assets for ورقة الشايب.

All 16 assets are 22050 Hz 16-bit mono PCM RIFF/WAVE files capped at <= 0.25 peak
full-scale amplitude, with gentle low-pass paper brush & warm muted wood thuds
so there are never harsh beeps, buzzers, or loud stingers.
"""

from __future__ import annotations

import math
import os
import random
import struct
import wave

SAMPLE_RATE = 22050
OUT_DIR = os.path.join(os.path.dirname(os.path.dirname(__file__)), "assets", "sounds")
RNG = random.Random(49)


def write_wav(filename: str, samples: list[float]) -> None:
    os.makedirs(OUT_DIR, exist_ok=True)
    # Soft limit every sample to <= 0.24 peak full scale
    peak = max((abs(s) for s in samples), default=0.0)
    scale = min(1.0, 0.24 / peak) if peak > 1e-6 else 1.0
    pcm = bytearray()
    for s in samples:
        clamped = max(-0.24, min(0.24, s * scale))
        pcm.extend(struct.pack("<h", int(clamped * 32767)))

    path = os.path.join(OUT_DIR, filename)
    with wave.open(path, "wb") as wf:
        wf.setnchannels(1)
        wf.setsampwidth(2)
        wf.setframerate(SAMPLE_RATE)
        wf.writeframes(bytes(pcm))


def lowpass_noise(duration_s: float, cutoff_hz: float, gain: float) -> list[float]:
    n = int(SAMPLE_RATE * duration_s)
    rc = 1.0 / (2.0 * math.pi * cutoff_hz)
    dt = 1.0 / SAMPLE_RATE
    alpha = dt / (rc + dt)
    prev = 0.0
    out: list[float] = []
    for i in range(n):
        white = RNG.uniform(-1.0, 1.0)
        prev = prev + alpha * (white - prev)
        # Soft fade in (6ms) & smooth tail envelope
        t = i / max(1, n - 1)
        attack = min(1.0, i / max(1.0, SAMPLE_RATE * 0.006))
        decay = math.sin(math.pi * t) ** 0.75
        out.append(prev * gain * attack * decay)
    return out


def paper_slide(duration_s: float, cutoff_hz: float = 1350.0, peak: float = 0.19) -> list[float]:
    raw = lowpass_noise(duration_s, cutoff_hz, 1.0)
    # Add a light damped paper-snap thump at start
    n = len(raw)
    out: list[float] = []
    for i in range(n):
        t = i / SAMPLE_RATE
        snap = 0.18 * math.sin(2.0 * math.pi * 145.0 * t) * math.exp(-t * 55.0)
        out.append(raw[i] + snap)
    mx = max((abs(x) for x in out), default=1.0) or 1.0
    return [(x / mx) * peak for x in out]


def wood_tap(
    duration_s: float = 0.075,
    base_hz: float = 195.0,
    peak: float = 0.18,
    second_tap_delay_s: float | None = None,
) -> list[float]:
    n = int(SAMPLE_RATE * duration_s)
    out = [0.0] * n
    taps = [(0.0, 1.0)]
    if second_tap_delay_s is not None:
        taps.append((second_tap_delay_s, 0.72))

    for offset_s, weight in taps:
        start_idx = int(offset_s * SAMPLE_RATE)
        for i in range(start_idx, n):
            t = (i - start_idx) / SAMPLE_RATE
            attack = min(1.0, t / 0.0025)
            body = (
                0.70 * math.sin(2.0 * math.pi * base_hz * t) * math.exp(-t * 42.0)
                + 0.30 * math.sin(2.0 * math.pi * (base_hz * 1.52) * t) * math.exp(-t * 70.0)
            )
            out[i] += body * attack * weight
    mx = max((abs(x) for x in out), default=1.0) or 1.0
    return [(x / mx) * peak for x in out]


def soft_chime(notes_hz: list[float], note_gap_s: float = 0.07, duration_s: float = 0.22, peak: float = 0.16) -> list[float]:
    n = int(SAMPLE_RATE * duration_s)
    out = [0.0] * n
    for idx, hz in enumerate(notes_hz):
        start_idx = int(idx * note_gap_s * SAMPLE_RATE)
        for i in range(start_idx, n):
            t = (i - start_idx) / SAMPLE_RATE
            attack = min(1.0, t / 0.008)
            tone = (
                0.82 * math.sin(2.0 * math.pi * hz * t)
                + 0.18 * math.sin(2.0 * math.pi * (hz * 2.0) * t) * math.exp(-t * 25.0)
            ) * math.exp(-t * 17.0)
            out[i] += tone * attack
    mx = max((abs(x) for x in out), default=1.0) or 1.0
    return [(x / mx) * peak for x in out]


def generate_all() -> None:
    # Tactile wooden & paper gameplay sounds
    write_wav("button_click.wav", wood_tap(0.055, base_hz=230.0, peak=0.14))
    write_wav("card_select.wav", paper_slide(0.055, cutoff_hz=1100.0, peak=0.12))
    write_wav("card_deal.wav", paper_slide(0.095, cutoff_hz=1450.0, peak=0.17))
    write_wav("card_flip.wav", paper_slide(0.090, cutoff_hz=1350.0, peak=0.17))
    write_wav("card_draw.wav", paper_slide(0.115, cutoff_hz=1280.0, peak=0.18))
    write_wav("card_shuffle.wav", paper_slide(0.210, cutoff_hz=1200.0, peak=0.18))

    # Double soft wood/card settle when discarding a matching pair
    write_wav("pair_matched.wav", wood_tap(0.145, base_hz=210.0, peak=0.19, second_tap_delay_s=0.055))

    # Gentle low-amplitude ambient cues (<= 220ms)
    write_wav("your_turn.wav", wood_tap(0.11, base_hz=250.0, peak=0.16))
    write_wav("room_joined.wav", soft_chime([330.0], duration_s=0.14, peak=0.13))
    write_wav("opponent_escaped.wav", paper_slide(0.11, cutoff_hz=1150.0, peak=0.13))
    write_wav("king_suspense.wav", wood_tap(0.14, base_hz=160.0, peak=0.14))
    write_wav("king_reveal.wav", soft_chime([246.94, 220.0], note_gap_s=0.075, duration_s=0.22, peak=0.16))
    write_wav("round_lost.wav", soft_chime([261.63, 220.0], note_gap_s=0.08, duration_s=0.22, peak=0.15))
    write_wav("challenge_reveal.wav", soft_chime([293.66, 329.63], note_gap_s=0.065, duration_s=0.19, peak=0.14))
    write_wav("match_victory.wav", soft_chime([329.63, 392.0], note_gap_s=0.07, duration_s=0.22, peak=0.16))
    write_wav("match_completed.wav", soft_chime([293.66, 392.0], note_gap_s=0.07, duration_s=0.21, peak=0.15))


if __name__ == "__main__":
    generate_all()
    print("Generated 16 soft acoustic WAV files in", OUT_DIR)
