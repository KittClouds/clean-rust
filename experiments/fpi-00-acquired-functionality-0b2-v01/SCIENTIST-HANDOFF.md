# FPI-00 · Stage 0B.2A Scientist Handoff — Frozen Learning-Mechanism Transfer

- **Campaign:** `fpi-00-acquired-functionality-0b2-v01` (`0B.2A_FROZEN_TRANSFER`)
- **Science Lead:** Scientist 1 · **Operator:** Antigravity
- **Authorization Executed:** `FROZEN_DEVELOPMENTAL_TRANSFER_ONLY` · **Qualification:** `HOLD`
- **Recommended Disposition (`proposed`):** **`PASS_STAGE_0B2A_PROPOSED_POSITIVE_FROZEN_TRANSFER_WITH_EXPLICIT_CALIBRATION_AND_DELAY_LIMITS`** ([`STAGE-0B2A-DISPOSITION.json`](file:///C:/code%20land/clean-rust/experiments/fpi-00-acquired-functionality-0b2-v01/STAGE-0B2A-DISPOSITION.json))

---

## 1. Executive Scientific Answer

> **Does the learned plasticity mechanism from Stage `0B.1` generalize beyond the environments in which its slow weights were trained, without retraining?**

**Yes on primary structural (`A1`), experience-distribution (`A2`), lexical (`A0`), and correspondence (`A4`) axes — with quantified calibration (`A1 vs B8`) and long-delay (`A3` `Lag12`) limits, plus a sharp causal finding that dynamic plasticity is required after shifts (`CI-02a < ZeroP`).**

Across **`3,024` fresh worlds (`207,360` evaluation events across `12` independent generator clusters)**, evaluating all **`34` untouched Stage `0B.1` checkpoints (`SHA-256` `34/34` verified before and after run, `0` lexical overlap with `63` prior words)** in a single clean orchestration (`1,173.703 / 2,400.0 CPU-s`, `0` retries):

| Arm (`W64 s20261204` / `s20261205`) | `ALL` Acc / NLL | `A1_GRAPH_STRUCT` Acc / NLL | `A2_EXPERIENCE_DIST` Acc / NLL | `A3_SCHED_FACTOR` Acc / NLL | `A0` / `A4` NLL |
|---|---|---|---|---|---|
| `PublicHistorySolver_0B2A_Prior` *(Ceiling)* | `0.94581 / 0.18466` | `0.94488 / 0.18348` | `0.95849 / 0.13686` | `0.94390 / 0.23021` | `0.20802` / `0.21797` |
| `B8_PublicBayesFilter` *(Bayesian)* | `0.82095 / 0.49070` | `0.77563 / 0.55373` | `0.86260 / 0.42874` | `0.75448 / 0.59142` | `0.47848` / `0.48055` |
| `R1_Addressable_Fixed_GRU_W64` (`s0`/`s1`) | `0.8067 / 0.5386` · `0.8042 / 0.5540` | `0.7197 / 0.7836` · `0.7165 / 0.8143` | `0.8113 / 0.6069` · `0.8037 / 0.6366` | `0.7820 / 0.5804` · `0.7832 / 0.5845` | `0.337–0.339` / `0.331–0.335` |
| `CMM_Ctrl_T4_W64` (`s0`/`s1`) | `0.8508 / 0.4520` · `0.8491 / 0.4501` | `0.8037 / 0.6138` · `0.7991 / 0.6203` | `0.8522 / 0.4546` · `0.8517 / 0.4437` | `0.8045 / 0.5929` · `0.8042 / 0.5826` | `0.320–0.324` / `0.312–0.318` |
| `CMM_MatchedFixedP_T4_W64` (`s0`/`s1`) | `0.8507 / 0.4425` · `0.8439 / 0.4672` | `0.8033 / 0.5950` · `0.7948 / 0.6298` | `0.8528 / 0.4451` · `0.8460 / 0.4844` | `0.8036 / 0.5726` · `0.7987 / 0.5936` | `0.318–0.328` / `0.312–0.317` |
| **`PlasticCTM_FastP_T4_W64`** (`s0`/`s1`) | **`0.8696 / 0.3910` · `0.8642 / 0.3997`** | **`0.8168 / 0.5752` · `0.8111 / 0.5782`** | **`0.8792 / 0.3637` · `0.8737 / 0.3684`** | **`0.8220 / 0.5281` · `0.8110 / 0.5556`** | **`0.280–0.288` / `0.266–0.275`** |
| **`PlasticCTM_FastP_T4_W32`** (`s0`/`s1`) | **`0.8508 / 0.4226` · `0.8456 / 0.4319`** | **`0.7916 / 0.6089` · `0.7838 / 0.6230`** | **`0.8671 / 0.3725` · `0.8619 / 0.3832`** | **`0.7967 / 0.5725` · `0.7868 / 0.5939`** | **`0.323–0.326` / `0.317–0.317`** |

- **`A2_EXPERIENCE_DIST` Unlock (`+2.20 to +2.77 pp` acc, `-0.075 to -0.116 nats` NLL vs fixed controls):** Fixed `CMM_Ctrl_W64` **saturates** as observation density grows (`p_obs 0.25 -> 0.75`: `0.847 -> 0.853` acc, `0.452 -> 0.460` NLL), whereas frozen `PlasticCTM_W64` scales cleanly (`0.864 -> 0.897` acc, `0.398 -> 0.321` NLL), improves on deeper `L_pre` (`8 -> 40`: `0.413 -> 0.330` NLL) and `T=96` horizons (`0.9888 / 0.0617` on tail `64..95`), and **beats `B8_PublicBayesFilter` NLL (`-0.046 to -0.065 nats`)** across all 4 checkpoints.
- **`A1_GRAPH_STRUCT` Transfer & Calibration Split:** All 4 checkpoints beat `CMM_Ctrl` (`-0.036 to -0.075 nats`) and `CMM_MatchedFixedP` (`-0.020 to -0.052 nats`) across unfamiliar Markov/random-walk transition graphs (`0` cyclic assumption), yet lose to `B8` in proper NLL (`+0.021 to +0.069 nats`) while leading `B8` in accuracy (`+0.81 to +4.12 pp`).
- **Four Important Negative / Boundary Receipts:** See [`NEGATIVE-DATA-LEDGER.md`](file:///C:/code%20land/clean-rust/experiments/fpi-00-acquired-functionality-0b2-v01/NEGATIVE-DATA-LEDGER.md) (`A1 vs B8` NLL calibration, `A3` `Lag12` null freeze delta & `R1_W32` outperforming `PlasticCTM_W32` on `A3`, `CI-02a < ZeroP` stale-`P` hazard, and `CI-09b` `0.0053–0.0130 KL` shared-trunk cross-context perturbation despite exact `0.0` `CI-09c` lexical/coordinate invariance and `<= 1.42e-15` Section 11.2 span bounds).

---

## 2. Complete Stage 0B.2A Deliverable Inventory (`20` Primary Artifacts)

1. [`STAGE-0B2A-EXECUTION-CONTRACT.md`](file:///C:/code%20land/clean-rust/experiments/fpi-00-acquired-functionality-0b2-v01/STAGE-0B2A-EXECUTION-CONTRACT.md) — Pre-confirmed Gate 00..05 contract & boundary locks
2. [`FROZEN-CHECKPOINT-INTEGRITY-RECEIPTS.json`](file:///C:/code%20land/clean-rust/experiments/fpi-00-acquired-functionality-0b2-v01/FROZEN-CHECKPOINT-INTEGRITY-RECEIPTS.json) — `34/34` pre/post `SHA-256` & vocabulary receipts
3. [`PREFLIGHT-PARITY-AND-RESOURCE-RECEIPTS.json`](file:///C:/code%20land/clean-rust/experiments/fpi-00-acquired-functionality-0b2-v01/PREFLIGHT-PARITY-AND-RESOURCE-RECEIPTS.json) — Batched-vs-serial parity (`<= 4.47e-7`) & CPU preflight projection
4. [`FRESH-TRANSFER-POPULATION-MANIFEST.json`](file:///C:/code%20land/clean-rust/experiments/fpi-00-acquired-functionality-0b2-v01/FRESH-TRANSFER-POPULATION-MANIFEST.json) — `3,024` worlds / `207,360` events / `300` fresh words / `ID_AMBIGUOUS_TWINS` check
5. [`TRANSITION-NOVELTY-ATLAS.md`](file:///C:/code%20land/clean-rust/experiments/fpi-00-acquired-functionality-0b2-v01/TRANSITION-NOVELTY-ATLAS.md) — Structural distance between Stage `0B.1` (`CYCLIC` `1.0`) and `0B.2A` regimes
6. [`A0-LEXICAL-INVARIANCE-REPORT.md`](file:///C:/code%20land/clean-rust/experiments/fpi-00-acquired-functionality-0b2-v01/A0-LEXICAL-INVARIANCE-REPORT.md) — Unseen vocabulary + exact `0.0` `CI-09c` lexical/coordinate invariance
7. [`A1-STRUCTURAL-TRANSFER-ATLAS.md`](file:///C:/code%20land/clean-rust/experiments/fpi-00-acquired-functionality-0b2-v01/A1-STRUCTURAL-TRANSFER-ATLAS.md) — Unfamiliar transition topologies (`MARKOV_STAY_SWITCH`, `NONSTATIONARY_RANDOM_WALK`)
8. [`A2-EXPERIENCE-DISTRIBUTION-ATLAS.md`](file:///C:/code%20land/clean-rust/experiments/fpi-00-acquired-functionality-0b2-v01/A2-EXPERIENCE-DISTRIBUTION-ATLAS.md) — `p_obs`, `L_pre`, and `T64 -> T96` horizon scaling
9. [`A3-DELAYED-CREDIT-TRANSFER-REPORT.md`](file:///C:/code%20land/clean-rust/experiments/fpi-00-acquired-functionality-0b2-v01/A3-DELAYED-CREDIT-TRANSFER-REPORT.md) — Feedback schedule transfer (`IMMEDIATE`, `DELAYED3`, `DELAYED12`)
10. [`A4-CORRESPONDENCE-ROBUSTNESS-REPORT.md`](file:///C:/code%20land/clean-rust/experiments/fpi-00-acquired-functionality-0b2-v01/A4-CORRESPONDENCE-ROBUSTNESS-REPORT.md) — `SBP-11` (`CORR_PERM_6_ONLY` vs `CORR_SUBS_ALL12`) correspondence invariance
11. [`FROZEN-REFERENCE-FRONTIER.md`](file:///C:/code%20land/clean-rust/experiments/fpi-00-acquired-functionality-0b2-v01/FROZEN-REFERENCE-FRONTIER.md) — Complete `43`-arm reference & neural frontier across all axes
12. [`CAUSAL-PLASTICITY-TRANSFER-ATLAS.md`](file:///C:/code%20land/clean-rust/experiments/fpi-00-acquired-functionality-0b2-v01/CAUSAL-PLASTICITY-TRANSFER-ATLAS.md) — `CI-01`, `CI-02a`, `CI-02b` causal interventions & stale-`P` proof
13. [`TARGETED-CONTEXT-INFLUENCE-REPORT.md`](file:///C:/code%20land/clean-rust/experiments/fpi-00-acquired-functionality-0b2-v01/TARGETED-CONTEXT-INFLUENCE-REPORT.md) — `CI-09b` context selectivity vs shared trunk leakage & `CI-09c`
14. [`PUBLIC-INFORMATION-BOUNDARY-RECEIPTS.json`](file:///C:/code%20land/clean-rust/experiments/fpi-00-acquired-functionality-0b2-v01/PUBLIC-INFORMATION-BOUNDARY-RECEIPTS.json) — Ambiguous twins (`0.00`) vs unique (`1.00`) & `T64/T96` causal zero-lookahead proof
15. [`DEVELOPMENTAL-GEOMETRY-ATLAS.md`](file:///C:/code%20land/clean-rust/experiments/fpi-00-acquired-functionality-0b2-v01/DEVELOPMENTAL-GEOMETRY-ATLAS.md) — `193,536` updates/checkpoint spectral geometry & `8/8` Section 11.2 span receipts
16. [`NEGATIVE-DATA-LEDGER.md`](file:///C:/code%20land/clean-rust/experiments/fpi-00-acquired-functionality-0b2-v01/NEGATIVE-DATA-LEDGER.md) — Complete ledger of negative, null, calibration, and leakage findings
17. [`FROZEN-TRANSFER-RESOURCE-LEDGER.jsonl`](file:///C:/code%20land/clean-rust/experiments/fpi-00-acquired-functionality-0b2-v01/FROZEN-TRANSFER-RESOURCE-LEDGER.jsonl) — Append-only `1,173.703 / 2,400.0 CPU-s` budget ledger (`0` retries)
18. [`STAGE-0B2A-DISPOSITION.json`](file:///C:/code%20land/clean-rust/experiments/fpi-00-acquired-functionality-0b2-v01/STAGE-0B2A-DISPOSITION.json) — Machine-readable Gate 00..05 disposition (`Qualification: HOLD`)
19. [`PROPOSED-STAGE-0B2B-READINESS.md`](file:///C:/code%20land/clean-rust/experiments/fpi-00-acquired-functionality-0b2-v01/PROPOSED-STAGE-0B2B-READINESS.md) — `DESIGN_ONLY` Stage `0B.2B` readiness package (`execution_authorized: false`)
20. [`SCIENTIST-HANDOFF.md`](file:///C:/code%20land/clean-rust/experiments/fpi-00-acquired-functionality-0b2-v01/SCIENTIST-HANDOFF.md) — This Stage `0B.2A` Scientist Handoff

---

## 3. Terminal Boundary

Execution stopped cleanly at the end of Stage `0B.2A`. Zero Stage `0B.2B` experiments, `E2-OP` runs, `P` transplants, checkpoint mutations, GPU calls, or protected slice accesses were performed.
