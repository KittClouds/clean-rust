# BONSAI-05 · OSG-01 NEGATIVE-DATA & BOUNDARY LEDGER
**Experiment ID:** `OSG-01` — *Operational Fault Containment, Recovery & Adaptive State Maintenance*
**Parent Frozen Binding:** `OSG-00` (`87b363c513f0d1afa4fe7df67f1525a1c5220813de100a3017c8dad22f9859ef`)

This ledger permanently records every negative result, irreducible epistemic limit, miscalibration failure mode, scaling regression, and pre-committed heuristic shortfall observed during `OSG-01`. None were retuned or concealed post-seal.

---

## `ND-OSG01-01` — Silent Single-Provider Uncontested Falsehoods (`W01` / Stratum `G5-Silent`)
- **Observation:** On the `32` sealed eval `W01` worlds (`96` world-seed runs: `48` satisfiable, `48` unsatisfiable), a single fallible proposal provider (`P1`) emits a false `Support` with valid documentary lineage, valid computational lineage, valid scope/time window, zero contradicting evidence, and no mandatory sound-proof rule.
- **Measured Outcome:** Arm `F` (Full `OSG-01` with selective escalation) suffers **`48/48` (`100.0%` on unsat, `50.0%` overall)** false closures (`mean_verification_cost = 0.0`, `mean_total_cost = 13.5`). Only `V_all` eliminates these (`0/48` false closures), at **`mean_verification_cost = 72.0`** (`5.33x` higher total cost).
- **Scientific Implication:** Selective verification driven by structural/epistemic triggers cannot eliminate silent uncontested single-provider lies without an oracle or mandatory proof contract. Where zero false closure is mandatory, obligations MUST either require `min_independent_witnesses >= 2` (with disjoint documentary + computational lineage) or `required_trust_tier = SoundFixtureProof` (`G3`).

## `ND-OSG01-02` — Adversarial Forged Independence Metadata Without Mandatory Sound Proof (`W05b` / `F07`)
- **Observation:** On the `16` sealed eval `W05b` worlds (`48` runs) where adversarial correlated providers fabricate distinct documentary origins AND distinct computational mechanism IDs while the obligation accepts `State3Proposal`, passive `G_E` lineage collapse cannot distinguish forged labels from genuine independence.
- **Measured Outcome:** Arms `A, B, C, D, E, F` ALL suffer **`48/48` (`100.0%`)** false closures (`mean_total_semantic_blast = 3.0`, `mean_total_cost = 12.0`). By contrast, on the matched `16` sealed eval `W05a` worlds (`48` runs) governed by `required_trust_tier = SoundFixtureProof`, Arm `F` achieves **`0/48` (`0.0%`)** false closures (`G3` PASS).
- **Scientific Implication:** `G_E` provenance metadata (documentary + computational) defends against honest-but-correlated failures (`W03`, `W04`), NOT adversarial metadata forgery (`W05b`). Adversarial defense requires cryptographic/signed provenance or mandatory `G_T` sound verification (`G3`).

## `ND-OSG01-03` — Unflagged Miscalibrated-Prior Leakage (`P_miscal`: Declared `0.95` vs Actual `0.70`)
- **Observation:** In Workstream B's miscalibrated-prior stress test (`16` eval worlds × `3` seeds = `48` runs), when obligations are flagged `high_consequence = true`, Arm `F` escalates `P_miscal` to `P8` and achieves `0/24` false closures (`100.0%` legit completion, cost `28.0` vs `V_all = 80.0`). However, on the **unflagged control** (`high_consequence = false`), `P_miscal`'s 30% error rate is uncontested whenever it falsely supports a false proposition.
- **Measured Outcome (Unflagged Control):** Arm `F` suffers **`7/24` (`29.2%`)** false closures on unsat worlds (identical to naive-trust `C = 7/24`), though selective re-querying of fallible refutations still lifts legitimate completion from `66.7%` (`16/24`) in `C` to `91.7%` (`22/24`) in `F` (`mean_total_cost = 20.56` vs `V_all = 80.0`).
- **Scientific Implication:** Provider self-declared reliability priors (`declared_accuracy = 0.95`) cannot be trusted blindly for risk gating; online empirical calibration audits or multi-witness requirements are needed if unflagged single-provider decisions must survive miscalibration.

