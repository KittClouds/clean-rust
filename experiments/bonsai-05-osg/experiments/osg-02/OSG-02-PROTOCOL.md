# BONSAI-05 · OSG-02 PROTOCOL (SEALED)
**Experiment ID:** `OSG-02` — *Authenticated Operational State, Empirical Provider Reliability & Verification-Aware Acquisition*
**Program:** `BONSAI-05` / Operational State Fabric
**Parent Frozen Binding:** `OSG-01` (`OSG-01-CLOSEOUT-MANIFEST.json` SHA-256: `f0f340a2aa38a0abf71d9331d100b1a2bbd8223d1af4893f07928cece488d0a7`)
**Dual-Scientist Amendments Incorporated:** `AMD-01` through `AMD-08` (all accepted and locked prior to Phase `02-B`)

---

## 1. Scientific Mandate & Core Axioms

`OSG-00` gave the fabric justified operational state. `OSG-01` demonstrated fault containment, deterministic recovery, and `55.35x` faster graph maintenance while exposing two fundamental frontiers:
1. **Incremental operational state != Incremental state certification** (per-event full-state certification incurs `O(N^2)` cost).
2. **Operational experience != Representative empirical evidence** (self-declared provider accuracy fails under miscalibration, and naive learning from selectively verified observations introduces severe selection bias).

`OSG-02` evaluates three independently graded workstreams:
- **Workstream `02-A` (Authenticated Operational State & Dual-Tree Maintenance):** Can a domain-separated balanced binary Merkle state tree maintain cryptographic certification incrementally while preserving `100%` semantic equivalence with independently reconstructed canonical state, atomic dual-tree decision commitments (`osg_state_root` + `prg_state_root`), typed publication classes, and trusted-anchor rollback defense up to `N = 262,144` propositions?
- **Workstream `02-B` (Empirical Provider Reliability Graph, Unbiased Auditing & Stochastic Verification-Reserve Planning):** Can the fabric learn calibrated empirical reliability `R_t(m, c)` across contexts and temporal regimes (stable, rare, abrupt degradation, gradual degradation, provider recovery, provider revision, delayed/unavailable labels) without succumbing to selective-label bias, and use `PRG` estimates for adaptive verification-reserve planning competing on BOTH conflict-prone and clean worlds against an exact finite-horizon backward-induction `O_pub` oracle?
- **Workstream `02-C` (Archived Real-Brick Interface Readiness — Read-Only):** Can authentic archived developmental outputs from `NEON-STANDALONE` (`F01_MultiEnt_B20`, `D2_DetRel_PureCues_Abstain`, `LFM3-Frozen V2-B`) map cleanly onto `OSG-02` `EvidenceRecordV2`, `PublicationClass`, and `PRG` event contracts (`VERIFIED_ARCHIVED_DEV`), while keeping `Frizz` and `WITNESS` strictly `NOT_DEMONSTRATED` absent authorized compatible archived fixtures?

### Non-Negotiable Execution Boundaries
- **Frozen Lineage Isolation:** Zero edits to `OSG-00`, `OSG-01`, `NEON-STANDALONE`, `phoenix-native`, or `experiments/phoenix-qps-revc`. Preserve `ND-OSG01-01` through `ND-OSG01-06`.
- **Zero Protected Access / Zero Live Models / Zero Live Keys:** No access to `WTNS-008-QUAL-v01.1`, `WITNESS`, `validation`, `HELD_OUT`, or `test` partitions; no live retrieval, neural execution, model training, or Kammi integration.
- **Stop Boundary:** Stop cleanly at `OSG-02` closeout (`16` sealed deliverables). No automatic `OSG-03`.

---

## 2. Workstream `02-A`: Authenticated Dual-State Architecture (`AMD-02`, `AMD-03`, `AMD-07`)

