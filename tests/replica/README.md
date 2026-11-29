# Local replica

A full local copy of the backend (Postgres + a Supabase-shaped REST/auth gateway) so you can
test anything without touching the live database. The gateway also serves this repo's pages, so
`http://localhost:54321/league.html?id=...` is the real app talking to your local data.

## One-time setup (macOS)

```bash
brew install postgresql@16 postgrest
```

Export the live schema (structure only, no data): open the Supabase SQL editor, run
`tests/export_schema.sql`, download the result as CSV and save it as `~/Downloads/sef_schema.csv`.

## Every day

```bash
tests/replica/start.sh            # start (first run builds the database)
tests/replica/start.sh --rebuild  # wipe and rebuild (after new migrations land in the live schema)
tests/replica/start.sh --stop
```

Everything it creates lives in the git-ignored `tests/replica/.run/` (database, logs) and
`tests/replica/seed/` (films, box office, Gold Derby odds and seasons pulled read-only from the
public API by `fetch_seed.py`).

## Testing a new migration

Migrations written after your schema export aren't in the replica yet. Apply one with:

```bash
SEF_PSQL=$(brew --prefix postgresql@16)/bin/psql python3 tests/replica/apply.py migrations/NNN_name.sql
```

`apply.py` rewrites `now()`/`current_date` to the simulator clock (`sim.now()`), same as the
rebuild does.

## Making test leagues and players

- `python3 tests/replica/sim_draft.py 6 main` signs up 6 players (`ava.main@sim.test` ...,
  password `password123`), creates a league and runs a full live draft. Log in on
  `http://localhost:54321` with any of them.
- `sim_season.py`, `sim_oscars.py` play a season forward and enter Oscar results;
  `sim_attacks.py` / `sim_attacks2.py` try to break the rules (permissions, junk input, races).
- The simulator clock: `from sef import set_clock; set_clock('2026-03-01T20:00:00Z')`
  (moves the database's idea of "now"; pages pick it up from `/__sim/clock`).

Helpers: `sef.py` (`sql()`, `signup()`, an API client), `gateway.py` (the local API + page server),
`load.py` / `seed.py` / `rebuild.sh` (building the database).

## Demo videos

`video/` records the Draft Room in a hidden headless Chrome (never your own browser), logs every
sound the page plays, and edits a time-lapse with the soundtrack rebuilt offline. See the
docstrings in `video/recorder.py`, `video/demo_run2.py`, `video/timeline.py`.
