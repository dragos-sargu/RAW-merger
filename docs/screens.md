# Screens and how they link

Every screen of the Mac app, how you get to it, what it can show, and where each action leads. The stories that walk
through them, with acceptance criteria, are in `docs/requirements/`. Decisions are in `docs/decisions/`; the detailed
flow is in `docs/ux-flows.md`. Visuals are on the [design canvas](https://claude.ai/artifact/9SQMZfBqYLHcCPpjBqHWro)
(Liquid Glass, checked against Apple's HIG: glass only on the floating bar and banner).

Status: **Built** = in the app as described (the build PR implementing 0011). **Designed** = agreed in a doc, not built yet. **Planned** = proposed in
the PRD, not agreed yet. **Gap** = nobody has designed it. Keep this file in step with the code (see CLAUDE.md).

The PoC tabs (Inventory, Test lab, Render test) are development tools, not part of this map.

## Map (0011)

```mermaid
flowchart LR
  P[Photos ▸ Share ▸ RAW Merger] -->|photos selected| M3[M3 Gallery]
  M3 -->|select, Convert| M6[M6 Progress]
  M6 -->|Done| M3
  M6 -->|Cancel…, macOS confirms| M3
  M3 -->|banner: Resume| M6
  M3 -->|banner: Undo, macOS confirms| M3
  M3 -.->|app menu, ⌘,| M12[M12 Settings]
  M3 -.->|no keep album: sheet, 0015 Proposed| M3
```

## Screens

| ID | Screen | Reached from | States | Actions → goes to | Status |
|---|---|---|---|---|---|
| M3 | Gallery | Launch; Done on M6; Photos ▸ Share ▸ RAW Merger (0013, Planned) | No toolbar. No Photos access (one line + Allow access) / first scan: photos appear as they're found, newest first, with a small floating “Finding more photos with a RAW… N%” line / grid by month / selection with floating bar (count, space freed, space needed in iCloud and on the Mac) / over 500 / can't start (one-line reason) / banner: "Selected N of M photos from Photos" (0013) / banner: last run didn't finish / banner: next-day check found a problem | Select (click, shift-click, month, arrows + shift + space) · Convert → M6 · Resume → M6 · Undo… → macOS confirm · next-day banner: Delete N again → macOS confirm, OK | Built (S2, S4, S7, S8) |
| M6 | Progress | Convert; Resume | Steps Convert → Check → Delete originals → Empty Recently Deleted → Done; only the current step is expanded. Converting (N of M, Pause, Cancel…) / checking (Cancel…) / cancelling (macOS asks to delete N copies; then back to M3 with a notice) / macOS asks to delete N originals (cancelled: Delete N originals) / waiting for Recently Deleted (Open Photos, I've deleted them) / done (space freed) | Pause / Continue · Cancel… → macOS confirm → M3 (Planned, 0012) · macOS delete dialog (automatic after Check) · Delete N originals (after Don't Allow) · Open Photos · I've deleted them · Done → M3 | Built (S4, S5, S6) |
| M12 | Settings | App menu, ⌘, (own window) | Quality: levels 60/75/90/100 as crops of one spot beside the original, with size and share of the RAW; loading; can't render a sample | Choose quality · drag a crop to move the spot · Use another photo (next recent pair) | Built (S9) |
| M1, M2, M4, M5, M7–M11 | — | Dropped or folded into M3/M6 by 0011 | | | — |

## Gaps

- The canvas uses placeholder tiles instead of real photos, and has no dark mode yet. The built app follows the
  system appearance; screenshots of the built screens are in the build PR.
- M6 has no list of skipped photos and why; the journal holds the reasons. Copies that fail their check stay in the
  library (in the converted album) until Undo or by hand. Issues #14 and #15.
- Planned (0015, Proposed): M3 gets a keep album sheet (make the album / fill it / convert without keeping any) and greyed-out kept photos.
- The PoC tabs open with the `--poc` launch argument, or in the Test lab (development only).

## Development tools (not part of the map)

| Window | Reached from | What it does |
|---|---|---|
| Test Lab | Window ▸ Test Lab (⌥⌘L) | Runs the real conversion on the photos in the album “RAW-merger Test” only: step by step (stops after each photo and before each step), all at once, or quitting after the first copy to test Resume. Buttons for Next step, Pause, Undo…, I've deleted them, Run next-day check now, Open Photos. A table shows each photo's state as Photos has it now (original, journal step, copy, check), with what to look for in Photos at the current step. Its second tab holds the PoC validation tabs. Rests on 0004 item 5. |
