#!/bin/sh
# Start (and on first run, build) the local SEF replica: Postgres :54329, PostgREST :54330,
# gateway :54321 (serves this repo's pages + a Supabase-shaped auth/REST API).
#   tests/replica/start.sh            start whatever isn't running
#   tests/replica/start.sh --rebuild  wipe the database and rebuild it from the schema export + seed
#   tests/replica/start.sh --stop     stop all three
# Needs: brew install postgresql@16 postgrest   and   ~/Downloads/sef_schema.csv
# (run tests/export_schema.sql in the Supabase SQL editor, download as CSV).
set -e
cd "$(dirname "$0")"
PGBIN="${PGBIN:-$(brew --prefix postgresql@16 2>/dev/null)/bin}"
export SEF_PSQL="$PGBIN/psql"
export LC_ALL="${LC_ALL:-en_US.UTF-8}"   # Postgres refuses to start without a valid locale on macOS
RUN="$PWD/.run"; mkdir -p "$RUN"

if [ "$1" = "--stop" ]; then
  pkill -f "postgrest postgrest.conf" 2>/dev/null || true
  pkill -f "python3 gateway.py" 2>/dev/null || true
  "$PGBIN/pg_ctl" -D "$RUN/pgdata" stop 2>/dev/null || true
  echo "stopped"; exit 0
fi

if [ ! -d "$RUN/pgdata" ]; then
  echo "creating database cluster in $RUN/pgdata"
  "$PGBIN/initdb" -D "$RUN/pgdata" -U postgres --auth=trust -E UTF8 >/dev/null
fi
if ! "$PGBIN/pg_ctl" -D "$RUN/pgdata" status >/dev/null 2>&1; then
  "$PGBIN/pg_ctl" -D "$RUN/pgdata" -o "-p 54329 -k $RUN -c listen_addresses=127.0.0.1" -l "$RUN/pg.log" start >/dev/null
  sleep 2
fi

FRESH=0
"$SEF_PSQL" -h 127.0.0.1 -p 54329 -U postgres -Atc "select 1 from pg_database where datname='sef'" | grep -q 1 || FRESH=1
if [ "$1" = "--rebuild" ] || [ $FRESH = 1 ]; then
  [ -f sef_schema.csv ] || cp ~/Downloads/sef_schema.csv . 2>/dev/null || { echo "need ~/Downloads/sef_schema.csv (see tests/replica/README.md)"; exit 1; }
  [ -f seed/universe_films.json ] && [ -f seed/seasons.json ] || python3 fetch_seed.py
  ./rebuild.sh
fi

pgrep -f "postgrest postgrest.conf" >/dev/null || (nohup postgrest postgrest.conf > "$RUN/postgrest.log" 2>&1 &)
pgrep -f "python3 gateway.py" >/dev/null || (nohup python3 gateway.py > "$RUN/gateway.log" 2>&1 &)
sleep 2
curl -s -o /dev/null -w "gateway: %{http_code}\n" http://localhost:54321/league.html
echo "replica up -> http://localhost:54321  (create test leagues with: python3 tests/replica/sim_draft.py 6 main)"
