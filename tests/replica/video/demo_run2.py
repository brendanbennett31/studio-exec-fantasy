"""Demo v3: the Draft Room on a desktop screen, recorded as Ava. Bots act through the API; Ava (the
admin) acts by tapping the real buttons in the recorded page (via the recorder's command file).
usage: demo_run2.py <cmd_file>"""
import json, os, random, sys, time
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), '..'))
from sef import *

HERE = os.path.dirname(os.path.abspath(__file__))
CMD = sys.argv[1]
LID = json.load(open(os.path.join(HERE, 'demo_state.json')))['league']
NAMES = ['Ava', 'Ben', 'Cleo', 'Dev', 'Elle', 'Finn']
P = {n: signup('%s.demo@sim.test' % n.lower(), 'password123', n) for n in NAMES}
ava = P['Ava']; AVA = ava.user['id']
by_id = {p.user['id']: p for p in P.values()}
rnd = random.Random(42)
def log(*a): print(time.strftime('%H:%M:%S'), *a, flush=True)
def ui(js): open(CMD, 'a').write(js.replace('\n', ' ') + '\n')
def sess(): return ava.get('draft_sessions?league_id=eq.%s&select=*' % LID)[0]
def active():
    r = ava.get('draft_items?league_id=eq.%s&status=eq.active&select=*' % LID); return r[0] if r else None
def secs_left(item_id): return float(sql("select extract(epoch from (ends_at - sim.now())) from draft_items where id = :'i';", i=item_id))
def budget(uid): return float(sql("select public.draft_remaining_budget(:'l', :'u');", l=LID, u=uid))
def beat(names):
    for n in names: P[n].rpc('draft_heartbeat', p_league_id=LID)

pool = json.loads(sql("select coalesce(json_agg(f order by bo desc nulls last), '[]') from (select imdb_id, title, bo from universe_films "
                      "where imdb_id is not null and release_date > sim.now()::date and release_date <= '2027-03-14' "
                      "and (festival_protected_until is null or festival_protected_until <= sim.now()::date)) f;"))
AVA_PICK = 'Odyssey'   # Ava types this on her turn

# ── lobby: the room fills up ──
ui("__ui.scrollTo(0)")
time.sleep(3)
for n in ['Cleo', 'Ben', 'Elle', 'Finn', 'Dev']:
    beat([n]); time.sleep(1.1)
time.sleep(2.5)
ui("__ui.top('.dr-room')"); time.sleep(1.2)
ui("__ui.btn('Start the draft')")
log('start tapped')
for _ in range(40):
    if sess()['status'] == 'active': break
    time.sleep(0.25)
time.sleep(4.2)   # 3-2-1 GO

