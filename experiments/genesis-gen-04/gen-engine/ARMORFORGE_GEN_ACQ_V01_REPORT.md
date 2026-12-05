# GEN Engineering Flight 01 · NAKED ASCENT — GEN-ACQ v01 report

**Disposition:** `GEN-ACQ v01` is implemented as an isolated, default-off descendant of frozen GEN inside `gen_engine`. The six frozen profiles still reproduce GEN-03 bit-for-bit (7,200/7,200). On the exposed NEON S01 instrument the registered composite reaches **Recall@10 0.721 / nDCG@10 0.784** (frozen GEN 0.594 / 0.694; FTS5 0.740 / 0.797).

It **fails** two locked criteria:

- **Gate 3:** 24 V02 and 15 G-E delivery regressions versus frozen GEN.
- **Precision:** the top-10 unrelated-result count exceeds FTS5 (270 vs 259).

A separately named post-hoc candidate, `GEN-ACQ-v01.1`, removes all 24 V02 regressions. The 15 G-E regressions remain; they trace to a design weakness in M04.1b's fragment channel.

This is proposed, AI-only, single-operator engineering evidence on previously exposed material. It is not independently reviewed, not qualified, and not a production or QPS change.

Inputs: the Scientist 2 minimal specification, plus the Scientist 1 technical amendment. Where the two conflict, the amendment wins. Arms, metrics and the composite were frozen before Gate 2 in [`results/GEN_ACQ_V01_ARM_LOCK_V01.json`](results/GEN_ACQ_V01_ARM_LOCK_V01.json).

## 1. What was built

| File | Change |
|---|---|
| `src/acq_v01.rs` (new) | `AcqV01Config` arm surface; OOV policies; allocation-free inflection key; raw-span compound detector and `cs:`/`cx:` keys; token scanner aligned with `tokenize_qps_exact`; 7 unit tests |
| `src/direct_runtime.rs` | GEN-ACQ branch behind `Option<AcqV01Config>`: auxiliary stem and compound channels, concept-group construction, M07.1a weights, additive fragment accumulation, Tier-2 backfill, explicit `(tier, score, doc)` rank key, read-only diagnostics. The frozen path is unchanged (parity below). |
| `src/pipeline.rs` | `GenEngine::build_acq`; planned menu depth passed to Stage 1; `candidate_tiers_into`, `acq_counters`, `touched_coverage_into`, `group_count` |
| `src/telemetry.rs` | 40-byte `AcqCounters` appended to `StageTelemetry` (now 504 B, with a compile-time `<= 512` assertion) and the `Acquisition` event |
| `tests/acq_v01_gates.rs` (new) | 8 Gate-1 invariant tests |
| `src/bin/gen_acq_v01_bench.rs` (new) | Gates 1–3 harness, with an append-only guard and a `--posthoc` mode |
| `examples/ge_regression_probe.rs` (new) | Read-only probe used for the G-E diagnosis |

Containment:

- `FrozenProfile` is unchanged (still six variants), so `tests/historical_parity.rs` is untouched.
- `src/engine.rs` (`6a207132…`) and `src/pack_eval.rs` (`80a9e12c…`) are byte-identical to their frozen hashes.
- No new crates, no global allocator in the library, no neural or external channels.
- M01.3 menu selection and packing are unchanged.

## 2. Amendment corrections as implemented

| Scientist 1 correction | Implementation |
|---|---|
| 1. OOV penalty | Three denominator policies (`MaxOov`, `CappedOov` = min(ln(1+2N), mean visible weight), `VisibleOnly`). `U_OOV` is reported per query at the ln(1+2N) weight. |
| 2. Existential rarity | Eligibility is `min over hit groups of df(e*_g)/N <= 0.25`. Tested: rare identifier plus `the` is admitted; stopword-only evidence is suppressed. |
| 3. Structural tier ordering | Explicit `(tier, score, doc)` key with no score rescaling. Tier-2 candidates keep their natural `L·C^p` score. M01.3 and packing are unchanged, and their interaction is measured (§4). |
| 4. Symmetric morphology (`M04.2b`) | Changed and unchanged eligible tokens share one key space, with `MaxImpact` and `LiteralFirst` both measured. Historical M04.2 is preserved. Protection uses raw source spans. |
| 5. Compound identity before tokenization | Raw-span detector. Each span becomes one concept group replacing its fragment groups. Separator-preserving surface key (q 1.00), separator-normalized identity key (0.95), and additive fragments capped at 0.85 in total. |
| 6. Stage sequence preserved | Positional coherence still runs after pool selection, for Tier 1 and Tier 2 alike. |
| 7. Backfill is not abstention | Tier provenance is reported everywhere. Insufficient and zero-overlap behaviour is measured separately (§5). |

