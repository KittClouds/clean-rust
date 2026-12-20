# FPI-00 Stage 0B.2B-II-S — Compact Operation Representation Atlas (`Gates 06, 07`)

Evaluates extraction and isolated modular execution of three distinct representations derived from the separated support-end state ([STATE-SEPARATION-FACTORIAL-RESULTS.json](file:///c:/code%20land/clean-rust/experiments/fpi-00-functional-separation-0b2biis-v01/STATE-SEPARATION-FACTORIAL-RESULTS.json)):

## 1. Raw Payload Comparison & Fidelity (`Decision D`)

| Representation | Contents | Raw Payload / Ep | Extra Execution Requirements | Reproduces Soft Query Out? | `Pop_G_Novel` (`18`) `Acc / CLL` (`s04 / s05`) | `Pop_K` (`108`) `Acc / CLL` (`s04 / s05`) |
|---|---|---:|---|---|---|---|
| **`R-P`** (`S001` `P-only`) | Active `16 × 16` FP32 `P_ctx0` | **`1,024 B`** | Frozen `C_omega` (`19,260 B`) + `conv3` + `36 B` frame | Yes (`TV=0.025–0.030` vs Native) | `0.6146 (0.7758)` / `0.6042 (0.7696)` | `0.6238 (0.7335)` / `0.5625 (0.8145)` |
| **`R-Soft`** (from `P-only`) | `5 × 3` FP32 `omega_probs` | **`60 B`** | `conv3` evaluator + `36 B` frame (**`0` NN weights**) | **Bit-exact (`max_diff = 0.0`) vs `S001`** | **`0.6146 (0.7758)` / `0.6042 (0.7696)`** | **`0.6238 (0.7335)` / `0.5625 (0.8145)`** |
| **`R-Soft`** (from `Native`) | `5 × 3` FP32 `omega_probs` | **`60 B`** | `conv3` evaluator + `36 B` frame (**`0` NN weights**) | **Bit-exact (`max_diff = 0.0`) vs `S111`** | **`0.6042 (0.7815)` / `0.5868 (0.7693)`** | **`0.6343 (0.7285)` / `0.5515 (0.8119)`** |
| **`R-Hard`** (from `P-only`) | `5` modal ternary ints | **`5 B`** | Exact `eval_affine` / one-hot `conv3` + `36 B` frame | Only hard argmax (`TV=0.19–0.21`) | Exact `7/7 = 1.0000` when coeff exact; collapses CLL overall! | `0.6262 (10.330)` / `0.5567 (12.248)` |
| **`R-Hard`** (from `Native`) | `5` modal ternary ints | **`5 B`** | Exact `eval_affine` / one-hot `conv3` + `36 B` frame | Only hard argmax | — | `0.6325 (10.154)` / `0.5515 (12.392)` |

## 2. Crucial Quantitative & Scientific Distinctions (`Gates 06–07`)

1. **`R-Soft` (`60 B`) Zero-Loss Readout Parity & Exact Pushforward:** Executing `R-Soft` through isolated `compose_modular_probs` reproduces native (`S111`) and `P-only` (`S001`) predictions to **`0.0` (`< 1e-6`)**, and exact `243`-rule pushforward transport matches native `u`-space execution within **`<= 2.12e-7`** (whereas multiplying transformed `x`-marginals fails by `0.586–0.635`). Note that `R-Soft` requires **zero neural weights (`0 B` of `C_omega` or `core`)** at query time!
2. **`R-Hard` (`5 B`) Proper-Loss Catastrophe on Uncertain Episodes:** Because `R-Hard` discards uncertainty (`entropy ~ 0.50–0.60` nats across `Pop_K`), every mispredicted query gets `p_true = 0 -> LOG_PROB_FLOOR (1e-12)`, **exploding Clipped Log Loss from `0.73–0.81` (`R-Soft`) to `10.15–12.39` (`R-Hard`)** on `Pop_K` (`11.72–12.39` on `Pop_G`), even while achieving `1.0000` acc (`-0.0` CLL) on the `7/18` conditional exact subset!
3. **Why `R-Hard` & `R-Soft` Are Derived Execution Payloads, Not Complete Adaptive States:** As `FIREFLY XV–XVI` (`note_29449c070fe84da8`) establishes, factorized coefficient packets discard:
   - Continued online plastic revision capability (`apply_P_delta_update` operates on `16 × 16` `P`, not `R-Soft`/`R-Hard`);
   - Support-history provenance & `M`/`h` state;
   - Joint correlated uncertainty across coefficients (`(w, b)` correlations under rank-deficient evidence);
   - Exact evidence retraction / unlearning.
   Neither `R-Hard` nor `R-Soft` substitutes for testing true neural state (`P_ctx0`) transplantation in Stage III!