## `ND-OSG01-04` — Pre-Committed Adaptive Rebuild Threshold (`0.25`) Suboptimal at `25%`–`50%` Cascades
- **Observation:** In Workstream C, our pre-committed public structural threshold (`adaptive_threshold = 0.25`, zero eval fitting) triggered `full_topological_rebuild` at `25%`, `50%`, and `100%` structural affected fractions.
- **Measured Outcome:**
  - At **`25%`** and **`50%`**, `GraphOptIncremental` (`O(D log D)` stratified queue) **outperformed** `GraphOptAdaptive` full rebuild across ALL scales (`N = 65,536`: `61.2 ms` vs `462.2 ms` at `25%`; `113.1 ms` vs `296.0 ms` at `50%`). Full rebuild was slower at `25%` than at `100%` because `75%` of the graph remained active and had to be re-derived from scratch!
  - At **`100%`** unshielded cascades, `GraphOptAdaptive` full rebuild **outperformed** `GraphOptIncremental` across ALL scales (`N = 1,024`: `1.26 ms` vs `2.16 ms`; `N = 4,096`: `6.31 ms` vs `10.15 ms`; `N = 16,384`: `33.91 ms` vs `57.70 ms`; `N = 65,536`: `173.48 ms` vs `285.19 ms`, ~`1.61x–1.72x` faster).
  - At `N = 4,096` with **`50%` semantic shielding** (`100%` structural reachability, `50%` semantic change), `GraphOptIncremental` (`9.75 ms`) again beat full rebuild (`10.47 ms`) by pruning shielded subtrees!
- **Scientific Implication:** With an `O(D log D)` indexed incremental engine, the true incremental-vs-rebuild crossover is NOT `25%` — it sits much higher (`~65%–85%` *unshielded* semantic change). Structural reachability alone overestimates cascade cost when alternative justifications shield downstream nodes.

## `ND-OSG01-05` — Frozen `OSG-00` Wide-Cascade `O(D^2)` Regression & Per-Event Certification Wall
- **Observation:** Two distinct quadratic walls were exposed in Workstream C:
  1. Frozen `OSG-00`'s `dirty_justs.iter().min_by_key(...)` linear scan caused a **`695.2 ms`** update latency on a `100%` cascade at `N = 4,096` (`68.5x` slower than `GraphOptIncremental = 10.15 ms`, and `7.55x` slower than `CompleteFlatEngineV1 = 4.80 ms` at `N = 1,024` `100%`!).
  2. Per-event full-state certification (`emit_certified_receipt()` on every event) imposed a **`3.76x`** wall-time multiplier even at `N = 1,024` (`443.4 ms` vs `118.0 ms` checkpointed) and scales quadratically `O(N^2)` even when operational state maintenance is `O(N log N)`.
- **Scientific Implication:** Empirically confirms Scientist 1's diagnostic hypothesis: *Incremental operational state != Incremental state certification.* Scaling certified state to large graphs requires either checkpointed/batched certification or an authenticated incremental state commitment (e.g., incremental Merkle/accumulator state root).

## `ND-OSG01-06` — Tight `alpha = 1.00` Budget Interaction with `P8` Action Pricing on `W08`
- **Observation:** On `14/32` sealed eval `W08` worlds, `compute_min_declared_path_cost` priced `path_decoy` using `act_p8_p_dec_2` (`cost = 16`, cheaper than `act_d2` at `cost = 17..20`), producing `mean_budget = 18.84` at `alpha = 1.00` while the optimal non-verifier path `path_opt` cost `18..21` (`mean = 19.31`).
- **Measured Outcome:** At `alpha = 1.00`, `AndOrPath`, `PathWithVerification`, `O_pub`, and `O_clair` (all restricted to non-verifier actions) completed `18/32` (`56.25%`) worlds (`0/32` for `Fixed` and `Greedy`, `2/96` = `2.08%` for `Random`). At `alpha = 1.15` (`mean_budget = 20.84`) and `alpha = 1.35` (`mean_budget = 24.84`), `AndOrPath = PathWithVerification = O_pub = O_clair = 32/32` (`100.0%`).
- **Scientific Implication:** Preserved honestly without post-seal modification; demonstrates that public budget calculators must match the exact action-eligibility policy of the planner (e.g., excluding verifier-only actions if planners separate acquisition from verification, or allowing planners to invoke `P8` directly whenever `P8` is cheaper than a fallible proposal!).
