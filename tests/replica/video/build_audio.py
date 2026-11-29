"""Rebuild a recording's soundtrack offline.

Headless Chrome's screencast has no audio, so the recorder logs every draftSound() call
(kind + wall-clock time) and grabs the page's own DRAFT_SFX recipes. This renders the same
tones/noise bursts (same envelope as the page: 12 ms attack, exponential decay) into a WAV
lined up with the video's first frame.
usage: build_audio.py <frames_dir> <out.wav> [speed]"""
import json, math, os, random, struct, sys, wave
from array import array

FR, OUT = sys.argv[1], sys.argv[2]
SPEED = float(sys.argv[3]) if len(sys.argv) > 3 else 1.0
SR = 44100
frames = json.load(open(os.path.join(FR, 'frames.json')))
data = json.load(open(os.path.join(FR, 'sfx.json')))
t0 = frames[0][1]                       # first frame, epoch seconds
SEGF = os.path.join(FR, 'segments.json')  # optional time-lapse plan (timeline.py)
SEGS = json.load(open(SEGF)) if os.path.exists(SEGF) else [[t0, frames[-1][1] + 1.5, SPEED]]
def out_time(t):
    acc = 0.0
    for a, b, sp in SEGS:
        if t < b: return acc + max(0.0, t - a) / sp
        acc += (b - a) / sp
    return None
total = sum((b - a) / sp for a, b, sp in SEGS)
buf = array('f', bytes(4 * int(total * SR + SR)))
rnd = random.Random(7)

def env(i, n, vol):
    """exponential 0.0001 -> vol over 12 ms, then exponential decay to 0.0001 at n"""
    a = int(0.012 * SR)
    if i < a: return 0.0001 * (vol / 0.0001) ** (i / a)
    return vol * (0.0001 / vol) ** ((i - a) / max(1, n - a))

def wave_at(kind, ph):
    x = ph % 1.0
    if kind == 'square': return 1.0 if x < 0.5 else -1.0
    if kind == 'triangle': return 4 * abs(x - 0.5) - 1
    if kind == 'sawtooth': return 2 * x - 1
    return math.sin(2 * math.pi * x)

def add_tone(at, f, start, dur, typ='sine', vol=0.16, f2=None):
    s0 = int((at + start) * SR); n = int(dur * SR); ph = 0.0
    for i in range(n):
        k = s0 + i
        if k < 0 or k >= len(buf): continue
        fr = f * (f2 / f) ** (i / n) if f2 else f
        ph += fr / SR
        buf[k] += wave_at(typ, ph) * env(i, n, vol)

def add_noise(at, start, dur, vol):
    s0 = int((at + start) * SR); n = max(1, int(dur * SR))
    for i in range(n):
        k = s0 + i
        if 0 <= k < len(buf): buf[k] += (rnd.random() * 2 - 1) * (1 - i / n) ** 3 * vol

sfx = data.get('sfx', {})
count = 0
for kind, ms in data.get('log', []):
    r = sfx.get(kind)
    if not r: continue
    at = out_time(ms / 1000.0)
    if at is None or ms / 1000.0 < t0: continue
    # in sped-up stretches, keep only the sounds that matter (no machine-gun ticks)
    sp = next((x[2] for x in SEGS if x[0] <= ms / 1000.0 < x[1]), 1.0)
    if sp > 1.5 and kind in ('tick', 'clock', 'extend'): continue
    for t in r.get('tones', []):
        f, start, dur = t[0], t[1], t[2]
        add_tone(at, f, start, dur, t[3] if len(t) > 3 else 'sine', t[4] if len(t) > 4 else 0.16, t[5] if len(t) > 5 else None)
    for nz in r.get('noise', []):
        add_noise(at, *nz)
    count += 1

with wave.open(OUT, 'wb') as w:
    w.setnchannels(1); w.setsampwidth(2); w.setframerate(SR)
    out = bytearray()
    for v in buf:
        v = math.tanh(v * 1.4) * 0.92          # gentle limiter so stacked sounds never clip
        out += struct.pack('<h', int(v * 32767))
    w.writeframes(bytes(out))
print('sounds', count, 'seconds', round(total, 1), '->', OUT)
