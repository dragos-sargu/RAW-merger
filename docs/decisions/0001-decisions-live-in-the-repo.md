# 0001. Decisions live in the repo, merged by pull request

- **Status:** Accepted · 2026-11-29
- **Area:** process

## Context

The owner runs RaceWatch with a spec-driven setup (vision, glossary, one file per decision, stories with testable
acceptance criteria, PR as the gate) and asked for the same setup here once the proof of concept was done.
Claude's project memory is a short scratchpad that any session can rewrite, so it can't hold the truth.

## Decision

- **Vision** (`docs/product/vision.md`), **glossary** (`docs/glossary.md`), **decisions** (`docs/decisions/NNNN-*.md`,
  status Proposed / Accepted / Provisional / Superseded / Rejected), **requirements** (`docs/requirements/S*.md`),
  **specs** (`docs/ux-*.md`, `docs/screens.md`), **research** (`FINDINGS.md`, `TEST-LOG.md`, `RISKS.md`).
- **Work** stays in GitHub issues.
- **The gate:** a new requirement becomes a Proposed decision in a pull request, after grilling and a conflict check.
  The owner merging the PR accepts it. Building starts after that.
- `CLAUDE.md` holds the rules every Claude session follows. Claude's memory only points here.

## Rejected

| Option | Why not |
|---|---|
| Claude's project memory as the record | Not versioned, not reviewed |
| A single PRD document | Mixes what's settled with what isn't; RaceWatch's split (vision + stories + decisions) already works for the owner |
| Notion or a Claude Doc as the record | Not next to the code, not reviewable in the same PR |

## Consequences

Slower to change a decision, on purpose. Any session can read the accepted set and know the rules.
