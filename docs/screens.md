# Screens and how they link

Every screen of the Mac app, how you get to it, what it can show, and where each action leads. The stories that walk
through them, with acceptance criteria, are in `docs/requirements/`. Decisions are in `docs/decisions/`; the detailed
flow is in `docs/ux-flows.md`. Visuals are on the [design canvas](https://claude.ai/artifact/9SQMZfBqYLHcCPpjBqHWro)
(Liquid Glass, checked against Apple's HIG: glass only on the floating bar and banner).

Status: **Built** = in the app as described. **Designed** = agreed in a doc, not built yet. **Planned** = proposed in
the PRD, not agreed yet. **Gap** = nobody has designed it. Keep this file in step with the code (see CLAUDE.md).

The PoC tabs (Inventory, Test lab, Render test) are development tools, not part of this map.

## Map (0011)

```mermaid
flowchart LR
  M3[M3 Gallery] -->|select, Convert| M6[M6 Progress]
  M6 -->|Done| M3
  M3 -->|banner: Resume| M6
  M3 -->|banner: Undo, macOS confirms| M3
  M3 -.->|app menu, ⌘,| M12[M12 Settings]
```

## Screens

| ID | Screen | Reached from | States | Actions → goes to | Status |
|---|---|---|---|---|---|
| M3 | Gallery | Launch; Done on M6 | No toolbar. No Photos access (one line + Allow access) / grid by month / selection with floating bar (count, space freed, space needed in iCloud and on the Mac) / over 500 / can't start (one-line reason) / banner: last run didn't finish / banner: next-day check found a problem | Select (click, shift-click, month) · Convert → M6 · Resume → M6 · Undo… → macOS confirm | Designed (S2, S4, S7, S8) |
| M6 | Progress | Convert; Resume | Steps Convert → Check → Delete originals → Empty Recently Deleted → Done; only the current step is expanded. Converting (N of M, Pause) / checking (wait) / macOS asks to delete N originals (cancelled: Delete N originals) / waiting for Recently Deleted (Open Photos, I've deleted them) / done (space freed) | Pause · macOS delete dialog (automatic after Check) · Open Photos · Done → M3 | Designed (S4, S5, S6) |
| M12 | Settings | App menu, ⌘, (own window) | Quality: levels 60/75/90/100 as crops of one spot beside the original, with size | Choose quality | Designed (S9) |
| M1, M2, M4, M5, M7–M11 | — | Dropped or folded into M3/M6 by 0011 | | | — |

## Gaps

- The canvas uses placeholder tiles instead of real photos, and has no dark mode yet.
