"""Real-time live-draft demo for a screen recording: 6 sim players, real clocks, human-ish pacing.
usage: demo_draft.py setup   -> creates league + starts draft, writes demo_state.json and Ava's session
       demo_draft.py run     -> plays LOTS lots in real time, then ends the draft"""
import json, os, random, sys, time
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), '..'))
from sef import *

HERE = os.path.dirname(os.path.abspath(__file__))
STATE = os.path.join(HERE, 'demo_state.json')
NAMES = ['Ava', 'Ben', 'Cleo', 'Dev', 'Elle', 'Finn']
STUDIOS = ['Nightjar Pictures', 'Lantern Films', 'Copper Reel', 'Paper Moon', 'Velvet Static', 'Harbor Light']
TIMER, SOFT, NOMTO = 20, 6, 25
LOTS = int(os.environ.get('LOTS', 7))
rnd = random.Random(2027)

def login_all():
    return [signup('%s.demo@sim.test' % n.lower(), 'password123', n) for n in NAMES]

if sys.argv[1] == 'setup':
    players = login_all(); admin = players[0]
    lg = admin.post('leagues?select=*', {
        'name': os.environ.get('DEMO_NAME', 'Live Draft Demo'), 'season': '2026', 'budget': 500, 'num_players': 6, 'min_bid': 10, 'max_bid': None,
        'oscar_nom_bonus': 25, 'oscar_win_bonus': 25, 'bp_bonus': 50, 'festival_picks': True, 'is_public': False,
        'share_token': os.urandom(9).hex(), 'draft_open_date': None, 'draft_close_date': None, 'season_end_date': None,
        'created_by': admin.user['id'], 'draft_status': 'open'})[0]
    LID = lg['id']
    admin.post('league_members', {'league_id': LID, 'user_id': admin.user['id'], 'role': 'admin', 'team_name': admin.name}, 'return=minimal')
    for p in players[1:]: assert p.rpc('join_league', p_invite_code=lg['invite_code'])['joined']
    for p, s in zip(players, STUDIOS): p.rpc('rename_my_team', p_league_id=LID, p_new_name=s)
    admin.rpc('choose_draft_mode', p_league_id=LID, p_mode='live')
    order = [p.user['id'] for p in players]
    # Ava (the recorded viewer) nominates second, so the video shows both "waiting" and "your turn"
    order = [order[2], order[0], order[4], order[1], order[5], order[3]]
    admin.rpc('configure_draft', p_league_id=LID, p_turn_order=order, p_timer_seconds=TIMER,
              p_soft_close_seconds=SOFT, p_nomination_timeout_seconds=NOMTO)
    json.dump({'league': LID}, open(STATE, 'w'))
    json.dump(players[0].session, open(os.path.join(HERE, 'demo_ava_session.json'), 'w'))
    print(LID)
    sys.exit()

# ── run ──
LID = json.load(open(STATE))['league']
players = login_all(); admin = players[0]
by_id = {p.user['id']: p for p in players}
pool = json.loads(sql("select coalesce(json_agg(f order by bo desc nulls last), '[]') from (select imdb_id, title, bo from universe_films "
                      "where imdb_id is not null and release_date > sim.now()::date and release_date <= '2027-03-14' "
                      "and (festival_protected_until is null or festival_protected_until <= sim.now()::date)) f;"))
pool = [f for f in pool][:40]
budget = {p.user['id']: 500 for p in players}
def log(*a): print(time.strftime('%H:%M:%S'), *a, flush=True)

log('running lots')
taken = set()
for lot in range(LOTS):
    s = admin.get('draft_sessions?league_id=eq.%s&select=*' % LID)[0]
    cur = by_id[s['turn_order'][s['current_turn_idx']]]
    time.sleep(rnd.uniform(3.5, 6))  # thinking about what to nominate
    film = next(f for f in pool if f['imdb_id'] not in taken); taken.add(film['imdb_id'])
    item = cur.rpc('nominate_film', p_league_id=LID, p_imdb_id=film['imdb_id'])
    log('lot', lot + 1, cur.name, 'nominates', film['title'])
    # each player's private ceiling for this film
    hot = lot in (0, 3, 5)
    ceil = {u: rnd.uniform(10, 140 if hot else 70) for u in by_id}
    ceil[cur.user['id']] += 15
    high, holder = None, None
    t_end = time.time() + TIMER
    sniped = False
    while True:
        item_row = admin.get('draft_items?id=eq.%s&select=status,ends_at,current_high_bid,current_high_bidder' % item)[0]
        if item_row['status'] != 'active': break
        # who still wants it at the next price?
        nxt = 10 if high is None else high + rnd.choice([5, 5, 10, 10, 15])
        keen = [u for u in by_id if u != holder and ceil[u] >= nxt and budget[u] - nxt >= 10 * 2]
        if not keen:
            time.sleep(0.5)
            # nobody else: wait out the clock; the viewer's own page resolves it at zero
            ends = sql("select extract(epoch from (ends_at - sim.now())) from draft_items where id = :'i';", i=item)
            if float(ends) < -2.5:
                try: cur.rpc('resolve_draft_item', p_league_id=LID, p_draft_item_id=item)
                except ApiError: pass
            continue
        # a late snipe on the hot lots shows the soft-close extension
        ends = float(sql("select extract(epoch from (ends_at - sim.now())) from draft_items where id = :'i';", i=item))
        if hot and not sniped and high is not None and ends > SOFT + 1:
            time.sleep(max(0.2, ends - 3.2))   # wait until ~3s left
            sniped = True
        else:
            time.sleep(rnd.uniform(1.2, 3.2) if high is not None else rnd.uniform(2, 4))
        u = rnd.choice(keen)
        try:
            by_id[u].rpc('place_draft_bid', p_league_id=LID, p_draft_item_id=item, p_amount=nxt)
            high, holder = nxt, u
            log('   ', by_id[u].name, 'bids', nxt)
        except ApiError as e:
            log('    bid refused', e.msg)
    if holder: budget[holder] -= high
    log('  sold' if holder else '  unsold', high, by_id[holder].name if holder else '')
    time.sleep(1)
time.sleep(4)
admin.rpc('admin_end_draft', p_league_id=LID)
log('draft ended')
time.sleep(5)
