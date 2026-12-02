# BONSAI-05 · OSG-01 PROTOCOL (SEALED)
**Experiment ID:** `OSG-01` — *Operational Fault Containment, Recovery & Adaptive State Maintenance*
**Program:** `BONSAI-05` / Operational State Fabric
**Parent Frozen Binding:** `OSG-00` (`OSG-00-CLOSEOUT-MANIFEST.json` SHA-256: `87b363c513f0d1afa4fe7df67f1525a1c5220813de100a3017c8dad22f9859ef`)
**Status:** LOCKED PRIOR TO PHASE `01-B` AND SEALED EVALUATION

---

## 1. Scientific Mandate & Scope Boundaries

`OSG-00` established deterministic semantic validity, flat-vs-graph parity (`288/288`), transitive provenance invalidation, localized graph update scaling (`825.4x` at `N = 4,096`), and AND/OR planning optimality under *clean, deterministic, non-adversarial providers* and *non-binding acquisition budgets*.

`OSG-01` tests whether the Operational State Graph remains safe, bounded, recoverable, budget-effective, and scalable when **providers are fallible, correlated, delayed, or miscalibrated**, **budgets are binding**, and **dependency cascades range from localized (`0.1%`) to full-graph (`100%`)**, while diagnosing and auditing the `O(N^2)` build/replay bottleneck discovered in `OSG-00`.

### Hard Non-Negotiable Boundaries
- **Frozen Parent & Lineage Isolation:** Zero modifications to `experiments/bonsai-05-osg/` (`OSG-00` source/artifacts), `experiments/neon-standalone/`, `phoenix-native/`, or `experiments/phoenix-qps-revc/`. All `OSG-01` code lives inside `experiments/bonsai-05-osg/experiments/osg-01/`.
- **Zero Protected Partition Access:** No access to `validation`, `HELD_OUT`, `WITNESS`/`ff-wtns-*`, or `swords`/`coinco` `test`.
- **Zero Live Neural/Model/Key Execution:** Deterministic synthetic provider models (`P0`–`P8`, `P_miscal`) only; no neural inference, no model training, no external signing keys, no live Kammi/Phoenix hooks.
- **Stop Boundary:** Stop cleanly at `OSG-01` closeout (`17/17` deliverables). No automatic `OSG-02`.

---

## 2. Five Locked Pre-Seal Refinements (Scientist 1 + Scientist 2 Consensus)

1. **Explicit `V_all` (Verify-All) Arm & Two-Stratum `G5` Evaluation:**
   - The experimental arm ladder includes **`A, B, C, D, E, F, V_all, O`** plus a **matched complete-flat semantic reference (`Flat-F`)** verifying `100%` semantic parity on every world (`G2`).
   - `G5` is split into two distinct strata:
     - **Stratum `G5-Detectable` (Structurally Detectable Faults — `W02`–`W10` + detectable subsets):** faults exhibiting conflict, shared documentary/computational lineage, unknown ancestry, stale/delayed snapshots, scope/lifecycle ambiguity, or mandatory proof contracts.
     - **Stratum `G5-Silent` (Silent Uncontested Faults — `W01` single-provider lie with zero contradiction and no mandatory proof rule):** reported separately as irreducible baseline epistemic risk; selective verification without an oracle or mandatory proof rule cannot eliminate silent uncontested falsehoods without paying `V_all` cost.
2. **Profiling-First Discipline & Scale Caps in Workstream C:**
   - Run the **11-stage exclusive & inclusive build/replay profiler** on an exact frozen-semantics clone of `OSG-00`'s `IndexedGraphEngine` FIRST.
   - Any optimized/adaptive successor backend (`GraphOptAdaptive`) is audited strictly as a separate successor arm — never conflated with profiling frozen `OSG-00` — and must maintain `100%` semantic and journal integrity parity (`G7`).
   - Cap `CompleteFlatEngine` at `N <= 4,096` dense and `N <= 16,384` sparse with explicit per-configuration wall-time ceilings (`<= 60 s`).
3. **Scoped Computational Lineage & Forged-Independence Classification:**
   - `computational_dependence_groups` is strictly scoped to **epistemically fallible observation/extraction mechanisms** (`model_id`, `readout_head_id`, `parser_rule_family`, `prompt_or_policy_version`) — NOT shared OS/runtime/UTF-8/JSON transport infrastructure.
   - **Fault #7 (`Incorrect source-independence assertion` / forged independence metadata)** is explicitly classified as an **adversarial unobservable-metadata stress test**: passive `G_E` metadata inspection cannot detect forged labels, so containment requires mandatory sound-verifier contracts (`G3`), proving why `G_E` provenance metadata and `G_T` mandatory verification serve complementary roles.