## 3. Inventory and oracle ceilings

Scientist 1's inventory reproduces from the V01 artifact:

- GEN has 26/40 underfilled queries, 3 full menus, 273 returned top-10 entries and 358 menu entries, against FTS5's 0, 40, 400 and 960.
- Top-10 `unrelated`-tagged entries are 161/273 (59.0%) for GEN and 259/400 (64.75%) for FTS5.
- `unrelated` is a relation tag, not grade 0. The broader grade-0 counts are 184 and 290.

Recall@10 oracle ceilings (macro; `min(10, n_stage)/R`):

| System | Touched (acquisition) | Admitted (pool) | Top-10 (ranking) | Delivered |
|---|---:|---:|---:|---:|
| SQLite FTS5 (top-24) | 0.903 | 0.903 | 0.740 | 0.903 |
| GEN (frozen) | **0.953** | **0.613** | 0.594 | 0.613 |
| C1 floor = 0 | 0.953 | 0.953 | 0.683 | 0.846 |
| GEN-ACQ-v01 | 0.959 | 0.868 | 0.721 | 0.868 |

Frozen GEN already touches more relevant evidence than FTS5's top 24. It loses **34 points at admission**, which confirms the starvation diagnosis. GEN-ACQ-v01 recovers 25.5 points of admission. Its binding boundary is now **ranking** (0.868 admitted → 0.721 in the top 10).

## 4. Gate 2 — exposed NEON S01 (150 docs, 40 queries)

| Arm | R@10 | nDCG@10 | Top-10 slots | Unrelated (share) | Relevant precision | <10 / empty / 24 | Tier-2 in top-10 (relevant) | Rank-1 identifier collisions | p95 µs* |
|---|---:|---:|---:|---:|---:|---|---:|---:|---:|
| SQLite FTS5 | 0.740 | 0.797 | 400 | 259 (64.8%) | 0.275 | 0/0/40 | — | 3 | 745 |
| Canonical QPS V2.01 | 0.597 | 0.696 | 273 | 160 (58.6%) | 0.330 | 26/1/3 | — | 6 | 38 |
| GEN (frozen) | 0.594 | 0.694 | 273 | 161 (59.0%) | 0.326 | 26/1/3 | — | 6 | 53 |
| GEN parent via descendant | 0.594 | 0.694 | 273 | 161 | 0.326 | 26/1/3 | — | 6 | 42 |
| C1 floor = 0 | 0.683 | 0.736 | 400 | 276 (69.0%) | 0.247 | 0/0/39 | — | 6 | 114 |
| C2 floor = 0, p = 0 | 0.697 | 0.756 | 400 | 273 (68.3%) | 0.245 | 0/0/39 | — | 5 | 116 |
| M07.1a MaxOov | 0.521 | 0.646 | 135 | 47 (34.8%) | 0.504 | 38/4/0 | — | 5 | 24 |
| M07.1a CappedOov | 0.535 | 0.654 | 156 | 63 (40.4%) | 0.468 | 38/4/0 | — | 5 | 23 |
| M07.1a VisibleOnly | 0.607 | 0.711 | 204 | 97 (47.5%) | 0.407 | 36/0/0 | — | 5 | 26 |
| M07.1b | 0.683 | 0.736 | 400 | 276 | 0.247 | 0/0/39 | 132 (10) | 6 | 66 |
| M04.2b MaxImpact | 0.630 | 0.739 | 299 | 180 | 0.318 | 22/1/3 | — | 6 | 55 |
| M04.2b LiteralFirst | 0.630 | 0.736 | 299 | 180 | 0.318 | 22/1/3 | — | 6 | 60 |
| M04.1b | 0.580 | 0.704 | 262 | 159 | 0.317 | 27/1/3 | — | 3 | 49 |
| L1 +M07.1a | 0.521 | 0.646 | 135 | 47 | 0.504 | 38/4/0 | — | 5 | 24 |
| L2 +M07.1b | 0.706 | 0.753 | 400 | 271 | 0.253 | 0/0/39 | 268 (33) | 5 | 61 |
| L3 +M04.2b | 0.731 | 0.776 | 400 | 267 | 0.258 | 0/0/40 | 246 (28) | 5 | 56 |
| **GEN-ACQ-v01** (L4) | **0.721** | **0.784** | 400 | **270 (67.5%)** | 0.253 | 0/0/40 | 258 (28) | 4 | **64** |
| GEN-ACQ-v01+META | 0.721 | 0.785 | 400 | 270 | 0.253 | 0/0/40 | 258 (28) | 4 | 76 |
| F1110 (no M07.1a) | 0.691 | 0.795 | 400 | 272 | 0.250 | 0/0/40 | 121 (11) | 3 | 58 |

