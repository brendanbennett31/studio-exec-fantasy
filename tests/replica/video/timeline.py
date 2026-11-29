"""Time-lapse plan for a recording: the first pick plays start to finish at real speed (so viewers
learn the flow), later picks keep only their highlights at 1x, and everything between is sped up
so the whole video fits a target length. Highlights come from the page's own sound log (the same
events the viewer hears). Speed changes ease in and out instead of cutting.
usage: timeline.py <frames_dir> [target_seconds=120]  -> writes <frames_dir>/segments.json
segments: [[start_epoch_s, end_epoch_s, speed], ...] covering the whole recording."""
import json, os, sys

FR = sys.argv[1]
TARGET = float(sys.argv[2]) if len(sys.argv) > 2 else 120.0
frames = json.load(open(os.path.join(FR, 'frames.json')))
log = json.load(open(os.path.join(FR, 'sfx.json'))).get('log', [])
t0, t1 = frames[0][1], frames[-1][1] + 1.5
ev = sorted((ms / 1000.0, k) for k, ms in log if t0 <= ms / 1000.0 <= t1)

WIN = {                     # seconds before / after each sound that play at real speed
    'count': (1.2, 0.4), 'go': (0.2, 2.0), 'lot': (0.2, 1.9),
    'sold': (2.2, 0.9), 'win': (2.2, 0.9), 'land': (0.1, 1.1), 'pause': (0.6, 1.3),
    'resume': (0.3, 1.0), 'turn': (0.1, 0.8), 'kickoff': (4.5, 7.5),
}
keys = [[t0, min(t1, t0 + 3.0)]]              # open on the lobby for a moment
for t, k in ev:
    if k in WIN:
        a, b = WIN[k]; keys.append([max(t0, t - a), min(t1, t + b)])
# the first pick, whole: from the 3-2-1 through the first film landing on the board
first_go = next((t for t, k in ev if k in ('count', 'go')), None)
first_land = next((t for t, k in ev if k == 'land'), None)
if first_go and first_land and first_land > first_go:
    keys.append([max(t0, first_go - 1.2), min(t1, first_land + 1.5)])
keys.sort()
merged = []
for a, b in keys:
    if merged and a <= merged[-1][1] + 0.8: merged[-1][1] = max(merged[-1][1], b)
    else: merged.append([a, b])

RAMP = 0.7   # recording seconds spent easing between 1x and the fast speed, each side
def plan(fast):
    segs, cur = [], t0
    for a, b in merged:
        gap = a - cur
        if gap > 0:
            if fast > 1.6 and gap > 4 * RAMP:
                mids = [(RAMP / 2, 1.6), (RAMP / 2, 3.0)]          # ease out of real speed
                x = cur
                for d, sp in mids: segs.append([x, x + d, min(sp, fast)]); x += d
                end_fast = a - RAMP
                segs.append([x, end_fast, fast]); x = end_fast
                for d, sp in reversed(mids): segs.append([x, x + d, min(sp, fast)]); x += d
            else:
                segs.append([cur, a, fast])
        segs.append([a, b, 1.0]); cur = b
    if cur < t1: segs.append([cur, t1, fast])
    return segs
def length(segs): return sum((b - a) / s for a, b, s in segs)

lo, hi = 1.5, 30.0                            # pick the fast speed that hits the target length
for _ in range(40):
    mid = (lo + hi) / 2
    if length(plan(mid)) > TARGET: lo = mid
    else: hi = mid
fast = hi
segs = plan(fast)
json.dump(segs, open(os.path.join(FR, 'segments.json'), 'w'))
key_len = sum(b - a for a, b in merged)
print('recording %.0fs -> video %.0fs (real-speed %.0fs incl. the whole first pick; the rest up to %.1fx, eased)'
      % (t1 - t0, length(segs), key_len, fast))
