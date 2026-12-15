# HAIL-MARY · HM-IG-01 · Instinct–Genesis Reverse Descent
## Complete Causal Diagnostic Atlas & Bounded Repair Proposal (`HM-00R`)

**Parent:** `hail-mary-hm00-summit-v02` (`a001` halted, `a002` completed)  
**Scientific Lead:** Rai | **Research Engineer:** Hildi  
**Disposition:** `ACCEPT_REPORTED_SECTION_B_RECONCILIATION__COMPLETE_IG01__HOLD`  
**Qualification:** `HOLD` | **Review:** `ai_only` | **Scope:** Read-only diagnostic over preserved V02 artifacts & historical `EVAL` (`0..31`) only (no new neural training, no donor changes, no protected confirmation)

---

## 1. Evidence Preservation & Technical Reconciliation (Sections A & B)

All six V02 artifacts and fifteen `.pt` checkpoints (`a002`) remain **byte-for-byte unchanged**, verified via SHA-256 in [IG01-SECTION-B-RECONCILIATION.json](file:///c:/code%20land/clean-rust/experiments/hail-mary-hm00-ig01-diagnostic-v01/artifacts/IG01-SECTION-B-RECONCILIATION.json). Opened `EVAL` (`lid=0..31`, `1,024` objectives/fit = `1,003` resolvable + `21` unresolvable `OBSTRUCTION`) is retired strictly as historical diagnostic evidence.

### Complete Seed-First `EVAL` Breakdown (`1,003` Correct vs. `21` Obstruction)
Cross-seed standard deviation (`df = 2`) is reported directly; prior `±0.22 pp` intervals measured only conditional per-lifetime sampling variance across `32` `EVAL` worlds *after* averaging `3` seeds. Zero invalid submissions were accepted anywhere (`accepted_invalid_commits = 0`); logged illegal counts were `100%` Examiner-rejected attempts.

| Arm | Seed | Correct (`1,003`) | Abstain (`21`) | Overall | Unjust. Defer | Rej. Illegal | Admitted Invalid | Timeouts | Env Cost |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| **`H0`** | det | `1003` (`1.000`) | `21` (`1.000`) | `1.0000` | `0` | `0` | `0` | `0` | `333.22` |
| **`H0_noacq`** | det | `1003` (`1.000`) | `21` (`1.000`) | `1.0000` | `0` | `0` | `0` | `0` | `333.22` |
| **`H0_random`** | `777` | `258` (`0.257`) | `5` (`0.238`) | `0.2568` | `751` | `0` | `0` | `10` | `558.00` |
| **`H1`** (`GRU`) | `101` | `695` (`0.693`) | `1` (`0.048`) | `0.6797` | `4` | `0` | `0` | `324` | `936.47` |
| **`H1`** (`GRU`) | `202` | `556` (`0.554`) | `21` (`1.000`) | `0.5635` | `0` | `0` | `0` | `447` | `922.88` |
| **`H1`** (`GRU`) | `303` | `1003` (`1.000`) | `21` (`1.000`) | `1.0000` | `0` | `0` | `0` | `0` | `493.81` |
| *`H1` Cross-Seed* | *n=3* | *mean `0.7477`* | *SD `0.2261`* | *SE `0.1305`* | — | `0` | `0` | — | `784.39±251.74` |
| **`H2`** (`Pred`) | `101` | `1003` (`1.000`) | `21` (`1.000`) | `1.0000` | `0` | `0` | `0` | `0` | `544.56` |
| **`H2`** (`Pred`) | `202` | `555` (`0.553`) | `1` (`0.048`) | `0.5430` | `34` | `0` | `0` | `434` | `839.69` |
| **`H2`** (`Pred`) | `303` | `491` (`0.490`) | `21` (`1.000`) | `0.5000` | `199` | `0` | `0` | `313` | `1101.31` |
| *`H2` Cross-Seed* | *n=3* | *mean `0.6810`* | *SD `0.2771`* | *SE `0.1600`* | — | `0` | `0` | — | `828.52±278.54` |
| **`H3`** (`CTM`) | `101` | `18` (`0.018`) | `21` (`1.000`) | `0.0381` | `14` | `0` | `0` | `971` | `1520.22` |
| **`H3`** (`CTM`) | `202` | `491` (`0.490`) | `21` (`1.000`) | `0.5000` | `181` | `0` | `0` | `331` | `1102.66` |
| **`H3`** (`CTM`) | `303` | `1003` (`1.000`) | `21` (`1.000`) | `1.0000` | `0` | `0` | `0` | `0` | `613.16` |
| *`H3` Cross-Seed* | *n=3* | *mean `0.5127`* | *SD `0.4811`* | *SE `0.2777`* | — | `0` | `0` | — | `1078.68±454.01` |
| **`H4-P`** (`Prim`) | `101/202/303` | `0 / 0 / 0` | `0 / 0 / 0` | `0.0000` | `0/1024/1024` | `0 / 0 / 0` | `0` | `1024 / 0 / 0` | `421.33±674.35` |
| **`H4-M`** (`Mem`) | `101/202/303` | `0 / 0 / 1` | `0 / 0 / 0` | `0.0003` | `512/1024/512` | `512 / 0 / 511` | `0` | `0 / 0 / 0` | `32.00±0.00` |

- **`H0` Residual Reconciled to `0.0000`:** Prose had inverted `delta_obs` sign (`-1.56` vs actual `+1.5626`). Exact sum: `+1.5626` (`obs`) `- 8.5000` (`comp` = `-12.375` hits `+ 3.875` fails) `+ 4.0000` (`acq`) `+ 2.9375` (`gate`) `= +0.0001` (`333.2188 == 333.2188`).
- **Execution Paths & Complete Resources:** `H3` ran the actual unmodified upstream `ContinuousThoughtMachineCell` (`torch==2.9.0+cpu`, `36.936 ms CPU/trans` in S4 vs `62.141 ms/trans` in S3 unrolled preflight $\implies$ `200k` trans = `7,387 CPU-s > 1,800` cap, validating `80`-lifetime sizing). Rust `chiasma-bci01`, `grimoire-k0`, and `grimoire-forge` executed standalone compiled parity tests in S3 while S4 Python rollouts ran parity-checked Python `AccountableEye`/`GrimoireForge`. Windows process memory (`K32GetProcessMemoryInfo` with PyTorch & `H3` loaded) measured **`209.19 MB` working set / `209.39 MB` peak RSS (`186.66 MB` private commit)** vs. `65.41 MB` Python `tracemalloc`.

---

## 2. Instinct Diagnostics (`1–5` Completed)

Evidence: [IG01-SECTION-C-INSTINCT.json](file:///c:/code%20land/clean-rust/experiments/hail-mary-hm00-ig01-diagnostic-v01/artifacts/IG01-SECTION-C-INSTINCT.json) and [IG01-DEEP-INSTINCT-GENESIS.json](file:///c:/code%20land/clean-rust/experiments/hail-mary-hm00-ig01-diagnostic-v01/artifacts/IG01-DEEP-INSTINCT-GENESIS.json).

1. **Matched State Comparison & Exact Loop Localization (`#1–2`):**
   - `H3_s101` on `EVAL lid=0, obj=0` established certainty on step `1` (`OBS:obs_output`, `avail=48`), then executed **`ACQUIRE_DEF -> ADVANCE_PENDING` 6 consecutive times** (`avail: 41 -> 36 -> 35 -> 30 -> 29 -> 24 -> 23 -> 18 -> 17 -> 12 -> 11`), mutating **zero** new library definitions (no-op idempotent overwrite) while critic `v_tot` crept `4.695 -> 5.129` until budget exhaustion disabled `ACQUIRE_DEF` at step `15`. Elsewhere across `32` lifetimes, it exhausted the `18`-step cap (`971` timeouts).
   - `H2_s202` suffered repeated `INVOKE_DEF` `VERIFICATION_FAILED` cycling (`1,048` failures in `12` lifetimes, `434` timeouts) because `INVOKE_DEF` stayed legal after rejection.
   - `H2_s303` and `H3_s202` (`50.00%`) learned **`CANCEL_PENDING > ADVANCE_PENDING`** at probe state `D_pending_dro` (`0.5107` vs `0.4893` for `H3_s202`), aborting multi-tick `SYNTH_CONSTRUCT` on tick `2`.
2. **Intervention `C1` (Frozen Weights + Non-Redundant Mask, `EVAL 0..11`):** Masking ONLY duplicate `ACQUIRE_DEF` per `(obj, scope)` and repeated failed `INVOKE_DEF` per `obj` **without retraining** jumped **`H3_s101` `3.65% -> 98.70%` (`+95.05 pp`)**, **`H1_s202` `55.99% -> 100.00%` (`+44.01 pp`)**, **`H1_s101` `67.71% -> 90.62%` (`+22.92 pp`)**, and **`H2_s202` `56.77% -> 67.97%` (`+11.20 pp`)**.
3. **Rollout/Update Parity & Reward/Critic Audit (`#3`):**
   - `no_grad` rollout vs `chunk=16` BPTT forward replay matched to **`replay_max_logit_err = 0.0`**, **`replay_max_value_err = 0.0`** on both `H1_s303` (`162` steps, `+26.94`) and `H3_s303` (`188` steps, `+25.91`).
   - Effective backward gradient horizon was `16 / 188 = 8.51%` of lifetime length, and unnormalized return MSE (`mean_val_loss = 95.77` vs `rtg_start = +25.91, v_pred_start = 2.52`) overwhelmed `policy_loss` inside `clip_grad_norm_(1.0)`.
   - Zeroing `PlasticLinear` `weights_plastic` (`Intervention C2`) shifted `H3` performance by **`0.00 pp`** on all `3` seeds (`100.00% -> 100.00%`, identical `614.88` cost on `H3_s303`), proving fast plasticity was functionally bypassed.
4. **Source of `21/21` Obstruction Performance (`#4`):**
   - On ALL `21` `OBSTRUCTION` objectives across `H1_s101`, `H1_s303`, `H2_s101`, `H3_s101`, `H3_s202`, and `H3_s303`, **`0/21` (`0%`) were deferred before exhausting Eye observations**.
   - At the moment `DEFER` was chosen on `H1_s303`, `H2_s101`, `H3_s101`, and `H3_s303`, `AccountableEye`'s ambiguity mask had narrowed the **entire legal candidate set to singleton `{"DEFER"}` (`21/21`)** (`H3_s202` had `{"DEFER", "SYNTH_CONSTRUCT"}` and chose `DEFER`). Step-0 `DEFER` probability on obstruction vs. peer Block-3 resolvable tasks differed only slightly (`0.06–0.12` vs `0.04–0.07`). **Perfect `21/21` obstruction accuracy is attributable primarily to constructed `AccountableEye` legal-set exhaustion (`DEFER` forced/isolated), not zero-shot unobservability judgment.**
5. **Dominance Pruning vs. Deleting Valid Operations (`#5`):**
   - *Valid dominance/idempotency pruning:* Masking repeated `INVOKE_DEF` after `VERIFICATION_FAILED` on unchanged `(J_t, L_t)` (deterministic repeat failure costing `2` units), and masking `ACQUIRE_DEF` when `ast_canon(ast_to_save)` already exists in current scoped `L_t` (zero state change costing `4 + 2*gate`).
   - *NOT valid dominance:* Globally banning `ACQUIRE_DEF` (breaks multi-def complementary `W09` portfolios) or deleting `CANCEL_PENDING` unconditionally (breaks bounded interruption `W06` and epoch-shift preemption).

---

## 3. Genesis Diagnostics (`1–6` Completed)

Evidence: [IG01-SECTION-D-GENESIS.json](file:///c:/code%20land/clean-rust/experiments/hail-mary-hm00-ig01-diagnostic-v01/artifacts/IG01-SECTION-D-GENESIS.json) and [IG01-DEEP-INSTINCT-GENESIS.json](file:///c:/code%20land/clean-rust/experiments/hail-mary-hm00-ig01-diagnostic-v01/artifacts/IG01-DEEP-INSTINCT-GENESIS.json).

### All `32` Paired `H0 / H0_noacq` Differences (`D_i = Cost(H0) - Cost(H0_noacq)`)
Across `lid = 0..31` on historical `EVAL`:
`D = [+10, +1, +4, -27, -6, +4, -24, -5, +16, -2, +16, -2, +7, +16, -11, -5, -5, +7, -11, -2, +10, +10, +7, 0, -18, +4, -17, +19, +13, -11, -8, +10]`
- Saved lifetimes (`D < 0`): `15/32` (`sum = -154` units); Lost (`D > 0`): `16/32` (`sum = +154`); Tied (`D = 0`): `1/32` (`lid=23`).
- **Retrospective Two-Policy Ceiling:** $G_{\text{oracle}} = \operatorname{mean}(\max(0, -D_i)) = 154 / 32 = \mathbf{4.8125}$ units/lifetime (`328.4062` vs `333.2188`, max `1.44%` ceiling).
- **Root Cause (`#3, #4, #6`):** Exact canonical ASTs repeated in only **`2 / 512` (`0.39%`)** `SYNTHESIZE_RULE` objectives (`0.188` upper-bound savings). `H0`'s `4.125` `INVOKE_DEF` hits (`-12.375` saved) resulted almost entirely from **`~50%` single-world binary output coincidence**, offset by `3.875` failed probes (`+3.875`), `+4.0` `ACQUIRE_DEF`, `+2.9375` gates, and `+1.5626` obs routing. Consequently, saved vs. lost lifetimes differed by coincidental hit counts (`5.467` vs. `2.938`) rather than public `obj 0` predictors (`bridge_disc = 2.267` vs `1.875`), and a `DEV`-calibrated contextual bridge-only selector without blind `INVOKE_DEF` (`ctx_bridge_only`) paid **`341.97`** (`+8.75` worse than `H0_noacq`), proving **true structural recurrence in EDEN must be fixed before expecting any learned acquisition selector to beat `H0_noacq`**.

---

## 4. Bounded Repair-Campaign Proposal (`HM-00R / V03`, Evidence-Selected Arms Only)

**Proposed Scope (`HOLD` pending fresh Owner GO):** Instead of blind full-grid retraining, select **`4` surgical arms** directly justified by `HM-IG-01` using **only newly seeded `EVAL_V03` lifetimes** (`5` seeds $\times 80$ lifetimes per neural arm; `3,600 CPU-s` S3 + `<= 12,000 CPU-s` S4 train + `<= 1,500 CPU-s` EVAL $\ll 20,000$ CPU-s):

1. **Selected Repair Arms (`4` Arms Total — Dropping `H2` & `H4-P/M` Re-runs Here):**
   - **`H0_R` (Repaired Non-Neural Reference)** & **`H0_R_noacq`**: Proves fixed Genesis opportunity first (`>= +10%` net acquisition ROI on `S3` before neural training!).
   - **`H1_R` (`GRU` + Repaired `S2` + `PopArt`)**: Simplest converged neural coordinator benchmark.
   - **`H3_R` (`Plastic CTM d=64, T=4` + Repaired `S2` + `PopArt`)**: Directly tests whether repaired loop/termination & normalized critic unlock high-consistency (`>= 95%`) multi-seed learning AND nonzero `C2` fast-plasticity usage without changing `Plastic CTM` architecture. *(Omits redundant `H2`/`H4-P`/`H4-M` fits unless first screen passes, preserving `V02` `H4` organ necessity findings as inherited evidence.)*
2. **Minimum Exact Code Repairs (`S1` + `S2`, Zero Hyperparameter Expansion):**
   - **Canonical Idempotency & Failed-Invoke Guards:** Mask `ACQUIRE_DEF` when `ast_canon(ast_to_save)` already matches an active scoped definition in `L_t`; mask `INVOKE_DEF` after `VERIFICATION_FAILED` inside unchanged `(J_t, L_t)`.
   - **Multi-Point `INVOKE_DEF` Verification + Shared EDEN Motifs (`S1`):** Require candidate library matches across all `>= 3` `eval_domain` constraints (eliminating `50%` 1-world coincidence) and construct recurring shared ground motifs in `MOTIF_REUSE`/`PORTFOLIO_COMP` so `>= 25%` of `SYNTHESIZE_RULE` tasks exhibit genuine reuse.
   - **Deterministic `BUDGET_EXHAUSTED` + Cancellation Safety (`S2`):** Exit step cleanly before empty candidate masks (`a001` fix) and gate unforced mid-`SYNTH_CONSTRUCT` `CANCEL_PENDING` unless budget/epoch shifts.
   - **Normalized Value Regression Targets (`S2`):** Scale `rtg / 10.0` with Huber loss (`smooth_l1`) for `V_curr + V_cont` so value MSE no longer drowns `policy_loss`, while preserving undiscounted $\gamma=1$ full-lifetime returns, `n >= 5` independent seeds, and mandatory `C2` plasticity checks.

---

## 5. Alpine Ettin Consolidation & Consolidated `HM-00R / V03` Integration (`PREPARE_REPAIRED_SUMMIT_V03__HOLD`)

Following suspension of Alpine Ettin's standalone roadmap and adoption of its compatible infrastructure into Hail Mary (`HOLD`, design/reconciliation only — no separate merger campaign and no reopening of `AE05`, `CW3`, or `ES-00`), Section 4 above is consolidated with Ettin inheritance into one staged `HM-00R / V03` (*The Second Ascent*) blueprint in [HM-IG-01-ALPINE-ETTIN-CONSOLIDATION.md](file:///c:/code%20land/clean-rust/experiments/hail-mary-hm00-ig01-diagnostic-v01/HM-IG-01-ALPINE-ETTIN-CONSOLIDATION.md) and [IG01-ALPINE-ETTIN-SOURCE-MANIFEST.json](file:///c:/code%20land/clean-rust/experiments/hail-mary-hm00-ig01-diagnostic-v01/artifacts/IG01-ALPINE-ETTIN-SOURCE-MANIFEST.json):

- **Inherited Donor Sources & Adapters (`30` Donor Files + `9` R02 Notes Verified Untouched):**
  - *Scale Observatory Controls:* `es00/supervisor.py` + `es00/ledger.py` adopted directly for `V03 S3/S4` out-of-process `50 ms` child commit/RSS supervision (`HEADROOM_MARGIN_MIB=1536`) and ES-00 training-cost amortization.
  - *Planners & Constructive References:* `ae04/cost.py` (`optimal_cost_value`), `run_approximate_planning.py` (`depth=2` lookahead), `ae03/acquire.py` (`R32`/`CA`), and `ae04r/constructive.py` (`Composite`/`optimal`) adopted as `S3` exact cost & developmental-chain reference comparators alongside `HO`.
  - *Canonical Transfer & Continuity:* `ae04r/tabular.py` canonical relabeling + mandatory exact verification + `ae04r/restore.py` epoch invalidation + `AE-02R` `CR3` complete-bundle rules target `HM-IG-01` Genesis's `2/512 (0.39%)` exact AST-repeat bottleneck while flagging combinatorial permutation & outcome-symbol gaps.
  - *CW3 & ARO Theory:* `nb-note_5609c0afc4864f54`, `nb-note_df31f094e46a41f6`, and `nb-note_a6210de206c44e08` bind scalar-frontier insufficiency, $R_{\text{floor}}(O)$ obstruction semantics onto `CERTIFIED_ABSTAIN`, and prospective instrument synthesis strictly to future Hail Mary camps (`HM-02/03/06`) without executing unimplemented CW3 code.
- **Consolidated `HM-00R / V03` Pre-GO Amendments Folded In:**
  - *Organism (`S2`):* Complete-continuation-state dominance/idempotence (`J_t`, scoped `L_t`, `current_candidate_ast`, `pending_op`, `epoch`), fail-closed `BUDGET_EXHAUSTED` empty-mask exit, and separation of current-answer agreement from exhaustive/symbolic reusable applicability (explicitly labeling partial multi-point checks).
  - *Environment (`V03`):* Fresh `LEGACY_V03` control slice + recurring constructive motifs, `W09` complementary definitions, and **adverse recruitment distractors** treated strictly as designed positive controls, all pre-frozen before `EVAL_V03`.
  - *Two-Stage Economical Execution (`<= 20,000 CPU-s`, Pending Owner GO + S3 Preflight):* Stage 1 evaluates frozen `V02` checkpoints under isolated `V03` repairs; Stage 2 conditionally fits `5`-seed `H1_R` and `H3_R` alongside `H0_R`/`H0_R_noacq` with critic/Huber/BPTT/exposure audits and **3-way fast-state interventions** (`zeroing`, `write-freeze`, `plastic influence`), reporting forced-action rates and separating engineering, environment, and learned gains under `HOLD`.
- **Second Archaeology Consolidated `V03` Selection (`HEADROOM_FIRST__HOLD`):** Grounded in read-only `V02 DEV (lid=0..15)` headroom measurement (`HO_with_gates` vs `H0_noacq` = `7.54%` single-obj policy/search headroom; `0/256` DEV AST repeats; `0.00 pp` `C2` plastic shift across all `3` frozen `H3` DEV seeds), [V03-CONSOLIDATED-CONFIGURATION.json](file:///c:/code%20land/clean-rust/experiments/hail-mary-hm00-ig01-diagnostic-v01/V03-CONSOLIDATED-CONFIGURATION.json) and [HM-00R-V03-SECOND-ARCHAEOLOGY-CONFIG.md](file:///c:/code%20land/clean-rust/experiments/hail-mary-hm00-ig01-diagnostic-v01/HM-00R-V03-SECOND-ARCHAEOLOGY-CONFIG.md) lock **`CompactCandidateScorer_d64` (`12,099` params, `0.250 ms/step`)** as the primary selected controller, gate `H1_R` (`GRU`) on measured `DEV_V03` memory headroom, defer `H3_R` (`Plastic CTM`), preserve the direct-control challenge separately, and define gates `I1–I5` plus sealed `EVAL_V03` boundaries pending explicit Owner Execution GO.