\*Warm per-query p95: median of 11 sweeps of 40 queries (FTS5 and QPS use a single pass). Timings are noisy on this host. Frozen GEN measured 53 µs here and 45.7 µs in ARMORFORGE V01. A re-measurement of GEN-ACQ-v01 in the post-hoc run gave 49.9 µs.

Index footprint:

- GEN: 302 KB.
- GEN-ACQ-v01: 512 KB (stem +130 KB, compound +80 KB).
- Build: 7–10 ms.

Findings:

1. **The admission floor is the dominant restriction.** M07.1b alone (+8.9 pp recall) reproduces the floor-0 control exactly. Removing the coverage exponent adds 1.4 pp more. The factorial main effects are M07.1b +12.9 pp recall and +7.4 pp nDCG, against +2.8/+3.3 for M04.2b, −1.1/+1.2 for M04.1b, and −2.3/−2.8 for M07.1a.
2. **Correction 1 is confirmed.** MaxOov IDF coverage *alone* lowers recall (0.594 → 0.521) and leaves 4 menus empty: one unknown word dominates the denominator.
   - It is also the cleanest arm by far: 34.8% unrelated, relevant precision 0.504.
   - VisibleOnly is the only IDF policy that raises recall alone (0.607).
   - With backfill, M07.1a becomes useful (M07.1a × M07.1b interaction +5.0 pp recall), because Tier-2 recovers what it excludes.
3. **Most of the recall gain comes from backfill, at a precision cost.** In the composite, 258 of 400 top-10 entries are Tier-2. Only 28 of those 258 are relevant, and 230 are grade 0. Tier 1 admits just 145 documents in total across 40 queries. The composite's unrelated share (67.5%) is worse than FTS5's (64.8%) and GEN's (59.0%), so **GEN's cleanliness advantage is not preserved.**
4. **Tier interaction with the unchanged stages.** The rank key keeps Tier 2 behind Tier 1 in the scored pool. This is tested on every V02 query and on a synthetic corpus, and holds by construction elsewhere. M01.3 still picks by its own objective, and because Tier 1 is small, most of the menu is Tier 2.
5. **Morphology.** M04.2b is +3.6 pp recall alone. `LiteralFirst` and `MaxImpact` are equal on recall; MaxImpact is +0.003 nDCG. Max-impact reversals (inflection displacing a literal) occurred 25 times in the composite.
6. **Compound identity** reduces rank-1 identifier collisions (6 → 3 alone, 4 in the composite) and raises identifier-stratum nDCG (0.75 → 0.85). Alone it costs recall in ordinary and low-overlap strata.
7. **Per query (composite vs GEN):** 11 queries improve recall, 2 regress (Q29 identifier, Q37 complementary), and Q06 is no longer empty. Q06 has judged-relevant evidence, so it is not an artificial fill.

## 5. Gate 3 — structural preservation (LegacyForMenuDepth, as in historical parity)

