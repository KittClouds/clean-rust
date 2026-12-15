# A02-CS-CHARTER-SUPPLEMENT · `CLAUDIA · ASCENT II`

- **Parent Campaign:** `claudia-gf-a02-first-transplant-v01` ([EXPEDITION-CHARTER.md](file:///C:/code%20land/clean-rust/experiments/claudia-gf-a02-first-transplant-v01/EXPEDITION-CHARTER.md))
- **Governing Notes Bound:** `note_bf83befb788b4086` (A02 Charter), `note_77336928122a4d8e` (Preflight Review), `note_bb2e09b507cf45d7` (Channel-Symmetry Synthesis), `note_8f139c800b294f59` (Ascent II Expedition Plan), `note_aab8daaf1fd04058` (Owner Computational-Economy Amendment), `art_de8d32954c85284b` (FAS S05–S11 Synthesis — representation MSE vs behavioral decision divergence). *(Note: `note_3f019f97701847b4` is private and unread directly; open FIREFLY artifacts `art_fc3c9b5e5aa5f673`, `art_2703d6a3fd699a14`, `art_6e002f8cbfd7c811`, `art_8871b0857e8c666c`, `art_d2ed4eec3118e32a` were directly read.)*
- **Authorization Posture:** **`DESIGN_PENDING_REVIEW`** (**Execution: `UNEXECUTED — AWAITING OWNER:GO`**)
- **Qualification:** **`HOLD`**

This document integrates **`A02-CS · The Language of Computational Organs`** (`CS-00` through `CS-06`) cleanly into `A02`'s existing `Exp 00`–`Exp 05` structure and resolves the pre-flight clarifications recorded in `note_77336928122a4d8e`. It **supplements** and does not replace the A02 contracts or authorize a separate campaign.

---

## 1. Preflight Clarifications (`note_77336928122a4d8e` Resolution)

1. **Access Matrix DEV Input Clarification:** Frozen `ORG-02 -> ORG-03` **does** run ordinary forward inference (`include_targets=False`) on admitted `DEV_IN` / `DEV_EXTRAP_*` / `DEV_FRESH` inputs during evaluation. Only **label access, channel correspondence selection, scaling estimation, or gradient/ridge fitting** against any `DEV` population is strictly forbidden (all fitting/selection restricted strictly to permitted `TRAIN` families).
2. **Horizon vs. Cost Disclosure:** `R = 2` vs `R = 2` is recurrence-horizon matched, NOT compute-cost matched (`TPv3` executes `2x` logits and different downstream/seam behaviors). All `Exp 02` / `CS-02` runs must report end-to-end wall-clock `ms/root` alongside donor recurrence `R`.
3. **Out-of-Distribution Caveat for `S5`–`S7`:** Zeroing or scrambling subsets of channels (`28` learned-dependent node channels or `26` pairwise channels) inside frozen `E1.node_in` / `edge_in` injects off-manifold activation vectors. `S5`–`S7` losses measure frozen recipient sensitivity to channel removal, not standalone semantic necessity.
4. **Statistical Uncertainty (`CT04` / `§12`):** Recompute native `E1` under the exact tie-guarded scorer (`NC-A04`), report paired family-cluster 95% CIs (`B=1000`), and record `UNCERTAIN_AT_CURRENT_N` whenever any paired interval crosses the `-2.0 pp` (`DEV_IN`, protected facets) or `-1.0 pp` (`DEPTH`/`SIZE`) margin.
5. **Distinguish MSE / Representation Similarity from Equivalence (`FAS S07`, `art_de8d32954c85284b`):** High `R^2` or low `L_repr` does NOT imply behavioral parity; always verify downstream exactness and protected facets separately.

---

## 1b. Scientist 1 `Gate CS-00` Pre-Flight Clarifications (Locked Before Execution)

1. **Gather & Weight Compensation Identity:** Under `z_new = z[perm]` (`z_new[..., i] = z[..., perm[i]]`), output-producing linear layers permute rows `V_new = V[perm, :]`, `c_new = c[perm]`, while downstream linear input weights compensate via **`W_new = W[:, perm]`** (`W P^T`). Verify this algebraic identity before full replay.
2. **Non-Involutive Cycle Controls:** `Gate CS-00` native reparameterization controls MUST test non-involutive **3-cycles** (e.g. `[1, 2, 0, 3]`) and **4-cycles** (e.g. `[1, 2, 3, 0]`) generating `S4 x S4`, where `perm != inv_perm`.
3. **Algebraic Symmetry vs Floating-Point Parity & Non-Maximality:** Record intermediate residuals across composer steps and seam tensors, declared floating-point tolerances, and generator-level receipts separately from algebraic proof; never infer maximality of the full parameter symmetry group from `S4 x S4` channel invariance.
4. **State Allocation Reconciliation (`928.1 KiB` Flagged):** Carried composer state `(T_reach [B,4,64,64], T_cont [B,4,64,64], M1_up [B,12,64])` in `float32` equals `134,144 B` (`131.0 KiB`) per root, or **`4,292,608 B` (`4,192.0 KiB` = `4.09 MiB`) at `B = 32`**, unreconciled with the historical `928.1 KiB` note in A01 `SOURCE-COMPUTATIONAL-MAP.md:26`; reconcile against live `Gate CS-00` allocations upon `OWNER:GO`.
5. **Custody Checkpoint Path Lock:** Authoritative checkpoint paths match `CHECKPOINT-GENEALOGY.json` and `DONOR-RECIPIENT-ANCESTRY.json` (`D:\codex-runs\claudia-gf-v01\runs\hybrid_lineage\e1_tp_to_rgcn\full\e1_tp_to_rgcn_model.pt`, `D:\codex-runs\claudia-gf-v01\runs\tp_lineage\tp_v2\tp_v2_model.pt`, `D:\codex-runs\claudia-gf-v01\runs\tp_lineage\tp_v3\tp_v3_model.pt`).
6. **Retain Insensitive Negative Controls:** Keep and report negative controls even where channel redundancy prevents an inconsistent permutation from altering terminal predictions, separating tensor inconsistency from behavioral insensitivity.

---

## 2. Integrated Expedition Map (`CS-00..CS-06` <-> `Exp 00..Exp 05`)

| CS Stage | Parent A02 Exp | Scope Summary | Required Artifact(s) on `OWNER:GO` |
|---|---|---|---|
| **CS-00** | `Exp 00` (`Gate CS-00`) | Static channel graph (complete: [CHANNEL-DEPENDENCY-MAP.md](file:///C:/code%20land/clean-rust/experiments/claudia-gf-a02-first-transplant-v01/CHANNEL-DEPENDENCY-MAP.md), [CANDIDATE-SYMMETRY-GROUP.json](file:///C:/code%20land/clean-rust/experiments/claudia-gf-a02-first-transplant-v01/CANDIDATE-SYMMETRY-GROUP.json)); positive seam control (`P` then `P^-1`), internal coherent reparameterization across `S4 x S4`, negative controls (`NC-CS01..05`). | `SYMMETRY-REPARAMETERIZATION-RECEIPTS.json` (`UNEXECUTED`) |
| **CS-01** | `Exp 01` | Controlled feature populations `S0..S7` keeping public `g["nf"]`, `g["e_ep"]`, `b` intact; isolate deterministic `0:39` vs learned `39:67` vs pairwise `tp_edge[0:26]`, plus `>= 5` seeds `S2` and scrambled `S4`. | `STRUCTURAL-COMPUTATION-ATLAS.md` (`UNEXECUTED`) |
| **CS-02** | `Exp 02` | Independent `TPv2` and `TPv3` native parity verification (retaining native `2x` logits and high caps), `R = 2` and `R = 6` direct transplantation (`T0`) and randomized permutation probes, failure taxonomy (`7` causes). | `INDEPENDENT-DONOR-COMPATIBILITY-ATLAS.md` (`UNEXECUTED`) |
| **CS-03** | `Exp 03` | Behavioral counterfactual fingerprinting on **TRAIN-only** matched interventions (insertion, depth, branching, blocking, gate, completeness, negative, conflict, upstream, revision, disconnected, rounds); normalized block loss over verified `G`, runner-up + bootstrap stability + singular spectra; strict DEV firewall. | `CHANNEL-FINGERPRINTS` (`TRAIN` summary), `ALIGNMENT-CANDIDATES.json`, `CHANNEL-IDENTIFIABILITY-REPORT.md` (`UNEXECUTED`) |
| **CS-04** | `Exp 03` (`T0..T6`) | Translation ladder: `T0` identity, `T1` coherent permutation, `T2` permutation + **structure-preserving primitive positive scaling** (`T'_c = a_c T_{pi(c)}` followed by exact source recomputation of frontier/`max`/`sat`), `T3` full primitive reconstruction (`TPv3` scale/recompute vs unconstrained), `T4` block-linear/ridge, `T5` bounded learned bridge (`<= 25k`, `<= 1,000` steps), `T6` local adaptation (`<= 50k`, `<= 1,000` steps). Retain random-donor, public-input-only, native-donor, deterministic, and untrained adapter controls. | `FUNCTIONAL-TRANSLATION-ATLAS.md` (`UNEXECUTED`) |
| **CS-05** | `Exp 04` | Trajectory step residual `eps_dyn = ||T F_D(s, x) - F_N(Ts, x)||` restricted strictly to comparable TP composer states (never falsely equating TP and R-GCN operators); first-correct, recurrence regression, counterfactual intervention transport, locked fresh-family (`DEV_FRESH`) evaluation. | `DYNAMICAL-ALIGNMENT-ATLAS.md` (`UNEXECUTED`) |
| **CS-06** | `Exp 05` | Multi-axis classification (`Exact gauge equivalence` .. `Blocked compatibility`), candidate interface signatures ([ORGAN-INTERFACE-SIGNATURES.yaml](file:///C:/code%20land/clean-rust/experiments/claudia-gf-a02-first-transplant-v01/ORGAN-INTERFACE-SIGNATURES.yaml)), 20-question Scientist handoff, no compiler implementation. | `COMPUTATIONAL-INTERFACE-ATLAS.md` (`UNEXECUTED`) |

---

## 3. Translation Ladder Mapping (`A02 I0..I7` <-> `A02-CS T0..T6`)

- `T0` <-> `I0` (Direct frozen correspondence)
- `T1` <-> `I1` (Coherent channel permutation in `G <= S4 x S4`)
- `T2` <-> `I2` (Permutation + positive primitive calibration with source-exact recomputation of derived `tp_node[59:67]` and `tp_edge[8:26]`)
- `T3` <-> *New Refinement inside `I2`/`I3` boundary* (Primitive state `(T_reach, T_cont, M1_up)` alignment + exact derived feature reconstruction vs unconstrained seam feature affine mapping)
- `T4` <-> `I3` / `I4` (Block-linear / ridge / low-rank affine mapping, bounded `<= 25k` params)
- `T5` <-> `I5` (Bounded nonlinear learned functional bridge, `<= 25k` params, `<= 1,000` updates)
- `T6` <-> `I6` (Local recipient-interface adaptation of `E1.node_in` / `edge_in`, `<= 50k` params, `<= 1,000` updates; reference `I7` remains baseline comparator only)

---

## 4. Twenty-Question Scientist Handoff Template (Pre-Committed for Closeout)

Upon completion of authorized `Exp 00`–`Exp 05`, the closeout dossier shall provide inspectable, evidence-cited answers to Questions `1..20` of `A02-CS §14` (`CHANNEL-DEPENDENCY-MAP.md` & `CANDIDATE-SYMMETRY-GROUP.json` provide the static pre-flight baseline for Q1–Q3 pending Gate CS-00 runtime verification).
