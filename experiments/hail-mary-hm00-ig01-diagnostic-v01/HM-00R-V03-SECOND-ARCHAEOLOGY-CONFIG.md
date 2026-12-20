# HAIL MARY · HM-00R / V03 · Consolidated Configuration & Headroom Selection

**Campaign:** `hail-mary-hm00r-v03-second-ascent` (prepared inside `hail-mary-hm00-ig01-diagnostic-v01`)  
**Scientific Lead:** Rai | **Research Engineer:** Hildi  
**Disposition:** `RESEARCH_COMPLETE_FOR_INITIAL_V03_SELECTION__HEADROOM_FIRST__HOLD`  
**Execution Status:** **PRE-EXECUTION DESIGN & DEV HEADROOM AUDIT ONLY.** Zero training, zero `EVAL_V03` access, zero donor modifications, and zero `H3_R` fitting executed here.

---

## 1. Read-Only `V02 DEV` (`lid=0..15`) Headroom & Frozen-Checkpoint Evidence

To ground architectural selection before authorizing any new training, all `9` frozen `V02` `H1`/`H2`/`H3` checkpoints and exact `HO`/`H0` baselines were audited read-only on `V02 DEV` (`512` objectives: `500` resolvable, `12` obstruction; `256` `SYNTHESIZE_RULE`):

1. **Exact Headroom Decomposition (`508/512` tractable objectives, `num_hypotheses <= 32`):**
   - Exact per-objective `HO_with_gates` (`solve_ho_exact_with_gates`, `gate_fee=1`, `SYNTH_CONSTRUCT` `2` ticks): **`322.750` units/lifetime (`10.1654 / obj`)**.
   - Deterministic greedy `H0_noacq`: **`349.062` units/lifetime (`10.9941 / obj`)** (`obs = 146.250`, `comp = 79.000`, `gate = 123.812`).
   - **Policy / Search Headroom (`H0_noacq - HO_with_gates`):** **`26.312` units/lifetime (`7.54%`)**.
   - **Developmental / Acquisition Headroom (`V02 DEV`, all `512` objs):** `0 / 256 (0.00%)` exact or handle-sorted AST repeats (because `eden_engine.py` picks random `secret_cells` per objective). Deterministic `H0` (`353.875`) *loses* to `H0_noacq` (`353.000`, `mean diff = +0.8750`, `10` wins / `6` losses, retrospective `G_oracle = 4.8750 = 1.38%`).
2. **Frozen `V02` Checkpoints Under Isolated `V03` Masks (`ORIG -> REPAIRED` on `DEV`, Zero Training):**
   - **`H1` (`GRU`):** `s101 67.97% -> 92.58%` (`cost 937.62 -> 676.06`), `s202 58.98% -> 87.50%` (`929.00 -> 730.62`), `s303 100.00% -> 100.00%` (`505.44`).
   - **`H2` (`Pred`):** `s101 100.00% -> 100.00%`, `s202 47.27% -> 58.59%`, `s303 50.00% -> 50.00%`.
   - **`H3` (`Plastic CTM`):** `s101 4.69% -> 67.58%` (`tout 481 -> 67`), `s202 50.00% -> 50.00%` (`tout 170 -> 16`, `cost 1123.50 -> 624.19`), `s303 100.00% -> 100.00%` (`607.69`).
   - **`C2` Plastic Zeroing on `DEV`:** Zeroing `H3` plastic weights and plastic state matrices changed all three `H3` seeds by **`0.00 pp` and `0.00` cost** (`67.58%/50.00%/100.00%`, identical costs).
3. **Measured Controller Footprints (Single-Thread CPU, `torch 2.9.0+cpu`):**
   - `CompactCandidateScorer_d64` (memoryless `s_vec[32]` + `e_cands[K,20]`): **`12,099` params | `0.250 ms CPU/step`**
   - `H1_GRU_d64`: **`37,059` params | `0.344 ms CPU/step`**
   - `H2_PredGRU_d64`: **`37,319` params | `0.375 ms CPU/step`**
   - `H3_PlasticCTM_d64_T4`: **`33,604` params | `3.750 ms CPU/step`** forward (`36.936 ms CPU/trans` training rollout+BPTT in `V02 S4`).

---

## 2. Selected Controller & Headroom-First Escalation Rule