| Candidate | Packet set | Parent complete | Candidate complete | Regressions | Improvements | Role-swap (M05.2 adversarial) |
|---|---|---:|---:|---:|---:|---|
| GEN-ACQ-v01 | V02 (1,200) | 904 | 880 | **24** | 0 | delivery 44/48 → 44/48; positive margins 48/48 → 48/48 |
| GEN-ACQ-v01 | G-E (144) | 135 | 120 | **15** | 0 | — |
| GEN-ACQ-v01+META | V02 (1,200) | 904 | 904 | 0 | 0 | 44/48; 48/48 |
| GEN-ACQ-v01+META | G-E (144) | 135 | 120 | **15** | 0 | — |
| GEN-ACQ-v01.1 *(post-hoc)* | V02 (1,200) | 904 | 904 | 0 | 0 | 44/48; 48/48 |
| GEN-ACQ-v01.1 *(post-hoc)* | G-E (144) | 135 | 120 | **15** | 0 | — |

Correction to the lock note: the role-swap subset's target-minus-foil pool margins are 48/48 positive for both frozen GEN and every candidate. The specification's "48/48" was correct as a margin count; 44/48 is the delivery count.

**Attribution:** isolated M07.1a, M07.1b and M04.2b each have 0 regressions on V02 and G-E. Isolated M04.1b reproduces all 24 + 15. Diagnosis:

- **V02 — defect.** All 24 regressions are `M06.1_composition` queries such as `sensor00104_unit … as_of_…`, whose witness spells the identifier `sensor00104Unit`. M04.1b's concept group dropped the frozen M04.1 alias, which is what bridged CamelCase notation. The witness lost to the foil `sensor00104`, which still earned fragment credit.
- **G-E — design weakness.** All 15 are G3 cross-axis compositions, for example `subsea_node_0_0 sonar_link epoch_5 acoustic_beacon`. Near-miss siblings (`subsea-node-0-1` … `0-6`) now earn 3 of 4 fragment credits and score 7.45, against 3.32 for the complementary second witness. That pushes the witness out of the 24-item menu.
  - In frozen GEN, an underscore query token had no fragment-level matching at all, so this channel is new scattered-overlap credit.
  - A second defect also counted repeated segments (`0`, `0`) twice.

**Post-hoc `GEN-ACQ-v01.1`** ([`results/GEN_ACQ_V01_POSTHOC_DIAGNOSTIC_V01.json`](results/GEN_ACQ_V01_POSTHOC_DIAGNOSTIC_V01.json)):

- What it changes: it applies the two defect corrections only (`M04.1b-r1`: keep the M04.1 alias inside compound groups, and credit each distinct fragment once). Quality values are unchanged.
- V02: regressions 24 → 0.
- G-E: still 15.
- S01: unchanged (0.721 / 0.784).
- Labelling: it was defined after observing the failure and does not change the v01 verdict.
- v01 itself was re-measured after the code change and reproduced exactly.

**Abstention (correction 7):**

- On the 16 `outcome_insufficient` queries in the unobservable packet, and the 240 in V02, no candidate placed any Tier-2 entry.
- On the 24 zero-overlap controls, non-empty menus rise from 4 (GEN) to 7 (v01, v01.1). Isolated M04.1b-r1 stays at 4, so the increase comes from the other operators.
- Backfill provenance is explicit; these entries are not treated as answers.

## 6. Gate 1 — invariants

- **Historical parity:** 7,200/7,200 across six frozen profiles (`tests/historical_parity.rs`, unmodified).
- **Descendant surface:** with every operator disabled, it reproduces frozen GEN and GEN+META on all 1,200 V02 queries each (2,400/2,400: pool scores and order, menu, packed IDs, completeness, bytes).
- **Tier order:** Tier 2 never precedes Tier 1 in the rank key (all V02 queries plus a backfill-forcing synthetic corpus).
- **Rarity:** the condition is existential, and stopword-only evidence is suppressed. Synthetic test: 0 backfilled, 8 suppressed, `U_OOV` > 0.9.
- **Segment boundaries:** `a_bc` vs `ab_c` resolve correctly in both orientations, with a positive target-minus-foil margin.
- **Contiguous identity outranks scattered overlap:** hyphen and underscore forms of `checkpoint-seal-v3` both rank above `checkpoint-init-v3 … seal`.
- **Protected identifiers** (`FastDocGuardIndex`, `checkpoint_seal_v3`, `L14_conv`, `v2_01`, CamelCase, digits) are never inflected. `LiteralFirst` never displaces a literal.
- **Allocation:**
  - Direct-pack allocations: 0 for GEN and GEN-ACQ-v01.
  - Warm scratch capacity is stable across 11 sweeps for every arm.
  - Controls: positive 1, free 0.
  - Whole-query allocations are identical for GEN and GEN-ACQ-v01 (70.3 calls / 2,942 B per query, inherited from tokenization and the alias parser).
