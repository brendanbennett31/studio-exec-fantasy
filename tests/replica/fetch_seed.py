"""Pull the read-only seed data the local replica needs from the live site's public API
(the same publishable key every page already ships). Writes tests/replica/seed/*.json.
usage: python3 tests/replica/fetch_seed.py"""
import json, os, urllib.request

HERE = os.path.dirname(os.path.abspath(__file__))
URL = 'https://fymkwkbatklfynnhxrsf.supabase.co/rest/v1/'
KEY = 'sb_publishable_HOd_kJ4JcmD2srkGPyjEPA_2LIzKFxG'   # public by design (it's in every page)

def get_all(path):
    rows, off = [], 0
    while True:
        req = urllib.request.Request(URL + path + ('&' if '?' in path else '?') + 'limit=1000&offset=%d' % off, headers={'apikey': KEY})
        batch = json.load(urllib.request.urlopen(req))
        rows += batch
        if len(batch) < 1000: return rows
        off += 1000

os.makedirs(os.path.join(HERE, 'seed'), exist_ok=True)
for table, q in [('universe_films', 'select=*&order=id.asc'), ('gold_derby_odds', 'select=*&order=id.asc'),
                 ('daily_bo', 'select=*&order=id.asc'), ('seasons', 'select=*&order=season.asc')]:
    rows = get_all('%s?%s' % (table, q))
    json.dump(rows, open(os.path.join(HERE, 'seed', table + '.json'), 'w'))
    print('%-16s %5d rows' % (table, len(rows)))
