# RAW Merger

Personal macOS app that frees iCloud Photos space by turning RAW+JPEG pairs (and RAW-only photos) the owner picks into
single HEIC photos, then removing the originals. The owner is a photographer, not a Photos internals expert, so explain
terms plainly.

The owner's view of the process below is `docs/how-we-work.md`.

New to the project? Start with `docs/HANDOFF.md`: goal, status, what the proof of concept found, architecture, how to
build and run.

## Read before any work

1. `docs/product/vision.md`: what the app is for and isn't.
2. `docs/glossary.md`: use these words, with these meanings, in code, copy, docs and replies.
3. `docs/decisions/README.md`, then every decision the task touches.
4. The requirement(s) the task touches in `docs/requirements/`.

Then run `gh issue list --label backlog` and keep the open issues in mind. When a request touches one, say which (by number).

## Guardrails

- **The owner's photos come first.** Never delete, convert or change a photo the owner did not pick in the app.
  Never run a delete on the real library without the owner's explicit OK in the thread; deletes are buttons the owner
  clicks. Probes and tests use a test album only ([0004](docs/decisions/0004-never-delete-blindly.md)).
- **Accepted decisions are the rules.** Code, copy or a doc that contradicts an Accepted decision is a bug: say so and
  fix it, or propose a superseding decision. Never quietly change behaviour a decision defines.
- **Provisional decisions** can be relied on, but say when a change leans on one, and on what will revisit it.
- **Proposed decisions are not built on.** No code until the owner merges the PR that accepts it.
- **Never rewrite an accepted decision.** Supersede it with a new file (`Supersedes NNNN`) and set the old one to
  `Superseded by NNNN`. Typos and links can be fixed in place.
- **Don't invent requirements.** If a task needs behaviour no requirement or decision covers, stop and raise it as a new
  requirement (below) instead of choosing silently.
- A detailed spec (`docs/ux-*.md`) that disagrees with an accepted decision is fixed to match the decision.

## When the owner adds a requirement or changes their mind

The pull request is the gate. Follow these steps, in this order:

1. **Restate it** in the glossary's words, and name the story (S…) and decisions it touches.
2. **Check for conflicts** against the vision, every Accepted and Provisional decision in its area, the requirements,
   and `docs/screens.md`. List each conflict plainly, with the file.
3. **Grill it.** Interview the owner one question at a time (use the `grilling` skill) until the open points are
   settled: what happens at the edges, with a huge library, offline, mid-batch, with Shared Library or edited photos.
4. **Suggest improvements** from product, design, safety and performance angles (use `design:design-critique` for
   flows and screens), and say which you'd pick and why. The owner decides.
5. **Write it down** on a branch: a new decision from `docs/decisions/0000-template.md` with status **Proposed** (its
   Conflict check section filled in), the requirement's acceptance criteria added or changed, superseded decisions
   marked, the index updated, and `docs/screens.md` if screens change. New words go in the glossary.
6. **Open a PR** (template in `.github/pull_request_template.md`). The owner merging it makes it **Accepted**: set the
   status in the same PR, so merge = accept.
7. **Build** only after the merge, in a separate change that references the decision (`Implements 0005`) and the issue.

Small, obviously-covered changes (a bug that breaks an accepted criterion, a copy fix toward the glossary) skip steps 3 to 6.

If it's unclear whether the owner decided something or was thinking aloud, ask before writing a decision or closing an issue.

## Where things live: one source of truth each

