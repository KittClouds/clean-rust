# PULSE-ARENA-RECLAMATION-ATLAS-V01

Campaign: `LEXICON-CHRYSALIS-PULSE-V01` · Work package: PU-04 · Date: 2026-12-06
Question: how does the arena compaction rule decide which dead bytes are reclaimed, when, and at what byte cost? Does the rule change work, or only bytes?

Status: ai-only, exploratory evidence. Not human-adjudicated. Sensitivity analysis, not a selectable candidate under amendment A-03.

Sources: `receipts/raw/pu04-p1-*-records.jsonl` (compaction arms), `receipts/raw/pu03-screen-p1-p3-records.jsonl` (production P1 rows), `receipts/raw/pu03-p1-dels0{15,45}-records.jsonl` (per-workload attribution). Machine-readable totals: `PULSE-RESOURCE-BOUNDARY-RECEIPTS-V01.json`.

## 1. The rule under test

Production compaction (`CompactionRule::PRODUCTION`, `rust/incremental-fst/src/core.rs`) reclaims dead arena bytes when the arena is at least `min_bytes` long and `dead × dead_den > len × dead_num`. Production values are `min_bytes = 4096`, `dead_num = 1`, `dead_den = 2`. The reclamation step (`compact_if_sparse` in `set/arena.rs` and `map/arena.rs`) copies live bytes into a new `Vec` allocated to the live length and replaces the old one.

The PU-04 sweep varies the floor (1024, 4096, 16384) and the ratio (1:2 and 3:4) on P1 at deletes ratio 0.30. Nine arms are involved. The production arm is in the screening matrix, and the other five are in the sweep.

## 2. Results (P1, base 50,000 and 200,000, seeds 1–3, six workloads, 36 cells per arm)

| Arm (floor / ratio) | Compactions | Bytes copied | Bytes reclaimed | Copied per reclaimed byte |
|---|---|---|---|---|
| 4096 / 1:2 (production) | 111 | 4,545,141 | 4,547,288 | 1.00 |
| 1024 / 1:2 | 115 | 4,590,741 | 4,591,911 | 1.00 |
| 16384 / 1:2 | 94 | 4,520,170 | 4,557,544 | 0.99 |
| 1024 / 3:4 | 18 | 1,352,777 | 4,058,864 | 0.33 |
| 4096 / 3:4 | 18 | 1,352,777 | 4,058,864 | 0.33 |
| 16384 / 3:4 | 18 | 1,352,777 | 4,058,864 | 0.33 |

- Every arm matches production on merged keys and span moves in all 36 cells. The rule changes arena bytes and no work measure.
- At ratio 3:4 the floor has no effect in these cells. At ratio 1:2 it moves the compaction count (115, 111, 94).
- Compactions do not spread evenly across workloads (section 3). The stricter ratio does not only reduce the number of compactions. It changes which workload compacts.

## 3. Where compaction happens (per workload, production versus 3:4, summed over six cells)

| Workload | Production: copied / reclaimed / compactions | 3:4: copied / reclaimed / compactions |
|---|---|---|
| W0 growth | 0 / 0 / 0 | 0 / 0 / 0 |
| W1 redundancy | 4,018,180 / 4,018,789 / 54 | 1,352,777 / 4,058,864 / 18 |
| W2 transience | 526,961 / 528,499 / 57 | 0 / 0 / 0 |
| W3 revision | 0 / 0 / 0 | 0 / 0 / 0 |
| W4 retrieval | 0 / 0 / 0 | 0 / 0 / 0 |
| W5 phase shift | 0 / 0 / 0 | 0 / 0 / 0 |

- Under production all compaction happens in W1 (54 compactions) and W2 (57 compactions). W0, W3, W4 and W5 never compact.
- Under 3:4 all compaction happens in W1, and none happens in W2. The W2 reclaim (528,499 bytes) is deferred indefinitely, and W1 reclaims 40,000 bytes more.
- So the 3:4 rule defers the transience reclaim completely, and it reduces the byte total by about 11% (4,547,288 to 4,058,864). The fall in compaction count (111 to 18) comes from W2 dropping out entirely (57 compactions) and W1 falling from 54 to 18.

## 4. Floor and ratio, read against the pre-registered measures

- The work measures in A-02 (merged keys plus span moves) are blind to compaction in every arm. A compaction-sensitive selection needs a byte or time measure, and the manifest does not provide one as a selection measure.
- The byte measure reads the rule differently from the work measure. The 3:4 arm copies a third as many bytes per byte reclaimed, but it reclaims less. Whether that is better depends on a cost weighting the campaign does not fix.
- The ratio is the lever. The floor only matters at 1:2, and at 1:2 it changes the count by at most 17 compactions out of 111.

## 5. Checks that remain open

- **Identical compaction totals across deletion arms (partly resolved).** At deletes ratio 0.15 and 0.45 the P1 compaction totals in W1 and W2 equal production to the byte (57 compactions and 526,961 bytes copied in W2). W1 at both bases, and W2 at base 200,000, are explained: no deletion-triggered rebuild occurs in any arm there, so the control paths are identical. The 0.45 arm matches production in every workload. At 0.15 the W2 rebuild total changes only at base 50,000 (24 to 27), where one deletion-triggered rebuild per seed occurs, yet compaction counts and bytes still match production. Existing records do not explain that identity, so its byte totals (273,223 bytes copied, screening seeds) are provisional. `PULSE-W1-W2-COMPACTION-INVESTIGATION-V01.md` sets out the evidence and what a lifecycle run would settle. This is recorded in the negative-data ledger.
- **Peak arena size.** Compaction is recorded as totals and end-of-run capacity. The rule's effect on peak arena size is not measured directly. See `PULSE-CAPACITY-RETENTION-REPORT-V01.md`.
- **Wall-clock cost of compaction.** Not measured. The byte counts are the only compaction cost recorded here.

## 6. Limits

- Proxies are bytes counted by the instrument, not time. Copying cost per byte is assumed equal across arms.
- Single-run latency for these arms is not a responsiveness result. See `PULSE-POLICY-SCREENING-ATLAS-V01.md` section 9.
- All results are at base 50,000 and 200,000 with the P1 policy. They are not extrapolated.