In [V03-CONSOLIDATED-CONFIGURATION.json](file:///c:/code%20land/clean-rust/experiments/hail-mary-hm00-ig01-diagnostic-v01/V03-CONSOLIDATED-CONFIGURATION.json), Hail Mary retains `AccountableEye`, `GrimoireForgeAdapter`, `PendingDRO`/`BudgetLedger`, and `IndependentExaminer`, preserves the original `has_organs=False` direct-control challenge (`H4-P`/`H4-M` `0.00%`/`0.03%`) separately, and applies a **smallest-justified-controller hierarchy**:

1. **Primary Authorized Neural Arm (`S_C` = `CompactCandidateScorer_d64`, `12,099` params, `0.250 ms/step`):** Current `s_vec[32]` + `e_cands[K, 20]` already exposes `AccountableEye` belief fraction `j_frac`, `verdict_established`, `has_valid_lib`, `has_ast_ready`, `pending_op`, `budget_avail/spent/reserved`, `regime_epoch`, `split_buckets`, and `refines_j`. `S_C` directly targets the measured `7.54%` policy/search headroom and `V03` motif/distractor ranking without unneeded recurrent/plastic compute (`15x` faster forward than `H3`).
2. **Gated Escalation 1 (`H1_R` = `GRU_d64`, `37,059` params):** *Not run unconditionally.* Unlocked **only** if `DEV_V03` headroom measurement establishes **`>= +3.0%` or `>= +10.0` units/lifetime** of lawful memory headroom ($V^*_{\text{history}} - V^*_{\text{Markov}}(s_{\text{vec}}, e_{\text{cands}})$) across Block `0/1 -> Block 2/3` wipe / `Return-to-Origin` transitions that `S_C` fails to recover.
3. **Gated Escalation 2 (`H3_R` = `Plastic CTM d=64, T=4`):** **DEFERRED / NOT AUTHORIZED for default `V03` fits.** Only unlocked if Stage-2 `S_C` vs `H1_R` demonstrates a concrete within-lifetime non-stationary adaptation opportunity exceeding its `~4,060 CPU-s` (`5`-seed) training cost, backed by `C2a/b/c` (`zeroing`, `write-freeze`, `plastic influence`) verification.

---

## 3. Matched Comparators, Exposure, Resource Envelope & Integrity Gates

- **Comparators:** `HO_with_gates` (`<=32` hyp exact DP) & `HO_depth2_receding` ([run_approximate_planning.py](file:///c:/code%20land/clean-rust/experiments/alpine-ettin-ae-04-geometry-of-foresight-v01/runs/run_approximate_planning.py)), `Constructive_Oracle_S3` ([constructive.py](file:///c:/code%20land/clean-rust/experiments/alpine-ettin-ae-04r-geometry-of-transfer-v01/ae04r/constructive.py)), `H0_R` (repaired + `R32`/`CA` contextual selector), `H0_R_noacq`, `H0_random`, and frozen `V02` checkpoints evaluated under isolated `V03` repairs (`Stage 1`). All arms are charged full physical observation, synthesis, verification, inference, amortized training, maintenance, and restoration costs.
- **Exposure (`S_C` & gated `H1_R`):** `5` independent seeds (`101, 202, 303, 404, 505`), `80` training lifetimes/fit (`20` updates $\times 4$, `2` PPO epochs, `gamma=1.0`, `clip=0.2`, `Adam 3e-4`, `cost_lambda=0.01`, scaled Huber critic `rtg / 10.0` `smooth_l1`), reporting downstream decision regret alongside critic calibration and policy/value gradient-norm ratios.
- **Resource Envelope:** CPU-only (`OMP_NUM_THREADS=1`), supervised by [supervisor.py](file:///c:/code%20land/clean-rust/experiments/alpine-ettin-es-00-scale-observatory-v01/es00/supervisor.py) + [ledger.py](file:///c:/code%20land/clean-rust/experiments/alpine-ettin-es-00-scale-observatory-v01/es00/ledger.py) (`HEADROOM_MARGIN_MIB=1536`, `mem_cap_mib=2048`). Initial S3 + Stage 1 + `S_C` (`5`-seed) + `H0_R`/`HO` + final `EVAL` requires **`~1,550–3,300 CPU-s`** (inside the `20,000 CPU-s` ceiling even if gated `H1_R` trips).
- **Mandatory Pre-`EVAL_V03` Integrity Gates (`I1–I5`):**
  1. `I1` Donor/history immutability (`30/30` Ettin + `6/6` V02 hashes intact; `0` `V02 EVAL` reuse).
  2. `I2` DRO & `BudgetLedger` conservation (`spent+reserved+available==b0`, fail-closed `BUDGET_EXHAUSTED`, `CANCEL_PENDING`/`W09`/`W08` intact, `accepted_invalid_commits==0`).
  3. `I3` Two-tier `INVOKE_DEF` verification (`VERIFICATION_EXHAUSTIVE`/`SYMBOLIC` vs labeled `VERIFICATION_PARTIAL_MULTIPOINT`; `0%` single-world false-match bypass).
  4. `I4` `DEV_V03` non-triviality (`>= 25%` genuine motif recurrence + explicit adverse recruitment distractors framed strictly as designed positive controls) & fresh `LEGACY_V03` retention, with all generators/thresholds/seeds frozen before unlocking `EVAL_V03`.
  5. `I5` Full `es00.supervisor` resource/amortization ledger, forced-action rates (`|legal_actions|==1`), and separate cross-seed `SD/SE` vs conditional eval intervals.
- **Protected Evaluation Boundaries:** `V02 EVAL (0..31)` and `AE02-CONFIRM` stay permanently sealed. `V03` splits use domain-separated `"EDEN_V03"` seeds: `DEV_V03 (2000..2015)`, `SELECT_V03 (3000..3015)`, sealed **`EVAL_V03 (4000..4031)`**, and sealed **`LEGACY_V03_EVAL (1000..1031)`** — unopened until explicit Owner Execution GO + passing S3 receipt.