| Kind | Lives in | Never in |
|---|---|---|
| **Vision and scope** | `docs/product/vision.md` | — |
| **Words** | `docs/glossary.md` | — |
| **Decisions**: what was decided, why, what was rejected | `docs/decisions/NNNN-*.md`, one per decision, with status | Issue comments, chat, Claude's memory |
| **Requirements**: the owner's stories (S1…) with testable acceptance criteria | `docs/requirements/S*.md` | — |
| **Detailed specs**: flows, copy, layouts | `docs/ux-*.md` | — |
| **Screens and how they link** | `docs/screens.md`: every screen (M1…), how you reach it, its states, where each action goes, and its status | Scattered across UX docs |
| **Research and evidence** | `docs/FINDINGS.md` (how Photos and iCloud behave), `docs/TEST-LOG.md` (live tests), `docs/RISKS.md` (what doesn't carry over) | — |
| **Work to do**: backlog, open questions, parked ideas, tests to run, bugs | GitHub issues on `viorelrj/RAW-merger`, label `backlog` plus an area (`app`, `photos`, `safety`, `design`, `research`) | Markdown. Docs link to the issue instead |
| **How it's built** | The code and its comments | — |

Claude's project memory only points to these files; it never holds a decision.

## Keeping issues in step

When a decision is merged: comment on its issue with the decision and a link, close the issue if the decision finishes
it (`gh issue close <n> --comment "…"`), or edit its body to what's left. New open questions and parked ideas become new
issues, linked from the decision. Say in the reply which issues were closed, edited or opened. Closing and creating
issues on this repo is fine; never touch other repositories.

## Keep the screen map and requirements current

In the same change that adds, removes or rewires a screen, a state, a navigation link or a sheet/alert, update
`docs/screens.md` (the table row, the Mermaid map, and the Gaps list). When the change alters what the owner can do, or
a story's steps, criteria or status, update its file in `docs/requirements/` and the index there. Use the existing IDs;
give a new screen the next free M number and a new story the next S number. Designs agreed but not built are listed
with status Designed/Planned, not left out.

When the owner asks to review flows or look for inconsistencies, read `docs/requirements/` and `docs/screens.md`
against each other, against the decisions, and against the code, and report: dead ends, screens no story reaches,
stories whose steps don't match the links, criteria the code doesn't meet, states with no design, and copy that
differs from the docs or glossary. Open issues for what isn't fixed on the spot.

## When work is done

Reference the issue in the commit message (`Closes #5` when it finishes it, `Refs #5` otherwise) and the decision it
carries out (`Implements 0005`). Work goes through a pull request, not straight to `main`.

## Building and testing

- Project: `xcodegen generate` (from `project.yml`), then
  `xcodebuild -project RAWMerger.xcodeproj -scheme RAWMerger -derivedDataPath build -allowProvisioningUpdates build`.
- Run: `open build/Build/Products/Debug/RAWMerger.app --args --out "$PWD/reports"` (reports/ is gitignored).
- App checks (launch arguments, results in `reports/`): `--app-selftest` (logic, render and the whole run against an
  in-memory library; never touches Photos; `reports/app-selftest.txt`) and `--screenshots` (draws every screen with the
  app's own views, no Screen Recording; real thumbnails, made-up runs; `reports/screenshots/`). Both write
  `reports/p2-done.txt` and quit. Launch with `open -n` so a running copy doesn't swallow the arguments.
- `--render-timing` (files only) and `--scan-timing` (read-only) measure render and scan speed. Headless checks use a
  temporary folder, never the real run's journal. Build into `build-dev` (`-derivedDataPath build-dev`) while the owner
  may be running the app from `build`, so a rebuild never swaps the app under a running conversion.
- The Share extension (`Share/`, shared code in `Shared/`) is a second target; `xcodegen generate` builds it into the
  app. Test it by hand: Photos ▸ Share ▸ RAW Merger; the app writes what it got to `reports/share-last.json`.
- `--poc` opens the PoC tabs instead of the gallery. In the app they are also in Window ▸ Test Lab (⌥⌘L), next to the
  manual scenarios the owner runs on the test album (step by step, power cut, Undo, next-day check).
- Headless, read-only PoC checks: `--scan`, `--lab-status`, `--lab-verify`,
  `--p2-meta-scan`, `--p2-library-scope`, `--render-samples`, `--render-selftest`, `--conversion-dryrun`.
  Each writes `reports/p2-done.txt` when finished where noted in `RAWMergerApp.swift`.
- Never use `screencapture` or System Events scripting to check the UI: they trigger Screen Recording and
  Accessibility prompts. Verify UI logic with a headless self-test instead.