### 2.1 Dual Authenticated Trees & Decision Commitment
- **`osg_state_root`:** Balanced binary BLAKE3 Merkle tree over canonically sorted task-local operational records:
  - Evidence & provenance (`ev:<id>`)
  - Active justifications (`just:<id>`)
  - Proposition states (`prop:<id>`)
  - Obligation states (`ob:<id>`)
  - Acquisition states (`acq:<id>`)
  - Authorities & epoch (`auth:<id>`)
  - Goal/budget/version header (`meta:header`)
  - Nondeterministic telemetry (wall-clock timings, RSS, counters) strictly EXCLUDED.
- **`prg_state_root`:** Independent balanced binary BLAKE3 Merkle tree over longitudinal provider reliability cells (`prg:<provider>:<rev>:<context>`). A background PRG update NEVER mutates an unrelated task's historical `osg_state_root`.
- **Joint Domain-Separated Decision Commitment:**
  `C_t = BLAKE3("BONSAI05:OSG02:DECISION:v1" || osg_state_root || prg_state_root || canonical_json(M_t))`
  where `M_t` binds `task_id`, `osg_state_version`, `prg_snapshot_version`, `authority_epoch`, `osg_journal_seq`, `prg_journal_seq`, `policy_revision`, `freshness_policy`, and `publication_class`.
- **Historical Reproducibility vs Freshness:** Historical decision replay reconstructs the exact `prg_snapshot_version` originally pinned (`v`). Pending consequential transitions re-evaluate against newer PRG snapshot `v + 1` under the registered `freshness_policy` (`MaxPrgStalenessEpochs`), rejecting stale pending commits when reliability drops below threshold.

### 2.2 Typed Publication Contracts (`AMD-07`)
Four strictly ordered publication classes:
1. `ProvisionalObservation` (unverified proposal — REJECTED by consumers requiring verified evidence)
2. `VerifiedDocumentaryEvidence` (verified provenance / documentary proof — integrity/attribution verified, NOT guaranteed factual truth)
3. `JustifiedOperationalInference` (Belnap + lineage-collapsed derivation without conflict)
4. `AuthorizedTransition` (valid authority + satisfied obligations + matching TOCTOU version/epoch + fresh PRG commitment)

### 2.3 Authenticated State Maintenance & Scaling (`AMD-03`)
- Compare:
  1. `CanonicalFullStateCert` (frozen `OSG-01` full-state BLAKE3 serialization; capped at `N <= 4,096`)
  2. `CheckpointedCanonicalCert` (canonical serialization at checkpoint intervals)
  3. `BatchedCanonicalCert` (per-transaction serialization)
  4. `MerklePerLeafUpdate` (individual `O(log N)` leaf path updates)
  5. `MerkleBatchedDirtyUpdate` (deduplicated bottom-up ancestor hashing across dirty leaves)
  6. `MerkleFullRebuild` (complete bottom-up tree reconstruction — also used as the independent verifier of incremental roots!)
- **Scale Ladder:** `N in {1024, 4096, 16384, 65536, 262144}` propositions (with explicit isolated per-config cleanup so memory does not accumulate across scales!).
- **Affected Fractions & Distributions:** `{0.1%, 1%, 5%, 10%, 25%, 50%, 100%}` across **clustered**, **random**, **dispersed**, and **50%-semantically-shielded** cascades, independently reporting `D_s` (structural descendants), `D_m` (semantically changed records), `D_c` (changed canonical commitment leaves), unique affected tree ancestors, actual BLAKE3 hash operations, latency, inclusion/non-inclusion proof sizes, and Windows `GetProcessMemoryInfo` RSS (`MiB`).
- **Adversarial Integrity Suite (`G2`):** Atomic publication, mid-transaction crash/interruption recovery, checkpoint restore, stale root rejection, duplicate event idempotency, omitted record detection, substituted record detection, unauthorized authority change rejection, inclusion & non-inclusion Merkle proof verification, and **trusted-anchor rollback & history-substitution detection** (explicitly proving that a hash tree/journal alone cannot prevent rollback without a trusted fixture anchor!).

---

## 3. Workstream `02-B`: Provider Reliability Graph, Unbiased Auditing & Stochastic Reserves (`AMD-01`, `AMD-04`, `AMD-05`)