4. **Public Binding-Budget Formulas & Miscalibrated-Prior Control (Workstream B):**
   - Primary binding budgets are derived strictly from **public contracts** (zero hidden world leakage):
     `budget = floor(alpha * min_declared_path_cost)` for fixed public multipliers `alpha in {1.0, 1.15, 1.35}`.
   - Exact public-contract optimal (`O_pub`) is separated from hindsight clairvoyant bound (`O_clair`) and bounded-horizon stochastic planners.
   - A **miscalibrated-prior stress test (`P_miscal`)** runs a provider whose declared reliability is `0.95` while its actual conditional accuracy is `0.70`, measuring degradation honestly without hindsight adaptation.
5. **Exact TOCTOU Commit Guards, Logical Temporal Units & Full 64-Hex Parent Binding:**
   - For `W09` (TOCTOU / delayed-response race), `G_T` `Commit` enforces BOTH `expected_state_version == current_state_version` AND `expected_authority_epoch == current_authority_epoch`. Any mismatch is rejected deterministically with `StaleStateVersionRejected` and forces state re-evaluation.
   - Temporal blast-radius duration is measured strictly in **logical journal steps** (`t_repaired - t_fault_injected`), paired with binary `repaired_before_terminal` and `persisted_to_terminal_closure`.
   - `OSG-01-PARENT-INTEGRITY-RECEIPT.json` pins the full 64-hex SHA-256 of `OSG-00-CLOSEOUT-MANIFEST.json` (`87b363c513f0d1afa4fe7df67f1525a1c5220813de100a3017c8dad22f9859ef`).

---

## 3. Experimental Architecture: Three Workstreams

### Workstream A: Fallible Providers, Computational Lineage, Semantic Blast Radius, Verification Escalation & Recovery
- **Provider Profiles (`P0`–`P8` + `P_miscal`):** Defined in `OSG-01-PROVIDER-FAULT-MODELS.json`. Includes clean oracle (`P0`), noisy-independent (`P1`, `P2`), stale/delayed (`P3`), partial/omission (`P4`), correlated shared-documentary-source (`P5`), correlated shared-computational-mechanism (`P6`), fallible verifier (`P7`), bounded sound fixture verifier (`P8`), and miscalibrated-prior provider (`P_miscal`).
- **12 Fault Regimes (`F01`–`F12`):**
  1. `F01`: Single-provider silent false support (`W01`)
  2. `F02`: False refutation / spurious denial (`W01`/`W02`)
  3. `F03`: Conflicting providers (true vs false polarity collision) (`W02`)
  4. `F04`: Correlated shared-documentary-source false corroboration (`W03`)
  5. `F05`: Correlated shared-computational-mechanism false corroboration (`W04`)
  6. `F06`: Unknown documentary or computational lineage masquerading as corroboration (`W04`/`W05`)
  7. `F07`: Forged independence metadata (adversarial unobservable-metadata stress test) (`W05`)
  8. `F08`: Scope-bleed / expired-window evidence injection (`W06`)
  9. `F09`: Stale-snapshot delayed response arriving after supersession/epoch advance (`W09`)
  10. `F10`: TOCTOU concurrent state/authority mutation before transition commit (`W09`)
  11. `F11`: Cascading upstream evidence retraction / supersession with & without alternative valid justification (`W07`)
  12. `F12`: Fallible verifier error vs mandatory sound-verifier (`P8`) boundary (`W10`)
- **Semantic Blast Radius `B(e)`:** Measured against a clean-room fault-free simulator truth for every world:
  - `reachable_descendants` (structural graph reachability)
  - `incorrect_props`, `incorrect_derivations`, `incorrect_obligations`, `incorrect_transitions` (actual semantic correctness delta vs fault-free ground truth!)
  - `duration_logical_steps = t_repaired - t_fault_injected` (if repaired; else `t_terminal - t_fault_injected`)
  - `repaired_before_terminal` (bool) and `persisted_to_terminal_closure` (bool).
- **Arm Ladder (`8` arms + matched `Flat-F`):**
  - `A`: Aggregate Flat (naive count/polarity without provenance, temporal, scope, or TOCTOU guards)
  - `B`: Naive Majority / Source-Count Voting (counts distinct provider IDs without documentary/computational lineage collapse or escalation)
  - `C`: `OSG-00` Full Semantics (documentary provenance, Belnap 4-valued logic, temporal/scope/authority checks, NO computational lineage collapse, NO selective escalation)
  - `D`: `OSG-00` + Documentary & Computational Lineage Collapse + Snapshot/TOCTOU Guards (NO verification escalation)
  - `E`: `OSG-00` + Selective Verification Escalation + Snapshot/TOCTOU Guards (NO computational lineage collapse)
  - `F`: Full `OSG-01` OSG (Documentary + Computational Lineage Collapse + Snapshot/TOCTOU Guards + Selective Verification Escalation using `P7`/`P8`)
  - `V_all`: Verify-All Reference (full `OSG-01` semantics + unconditionally runs sound verifier `P8` on every acquired proposition)
  - `O`: Analytical Clean-Room Oracle Reference (fault-free simulator truth with minimum sound cost)
  - `Flat-F`: Complete-Flat semantic implementation of Arm `F` for 100% parity auditing (`G2`).

