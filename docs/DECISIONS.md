# Why it's built this way

Short records of decisions that aren't obvious from the code, so nobody "fixes" them by accident.
Add to this when you make a call future-you (or the other maintainer) would otherwise question.

### Static pages + Supabase, no app server
The site is plain HTML on Vercel talking to Supabase's REST API. All rules live in Postgres
(RLS policies and SECURITY DEFINER functions), so there's no server of our own to run or secure.
Anything a client could cheat on (bids, turns, budgets, deadlines) is enforced in the database.

### `league.html` is one React file, precompiled at deploy
It started as an in-browser-Babel single file. Rather than rewrite it, the Vercel build compiles
the JSX once (`build/compile-league.js`) and serves an immutable, cache-forever bundle. Splitting
it into modules is a reasonable future step; the build step makes it possible.

### Films are identified by `imdb_id`
Titles drift (retitles, accents, all-caps from TMDb). Every join (`league_picks`, acquisitions,
draft items, scrapers) uses `imdb_id`. The Universe scraper also matches by IMDb ID before
inserting, after title-only matching kept failing on retitled films.

### Box office lives once, on `universe_films`
Every league drafting the same film shares one scraped number instead of N copies.
`league_picks` is the per-league join table.

### Budgets are derived, never stored
Remaining draft and acquisition budgets are computed from picks/bids/refunds under a row lock
(`draft_remaining_budget`, `acq_remaining_budget`). No wallet column can drift out of sync.

### Live draft: Realtime for speed, server for truth
The Draft Room uses Supabase Realtime so bids appear instantly, with polling as a fallback for
dropped sockets. Whichever connected client sees the clock hit zero calls `resolve_draft_item`;
it's idempotent behind a row lock, so several clients racing is harmless. Every bid adds 5
seconds (capped at a full clock) so last-second bids can be answered. Clients sync their clocks
to the server via `draft_heartbeat`.

### Scheduled work runs in Google Apps Script
Scrapers and timed jobs (box office, film discovery, acquisition weeks, notifications) run as
Apps Script triggers that call Postgres functions. The database re-checks deadlines itself, so
trigger timing drift can't cause wrong results. No Supabase Edge Functions or cron are used.

### Acquisitions are sealed, the live draft is open
Acquisition bids are hidden until the week resolves (waiver-wire style). Live draft bids are
visible to everyone instantly (auction style).

### Experimental features ship behind per-league switches
Acquisitions, Weekend Picks and the live draft are opt-in per league, tested in alpha leagues,
and never switched on for the live 2026 league without the owner's say-so.

### Unspent budget counts toward a team's total
Standings' grand total includes remaining budget (the "remainder"). That's why a team with no
films can rank high on day one.

### Sounds are synthesized, not audio files
All sounds are short Web Audio recipes in `DRAFT_SFX` (no downloads, tiny, easy to tune). The
same recipes are reused offline to rebuild demo-video soundtracks.

### "Admin", not "commissioner"
Product wording choice by the owner. Applies to all user-facing text.
