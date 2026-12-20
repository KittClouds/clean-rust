# PULSE-W1-W2-COMPACTION-INVESTIGATION-V01

Campaign: `LEXICON-CHRYSALIS-PULSE-V01` · Work package: PU-06 · Date: 2026-12-06
Status: ai-only, exploratory. Not human-adjudicated. This investigation reads existing records only. No measurement was run for it.

Trigger: negative-data ledger N-05 and the open check in `PULSE-ARENA-RECLAMATION-ATLAS-V01.md` section 5. The interim scientific review asked for this investigation after confirmation completed, from existing records, with no new sweep.

## 1. Question

At deletes ratio 0.15 and 0.45, the P1 compaction totals in W1 and W2 equal production to the byte. At ratio 0.15 the W2 rebuild count changes. Why?

## 2. Records used

Read-only. No file was modified.

| File (`receipts/raw/`) | Arm | Rows used |
|---|---|---|
| `pu03-screen-p1-p3-records.jsonl` | production, ratio 0.30, P1 | verify rows, W1 and W2, bases 50,000 and 200,000, screening seeds 1–3 |
| `pu03-p1-dels015-records.jsonl` | ratio 0.15 | same |
| `pu03-p1-dels045-records.jsonl` | ratio 0.45 | same |
| `pu06-confirm-p0-p3-records.jsonl` | production, ratio 0.30, P1 | verify rows, W2, base 50,000, confirmation seeds 101–103 |
| `pu06-confirm-p1-dels015-records.jsonl` | ratio 0.15 | same |

Each verify row carries instrument counters (`pulse`: trigger counts, compactions, bytes copied and reclaimed), proxy counts (`proxies`) and end-of-run state (`stats`).

Not available: a per-operation lifecycle trace exists only for the PU-02 P0 baseline (`receipts/raw/pu02-baseline-p0-lifecycle.jsonl`). The P1 arms have none, so the order of rebuilds and compactions inside a run is not recorded. The `checkpoints` field is a count (11 in each run) and carries no position.

## 3. Counts

Rebuilds are successful rebuilds (no failed rebuilds in any arm). Deletion-triggered rebuilds are counted by the `trigger_deletes` counter. Values are listed for seeds 1 / 2 / 3.

| Workload | Base | Ratio | Rebuilds | Deletion-triggered | Compactions | Bytes copied |
|---|---|---|---|---|---|---|
| W1 | 50,000 | 0.30, 0.15, 0.45 | 0 / 0 / 0 | 0 | 9 / 9 / 9 | 264,848 / 270,735 / 268,351 (all arms) |
| W1 | 200,000 | 0.30, 0.15, 0.45 | 0 / 0 / 0 | 0 | 9 / 9 / 9 | 1,071,220 / 1,074,495 / 1,068,531 (all arms) |
| W2 | 50,000 | 0.30 | 8 / 8 / 8 | 0 | 9 / 10 / 10 | 83,437 / 91,815 / 97,971 |
| W2 | 50,000 | 0.45 | 8 / 8 / 8 | 0 | 9 / 10 / 10 | same as 0.30 |
| W2 | 50,000 | 0.15 | 9 / 9 / 9 | 1 / 1 / 1 | 9 / 10 / 10 | same as 0.30 |
| W2 | 200,000 | 0.30, 0.15, 0.45 | 32 / 32 / 32 | 0 | 9 / 10 / 9 | 91,052 / 92,880 / 69,806 (all arms) |

Merged keys differ from production only in W2 at base 50,000 under ratio 0.15 (551,844 / 552,022 / 551,952, against 481,669 / 481,647 / 481,737).

Totals for W2 across both bases: 57 compactions and 526,961 bytes copied in every arm. Rebuilds across both bases: 120 at 0.30 and 0.45, and 123 at 0.15. The increase is entirely at base 50,000 (24 to 27). At base 200,000 the count is 96 in every arm.

Confirmation seeds (W2, base 50,000) follow the same pattern. Production rebuilds are 7 / 8 / 8 and the 0.15 arm has one deletion-triggered rebuild per seed, giving 8 / 9 / 9. Compactions are 11 / 9 / 10 in both arms. Bytes copied are 113,310 / 73,770 / 116,349 in both arms.

## 4. Findings

**4.1 W1: explained.** No rebuild occurs in W1 in any arm, so no deletion trigger can fire. The ratio is read in one place (`dels_ratio` in `rust/incremental-fst/src/core.rs`, the deletion-trigger predicate in the rebuild check). With no rebuilds the three arms take the same operation path. W1 compactions occur with no rebuild at all, so they are not caused by the ratio.

**4.2 W2 at base 200,000: explained.** Every arm has 32 rebuilds per seed, all adds-triggered, with merged keys identical to production. No deletion trigger fires at any ratio. The arms follow the same path, so identical compaction totals are the expected result.

**4.3 W2 at base 50,000, ratio 0.45: explained.** Rebuilds and merged keys equal production in every seed, so the path is the same.

**4.4 W2 at base 50,000, ratio 0.15: not explained from existing records.** This arm adds one deletion-triggered rebuild per seed. Merged keys rise by 70,175, 70,375 and 70,215 (screening seeds 1, 2, 3). Yet compaction counts and bytes match production exactly in every seed, on both screening and confirmation seeds. That requires the extra rebuild to fall after the last compaction of the run, or the compactions to be unaffected by it. The records do not show which holds.

The end-of-run state is consistent with the first reading. Screening seed 1: production ends at generation 8 with 10,949 buffered records and a 136,756-byte arena. The 0.15 arm ends at generation 9 with 1,889 buffered records and a 22,636-byte arena. A late deletion rebuild would produce that state. It does not establish the ordering.

## 5. What would settle it

One per-operation lifecycle run of the W2, base 50,000, seed 1 cell at ratio 0.15, paired with the production ratio 0.30 cell, using the driver's lifecycle output. That is one new measurement. It was not run, because this investigation is limited to existing records. Whether to run it is for the scientific review to decide.

## 6. Effect on the campaign

- **Selection, gate, regret and P5 decisions do not depend on this cell.** They use the A-02 work measure (merged keys plus span moves). Arena bytes are not part of that measure.
- **Byte totals.** W1 at both bases and W2 at base 200,000 stand. W2 at base 50,000 under ratio 0.15 is provisional: 273,223 bytes copied across screening seeds 1–3, and 303,429 across confirmation seeds 101–103. The compaction counts match production, but the identity is not explained.
- The open-check statements in `PULSE-ARENA-RECLAMATION-ATLAS-V01.md` section 5, `PULSE-BYTE-PRESSURE-DISCRIMINATION-V01.md` section 5 and `PULSE-NEGATIVE-DATA-LEDGER-V01.md` N-05 are updated to match this status.

## 7. Limits

- Instrument counts only. No timing is used here.
- One run per seed, per arm.
- The per-run order of events is not recorded for P1 arms, so 4.4 cannot be closed without a new measurement (section 5).
