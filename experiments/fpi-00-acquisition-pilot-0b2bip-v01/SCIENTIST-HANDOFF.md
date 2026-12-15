# FPI-00 Stage 0B.2B-I-P — Scientist Handoff (`FPI-00-0B2BI-PILOT-V01`)

- **Disposition:** **`INSUFFICIENT_ACQUISITION_EVIDENCE`** (`Qualification: HOLD`)
- **Authorization executed:** `BOUNDED_ACQUISITION_TRAIN_TUNE_ONLY` (`DEV_CONFIRM_0B2B` remains strictly unmaterialized / `54` sealed rules untouched)
- **Resource compliance:** **`645.717 / 2,400.0 CPU-s`** cumulative (including all dev failures, Gate 00–04, 4 principal 8-epoch fits, and Gate 06–10 diagnostics); max inc RSS `123.78 MiB`; min host avail RAM `4,138.08 MiB`.

## 1. Summary of Verified Outcomes

1. **Gates 00–04 (Inherited Math, ABI, Frontier & Numerics): PASS.**
   - Parent `fpi_0b1_models.py` constants verified exact (`ETA_0_DEFAULT = 0.35`, `Z_MIN_RAW = 0.25`, `LAMBDA_P = 0.02`, `E_MAX = 4.0`, `P_MAX = 4.0`). Reconciled erroneous `0.90` prose figure in Stage `0B.2B-I`.
   - Exact `GF(3)` Bayesian solver achieved `100%` parity (`17,280/17,280` `TRAIN`, `3,840/3,840` `TUNE`), hitting `1.00000 / 0.00000` on rank-5 and identifiable queries (`0.66172 / 0.55875` overall `TUNE`). `RealLinearLMS` failed (`1.17628` `TUNE` NLL); `ExactEpisodicLookup` stayed at `1.09861` uniform.
   - Gradient isolation (`w_e/w_g` detached `0.0`), `float64` central-FD (`rel_err <= 5.21e-6`), serial-vs-batch (`5.96e-8`), repeat-reset (`0.0`), and `blk 1` zero `P` all verified exact.
2. **Gate 05 (`4` Principal `8`-Epoch Fits): COMPLETE — Out-of-Distribution Acquisition Failed.**
   - `P1` reduced `DEV_TRAIN` loss faster (`1.1010 -> 1.0777` `s20261204`, `1.1018 -> 1.0847` `s20261205`) than `P0` (`1.1013 -> 1.0938`, `1.1018 -> 1.0930`), but both architectures peaked at epoch `1–2` on `DEV_TUNE` near uniform chance (`P0: 0.32891`, `P1: 0.31745–0.32292`) and `P1` monotonically overfit `TUNE` across epochs `2–8` (`1.1402` and `1.1430` NLL).
3. **Gates 06–10 (`TUNE` Acquisition, Causal `P`, Twins & Geometry): COMPLETE.**
   - Zero gain over `A1` no-support / `A2` label-withheld (`rank-5` delta `<= 0.0` acc) and random response on `A3_alt_op` disagreeing queries (`0.325–0.328` vs `0.333`).
   - `Public twins`: `max_prob_diff = 0.0` (zero leakage); no resolution after `+1` resolving step.
   - `Causal P` (`CI-A/B/C`): `P` causally shifts outputs (`q0` TV `0.0059–0.0150`, query mutation contraction err `<= 7.2e-7`), yet zeroing `P` does not hurt performance (`-0.00434 nat` `s20261204`, `+0.00074 nat` `s20261205`).
   - Geometry anatomy identifies a clear structural bottleneck: `82.0–94.9%` of `P`'s singular value mass concentrates into a single axis (`eff_rank_2 = 1.24–1.69` out of `16`), preventing retention of a `5`-parameter `GF(3)^4` system.

## 2. All `20` Deliverable Files in `experiments/fpi-00-acquisition-pilot-0b2bip-v01/`

1. `PARENT-UPDATE-LAW-INHERITANCE-RECEIPTS.json`
2. `PILOT-PARAMETER-AND-STATE-CENSUS.json`
3. `PILOT-POPULATION-LOCK.json`
4. `GRADIENT-AND-NUMERICAL-PARITY-RECEIPTS.json`
5. `PILOT-TRAINING-TRAJECTORIES.jsonl`
6. `PILOT-RESOURCE-LEDGER.jsonl`
7. `PILOT-CHECKPOINT-INTEGRITY-RECEIPTS.json`
8. `PILOT-MATCHED-RESULTS.json`
9. `ACQUISITION-PILOT-EXECUTION-CONTRACT.md`
10. `E2OP-ABI-AND-MEMORY-ADDRESS-ATLAS.md`
11. `PILOT-REFERENCE-FRONTIER.md`
12. `TUNE-ACQUISITION-ATLAS.md`
13. `ACQUIRED-P-CAUSAL-CONTRIBUTION-ATLAS.md`
14. `PUBLIC-INFORMATION-AND-UNCERTAINTY-REPORT.md`
15. `SUPPORT-RANK-AND-QUERY-IDENTIFIABILITY-ATLAS.md`
16. `DEVELOPMENTAL-TRANSFORMATION-ANATOMY.md`
17. `NEGATIVE-DATA-LEDGER.md`
18. `ACQUISITION-PILOT-DISPOSITION.json`
19. `PROPOSED-NEXT-EXPEDITION.md` (`DESIGN_ONLY`, `HOLD`)
20. `SCIENTIST-HANDOFF.md`
