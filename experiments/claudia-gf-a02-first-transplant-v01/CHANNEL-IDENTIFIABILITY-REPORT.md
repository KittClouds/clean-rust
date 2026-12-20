# CHANNEL-IDENTIFIABILITY-REPORT · `CLAUDIA-GF-A02 · CS-03`

**Authoritative Source:** [ALIGNMENT-CANDIDATES.json](file:///C:/code%20land/clean-rust/experiments/claudia-gf-a02-first-transplant-v01/ALIGNMENT-CANDIDATES.json)  
**Firewall:** Fitted strictly on `TRAIN_fit` (`96` balanced roots + `32` matched counterfactual edge/entity edits across `B1..B4`); zero `DEV` or `DEV_FRESH` contact.

---

## 1. Recovered Channel Alignments & Stability (`S4_reach x S4_cont`)

| Donor & Horizon | Best `pi_r` (Margin, Boot) | Best `pi_c` (Margin, Boot) | Second-Best `pi_r` | Joint Margin | Primitive Scales `a_r` / `a_c` |
|---|---|---|---|---|---|
| `TPV2_R2` | `[1, 2, 3, 0]` (`0.0158`, **`1.00`**) | `[0, 3, 2, 1]` (`0.0057`, **`1.00`**) | `[2, 1, 3, 0]` | `0.0057` | `[0.804, 0.812, 0.805, 0.718]` / `[...]` |
| `TPV2_R6` | **`[1, 2, 3, 0]`** (`0.0157`, **`1.00`**) | **`[0, 3, 2, 1]`** (`0.0053`, **`1.00`**) | `[2, 1, 3, 0]` | `0.0053` | `[0.662, 0.670, 0.670, 0.595]` / `[0.706, 0.711, 0.742, 0.714]` |
| `TPV3_R2` | `[1, 2, 0, 3]` (`0.0204`, `0.80`) | `[0, 3, 1, 2]` (`0.0084`, **`1.00`**) | `[1, 3, 0, 2]` | `0.0084` | `[0.789, 0.795, 0.804, 0.703]` / `[0.753, 0.765, 0.788, 0.762]` |
| `TPV3_R6` | **`[1, 2, 0, 3]`** (`0.0200`, `0.80`) | **`[0, 3, 1, 2]`** (`0.0082`, **`1.00`**) | `[1, 3, 0, 2]` | `0.0082` | `[0.590, 0.603, 0.606, 0.532]` / `[0.599, 0.608, 0.622, 0.602]` |

Notice cross-horizon consistency: both `TPv2` (`R=2` & `R=6`) and `TPv3` (`R=2` & `R=6`) independently recover the **exact same sector permutations** across recurrence horizons!

---

## 2. Centered Singular Spectra & Redundancy Diagnosis (`CS05`)

| Model / Block | Singular Values (`[N_obs, 4]` centered) | Condition Number | Structural Interpretation |
|---|---|---|---|
| Native `E1` `s_r` | `[250.107, 11.705, 5.219, 1.100]` | `227.4` | **Rank-1 dominated** symmetric transitive signal + moderate secondary axes |
| `TPV2_R6` `s_r` | `[248.812, 18.811, 2.658, 0.254]` | `979.2` | Channel 4 (`sv4 = 0.254`) near-null / redundant; sharp channel 1–2 swaps have small margin (`0.0157`) |
| **`TPV3_R6` `s_r`** | `[249.281, 7.665, 3.971, 2.250]` | **`110.8`** | **`8.9x` higher minor-channel singular energy (`2.250` vs `0.254`)** — less collapsed, more distributed subspace |
| Native `E1` `s_c` | `[252.417, 9.678, 2.398, 0.928]` | `272.0` | Rank-1 dominated; near-equivalent `c`-sector pairs (`margin = 0.0053–0.0084`) |
| `TPV2_R6` `s_c` | `[252.242, 4.668, 0.854, 0.309]` | `816.4` | Weak minor `s_c` axes |
| `TPV3_R6` `s_c` | `[252.185, 7.292, 1.169, 0.695]` | `362.8` | Higher minor containment energy (`2.2x` `TPv2`) |

**Identifiability Conclusion (`CS-03 §8.3` / `CS05`):**
Channel correspondence is **bootstrap-stable on `TRAIN`** (`0.80–1.00`), yet **near-equivalent in `L_fingerprint` margin (`0.005–0.020`)** due to the dominant rank-1 shared mode (`sv1 ≈ 250`). Per `§8.3`, we treat the recovered mapping as an **equivalence-class representative** rather than asserting a unique biological channel ontology.