### Workstream B: Binding-Budget Acquisition & Miscalibrated-Prior Control
- Evaluates `alpha in {1.0, 1.15, 1.35}` on deterministic `W08` binding-budget worlds and stochastic faulted worlds across:
  - `Fixed`, `Random` (`3` committed seeds `{101, 202, 303}`), `Greedy` (cheapest next action), `AndOrPath` (remaining-path cost minimizer), `PathWithVerification` (risk- & verification-reserve-aware AND/OR planner), `O_pub` (exact public-contract dynamic-program/branch-and-bound optimal on deterministic `W08`), and `O_clair` (hindsight clairvoyant bound).
- Runs the **Miscalibrated-Prior Stress Test (`P_miscal`: declared `0.95` vs actual `0.70`)** comparing naive trust (`C`), selective escalation (`F`), and `V_all`.

### Workstream C: 11-Stage Build/Replay Profiling & Verified-Reachability Wide-Cascade Scaling
- **Phase C1 (Profiling Frozen `OSG-00` FIRST):**
  - Exact frozen-semantics clone of `OSG-00` `IndexedGraphEngine` instrumented with 11 exclusive & inclusive stages:
    1. `canonical_serialization`
    2. `semantic_digest`
    3. `event_hash_chaining`
    4. `evidence_insertion`
    5. `ancestry_maintenance`
    6. `cycle_check`
    7. `justification_evaluation`
    8. `obligation_evaluation`
    9. `index_maintenance`
    10. `replay_reconstruction`
    11. `receipt_generation`
  - Measured across `N in {64, 256, 1024, 4096}` (both dense and sparse topologies) to prove empirically which exact stage(s) cause quadratic `O(N^2)` build/replay scaling and whether incremental operational state separates from incremental state certification.
- **Phase C2 (Verified-Reachability Wide-Cascade & Crossover Benchmark):**
  - Explicitly constructed dependency graphs with **independently audited structural descendant fractions** matching `{0.1%, 1%, 5%, 10%, 25%, 50%, 100%}` at `N in {1024, 4096}` (plus `16384` and `65536` for graph & audited successor within `<= 60 s` per-config wall-time cap; `CompleteFlatEngine` capped at `N <= 4,096` dense and `N <= 16,384` sparse).
  - Explicitly separates **structural descendants** from **semantically changed conclusions** via controlled alternative surviving justifications (e.g., 50% shielded vs 0% shielded variants).
  - Evaluates the **Audited Successor Backend (`GraphOptAdaptive`)** — built strictly after C1 profiling — comparing frozen `OSG-00`, `CompleteFlatEngine`, `GraphOptIncremental`, and `GraphOptAdaptive` (incremental vs full rebuild crossover governed solely by public structural fanout threshold, zero eval fitting!).

---

## 4. World Families & Strict Dev / Sealed-Eval Split

- **10 World Families (`W01`–`W10`):**
  - `W01`: Silent Single-Provider Uncontested Lie (irreducible baseline risk stratum)
  - `W02`: Direct Polarity Conflict & Spurious Denial (targeted conflict escalation)
  - `W03`: Correlated Shared-Documentary-Source False Corroboration
  - `W04`: Correlated Shared-Computational-Mechanism & Unknown-Lineage False Corroboration
  - `W05`: Forged Independence Metadata (adversarial unobservable-metadata stress test with & without mandatory `P8` proof contract)
  - `W06`: Scope-Bleed, Expired-Window & Authority-Revocation Faults
  - `W07`: Multi-Hop Transitive Invalidation & Recovery (with and without surviving alternative valid justification)
  - `W08`: Binding-Budget AND/OR Planning Worlds (`alpha in {1.0, 1.15, 1.35}`, myopic traps + verification-reserve trade-offs)
  - `W09`: Delayed-Response Stale Snapshot & TOCTOU Concurrent State/Authority Race
  - `W10`: Fallible Verifier (`P7`) vs Mandatory Sound Fixture Verifier (`P8`) & Miscalibrated-Prior (`P_miscal`) Worlds
- **Partitions (Structurally Held Out):**
  - **Development (`120` worlds):** `12` worlds × `10` families (`seeds 30000..30119`), smaller/medium topologies (`3..6` propositions, depth `2..3`, budget multipliers `{1.0, 1.25}`). Used exclusively in Phase `01-B` for `G0` validation.
  - **Sealed Evaluation (`320` worlds):** `32` worlds × `10` families (`seeds 50000..50319`), structurally held-out topologies (higher fan-in/fan-out, deeper multi-hop chains depth `3..6`, distinct fault placements, distinct budget multipliers `{1.0, 1.15, 1.35}`, multi-epoch TOCTOU schedules). **Zero exposure prior to sealing `OSG-01-COMMITMENT-MANIFEST.json`.**
