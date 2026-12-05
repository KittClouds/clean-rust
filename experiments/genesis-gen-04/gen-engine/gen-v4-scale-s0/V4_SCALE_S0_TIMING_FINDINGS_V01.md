# GEN-V4-SCALE-S0-A: timing residual reconciliation (findings)

**Status:** S0-A complete for R23, all five arms, all 60 queries.
**Disposition:** `TIMING_RESIDUAL_RECONCILED`
**Scope:** measurement integrity only. No retrieval behaviour was changed. Canonical `gen-engine/src/` was not modified.

## 1. The residual

| Arm | Correctness (verifier, titled) | Timing harness (historical) | Residual |
|---|---:|---:|---:|
| A0 V3-A, depth 10 | 590 | 590 | 0 |
| A1 V3-AB, depth 24 | 1,414 | 1,401 | 13 |
| A2 exhaustive | 3,268 | 3,017 | 251 |
| A3 competitive top-10 | 1,452 | 1,466 | -14 |
| A4 competitive top-24 | 2,522 | 2,403 | 119 |

Sum of counts is over the 59 non-refused queries. Q43 is refused with `QueryTooLarge` in both harnesses and contributes 0 to each total.

## 2. Cause

**Cause: `INPUT_DIFFERENCE`.** The timing harness indexed R23 with an empty `title` for every document.

- Timing harness: `src/bin/v4_01b_timing.rs:156-159` builds `PassageRecord { title: String::new(), ... }`, and `:345` passes only `d["text"]`.
- Correctness verifier: `src/bin/v4_01b_verify.rs:64-74` reads `d["title"]`.
- The R23 corpus file (`G4V2_CORPUS_V01.json`) has a non-empty title on all 200 documents.

Titles feed the multi-field lexical index (`title_weight = 2.0`, `engine.rs:70`, and the `multi_field` branch of `direct_runtime.rs:738-743` and `:865-867`). Dropping them changes the touched, eligible and admitted inventory and therefore the candidate counts.

## 3. Evidence

All runs use the same engine code (`gen_engine`, source identity `a71af90d…` for the V4-01B tree, byte-identical to the S0 audit copy before the diagnostic was added).

| Variant | Input | Protocol | A0 | A1 | A2 | A3 | A4 |
|---|---|---|---:|---:|---:|---:|---:|
| `verify_titled` | titled | verifier (audit on, one pass) | 590 | 1,414 | 3,268 | 1,452 | 2,522 |
| `timing_untitled` | untitled | timing replica (warm-up, 5x31 sweeps, counting pass) | 590 | 1,401 | 3,017 | 1,466 | 2,403 |
| `timing_titled` | titled | timing replica | 590 | 1,414 | 3,268 | 1,452 | 2,522 |
| `verify_untitled` | untitled | verifier | 590 | 1,401 | 3,017 | 1,466 | 2,403 |
| `fresh_titled` | titled | fresh workspace per query | 590 | 1,414 | 3,268 | 1,452 | 2,522 |
| `fresh_untitled` | untitled | fresh workspace per query | 590 | 1,401 | 3,017 | 1,466 | 2,403 |

Per-query checks (59 queries, every arm):

- Timing-replica counts and candidate snapshots are identical to the verifier's on the same input, for all 59 queries and all arms. This rules out execution-protocol and state-history effects (warm-up, `end_to_end`, rotated sweeps).
- Fresh-workspace runs are identical to persistent-workspace runs, so there is no cross-query state leakage.
- Titled and untitled inventories (touched, eligible, admitted) differ in 59 of 59 queries. That is the input effect.
- Counter identities hold per query: `candidate_count == snapshot length`, `audit.evaluated == candidate_count` (A2), and `cert.evaluated == candidate_count` (A3, A4). No mismatches.
- A0's count is exactly 10 per admitted query (structural depth 10), so it does not move with the input. That is why A0 matches.

## 4. Classification (directive categories)

| Category | Finding |
|---|---|
| `COUNTER_SEMANTICS` | Not involved. The two counters are identical per query. |
| `INPUT_DIFFERENCE` | **Cause of all four non-zero residuals.** Title field dropped in the timing harness. |
| `CONFIGURATION_DIFFERENCE` | None found. Profiles, depths, capacity, menu and delivery settings match. |
| `STRUCTURAL_FILTERING` | Not involved. |
| `EXECUTION_PATH_DIFFERENCE` | Not involved for counts. The protocols differ, but reproduce each other exactly on equal input. |
| `IMPLEMENTATION_DEFECT` | The loader in the timing harness is a defect against its stated purpose ("identical to the developmental runs" in the corpus, the correctness battery and the R23 corpus). It does not affect the engine. |
| `UNRESOLVED` | None. |

## 5. What this changes in the record

1. **The R23 latency results were measured on a title-stripped index.** The V4-01B timing figures (for example the R23 top-10 latency gain of about 29 percent) describe that index variant. Exactness results were measured on the titled corpus. Any R23 latency statement must say which index it used.
2. The directive's "known discrepancies" are not evidence of a scheduler, loader, hard-filter or counter defect. Counts agree under the same input.
3. The historical timing JSON and correctness JSON are not rewritten. This record adds the reconciliation.

## 6. Limitations

- Counts are reconciled. Per-candidate identity lists are not in the timing artifact (it stores only counts); they are reconstructed here for the verifier and the replica, and are in the raw file.
- The timing replica reproduces the historical counts exactly, but this does not re-measure latency. No timing run was performed under S0-A.
- `structurally_scored` in the historical JSON counts post-hard-filter survivors in `pool_scored`. It is not the number of structural attempts. Attempts and hard-filter exclusions are not exported by either harness for A2. S0-C addresses this.

## 7. Artifacts

- `V4_SCALE_S0_TIMING_IDENTITY_V01.json`: source, executable and toolchain identities, plus the item-by-item comparison.
- `V4_SCALE_S0_TIMING_RECONCILIATION_V01.json`: aggregate residuals, per-query comparison counts, protocol tests, implication.
- `V4_SCALE_S0_TIMING_PER_QUERY_V01.json`: 60-row table (candidate counts, digests, inventories, titled and untitled).
- `raw/s0a_reconcile_r23.json`: raw per-query output of all six variants (sha256 `7b590e92…`).
- `diagnostics/s0_reconcile.rs`: the measurement-only binary (sha256 `c92d1c52…`), built in `gen-engine-scale-s0-bound-audit` with the existing public API only.
- `s0a_build_timing_reconciliation.py`: reproduces the three JSON artifacts from the raw file.

Disposition: **TIMING_RESIDUAL_RECONCILED.** The residuals are explained by one input difference, verified per query.
