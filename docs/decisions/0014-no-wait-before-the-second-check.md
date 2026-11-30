# 0014. No wait before the second check

- **Status:** Provisional · 2026-11-30 (merging the PR that adds this file accepts it)
- **Area:** safety, product
- **Revisit when:** any check or the next-day check finds a RAW that came back on a copy (S5, S7)

## Context

S5 #2 has the run check every copy at once, then again 5 minutes after the last copy, before asking to delete the
originals. It guards against Photos re-linking a RAW late. In the PoC every re-link of an identical file happened
within minutes, and the tagged copies never re-linked: 0 of 254 after 5 minutes ([TEST-LOG.md](../TEST-LOG.md)). In
real runs the 5 minutes is pure waiting. The owner asked to remove it for now, trusting it isn't needed.

## Decision

1. The second check runs **right after the last copy is made**, with no wait. M6 shows no countdown.
2. Everything else stays: each copy is checked once when it's made, all copies are checked again before the delete
   dialog, and the next-day check (S7) still looks again about a day later.
3. Provisional: if a RAW ever comes back on a copy, the wait comes back.

## Rejected

| Option | Why not |
|---|---|
| Keep the 5-minute wait | The owner finds it pure waiting; no tagged copy has re-linked in testing |
| Drop the second check too | It costs a second; it still catches anything that changed during the run |

## Consequences

S5 #2 changes. The Test Lab's "Skip the 5-minute wait" toggle goes. The next-day check (S7) is now the only check
after the originals are deleted.

## Conflict check

Read 0004 and 0011, S5 and S7. 0004 item 2 (original deleted only after its copy passed its check) still holds. No
decision fixed the 5 minutes; only S5 #2 did, and it changes here.
