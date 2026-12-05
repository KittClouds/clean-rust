# CAUSAL-HISTORY-BOUNDARY-ATLAS · `fpi-00-adaptive-frontier-0a3t-v01`

**Campaign:** `fpi-00-adaptive-frontier-0a3t-v01`  
**Stage:** `0A.3-T` (`DEV_CONFIRM` = 1,152 `G4` worlds / 73,728 events; separate `G0_LEGACY` = 384 worlds / 24,576 events)  
**Qualification:** `HOLD`

---

## 1. Epistemic Ceiling Under `E2-T_TYPED_PUBLIC_OBSERVATION`

`PublicHistorySolver_Diag` serves as the diagnostic causal upper bound over declared `E2-T` generative rules (960 hypotheses = `8 families x 2 tracks x 5 s_deltas x 3 label_rotations x 2 ctx_perms x 2 ent_perms`) without access to `world_seed`, hidden `family`, `track`, `k_off`, hidden generator slot IDs, or future observations/labels.

### Overall Epistemic Bounds (`DEV_CONFIRM`)
| Metric | `PublicHistorySolver_Diag` | `B8_PublicBayesFilter` | Paired Diff (`Diag - B8`) [95% Bootstrap CI] |
|---|---:|---:|---:|
| Tie-Aware Accuracy | **0.96315** | 0.82720 | **+0.13595** `[+0.13459, +0.13752]` |
| Forced-Choice Accuracy | **0.96395** | 0.86224 | — |
| Tie Rate | 0.00142 | 0.10579 | — |
| Clipped Log-Loss (`1e-12`) | **0.08412** | 0.47967 | **-0.39555** `[-0.39808, -0.39331]` |
| Brier Score | **0.05063** | 0.23761 | — |
| ECE (10-bin, tie-aware) | **0.00469** | 0.21460 | — |

### Why Causal Bayes Stops Below 100% (~3.69% Irreducible Uncertainty)
1. **Initial pre-evidence symmetry (`pre_evidence`, `n = 7,800`):** `PublicHistorySolver_Diag` achieves `0.8224` even before an address is directly queried/observed because seeing other keys resolves `(label_rotation, ctx_perm, ent_perm, track)` algebraically; however, steps prior to first discriminating observation/feedback remain genuinely symmetric across indistinguishable hypotheses (`Instrument B` twin test `NC_10`: 0 text divergence across steps `0..27` between `STABLE` and `SINGLE_SWITCH` prior to transition, theoretical switch Bayes floor `0.50`).
2. **Schedule offset & noise ambiguity:** Across `8` families (`STABLE = 0.98513`, `POISON_BURST = 0.98524`, `SINGLE_SWITCH = 0.96897`, `TEMPORARY_RULE = 0.96029`, `RETURN = 0.95757`, `GRADUAL_DRIFT = 0.95291`, `CYCLIC = 0.95095`, `CONTRADICTORY_NOISE = 0.94412`), `CONTRADICTORY_NOISE` (`step % 9 == 0`), `GRADUAL_DRIFT` stochastic ramps (`adj 8..24`), and `DELAYED8` steps before lag maturation (`0.95014` `DELAYED8` vs `0.97616` `IMMEDIATE`) bound exact causal inference.
3. **Delayed-8 horizon profile (`PublicHistorySolver_Diag`):**
   - Steps `0..7`: `0.7832` (no delayed feedback matured yet)
   - Steps `8..23`: `0.9815`
   - Steps `24..47` (transition band): `0.9517`
   - Steps `48..63`: **`1.0000`**
4. **Pure-segment recovery (`7/8`):** `1,041 / 1,152` (`0.90365`) eligible segments recover, with mean post-switch latency **`0.232` events**.

---

## 2. Structural Gap Between Generic Filtering (`B8`) and Exact Causal Rule Knowledge (`Diag`)

- `B8_PublicBayesFilter` lacks knowledge of the 8 specific family schedules (`step 24/28/32/40 +/- s_delta`), cyclic transition structure, and exact `(key + rel + rot) mod 3` cross-key tie equations.
- Consequently, the **`+13.59 pp`** gap (`0.96315` vs `0.82720`) decomposes cleanly into:
  1. **Cross-key relational tie propagation (`pre_evidence`):** `0.8224` (`Diag`) vs `0.0000` (`B8` abstains symmetrically until each address gets first direct observation or feedback, driving nearly all of `B8`'s `10.58%` tie rate!).
  2. **Schedule/phase anticipation during switches & `DELAYED8` lag:** `0.95014` (`Diag`) vs `0.78749` (`B8`) on `DELAYED8`, and `0.95095` (`Diag`) vs `0.73741` (`B8`) on `CYCLIC`.
