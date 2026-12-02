# GEN-ACQ v02 — NAKED ASCENT bounded corrective flight (OWNER:GO)

**Disposition: `GEN-ACQ-v02` FAILED one locked criterion and is preserved as measured.** It places 272 `unrelated`-tagged results in the top 10, against a target of fewer than 259 (FTS5's count). Every other target is met:

| Target | Result |
|---|---|
| Recall@10 ≥ 0.70 | 0.705 |
| nDCG@10 ≥ 0.77 | 0.808 (FTS5 0.797) |
| Warm p95 ≤ 75 µs | 27 µs |
| Historical complete-delivery regressions | 0 (V02 and G-E) |
| M05.2 positive margins | 48/48 (delivery 44/48, same as GEN) |
| Direct-pack allocations | 0 |

Under the stop condition this ends corrective hill-climbing on NEON S01. No further tuning cycle is started. Gate 4 was prepared before any v02 measurement and is not executed (§6).

This is proposed, AI-only, single-operator evidence on exposed developmental material. It is not independently reviewed, not qualified and not promoted. The prior dispositions are accepted and preserved unchanged: `GEN-ACQ-v01` FAILED, and `GEN-ACQ-v01.1` is a post-hoc diagnostic only.

## 1. Frozen policies

The three authorized changes, plus M04.2b retained from v01, were frozen before measurement in [`results/GEN_ACQ_V02_ARM_LOCK_V01.json`](results/GEN_ACQ_V02_ARM_LOCK_V01.json) (lock SHA-256 `055396dd…`).

1. **Whole-identifier transport (`COMPOUND_V02`).**
   - Each raw compound span forms one concept group, matched only by whole-identifier keys:
     - exact surface (1.00);
     - separator-normalized identity (0.95);
     - the frozen M04.1 boundary-preserving alias, which also bridges CamelCase (0.85).
   - There is no fragment credit, so siblings that share segments earn nothing for the group.
2. **VisibleOnly coverage.**
   - IDF-weighted coverage is normalized over visible groups.
   - Unmet OOV demand is reported separately.
   - A query with zero visible groups sets an explicit `zero_visible_query` counter, and no coverage is manufactured.
3. **Bounded quality-gated backfill (`TIER2_V02`).**
   - A Tier-2 candidate needs both the existential rarity condition (df/N ≤ 0.25, unchanged) and visible-IDF coverage ≥ 0.08.
   - Backfill triggers only when K1 < min(10, K_target).
   - It admits at most max(0, min(10, K_target) − K1) documents.
   - The rank key is explicit: `(tier, score, doc)`.

All new fields default to the v01 values, so v01 and v01.1 reproduce exactly. Both were re-measured in this run: 0.721 / 0.784.

## 2. Gate 2 — NEON S01 (final corrective use)

| Arm | R@10 | nDCG@10 | Top-10 slots | Relevant (precision) | Grade 0 | Unrelated tag (share) | Tier-2 top-10 (relevant) | <10 / empty | Complete sets | Rank-1 id collisions | p95 µs |
|---|---:|---:|---:|---:|---:|---:|---:|---|---|---:|---:|
| SQLite FTS5 | 0.740 | 0.797 | 400 | 110 (0.275) | 290 | 259 (64.8%) | — | 0/0 | 3/4 | 3 | 1,267† |
| QPS V2.01 | 0.597 | 0.696 | 273 | 90 (0.330) | 183 | 160 (58.6%) | — | 26/1 | 3/4 | 6 | 24† |
| GEN (frozen) | 0.594 | 0.694 | 273 | 89 (0.326) | 184 | 161 (59.0%) | — | 26/1 | 3/4 | 6 | 44 |
| v01 (FAILED) | 0.721 | 0.784 | 400 | 101 (0.253) | 299 | 270 (67.5%) | 258 (28) | 0/0 | 3/4 | 4 | 57 |
| W whole-identifier | 0.559 | 0.693 | 238 | 79 (0.332) | 159 | 143 (60.1%) | — | 28/1 | 2/4 | 3 | 40 |
| V VisibleOnly | 0.607 | 0.711 | 204 | 83 (0.407) | 121 | 97 (47.5%) | — | 36/0 | 2/4 | 5 | 24 |
| B bounded backfill | 0.691 | 0.739 | 400 | 100 (0.250) | 300 | 276 (69.0%) | 127 (11) | 0/0 | 3/4 | 6 | 41 |
| M04.2b (retained) | 0.630 | 0.739 | 299 | 95 (0.318) | 204 | 180 (60.2%) | — | 22/1 | 3/4 | 6 | 46 |
| **GEN-ACQ-v02** | **0.705** | **0.808** | 399 | 99 (0.248) | 300 | **272 (68.2%)** | 223 (19) | 1/0 | 3/4 | **1** | **27** |
| GEN-ACQ-v02+META | 0.705 | 0.808 | 399 | 99 (0.248) | 300 | 272 | 223 (19) | 1/0 | 3/4 | 1 | 34 |

p95 is the median of 11 warm sweeps (†single pass). The `unrelated` relation tag is not all non-relevance; the grade-0 column holds the broader count.

**Observations:**

- **The gains are in ranking quality, not precision.** v02 has the best nDCG of any system (0.808, above FTS5) and the fewest rank-1 identifier collisions (1). It is also the fastest GEN-ACQ arm (27 µs, versus 44 µs for frozen GEN), because VisibleOnly shrinks the scored pool. But relevant precision over returned slots (0.248) is below FTS5 (0.275) and frozen GEN (0.326). The backfill quality gate did not make Tier-2 precise: 223 Tier-2 top-10 entries, of which only 19 are relevant (8.5%).
- **Per arm:**
  - VisibleOnly alone is the cleanest arm: 47.5% unrelated, precision 0.407. It does not underfill to emptiness: 0 empty menus, 36 underfilled.
  - Bounded backfill alone fills the surface at the same precision cost as v01's backfill.
  - Whole-identifier transport alone lowers recall (0.559) but cuts identifier collisions.
- **Per query (v02 vs GEN):** 11 queries improve, and 3 regress: Q29 and Q30 (identifier cross-notation) and Q37 (complementary).
- **Ceilings:**
  - Acquisition touches 0.941 of the recall ceiling.
  - Admission keeps 0.705, and ranking loses nothing after admission (0.705).
  - **Admission is binding again**, with 23.6 pp lost between touched and admitted.
- **Precision ceiling on S01:** with all 400 top-10 slots filled, the oracle minimum is 203 `unrelated`-tagged entries and the maximum relevant count is 161. The target is attainable in principle; v02 misses it by 14 entries.
- **Hyphenated-compound queries (19 in S01), recall@10:**

  | Arm | Recall@10 |
  |---|---:|
  | GEN | 0.664 |
  | W alone | 0.589 |
  | v02 | 0.766 |

  Removing fragment credit costs hyphenated recall on its own; the composite recovers it through VisibleOnly and backfill. **V02, G-E and the unobservable packet contain no hyphenated-compound queries**, so the historical hyphenated-query delivery check outside S01 is vacuous (n = 0).

## 3. Gate 3 — structural preservation (LegacyForMenuDepth, as in historical parity)

| Candidate | V02 (1,200): complete / regressions | G-E (144): complete / regressions | Role-swap: delivery; positive margins | Multi-witness complementary: V02; G-E |
|---|---|---|---|---|
| W | 904 / 0 | 135 / 0 | 44/48; 48/48 | 144/144; 39/48 (= GEN) |
| V | 904 / 0 | 135 / 0 | 44/48; 48/48 | 144/144; 39/48 |
| B | 904 / 0 | 135 / 0 | 44/48; 48/48 | 144/144; 39/48 |
| **GEN-ACQ-v02** | **904 / 0** | **135 / 0** | **44/48; 48/48 (0 lost)** | **144/144; 39/48 (0 lost)** |
| GEN-ACQ-v02+META | 904 / 0 | 135 / 0 | 44/48; 48/48 | 144/144; 39/48 |

Removing fragment credit eliminates all 15 G-E sibling-identifier regressions and the 24 V02 CamelCase regressions. The G-E complementary second witnesses are retained (39/48, identical to frozen GEN).

**Corpus-absent and insufficient behaviour:**

- **Tier-2 never fires on insufficient queries:** across the 240 V02 and 16 unobservable `outcome_insufficient` queries, no Tier-2 entries appear. Menus were already non-empty for frozen GEN on all 256.
- **More zero-overlap queries return results:** on the 24 zero-overlap controls, non-empty menus rise from 4 (GEN) to 7 (v02). Isolated V and B each give 6, and W alone stays at 4. These are retrieval results, not answers; backfill provenance is reported.

## 4. Gate 1 — invariants

- **Historical parity:** 7,200/7,200 (six frozen profiles; `tests/historical_parity.rs` unmodified). `src/engine.rs` and `src/pack_eval.rs` keep their frozen hashes.
- **Gate tests:** 11 pass, including the 3 new for v02:
  - siblings blocked and the CamelCase bridge kept;
  - zero-visible queries manufacture nothing (`zero_visible_query = 1`, `U_OOV` > 0.99);
  - backfill stays bounded by max(0, 10 − K1) and tier-ordered on all 1,200 V02 queries.
- **Unit tests:** 16 pass. `cargo fmt --check` is clean.
- **Allocation (v02):**
  - Direct-pack allocations: 0.
  - Warm scratch capacity is stable across 11 sweeps.
  - Controls: positive 1, free 0.
  - Whole-query allocations: 70.3 calls / 2,942 B per query, identical to GEN.
- **Telemetry:** `StageTelemetry` is 512 B, exactly at the 512 B ceiling (compile-time assertion). Two counters were added: `zero_visible_query` and `backfill_quality_suppressed`. **No telemetry headroom remains** for further counters without restructuring.

## 5. Remaining boundaries

1. **Precision of the filled decision surface.** This is the only failed criterion. Tier-1 evidence under VisibleOnly is clean (precision 0.407), but filling the top 10 from Tier 2 brings in mostly unrelated material. Neither existential rarity nor a visible-coverage floor of 0.08 separates relevant from unrelated below-floor documents. The 14-entry gap to FTS5 is entirely backfill content.
2. **Admission.** 23.6 pp of the recall ceiling is touched but not admitted. Backfill recovers recall only by trading precision.
3. **Directional and complementary strata stay weakest:** reversed-role recall 0.56, complementary nDCG 0.70.
4. **Telemetry budget is exhausted** at 512 B.

These are reported, not acted on. The owner's stop condition rules out another tuning cycle on S01.

## 6. Gate 4 preparation (independent of v02 outcomes)

Prepared and receipted at `2026-11-30T05:47:06Z`, before any v02 result existed. Files are in [`gate4/`](gate4/), receipt [`gate4/GATE4_PREPARATION_RECEIPT_V01.json`](gate4/GATE4_PREPARATION_RECEIPT_V01.json).

**Prepared:**

- **Protocol** (`GATE4_FRESH_EVALUATION_PROTOCOL_V01.md`). It fixes:
  - question categories and quotas: 48 questions across answerable, corpus-absent, ambiguous, complementary, directional and revision-sensitive;
  - exhaustive judging with the S01 rubric;
  - systems: FTS5, QPS, GEN, the authorized GEN-ACQ composite, and scoped hybrid only if a corpus-scoped endpoint exists;
  - matched resources, metrics and paired bootstrap CIs;
  - no-tuning and score-once rules.
- **Corpus, frozen:** `gate4_corpus_v01.json`, 183 workspace excerpts from 48 files in 36 directories, SHA-256 `4d4699c4…`.
  - It excludes every S01 origin directory, all GENESIS-GEN and NEON development folders, protected, custody, sealed and credential material, and credential-like text.
  - Four revision families are seeded.
  - The builder printed counts and hashes only; I did not read excerpt text.
- **Validator:** `freeze_gate4.py` checks quotas, observability labels, exhaustive unique judgments (8,784 pairs), that corpus-absent questions have no relevant excerpt, and the presence of two raw annotations and an honest review label. It refuses to freeze until all of these hold, and it does now.

**Not done; each needs someone other than me:**

- Owner confirmation that these workspace excerpts count as *authorized open-Library material*.
- Independent question authoring and two blind exhaustive annotations. I designed the operators under test, so I should not author or judge.
- The freeze itself, then owner authorization naming the GEN-ACQ composite to evaluate.
- Extending the Gate-2 harness to read the Gate-4 files. This is a mechanical change, deferred until authorization.

## 7. Library registration

**Pending, not performed.** This session has no Worker write route. [`scripts/Register-GenAcqV01Evidence.ps1`](scripts/Register-GenAcqV01Evidence.ps1) now also lists the v02 lock, results, report, artifact index and the Gate-4 preparation files, with v02 kept as its own attempt. Hashes are in [`results/GEN_ACQ_V02_ARTIFACT_INDEX_V01.json`](results/GEN_ACQ_V02_ARTIFACT_INDEX_V01.json).
