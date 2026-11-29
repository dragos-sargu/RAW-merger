# Screens and how they link

Every screen of the Mac app, how you get to it, what it can show, and where each action leads. The stories that walk
through them, with acceptance criteria, are in `docs/requirements/`. Decisions are in `docs/decisions/`; the detailed
flow is in `docs/ux-flows.md`.

Status: **Built** = in the app as described. **Designed** = agreed in a doc, not built yet. **Planned** = proposed in
the PRD, not agreed yet. **Gap** = nobody has designed it. Keep this file in step with the code (see CLAUDE.md).

The PoC tabs (Inventory, Test lab, Render test) are development tools, not part of this map.

## Map

```mermaid
flowchart LR
  M1[M1 Welcome] -->|access granted| M2[M2 Library]
  M2 -->|Browse| M3[M3 Browse]
  M3 -->|open a photo| M4[M4 Photo]
  M4 -->|back| M3
  M3 -->|Review batch| M5[M5 Review batch]
  M5 -->|Back| M3
  M5 -->|Convert| M6[M6 Converting]
  M6 -->|done| M7[M7 Check]
  M7 -->|Remove originals, macOS confirms| M8[M8 Removed]
  M8 -->|Free the space| M9[M9 Free the space]
  M9 -->|done| M11[M11 Batch]
  M2 -->|History| M10[M10 History]
  M10 --> M11
  M11 -->|next-day check| M7
  M2 -->|unfinished batch| M11
```

## Screens

| ID | Screen | Reached from | States | Actions → goes to | Status |
|---|---|---|---|---|---|
| M1 | Welcome | First launch; Photos access missing | First time / access denied / limited | Continue → macOS access prompt → M2 · Open System Settings | Planned (S1) |
| M2 | Library | Launch with access | Scanning (progress) / result / cached result with date / unfinished batch banner | Browse → M3 · History → M10 · Rescan · banner → M11 | Planned (S1) |
| M3 | Browse | M2 | Grid by month; filters; Show excluded; selection bar with count and saving | Photo → M4 · Keep RAW · Review batch → M5 | Planned (S2, S8) |
| M4 | Photo | A tile on M3 | Before / After (Apple render); excluded reason | Select · Keep RAW · Back → M3 | Planned (S2) |
| M5 | Review batch | M3 | Warnings with photo lists; over the limit | Convert → M6 · Back → M3 | Planned (S3) |
| M6 | Converting | M5; resume from M11 | Running / paused / failures listed | Pause / Resume · done → M7 | Planned (S4) |
| M7 | Check | M6 done; next-day check from M11 | Checking / waiting 5 min / result N OK, M failed; side-by-side sample | Remove N originals → macOS confirm → M8 | Planned (S5, S7) |
| M8 | Removed | M7 | "Not freed yet" message | Free the space → M9 | Planned (S6) |
| M9 | Free the space | M8; M11 | Waiting / seen gone / confirm by hand | Open Photos · I've deleted them → M11 | Planned (S6) |
| M10 | History | M2 | Empty / list of batches | A batch → M11 | Planned (S7) |
| M11 | Batch | M10; notification; M2 banner | In progress (which step) / done / flagged | Continue the step · Next-day check → M7 | Planned (S7) |

## Gaps

- Settings (batch limit, RAW export folder) has no screen; see the open questions in `docs/ux-flows.md`.
- Edited photos ([0007](decisions/0007-edited-photos-are-skipped-in-v1.md)) have no flow beyond being excluded.
- No visual design yet: screens are described, not drawn.
