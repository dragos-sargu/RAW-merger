# How we work: from an idea to a built feature

For the owner. The same rules, written for Claude, are in `CLAUDE.md`. Same setup as RaceWatch.

## The pieces

| You want to know… | Look in |
|---|---|
| What the app is for, and what it won't do | `docs/product/vision.md` |
| What a word means | `docs/glossary.md` |
| What's been decided, and why | `docs/decisions/` (start at its README) |
| What the app must do, and how we'd check it | `docs/requirements/` (stories S1…). Together with the vision, this is the PRD |
| How a screen looks and links | `docs/screens.md`, `docs/ux-flows.md` |
| What we learned about Photos and iCloud | `docs/FINDINGS.md`, `docs/TEST-LOG.md`, `docs/RISKS.md` |
| What's left to do | GitHub issues |

## The loop for a new idea

1. **Drop it in the project chat**, in your own words. Half-formed is fine.
2. **Claude checks it** against the vision and every decision in that area, and tells you about any conflict
   ("this would break 0004, nothing is deleted before its copy is checked").
3. **Claude grills you**, one question at a time, until the edges are settled, and suggests improvements
   (product, design, safety, performance) with a recommendation.
4. **Claude opens a pull request** with a *Proposed* decision and the changed acceptance criteria. Nothing is built yet.
5. **You review the PR.** Comment to change it; merge to accept it. Merging is your "yes".
6. **Then it's built**, in a separate PR that says which decision it implements and which criteria it makes pass.

Changing your mind later is the same loop: a new decision *supersedes* the old one, and the old one stays, marked, so
the history is never lost.

## Statuses you'll see

- **Proposed:** in a PR, waiting for you.
- **Accepted:** the rule. Code that breaks it is a bug.
- **Provisional:** the rule for now, with a note on what will revisit it.
- **Superseded / Rejected:** history.

## Why this works

- Every rule is a file in git, so every change is a diff you approved.
- A new Claude session reads the same files and follows the same rules, so answers don't depend on what one
  conversation remembered.
- Acceptance criteria are written as checks, so "done" means the same thing to you and to Claude.
