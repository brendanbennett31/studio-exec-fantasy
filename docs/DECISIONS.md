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

### The Box Office Mojo parser never guesses
`extractDomesticBO` reads only the money figure after the "Domestic (NN%)" heading. If that
isn't on the page it returns nothing and the film is logged under "no domestic box office". It
used to fall back to "the first big dollar figure on the page", and when BOM redesigned its title
page in December 2026 that figure became the worldwide total: for about ten days roughly 40% of
films scored worldwide box office and the weekly snapshots jumped. A missing number is visible in
the log; a wrong one isn't. The daily table is read by column heading for the same reason.
`node tests/bom_parse_test.js` checks the parsers against both layouts; if BOM changes again,
save a real page and pass it to that script (see its header).

### Budgets are derived, never stored
Remaining draft and acquisition budgets are computed from picks/bids/refunds under a row lock
(`draft_remaining_budget`, `acq_remaining_budget`). No wallet column can drift out of sync.

### Live draft: Realtime for speed, server for truth
The Draft Room uses Supabase Realtime so bids appear instantly, with polling as a fallback for
dropped sockets. Whichever connected client sees the clock hit zero calls `resolve_draft_item`;
it's idempotent behind a row lock, so several clients racing is harmless. Every bid adds 5
seconds (capped at a full clock) so last-second bids can be answered. Clients sync their clocks
to the server via `draft_heartbeat`. Reloads are queued: events within ~120ms merge into one
load, one load runs at a time, and a bid only refetches the session, lots and bids; budgets and
picks reload when a lot sells or the turn moves on. supabase-js loads only when a Draft Room opens.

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

### The league page loads in one round
Everything that only needs the league id is requested at once; only the Oscar results and the
Acquisitions budgets wait for the league row. Trends loads its own weekly snapshots when opened.
Keep new data loads in that first `Promise.all` in `loadData` unless they truly depend on
something else.

### Every tab sits inside an error boundary
`TabErrorBoundary` wraps each tab (and the whole page), so one crashing chart shows a "this tab hit
a problem" card and reports itself through `error-report.js` instead of blanking the page.

### Phones get their own layout (<= 640px)
A bottom tab bar (Standings, Calendar, By Price, Trends, More; in the awards endgame Awards takes
Calendar's place and Calendar moves under More), a one-line header and two-line standings cards.
By Price stays a spreadsheet on phones, because players compare films row by row: four fixed number
columns (Paid, Dom BO, ROI, Legs) and a film column that takes the rest, with the title wrapping to
two lines and the owner and date in one small line under it. It fits 320px with no sideways scroll;
tap a heading to sort. (A card-per-film version was tried and rejected as too spread out.) Charts draw at their real pixel width on phones so labels stay
readable, and they scrub by tap and drag. Small inline font sizes get a floor on phones through
attribute selectors in the page's CSS (search "Phones: readable text"). Pinch-zoom is allowed.

### Films without an IMDb id aren't auto-added
The film scraper holds a title back until TMDb has its IMDb id, and skips obvious events and
re-releases. Everything joins by IMDb id, and every non-film that slipped in (an NFL game, an F1
race, a re-release) had none.

### The approval emails use a stored web app address

From Nov 29 to Dec 18 2026 every "Add this one" / "Skip" button in the film emails opened
Drive's "unable to open the file" page. A new web app deployment had been made (instead of a
new version of the existing one) and the old one archived, but `ScriptApp.getService().getUrl()`
kept returning the archived deployment's address, which answers 404. Nothing alerted because
the emails still sent. Now the address comes from the `WEBAPP_URL` Script Property
(`sefWebAppUrl()`, falling back to `getUrl()`), and `checkSetup` fetches it and fails unless it
answers 200.