taken = set(); lot = 0; LOTS = int(os.environ.get('LOTS', 5)); did_pause = did_undo = False
hb_t = 0
while lot < LOTS:
    if time.time() - hb_t > 10: beat(['Ben', 'Cleo', 'Dev', 'Elle', 'Finn']); hb_t = time.time()
    s = sess()
    if s['status'] != 'active': time.sleep(0.5); continue
    cur = s['turn_order'][s['current_turn_idx']]
    it = active()
    if not it:
        ui("__ui.top('.dr-room')")
        if cur == AVA:
            time.sleep(2.2)
            ui("__ui.type('Search films', %s)" % json.dumps(AVA_PICK)); time.sleep(2.2)
            ui("__ui.sel('.dr-film')"); time.sleep(1.6)
            ui("__ui.sel('.dr-step + span + .dr-step')"); time.sleep(0.7); ui("__ui.sel('.dr-step + span + .dr-step')"); time.sleep(1.4)
            ui("__ui.btn('Nominate')")
            for _ in range(40):
                if active(): break
                time.sleep(0.25)
            AVA_PICK = 'Mandalorian'
        else:
            time.sleep(rnd.uniform(3.5, 5.5))
            f = next(f for f in pool if f['imdb_id'] not in taken and 'Odyssey' not in f['title'] and 'Mandalorian' not in f['title'])
            try: by_id[cur].rpc('nominate_film', p_league_id=LID, p_imdb_id=f['imdb_id'], p_opening_bid=rnd.choice([10, 10, 15, 20]))
            except ApiError as e: log('nominate refused', e.msg); taken.add(f['imdb_id']); continue
        it = active()
        if not it: continue
        taken.add(it['imdb_id']); lot += 1
        log('lot', lot, by_id[cur].name, it['imdb_id'], 'opens', it['current_high_bid'])
        hot = lot in (3, 5)   # pick 1 stays short: it plays at real speed in the video
        ceil = {u: rnd.uniform(20, 115 if hot else 55) for u in by_id}
        ceil[AVA] = {1: 95, 2: 85, 3: 40, 4: 0, 5: 120, 6: 30, 7: 0}.get(lot, 0)
        sniped = False; paused_here = False
        while True:
            s = sess(); it = active()
            if not it: break
            if s['status'] == 'paused': time.sleep(0.4); continue
            high, holder = float(it['current_high_bid']), it['current_high_bidder']
            left = secs_left(it['id'])
            # lot 4: the commissioner pauses mid-lot, then resumes
            if lot == 4 and not did_pause and left < 12:
                did_pause = True
                ui("__ui.top('.dr-room')"); time.sleep(0.3)
                ui("__ui.openAdmin()"); time.sleep(1.6)
                ui("__ui.btn('Pause draft')"); time.sleep(5)
                ui("__ui.btn('Resume draft')"); time.sleep(1.2)
                ui("__ui.top('.dr-room')")
                continue
            nxt_small = high + rnd.choice([5, 10, 10, 15])
            keen = [u for u in by_id if u != holder and ceil[u] >= nxt_small and budget(u) >= nxt_small + 10]
            if not keen:
                if left < -2.5:
                    try: P['Ben'].rpc('resolve_draft_item', p_league_id=LID, p_draft_item_id=it['id'])
                    except ApiError: pass
                time.sleep(0.4); continue
            if hot and not sniped and left > 7:
                time.sleep(max(0.3, left - 3.3)); sniped = True
            else:
                time.sleep(rnd.uniform(1.1, 2.4))
            u = rnd.choice(keen)
            it = active()
            if not it or sess()['status'] != 'active': continue
            if u == AVA:
                ui("__ui.sel('.dr-quick:not(:disabled)')")   # Ava taps the first quick-bid button
                time.sleep(0.8)
            else:
                amt = float(it['current_high_bid']) + rnd.choice([5, 10, 10, 15])
                try: by_id[u].rpc('place_draft_bid', p_league_id=LID, p_draft_item_id=it['id'], p_amount=amt)
                except ApiError as e: pass
        time.sleep(4.2)   # let the SOLD stamp play
        # after lot 5: show the board, then the commissioner undoes that sale
        if lot == 5 and not did_undo:
            time.sleep(1.5)
            ui("__ui.openAdmin()"); time.sleep(1.6)
            ui("__ui.btn('Undo last sale')")
            for _ in range(60):   # don't move on until the undo has landed
                if sql("select count(*) from draft_items where league_id = :'l' and status = 'undone';", l=LID) != '0': break
                time.sleep(0.25)
            time.sleep(2.5)
            did_undo = True; lot -= 1
            ui("__ui.top('.dr-room')"); time.sleep(0.5)
    else:
        time.sleep(0.5)

# wrap up: end the draft from the commissioner panel, watch the recap, then start the season
time.sleep(1)
ui("__ui.top('.dr-room')"); time.sleep(0.8)
ui("__ui.openAdmin()"); time.sleep(1.6)
ui("__ui.btn('End draft')")
for _ in range(40):
    if sess()['status'] == 'completed': break
    time.sleep(0.25)
time.sleep(1.2)
ui("__ui.scrollTo(0)"); time.sleep(5.5)          # recap fades up, confetti
ui("__ui.btn('Start the season')"); time.sleep(7) # slates fill in -> leaderboard -> Standings
ui("window.scrollBy({top:380,behavior:'smooth'})"); time.sleep(3)
log('done')
