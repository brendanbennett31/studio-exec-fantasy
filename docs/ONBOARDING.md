# Getting set up (new maintainer)

Written so Claude Code can do most of it for you. Paste the prompt at the bottom into Claude
Code once you have the accounts below.

## 1. Accounts (Brendan sends the invites)

- **GitHub**: accept the invite to `brendanbennett31/studio-exec-fantasy`.
- **Supabase**: accept the invite to the project's organisation (project
  `fymkwkbatklfynnhxrsf`). You'll use the SQL editor to run migrations and export the schema.
- **Google Apps Script**: the "STUDIO EXE FANTASY" project is bound to the "MASTER - STUDIO
  EXEC" sheet, so Editor access to that sheet is all you need. Open the sheet, then
  Extensions → Apps Script. Leave the scheduled triggers alone (they run under Brendan's account;
  see CONTRIBUTING.md).
- **The app itself**: your account is already a site admin (`profiles.is_admin`). League admin
  is per league (Manage tab).
- **Claude Code**: installed and signed in on your Mac.

## 2. Tools

```bash
brew install git gh node postgresql@16 postgrest
gh auth login
gh repo clone brendanbennett31/studio-exec-fantasy ~/studio-exec-fantasy
cd ~/studio-exec-fantasy && npm install
```

## 3. Local test copy of the backend

1. In the Supabase SQL editor, run `tests/export_schema.sql` and download the result as CSV to
   `~/Downloads/sef_schema.csv`.
2. `tests/replica/start.sh` (first run builds the database and pulls seed data).
3. `python3 tests/replica/sim_draft.py 6 main` creates six test players and a league with a full
   draft. Log in at http://localhost:54321 as `ava.main@sim.test` / `password123`.

Full details: `tests/replica/README.md`.

## 4. Read

- `CLAUDE.md`: map of the code, house rules, gotchas. Claude Code reads it automatically.
- `CONTRIBUTING.md`: branch → pull request → review → merge → migration → Apps Script.
- `docs/DECISIONS.md`: why things are built the way they are.
- `gh issue list`: what's being worked on and what's up for grabs.

## 5. First change

Pick a small issue, assign yourself, branch `rafa/...`, make the change, test it on the replica,
open a PR, and ask Brendan (or his Claude) to review.

## Prompt to paste into Claude Code

```
I'm joining Studio Exec Fantasy as a co-maintainer. Repo: brendanbennett31/studio-exec-fantasy
(I've accepted the GitHub invite). Please:
1. Make sure git, gh, node, postgresql@16 and postgrest are installed (Homebrew) and gh is logged in.
2. Clone the repo to ~/studio-exec-fantasy if it isn't there, then read CLAUDE.md,
   CONTRIBUTING.md, docs/ONBOARDING.md and docs/DECISIONS.md.
3. Set up the local replica per tests/replica/README.md. If ~/Downloads/sef_schema.csv is missing,
   tell me exactly how to export it from the Supabase SQL editor, then wait.
4. Create test players with tests/replica/sim_draft.py and confirm the app loads at
   http://localhost:54321.
5. Summarise how the app is built, the house rules, and the open issues (gh issue list).
Follow the house rules in CLAUDE.md from now on: never push or merge without asking me, never
touch the live 2026 league, and always paste SQL I need to run as a full code block.
```
