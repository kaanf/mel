# Mel's notification sound (Mel/Sounds/Mel.caf): a two-note bell, A5 then C#6. Regenerate with
# python3 scripts/chime.py Mel.wav && afconvert -f caff -d LEI16 Mel.wav Mel/Sounds/Mel.caf
# Two-note bell chime: each note a few inharmonic partials with exponential decay, soft attack.
import math, struct, sys, wave
RATE = 44100
def note(freq, start, length, gain):
    partials = [(1.0, 1.0, 3.2), (2.0, 0.32, 5.0), (2.76, 0.16, 7.5), (5.4, 0.05, 11.0)]
    out = {}
    for i in range(int(length * RATE)):
        t = i / RATE
        attack = min(1.0, t / 0.006)
        s = sum(a * math.exp(-d * t) * math.sin(2 * math.pi * freq * r * t) for r, a, d in partials)
        out[int(start * RATE) + i] = gain * attack * s
    return out
def render(notes, total, path):
    buf = [0.0] * int(total * RATE)
    for n in notes:
        for i, v in note(*n).items():
            if i < len(buf): buf[i] += v
    peak = max(abs(x) for x in buf)
    fade = int(0.08 * RATE)
    with wave.open(path, "w") as w:
        w.setnchannels(1); w.setsampwidth(2); w.setframerate(RATE)
        frames = bytearray()
        for i, x in enumerate(buf):
            f = 1.0 if i < len(buf) - fade else (len(buf) - i) / fade
            frames += struct.pack("<h", int(x / peak * 0.7 * f * 32767))
        w.writeframes(bytes(frames))
render([(880.0, 0.0, 1.3, 1.0), (1108.7, 0.13, 1.2, 0.85)], 1.35, sys.argv[1])
