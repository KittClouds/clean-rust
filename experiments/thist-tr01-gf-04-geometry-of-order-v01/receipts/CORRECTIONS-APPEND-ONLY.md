# Corrections and notes added after registration (append-only)

## 1. Timing conditions were not controlled
Added after the four records were registered; the records are unchanged.

Another session committed `GR-04R2` work on the checkout's branch at 2026-12-13 12:12 local time, while this campaign
was running. Machine load was not controlled or recorded for any timing in this campaign. Treat every ns, ms and s
figure as indicative. No non-timing result depends on this.

Single-query cost in ns across three runs. The ordering laminar < DFS < cap < cone held in all six rows; absolute
values differ between runs.

| tree | run | laminar i128 | DFS intervals | cap dot | FP64 cone |
|---|---|---|---|---|---|
| h0 | committed results | 3.4 | 4.9 | 9.2 | 17.8 |
| h0 | a002 rerun | 4.6 | 5.8 | 12.1 | 25.4 |
| h0 | a003 rerun | 3.4 | 5.0 | 9.5 | 18.7 |
| h0scale | committed results | 5.1 | 6.1 | 14.6 | 36.6 |
| h0scale | a002 rerun | 4.5 | 6.0 | 19.4 | 47.0 |
| h0scale | a003 rerun | 5.4 | 6.5 | 18.3 | 44.2 |