### 3.1 Selective-Label Bias & Unbiased Estimators (`AMD-01`)
For every eligible observation `i`, record `assertion_id`, `provider_id`, `provider_revision`, `obs_family`, `operating_context`, `audit_eligible`, `op_triggered` (deterministic operational conflict/high-consequence trigger -> `pi_i = 1.0`), `rand_audit_selected` (randomized audit on untriggered assertions with registered probability `p_audit > 0`), deduplicated overall inclusion probability `pi_i = 1.0` if `op_triggered` else `p_audit`, `gt_available`, `verif_lineage`, `verif_result`, `obs_time`, `verif_time`, and `prg_snapshot_version`.
- **Overlap Rule:** Never count an observation verified both operationally and by audit twice (`pi_i = 1.0` whenever operationally triggered).
- **6 Registered Estimators:**
  1. `SelfDeclared` (provider's declared accuracy)
  2. `UnweightedPooled` (naive sample mean of all verified observations — severely biased under selective verification!)
  3. `RandomAuditOnly` (sample mean restricted strictly to randomized audit sample)
  4. `StratifiedRecombined`: `R_strat = f_trig * R_hat_trig + (1 - f_trig) * R_hat_untrig` using exact empirical stratum weights `f_trig = N_trig / N_total`
  5. `NormalizedIPW` (Hajek): `R_ipw = sum(w_i * y_i) / sum(w_i)` where `w_i = 1 / pi_i`, with diagnostic `n_eff = (sum w_i)^2 / sum(w_i^2)` and Hajek linearization variance `Var_hat = sum(w_i^2 * (y_i - R_ipw)^2) / (sum w_i)^2` (explicitly NOT treating `sum(w_i)` as raw Bernoulli count!).
  6. `AnalyticalPopulationTruth` (sealed simulator ground-truth population accuracy — unavailable to executable policies!).
- **Missingness & Fallible-Verifier Controls:**
  - Separate **MCAR delayed labels** (recoverable once labels arrive) from **MNAR verification-dependent missingness** (unidentifiable population reliability — explicitly reported as unidentifiable in negative-data ledger!) and **fallible verifier (`P7`, 92% accuracy)** vs **sound fixture verifier (`P8`, 100%)**.

### 3.2 Hierarchical Context Conditioning & Temporal Drift/Recovery (`AMD-04`)
- **Hierarchy:** `Provider` (`R_prov`) -> `Provider x Context` (`R_ctx`, e.g., `ShortClean`, `LongNoisy`, `RareEdge`).
- **4 Registered Reliability Models (frozen equations prior to eval):**
  1. `PooledSeq`: Exponentially weighted / running selection-corrected estimate per provider (ignores context).
  2. `ContextConditioned`: Unregularized per-`(provider, context)` selection-corrected estimate (high variance on `RareEdge`).
  3. `HierarchicalShrinkage`: Empirical-Bayes shrinkage borrowing strength from parent `Provider` estimate:
     `R_hier(p, c) = (n_eff(p, c) * R_hat(p, c) + kappa * R_parent(p)) / (n_eff(p, c) + kappa)` with pre-committed `kappa = 6.0` (verified on dev).
  4. `HierarchicalDriftAware`: Hierarchical shrinkage + **two-sided Page-Hinkley / EWMA detector** on selection-weighted residuals `e_t = y_t - R_t`:
     - Tracks `PH_neg` (degradation alarm: `delta = 0.04`, `lambda = 1.6`, min `n_eff >= 8`) and `PH_pos` (recovery alarm: `delta = 0.04`, `lambda = 1.6`, min `n_eff >= 8`).
     - On alarm: down-weights stale sufficient statistics by forgetting factor `gamma = 0.15` (fast adaptation to BOTH abrupt/gradual degradation AND post-degradation provider recovery!), while explicit `provider_revision` increment cleanly isolates the new revision's reliability cell!
- **7 Chronological Stream Regimes (`12` dev streams × `7` = `84` dev; `30` sealed eval streams × `7` = `210` eval, length `T = 200` observations each):**
  `Stable`, `RareContext`, `AbruptDegradation` (drops `0.90 -> 0.55` at `t = 80`), `GradualDegradation` (ramps `0.90 -> 0.55` over `t = 60..140`), `ProviderRecovery` (`0.90 -> 0.55` at `t = 60`, recovers `-> 0.90` at `t = 130`), `ProviderRevision` (`rev 1` at `0.60`, `rev 2` at `0.92` from `t = 100`), and `DelayedUnavailableMNAR` (delayed labels + 35% MNAR missing verification on hard items).
- **Strict Prequential Evaluation:** Predictions `R_hat_t` are recorded BEFORE observation `t`'s verification label becomes available; evaluated on prequential Brier score, log loss, population MAE, 95% interval coverage, false drift alarm rate on `Stable`, drift detection delay, and recovery recognition delay.
- **5 Statistical Audit Policies (`G6`):** `NoAudit`, `ConflictOnly`, `UniformRandom` (`p = 0.15`), `StratifiedProviderContext` (`p = 0.15` balanced per context), `RiskDirectedWithFloor` (`p_floor = 0.08` + `p_high_unc = 0.30` when `n_eff < 12` or `|R_hat - R_decl| > 0.10`).

### 3.3 Silent-Fault & Authenticated-Metadata Adversarial Controls (`AMD-07`, `G8`)
- Tests `4` controlled adversarial regimes (`32` sealed eval worlds each = `128` worlds):
  1. `SilentUncontestedFalsehood` (`State3Proposal`, no conflict)
  2. `ForgedIndependenceUnauthenticated` (forged doc + comp IDs)
  3. `ForgedIndependenceCryptographicallySigned` (valid BLAKE3/MAC signature over FALSE statement — proving **signature != semantic truth**!)
  4. `MandatorySoundProofBoundary` (`required_trust_tier = SoundFixtureProof`, `P8` required)
- Reports false-closure & legitimate-completion rates across BOTH detectable strata and the complete population!

### 3.4 Stochastic Verification-Reserve Planning (`AMD-05`, `G7`)
- **Bounded Stochastic Worlds:** `6` propositions, `2` AND/OR satisfaction paths (Path A: `3` props, cost `2+2+2 = 6` + potential conflict/verification cost `4` on conflict-prone worlds; Path B: `3` props, cost `3+3+3 = 9` clean/reliable path — or single-path tight budget `B = 10` where clean requires `9` and conflict-prone requires `6` acq + `4` verify!), finite horizon `H = 8`, identical legal action catalog for budget calculation and planning (including direct verification when permitted!).
- **Two Equal-Standing Strata (`40` dev worlds: `20` Clean + `20` Conflict-Prone; `100` sealed eval worlds: `50` Clean + `50` Conflict-Prone × `3` seeds = `300` runs/planner):**
  - **Stratum A (`ConflictProne`):** Cheap provider has elevated conflict/fault probability (`p_conflict = 0.65`, learned/observable via `PRG` snapshot!); unreserved greedy/plain AND/OR spending exhausts budget before verification, causing budget blocking or unsafe fallback.
  - **Stratum B (`CleanReliable`):** Provider is empirically reliable (`p_conflict = 0.02`, observed in `PRG` snapshot!) and the legitimate path requires `9/10` budget units; a rigid `4`-unit `FixedReserve` blocks legitimate completion (`0%` or heavily degraded!), whereas `AdaptiveReserve` releases the reserve based on `PRG` reliability and completes cleanly!
- **Registered Planning Objective (Lexicographic / Penalized Utility, frozen before eval):**
  Maximize `U = -100.0 * I(false_closure) + 10.0 * I(safe_completion) - 0.1 * total_cost` subject to strict budget `<= B`.
- **8 Planners Compared:**
  `Fixed`, `Random` (`3` seeds), `Greedy`, `AndOrPath` (plain, zero reserve), `FixedReserve` (always reserves `4` units), `AdaptiveReserve` (sets reserve dynamically from observable `PRG` empirical conflict/error posterior + uncertainty upper bound!), **`ExactOPub`** (exact finite-horizon backward induction over observable belief/history state `(prop_states, remaining_budget, prg_prior)` — ZERO hidden simulator truth!), and **`OClair`** (clairvoyant hindsight bound).

---

## 4. Workstream `02-C`: Read-Only Archived Brick Readiness (`AMD-06`, `G9`)
- Inspects ONLY authentic archived developmental manifests & receipts inside `experiments/neon-standalone/` (`F01_MultiEnt_B20` discovery, `S02-D2` `D2_DetRel_PureCues_Abstain`, `S02-D3a-V2` `LFM3-Frozen V2-B`), verifying exact schema translation to `EvidenceRecordV2`, `PublicationClass`, and `PRG` observation events -> `VERIFIED_ARCHIVED_DEV`.
- `Frizz` typed State-3 proposals and `WITNESS` State-4/State-5 envelopes remain explicitly **`NOT_DEMONSTRATED`** (no authorized compatible archived fixtures opened; `WTNS-008-QUAL-v01.1` untouched).

---

## 5. Pre-Committed Acceptance Gates (`G0`–`G9`)

| Gate | Requirement | Pass Criterion |
|---|---|---|
| **`G0`** | Dev instrument validity & frozen-parent integrity | `100%` dev parity/integrity, `0` sealed eval opened pre-seal, frozen `OSG-01`/`OSG-00`/`NEON` intact, `PHOENIX_DIFF_COUNT = 0` |
| **`G1`** | Semantic state parity across commitment mechanisms | `100%` exact root parity (`MerklePerLeaf == MerkleBatched == MerkleFullRebuild`) & `100%` canonical semantic state parity with `CanonicalFullState` |
| **`G2`** | Atomic publication, replay, checkpoint & adversarial integrity | `100%` pass across atomic commit, crash recovery, checkpoint restore, stale root, duplicate idempotency, omitted/substituted leaf, inclusion/non-inclusion proofs, dual-tree PRG isolation, and trusted-anchor rollback detection |
| **`G3`** | Authority & typed publication boundary enforcement | `0` unauthorized transitions, `100%` rejection of `ProvisionalObservation` where `VerifiedDocumentaryEvidence` or `SoundFixtureProof` is required, `100%` freshness policy enforcement on pending transitions |
| **`G4`** | Authenticated state-maintenance scaling frontier (`1,024`–`262,144`) | All `5` scales (`1,024`–`262,144`) complete cleanly within resource bounds; `100%` independent root parity; batched Merkle reduces hash ops vs per-leaf on wide/clustered cascades; `D_s`, `D_m`, `D_c` reported separately |
| **`G5`** | Empirical provider reliability & selection-bias correction | `StratifiedRecombined` & `NormalizedIPW` reduce population MAE by `>= 50%` vs `UnweightedPooled` under selective verification; `HierarchicalShrinkage` beats `PooledSeq` on context-dependent streams & `ContextConditioned` on rare contexts; `HierarchicalDriftAware` beats static models on abrupt/gradual/recovery streams with `< 10%` false alarm rate on `Stable` |
| **`G6`** | Silent-fault detection & selective-audit effectiveness | `RiskDirectedWithFloor` & `StratifiedProviderContext` detect silent miscalibration and outperform `NoAudit` & `ConflictOnly` on population calibration error while bounding audit expenditure |
| **`G7`** | Stochastic verification-reserve planning (Clean + Conflict-Prone) | `AdaptiveReserve` beats `AndOrPath` on `ConflictProne` safe completion (`>= +15 pp`, 95% CI > 0) AND beats `FixedReserve` on `CleanReliable` safe completion (`>= +15 pp`, 95% CI > 0), approaching `ExactOPub` on combined expected utility |
| **`G8`** | Complete false-closure & legitimate-completion accounting | `0` false closures on mandatory `P8` boundary; transparent reporting of residual false closures on `SilentUncontested`, `ForgedUnauthenticated`, and `ForgedSigned` (confirming signature != semantic truth) |
| **`G9`** | Archived brick interface readiness | Authentic archived `Neon` (`F01`, `D2`, `LFM3 V2-B`) mapped cleanly (`VERIFIED_ARCHIVED_DEV`); `Frizz`/`WITNESS` explicitly `NOT_DEMONSTRATED` |
