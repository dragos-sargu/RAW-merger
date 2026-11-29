# Screens and how they link

Every screen of the Mac app, how you get to it, what it can show, and where each action leads. The stories that walk
through them, with acceptance criteria, are in `docs/requirements/`. Decisions are in `docs/decisions/`; the detailed
flow is in `docs/ux-flows.md`. Visuals are on the [design canvas](https://claude.ai/artifact/9SQMZfBqYLHcCPpjBqHWro)
(Liquid Glass, one shared set of components on its Components board).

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
  M7 -->|Delete originals, macOS confirms| M9[M9 Free the space]
  M9 -->|done| M11[M11 Batch]
  M2 -->|History| M10[M10 History]
  M10 --> M11
  M11 -->|next-day check| M7
  M2 -->|unfinished or interrupted batch| M11
  M11 -->|Resume| M6
  M11 -->|Roll back, macOS confirms| M2
  M2 -->|Settings| M12[M12 Settings]
  M5 -->|change quality| M12
```

## Screens

| ID | Screen | Reached from | States | Actions → goes to | Status |
|---|---|---|---|---|---|
| M1 | Welcome | First launch; Photos access missing | First time / access denied / limited | Continue → macOS access prompt → M2 · Open System Settings | Designed (S1) |
| M2 | Library | Launch with access | Scanning (progress) / result / cached result with date / next-step banner for an unfinished batch / interrupted batch shown first | Quick picks → M3 with selection · Browse → M3 · History → M10 · Settings → M12 · Rescan · banner → M11 | Designed (S1, S2, S4) |
| M3 | Browse | M2 | Grid by month; filters; Show excluded; selection bar with count and saving | Photo → M4 · Keep RAW · Review batch → M5 | Designed (S2, S8) |
| M4 | Photo | A tile on M3 | Before / After (Apple render); excluded reason | Select · Keep RAW · Back → M3 | Designed (S2) |
| M5 | Review batch | M3 | Saving; usage now / after convert / after freeing; before/after samples; warnings with photo lists; RAW backup folder; quality; blocked (over 500, not enough disk) | Convert → M6 · Change quality → M12 · Back → M3 | Designed (S3, S9) |
| M6 | Converting | M5; resume from M11 | Running / paused / failures listed | Pause / Resume · done → M7 | Designed (S4) |
| M7 | Check | M6 done; next-day check from M11 | Checking / waiting 5 min / result N OK, M failed; side-by-side sample | Delete N originals → macOS confirm → M9 | Designed (S5, S7) |
| M8 | — | Folded into M9 (0010) | | | — |
| M9 | Free the space | M7; M11 | "Not freed yet"; newest N items at the top, first and last shown; waiting / seen gone / confirm by hand; Delete All only when nothing else is there | Open Photos · I've deleted them → M11 | Designed (S6) |
| M10 | History | M2 | Empty / list of batches | A batch → M11 | Designed (S7) |
| M11 | Batch | M10; notification; M2 banner | In progress (which step) / interrupted / done / flagged / originals recovered | Continue the step · Resume → M6 · Roll back → confirm → M2 · Next-day check → M7 · Delete copies (undo) → confirm | Designed (S4, S7) |
| M12 | Settings | M2; M5 | Quality comparison: levels 60/75/90/100 as crops of one spot next to the original, with size and % of RAW; RAW backup on/off and folder; batch limit | Choose quality · Choose folder · Back | Designed (S9) |

## Gaps

- Edited photos ([0007](decisions/0007-edited-photos-are-skipped-in-v1.md)) have no flow beyond being excluded.
- The canvas uses placeholder tiles instead of real photos, and has no dark mode yet.
- M12 shows only the Quality tab; General and RAW backup tabs are not drawn.
