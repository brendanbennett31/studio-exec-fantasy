# How we work

Two maintainers (Brendan, Rafa), each with their own Claude. `main` is the live site: every
merge deploys to studioexecfantasy.com within a couple of minutes. So nothing goes to `main`
except through a pull request.

## The routine

1. **Sync and claim.** `git checkout main && git pull`. Check `gh issue list` and `gh pr list`.
   Pick an issue (or open one) and assign yourself, so the other person knows it's taken.
2. **Branch.** `git checkout -b rafa/short-description` (or `brendan/...`).
3. **Build and test locally.** `tests/replica/start.sh`, then try it at
   `http://localhost:54321`. No console errors; database changes exercised with a script.
4. **Open a pull request** when the maintainer asks for it. Description covers:
   - what changed and why,
   - how it was tested,
   - manual steps after merge: SQL to run (paste it in full), Apps Script files to update.
   Vercel builds a preview of every PR automatically.
5. **Review.** The other maintainer (or their Claude, with `/code-review <PR#>`) takes a look.
   Small fixes can be merged by the author if the other person is unavailable.
6. **Merge** when the maintainer says "merge it" / "push it". Then do the manual steps and check
   the live site (pages load, the change is there).

## Migrations (the shared live database)

- Name: `migrations/NNN_what_it_does.sql`, next free number when you open the PR. If the other
  person merges that number first, renumber yours.
- Re-runnable where practical (`create or replace`, `if not exists`, `drop ... if exists`), and end
  with a check `select` that shows it worked.
- SECURITY DEFINER functions: `revoke all ... from public; revoke execute ... from anon;` then
  grant only what's needed.
- Test on the replica first: `python3 tests/replica/apply.py migrations/NNN_...sql`.
- Run it on the live database **after the PR merges**, in the Supabase SQL editor. Comment on the
  PR that it's been run and what the check returned.
- If the page change needs the migration, run the SQL first, then merge the page change (or make
  the page tolerate both states).

## Apps Script

`apps-script/` is the source of truth. After a `.gs` change merges:

1. Open the "STUDIO EXE FANTASY" project, compare the editor's file with the repo's previous
   version (they must match before you paste), then paste the new version and Save.
2. If `GoldDerbyCombinedOddsScraper.gs` changed, Deploy → Manage deployments → edit the web app
   → New version (the email approval buttons run on it; the URL doesn't change). Never use
   "New deployment" for this: it makes a new URL. If a new deployment is ever unavoidable, paste
   its URL into the `WEBAPP_URL` Script Property and run `checkSetup`.
3. Run the changed function once from the editor and check the execution log.

The script is bound to the "MASTER - STUDIO EXEC" sheet: anyone with Editor on the sheet opens it
from the sheet via Extensions → Apps Script. **Triggers (the schedules) belong to whoever created
them and run under that person's Google account**, so they stay with Brendan: don't run
`resetAllTriggers()` or any `create…Trigger()` function from another account, or the jobs will
double up (this has happened before). Running a job once by hand from the editor is fine.

## If two PRs collide

`league.html` is one large file, so overlapping edits are the main risk. Keep PRs small, land
one, then `git rebase main` the other and re-test. If both people need the same area for a
while, split the work by issue first.

## Hotfixes

Still a PR, just a fast one: branch, fix, PR, merge. Never push straight to `main`.
