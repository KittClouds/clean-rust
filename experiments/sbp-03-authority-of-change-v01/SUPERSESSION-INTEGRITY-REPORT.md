# Supersession Integrity Microstudy (`Stage D`, `N = 120` Paired Episodes)

| Mechanism | Any Stale Return | Post-Evict Stale | Delayed-v1 Stale | Post-Retract Stale | Post-Evict Cur Avail | Safe Unknown/Cur | Hist v1 Query | Same-Val Reissue v4 | Full Bytes |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| S1_ordinary_write_back | 1.0000 | 1.0000 | 1.0000 | 1.0000 | 0.0000 | 0.0000 | 0.0000 | 1.0000 | 376 B |
| S2_write_through | 0.0000 | 0.0000 | 0.0000 | 0.0000 | 1.0000 | 1.0000 | 1.0000 | 1.0000 | 616 B |
| S3_wb_eviction_flush | 1.0000 | 0.0000 | 1.0000 | 1.0000 | 1.0000 | 1.0000 | 0.0000 | 1.0000 | 376 B |
| S4_wb_version_watermark | 0.0000 | 0.0000 | 0.0000 | 0.0000 | 0.0000 | 1.0000 | 1.0000 | 1.0000 | 616 B |
| S5_wb_tombstone_unknown | 0.0000 | 0.0000 | 0.0000 | 0.0000 | 0.0000 | 1.0000 | 1.0000 | 1.0000 | 628 B |
| S6_no_retention | 0.0000 | 0.0000 | 0.0000 | 0.0000 | 0.0000 | 0.0000 | 0.0000 | 0.0000 | 0 B |
| S7_always_defer | 0.0000 | 0.0000 | 0.0000 | 0.0000 | 0.0000 | 0.0000 | 0.0000 | 0.0000 | 0 B |

## `H12` Gate Evaluation (`S5_wb_tombstone_unknown`)
- Vs `S1_ordinary_write_back`: `rel_harm_red = 1.0`, `passes_gate = True` (`+252 B` explicit watermark + tombstone + history audit cost).
- Vs `S3_wb_eviction_flush`: `rel_harm_red = 1.0`, `passes_gate = True` (`S3` eliminates post-evict stale yet still suffers `1.0000` stale return on delayed-`v1` & post-retraction without tombstones/watermarks!).
