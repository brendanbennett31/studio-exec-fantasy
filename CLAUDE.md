# Studio Exec Fantasy — project guide

Read this first, every session. It is shared by everyone working on the app (Brendan, Rafa) and
by each of their Claudes, so it's the one place the rules and the "why" live. If you learn
something durable, update this file (or `docs/DECISIONS.md`) in the same pull request — private
memory on one machine is invisible to the other maintainer.

## What the app is

Fantasy league for the box office. Each player runs a studio, drafts the season's films with a
budget (live auction in the Draft Room, or manual entry by an admin), and scores on domestic box
office plus Oscar nomination/win bonuses. A season runs Oscar to Oscar. Extras: Acquisitions
(weekly sealed-bid waiver market), Weekend Picks (alpha), notifications, Season Wrapped recap.

- Live site: https://www.studioexecfantasy.com (Vercel, deploys `main` automatically)
- Maintainers / site admins (`profiles.is_admin`): Brendan (owner), Rafa (Rafael)

## Map

| Piece | Where | Notes |
|---|---|---|
| League app | `league.html` | One React 18 file inside `<script type="text/babel">`. Precompiled at deploy by `build/compile-league.js` into `league.app.<hash>.js`. Big (7k lines): keep edits surgical, search before adding a helper (a second `function X` silently overrides the first). |
| Other pages | `index.html` (landing page; `/landing` redirects to it), `dashboard.html` (my leagues, create/join), `join.html`, `universe.html` (site-admin film list), `wrapped.html` (season recap), `about.html`, `reset-password.html` | Plain HTML + JS. |
| Build/deploy | `vercel.json`, `build/build.js` | Only top-level site files are published to `dist/`; `migrations/`, `tests/`, `apps-script/` are never public. |
| Database | Supabase project `fymkwkbatklfynnhxrsf` | Postgres + Auth; Realtime only for the Draft Room. Pages call REST directly with the publishable key (public by design). Every write is guarded by RLS or a SECURITY DEFINER RPC. |
| Schema history | `migrations/NNN_name.sql` | Run by hand in the Supabase SQL editor. Numbered in order. |
| Scheduled jobs | `apps-script/*.gs` | Mirror of the Google Apps Script project "STUDIO EXE FANTASY": TMDb film discovery, Box Office Mojo scrape, Gold Derby odds, acquisition weeks, notifications, film-request email approvals (a web app). The repo copy is the source of truth. |
| Local testing | `tests/replica/` | Full local backend + the real pages. See its README. `tests/replica/video/` makes demo videos. |
| Docs | `docs/ONBOARDING.md`, `docs/DECISIONS.md`, `docs/DESIGN_GUARDRAILS.md`, `CONTRIBUTING.md` | Setup, the why, the design rules, the workflow. |

Main tables: `universe_films` (every draftable film; box office lives here), `leagues`,
`league_members` (team_name, role, color), `league_picks` (a league's films: team_name, bid,
source draft/live_draft/acquisition), `seasons`, `oscar_results`, `draft_sessions` / `draft_items`
/ `draft_bids` / `draft_presence`, `acquisition_*`, `notifications`, `profiles` (display_name,
is_admin), `weekly_bo_snapshots` / `weekly_poi_snapshots`, `daily_bo`, `gold_derby_odds`.

## House rules (follow these)

1. **Never change the live 2026 league** (`c388b799-6240-46c4-ba75-da8a0d2e8db5`) or its data
   unless a maintainer explicitly asks. Try things in the local replica or an alpha/test league.
2. **Never commit, push or merge unless the maintainer says so.** Work on a branch and open a
   pull request; `main` is protected. "Push it" / "ship it" / "merge it" means merge the PR.
3. **SQL a maintainer has to run goes in the chat as a complete, runnable code block** (not just a
   file path), with what result to expect. Migrations should be re-runnable where practical and
   end with a check `select`.
4. **Every new SECURITY DEFINER function:** `revoke all ... from public;` *and*
   `revoke execute ... from anon;` in the same migration, then grant only what's needed. Supabase
   grants anon/authenticated by default; forgetting this has leaked functions three times.
5. **Wording:** "admin", never "commissioner". Money shows as `$12M` / `$1.2B`. Keep copy plain
   and friendly.
6. **No secrets in the repo.** The Supabase service key and TMDb key live in Apps Script Script
   Properties. The `sb_publishable_…` key in the pages is public and fine.
7. **Motion and sound:** respect reduced motion (`REDUCED_MOTION`); sounds go through
   `draftSound(kind)` with a recipe in `DRAFT_SFX`, only in response to something the player did,
   and honour the Sound effects setting (`sef_draft_sound`).
8. **Test before asking to ship:** run it on the replica (no console errors), and for anything
   database-side, exercise the new rule with a script (see `tests/replica/sim_*.py`).
9. **Visual changes follow `docs/DESIGN_GUARDRAILS.md`** (readability, phone first, motion, copy:
   no em dashes in user-facing text).

## Conventions and gotchas

- Films join by `imdb_id`, never by title.
- Budgets are derived live (`draft_remaining_budget`, `acq_remaining_budget`), never stored.
- `leagues.season` is text. Season windows come from the `seasons` table.
- Standings are computed in the browser; rank-change arrows diff against a localStorage snapshot
  (`RANK_SCHEMA_VERSION` — bump it if totals change meaning).
- PostgREST returns at most 1000 rows; page with `supabaseFetchAll`.
- A user can create at most 5 leagues a day (guardrail in migration 069).
- Apps Script once drifted from the repo and broke box office for days. Before editing in the
  Apps Script editor, compare it with `apps-script/`; after changing a `.gs` file, paste it in,
  Save, and if `GoldDerbyCombinedOddsScraper.gs` changed, deploy a new web app version
  (Deploy → Manage deployments → edit → New version, never "New deployment": the email
  approval buttons use the `WEBAPP_URL` Script Property, and a new deployment gets a new URL).
- Local build: `npm install && npm run build` (uses `@babel/standalone` 7.23.9, same as Vercel).

## Working alongside the other maintainer

The two Claudes never talk directly; they coordinate through GitHub and this repo:

- Before starting: `git pull`, then `gh pr list` and `gh issue list` to see what's in flight.
  Pick (or open) an issue and assign it, so two people don't build the same thing.
- One branch per task (`rafa/...`, `brendan/...`), small pull requests. `league.html` is one big
  file, so two big PRs touching it at once will conflict; land one, rebase the other.
- PR description: what changed, why, how it was tested, and any manual steps (SQL to run, Apps
  Script to paste). Either Claude can review the other's PR (`/code-review <PR#>`).
- Migrations: take the next free number when you open the PR; if someone merges that number
  first, renumber yours before merging. Run a migration on the live database only after its PR
  merges, then say so in the PR.

See `CONTRIBUTING.md` for the full routine and `docs/DECISIONS.md` for why things are the way
they are.
