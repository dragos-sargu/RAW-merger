# 0002. A personal Mac app built on PhotoKit

- **Status:** Accepted · 2026-11-29
- **Area:** product, app

## Context

The library lives in iCloud Photos and is managed in Photos on the Mac and iPhone. The owner wanted the PoC and the
full app as a Mac app. The PoC (`App/`) is a SwiftUI app using PhotoKit, signed with the owner's Apple developer team.

## Decision

A native SwiftUI macOS app (macOS 14 and later) that works on the system Photos library through PhotoKit, plus
Photos' AppleScript for the few things PhotoKit can't do (titles, captions, keywords). One user; not on the App Store.

## Rejected

| Option | Why not |
|---|---|
| iPhone app | Converting thousands of 20 MB RAWs needs disk, power and time; the Mac has them |
| Working on the Photos library files directly | Unsupported, breaks iCloud sync |
| A script instead of an app | The owner needs to browse, pick and check visually |

## Consequences

Everything depends on PhotoKit behaviour, which can change with macOS. Private flags the app relies on are listed in
`RISKS.md`.
