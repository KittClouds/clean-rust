# COUNTEREXAMPLE-LEDGER · `CLAUDIA-GF-A01`

Specific roots, checkpoints, and controlled fixtures refuting overbroad claims.

---


## Expedition 00 · Scorer & Instrumentation Counterexamples

- **`CE-00-01` (Spurious Credit Under All-Zero Ties, `NC_A04`):** Parent `evaluate_disaggregated` and `evaluate_bank_predictions` evaluate `np.argmax(zeros) == 0`, granting `0.3125` `gf_fq`, `0.1689` `gf_clause`, `0.5625` `bank_mode`, `0.5391` `bank_cand_legality`, and `0.2778` `bank_act_in_opt` on zero-filled dummy tensors. Any diagnostic scorer that omits exact-tie / zero-row checks can silently hallucinate non-trivial performance on degenerate or masked outputs.


## Expedition 01 · Developmental Counterexamples

- **`CE-01-01` (High `fq_acc` Masking Root Failure in Attention Baseline, `ruler_baseline`):** `ruler_baseline` reaches `0.9719` `DEV_IN fq_acc`, yet `cand_exact` is `0.7121` and `root_exact_all` is `0.1729` (including `perm_acc=0.8004` and `B4 fq_ch=0.7609`). Query-level scalar accuracy fails to detect multi-clause / permission / revision failures.
- **`CE-01-02` (Size Generalization Failure of Pre-Sparse-Norm R-GCN, `rgcn_v2`):** `rgcn_v2` achieves `0.9932` `DEV_IN` root exactness and `1.0000` `DEV_EXTRAP_DEPTH`, yet drops to `0.5430` `root_exact_all` (`0.9030` `fq_acc`) on `DEV_EXTRAP_SIZE` (`n_ent=24..48`), isolating degree/size sensitivity prior to `rgcn_v3`.
- **`CE-01-03` (Non-Monotonic Independent Sample-Budget Curves, `n512` vs `n2048` on `DEPTH d6_tgt`):** Because `n512` and `n2048` are independent cold-start training runs (not optimizer snapshots), `tp_v3` `d6_tgt` is `0.9531` (`n512`) vs `0.9297` (`n2048`), and `rgcn_v3` `d6_tgt` is `0.9922` (`n512`) vs `0.8906` (`n2048`) despite higher `DEV_IN` root exactness at `n2048`.


## Expedition 02 · Complementarity & Localization Counterexamples

- **`CE-02-01` (`cand_legality == 1.0` Zero-Unresolved Does Not Imply `ACT` in `BANK-v5 PZU`):** Despite `1.0000` resolved candidate legality on all `512` `PZU` roots, `228` roots remain true `ASK` (`188`) or `ABSTAIN` (`40`); `rgcn_v3`/`e1`/`e4` predict `ACT` on `364/512` `PZU` roots (`Pred-ACT prec=0.7582` vs `Pred-ASK prec=0.9831..1.0000`).
- **`CE-02-02` (Raw Logit Ties Detected Under `NC-A04`):** Guarding raw max logits caught exact-tie rows on `BANK-v4` (`typed_mlp=23`, `ruler_baseline=27`, `tp_v2=18`, `rgcn_v3=1`) and `BANK-v5` (`typed_mlp=4`, `tp_v2=1`), whereas `e1`, `e4`, and all `7` GF models had `0` raw ties.


## Expedition 03 · Cartography & Causal Control Counterexamples

- **`CE-03-01` (TP Stream Accessibility Without Causal Control in `E4`):** `E4`'s `q_tp` stream strongly encodes `status_all` (`0.9783` MLP probe accuracy vs `0.5112` shuffled), yet has `0.0000` counterfactual causal efficacy when swapped into `q_gate` (`CA03 != CA04`).
- **`CE-03-02` (Partial vs Complete Control Across Residual Bypass Seams):** Swapping `E1_tp_seam` flips `0.5435` of counterfactuals vs `1.0000` for `E1_hR_seam`, and `off_target_swap` on `E1_hR_seam` causes `0.0462` protected query drop (`prot_q_acc=0.9538`, drift `6.53873`) whereas `native_seam_swap` maintains `1.0000` (`drift=0.86879`).


## Expedition 04 · Trajectory & No-Op Counterexamples

- **`CE-04-01` (Late Stress-Horizon Oscillation on `DEV_IN` at `R=12`):** While `e1_tp_to_rgcn` holds `1.0000 -> 1.0000` through `R=12` on `DEV_EXTRAP_DEPTH` and `DEV_EXTRAP_SIZE`, on `DEV_IN` it oscillates/regresses from `1.000` (`R=6`) to `0.961` (`R=12`, `Osc/Reg=0.0430`); similarly `e4` drops `0.996 -> 0.957` (`Osc/Reg=0.0547`). `tp_v2`, `e2`, and `e3` regress even earlier on `DEPTH` (`tp_v2`: `0.965 -> 0.895` at `R=12`; `e3`: `0.984 -> 0.938`).
- **`CE-04-02` (Disconnected Entity Insertion Sensitivity in Global Graph Readouts vs Pure TP):** Injecting one unrelated disconnected entity causes `0.0996` (`e1`), `0.0578` (`e4`), and `0.0498` (`rgcn_v3`) max logit shift vs `0.000010` on `tp_v3`.


## Expedition 05 · Surgical Isolation Counterexamples

- **`CE-05-01` (Random-Init `ORG-01` Still Preserves `0.9580` `DEV_IN` Root Exactness vs `0.3584` Zero-TP):** Randomly initialized `ExtractedTPTransitiveOrgan` (`rand_org1`) yields `0.9580` `DEV_IN`, `0.9688` `DEPTH`, and `0.9648` `SIZE` root exactness when piped into trained `ORG-02 -> ORG-03`, demonstrating that `E1`'s `EpistemicRGCNLayerV3` downstream exploits structural non-zero random projections (`U_x^T T U_y`) from `TPSeamOutput`, not solely its `4,901` tuned scalar edge weights — while zeroing `TPSeamOutput` drops `DEV_IN` by `-63.38 pp`.