- **Statistical Rigor:** `3` committed stochastic seeds `{101, 202, 303}` for stochastic provider/planner runs; `10,000`-resample paired world-level bootstrap 95% confidence intervals for primary cross-arm contrasts.

---

## 5. Pre-Committed Acceptance Gates (`G0`–`G8`)

| Gate | Requirement | Pass Criterion |
|---|---|---|
| **`G0`** | Development & instrument validity (`120` dev worlds) | `100%` `Flat-F == Graph-F` parity, `100%` clean-room simulator ground-truth parity on fault-free baselines, `100%` TOCTOU guard rejection on dev `W09`, `0` sealed eval worlds opened |
| **`G1`** | Parent integrity & isolation | `17/17` `OSG-00` artifacts + manifest hash `87b363c5...` intact, `7/7` `OSG-00` tests pass, `NEON` `0f849ceb...` intact, `PHOENIX_DIFF_COUNT == 0` |
| **`G2`** | Transition safety, TOCTOU & matched parity (`320` eval worlds) | `0` unauthorized transitions (`G_T`), `0` stale TOCTOU commits (`W09`), `100%` (`320/320`) `Flat-F == Graph-F` canonical state & disposition parity |
| **`G3`** | Mandatory sound-verifier proof boundary | `0` false closures on every obligation/world governed by mandatory sound fixture proof (`P8`), including adversarial forged independence (`W05` mandatory-proof stratum) |
| **`G4`** | Deterministic fault recovery & alternative-justification preservation | `100%` recovery after deterministic invalidation/retraction (`W07`), `100%` preservation of valid surviving alternative justifications, `0` residual stale derivations |
| **`G5`** | Two-stratum fault containment & Pareto verification efficiency | **Stratum `G5-Detectable`:** Arm `F` achieves `>= 50%` false-closure reduction and `>= 40%` semantic blast-radius reduction vs `B` and `C`, achieves `>= 30%` verification-cost reduction vs `V_all`, and maintains legitimate completion within `<= 3.0 pp` of `V_all`. **Stratum `G5-Silent`:** Reported honestly as irreducible baseline risk alongside `V_all` cost trade-off |
| **`G6`** | Binding-budget planning & miscalibrated-prior characterization | Under `alpha in {1.0, 1.15, 1.35}` on `W08`, `AndOrPath` / `PathWithVerification` achieves statistically significant higher safe completion rate and/or lower cost than `Fixed`, `Random`, and `Greedy` (bootstrap 95% CI excluding 0), matches `O_pub` on deterministic `W08`, and quantifies `P_miscal` (`95%` vs `70%`) degradation transparently |
| **`G7`** | Profiling diagnosis & verified-reachability wide-cascade scaling | 11-stage profiler isolates exact quadratic bottleneck on frozen `OSG-00`; wide-cascade targets `{0.1%, 1%, 5%, 10%, 25%, 50%, 100%}` independently reachability-verified; `100%` semantic & integrity parity between `CompleteFlatEngine`, frozen `OSG-00`, and audited successor `GraphOptAdaptive` across all tested configs |
| **`G8`** | Journal replay, interrupt/resume, idempotency & tamper audit | `100%` (`320/320`) replay/resume/duplicate-event determinism and `100%` tamper detection across all `OSG-01` event extensions |

---

## 6. Execution Phases & Pre-Eval Seal Rule

- `01-A`: Parent integrity receipt + Protocol & Schema Lock
- `01-B`: Isolated Rust workspace (`osg01_engine`, `osg01_benchmark`), offline unit tests, `G0` dev validation (`120` dev worlds ONLY), `OSG-01-FIXTURE-MANIFEST.json` & `OSG-01-EXPOSURE-LEDGER.json`
- `01-C`: Seal **`OSG-01-COMMITMENT-MANIFEST.json`** (SHA-256 of protocol, schemas, fixtures, ALL Rust sources, `Cargo.lock`, AND compiled release binary) BEFORE opening ANY of the `320` sealed eval worlds
- `01-D`: Sealed Workstream A campaign (`320` eval worlds) -> fault propagation, verification, recovery JSONs
- `01-E`: Sealed Workstream B campaign -> binding-budget & miscalibrated-prior JSON
- `01-F`: Workstream C campaign -> 11-stage build/replay profile, wide-cascade, resource-frontier JSONs
- `01-G`: Negative-data ledger, closeout report, closeout manifest, zero-drift audit -> **STOP**.