- **Telemetry:** 504 B ≤ 512 B. The specification anticipated 488 B; the counters were widened to 10 fields.
- **Verification:** `cargo fmt --check` clean; 16 unit + 8 gate + 1 parity tests pass; release build clean apart from the pre-existing dead-code warning in frozen `engine.rs`.

## 7. Engineering targets (exploratory, not predicted)

| Target | Result | Status |
|---|---|---|
| Recall@10 ≥ 0.70 | 0.721 | met (exposed development material) |
| nDCG@10 ≥ 0.77 | 0.784 | met (exposed development material) |
| Warm p95 ≤ 75 µs | 64 µs (re-measured 50 µs); +META 76 µs | met for v01; borderline for +META |
| Unrelated top-10 < 259 (FTS5) | 270 | **not met** |
| Empty menus 1 → 0 without artificial filling | 0, and Q06 has judged evidence | met |
| 0 Gate-3 delivery regressions | 24 V02 + 15 G-E (v01); 0 + 15 (v01.1 post-hoc) | **not met** |
| Historical parity, allocation, telemetry | all pass | met |

The 8–10 pp and 55–65 µs forecasts were not adopted as predictions.

## 8. Remaining ceiling and first failing boundaries

1. **Structural preservation** is the first failing gate. It is entirely M04.1b, and once the two defects are corrected it is entirely the scattered-fragment channel: near-miss sibling identifiers displace complementary evidence from the menu.
2. **Precision** is the second failing criterion. The recall gain is carried by Tier-2 backfill, whose top-10 entries are 11% relevant. Bounded backfill fills the decision surface but does not discriminate within it.
3. **On S01 the binding retrieval boundary is now ranking.** 86.8% of the recall ceiling is admitted, 72.1% reaches the top 10. Acquisition is not binding: 95.9% of relevant evidence is touched.

## 9. Deviations and limitations

- **Derivational suffixes:** `-ly`/`-ally` stripping from Scientist 2's rule list was omitted to avoid over-stemming. Inflection only.
- **Tier-2 ordering:** Tier-2 candidates rank by `L·C^p`, not Scientist 2's `L·(1+0.5·Coh_lite)` (correction 6).
- **Legacy pool cap:** in GEN-ACQ it is keyed on the raw token count, not the collapsed group count.
- **Sequencing:** operator code was written before the oracle-ceiling and control runs. All three ran in one Gate-2 pass after the lock. No operator quality had been measured before the lock (see the lock's `sequencing_note`).
- **Gate 2 instrument:**
  - S01 is exposed developmental material with no corpus-absent partition.
  - Its frozen judgments carry annotator provenance from the instrument. I did not re-examine how they were adjudicated.
  - Nothing in this flight was reviewed by a human.
- **Fresh validation:** a fresh, unexposed open-Library set with an A2 partition (Gate 4) remains a separate, future evaluation.

## 10. Library registration

**Registration is pending; it has not happened.** This session had no Worker write route; the read-only Phoenix connection must not be used for writes.

- The dry-run-by-default script [`scripts/Register-GenAcqV01Evidence.ps1`](scripts/Register-GenAcqV01Evidence.ps1) reads credentials only from the environment and prints SHA-256 hashes.
- The artifact list and hashes are in [`results/GEN_ACQ_V01_ARTIFACT_INDEX_V01.json`](results/GEN_ACQ_V01_ARTIFACT_INDEX_V01.json).
- Suggested fresh run key: `research:run:gen-acq-v01:naked-ascent-flight-01:<UTC timestamp>`. Check `graph_get_node` first, because V02 can overwrite keys.
- The failed v01 composite and the post-hoc v01.1 must be registered as separate attempts. Neither replaces the other.
