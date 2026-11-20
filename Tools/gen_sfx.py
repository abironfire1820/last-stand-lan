#!/usr/bin/env python3
"""Generates the original synthesized SFX bank for Last Stand LAN (M10).

Every sample is produced from noise/sine maths here, so the game ships no
third-party audio. Run from the project root:

    python3 Tools/gen_sfx.py

Output: Audio/sfx/*.wav, 22050 Hz mono 16-bit PCM (small, phone friendly).
"""

import math
import os
import random
import struct
import wave

SR = 22050
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT_DIR = os.path.join(ROOT, "Audio", "sfx")


def secs(s):
    return int(round(s * SR))


def envelope(i, n, attack=0.002, decay=7.0, curve=1.0):
    t = i / SR
    a = 1.0 if attack <= 0 else min(1.0, t / attack)
    return a * math.pow(max(0.0, 1.0 - i / n), curve) * math.exp(-decay * t)


def lowpass(samples, cutoff):
    rc = 1.0 / (2.0 * math.pi * cutoff)
    dt = 1.0 / SR
    alpha = dt / (rc + dt)
    out = []
    y = 0.0
    for x in samples:
        y += alpha * (x - y)
        out.append(y)
    return out


def highpass(samples, cutoff):
    rc = 1.0 / (2.0 * math.pi * cutoff)
    dt = 1.0 / SR
    alpha = rc / (rc + dt)
    out = []
    prev_x = 0.0
    prev_y = 0.0
    for x in samples:
        y = alpha * (prev_y + x - prev_x)
        out.append(y)
        prev_x = x
        prev_y = y
    return out


def noise(n, rng):
    return [rng.uniform(-1.0, 1.0) for _ in range(n)]


def sweep(f0, f1, n, shape="sine"):
    out = []
    phase = 0.0
    for i in range(n):
        t = i / max(n - 1, 1)
        f = f0 + (f1 - f0) * t
        phase += 2.0 * math.pi * f / SR
        if shape == "sine":
            out.append(math.sin(phase))
        elif shape == "square":
            out.append(1.0 if math.sin(phase) >= 0.0 else -1.0)
        else:
            out.append(2.0 * (phase / (2.0 * math.pi) % 1.0) - 1.0)
    return out


def mix(*tracks):
    length = max(len(t) for t in tracks)
    out = [0.0] * length
    for track in tracks:
        for i, value in enumerate(track):
            out[i] += value
    return out


def scale(samples, gain):
    return [s * gain for s in samples]


def write(name, samples, peak=0.85):
    n = len(samples)
    fade = max(1, secs(0.008))
    biggest = max(1e-6, max(abs(s) for s in samples))
    norm = peak / biggest
    pcm = bytearray()
    for i, value in enumerate(samples):
        gain = norm
        if i < fade:
            gain *= i / fade
        if i > n - fade:
            gain *= max(0.0, (n - i) / fade)
        pcm += struct.pack("<h", int(max(-1.0, min(1.0, value * gain)) * 32767))
    path = os.path.join(OUT_DIR, name + ".wav")
    with wave.open(path, "wb") as handle:
        handle.setnchannels(1)
        handle.setsampwidth(2)
        handle.setframerate(SR)
        handle.writeframes(bytes(pcm))
    return path


def main():
    os.makedirs(OUT_DIR, exist_ok=True)
    rng = random.Random(1337)

    def gunshot(duration, body_hz, brightness, punch):
        n = secs(duration)
        raw = noise(n, rng)
        bright = highpass(raw, brightness)
        dark = lowpass(raw, brightness * 0.25)
        body = sweep(body_hz, body_hz * 0.55, n, "sine")
        track = []
        for i in range(n):
            env = envelope(i, n, 0.001, 8.0, 1.6)
            track.append((bright[i] * 0.6 + dark[i] * 0.7 + body[i] * punch) * env)
        return track

    write("shot_rifle", gunshot(0.20, 150.0, 2400.0, 0.9))
    write("shot_smg", gunshot(0.13, 190.0, 3200.0, 0.6))
    write("shot_shotgun", gunshot(0.34, 90.0, 1400.0, 1.2))
    write("shot_dmr", gunshot(0.30, 120.0, 3800.0, 1.0))
    write("shot_pistol", gunshot(0.15, 210.0, 2800.0, 0.7))

    # Reload: magazine out, metallic slide, magazine in.
    n = secs(0.55)
    click = [0.0] * n
    for start, gain, freq in ((0.02, 0.7, 900.0), (0.20, 0.5, 1500.0), (0.38, 0.8, 700.0)):
        idx = secs(start)
        length = secs(0.05)
        for i in range(length):
            if idx + i < n:
                click[idx + i] += math.sin(2 * math.pi * freq * i / SR) * math.exp(-60.0 * i / SR) * gain
    write("reload", mix(click, scale(lowpass(noise(n, rng), 1200.0), 0.12)))

    n = secs(0.08)
    write("empty", scale(mix(sweep(1400.0, 900.0, n), noise(n, rng)), 0.5))

    n = secs(0.06)
    write("hit", sweep(1250.0, 900.0, n, "square"), peak=0.5)

    n = secs(0.24)
    tone_a = sweep(1500.0, 1500.0, secs(0.08))
    tone_b = sweep(1950.0, 1950.0, secs(0.12))
    ding = [0.0] * n
    for i, value in enumerate(tone_a):
        ding[i] += value * math.exp(-24.0 * i / SR)
    off = secs(0.07)
    for i, value in enumerate(tone_b):
        if off + i < n:
            ding[off + i] += value * math.exp(-16.0 * i / SR)
    write("headshot", ding, peak=0.55)

    n = secs(0.95)
    rumble = lowpass(noise(n, rng), 260.0)
    crack = highpass(noise(n, rng), 1800.0)
    boom = sweep(85.0, 38.0, n, "sine")
    track = []
    for i in range(n):
        env = envelope(i, n, 0.002, 3.2, 1.2)
        track.append((rumble[i] * 2.2 + crack[i] * 0.35 * math.exp(-30.0 * i / SR) + boom[i] * 1.1) * env)
    write("explosion", track, peak=0.92)

    n = secs(0.60)
    write("death", mix(scale(sweep(420.0, 90.0, n, "sine"),
                            1.0), scale(lowpass(noise(n, rng), 700.0), 0.35)))

    n = secs(0.10)
    write("footstep", scale(lowpass(noise(n, rng), 500.0), 0.8), peak=0.35)

    n = secs(0.05)
    write("ui_click", sweep(900.0, 1100.0, n), peak=0.45)
    n = secs(0.07)
    write("ui_back", sweep(650.0, 420.0, n), peak=0.4)

    n = secs(0.38)
    rise = sweep(300.0, 720.0, n, "sine")
    shimmer = sweep(900.0, 1400.0, n, "sine")
    track = []
    for i in range(n):
        env = envelope(i, n, 0.02, 1.8, 1.0)
        track.append((rise[i] * 0.7 + shimmer[i] * 0.2) * env)
    write("spawn", track, peak=0.5)

    n = secs(0.07)
    write("grenade_bounce", sweep(1700.0, 1100.0, n, "square"), peak=0.4)

    total = 0
    for entry in sorted(os.listdir(OUT_DIR)):
        if entry.endswith(".wav"):
            total += os.path.getsize(os.path.join(OUT_DIR, entry))
    print("wrote %d files, %.1f KB" % (
        len([f for f in os.listdir(OUT_DIR) if f.endswith('.wav')]), total / 1024.0))


if __name__ == "__main__":
    main()
