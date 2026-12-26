# GRANULARIA-A001 · Results Receipt
## Granularity-Born Expressivity, Robust Frozen XOR & Local-Plasticity Acquisition

**Campaign:** `physis-mycelium-v01`  
**Attempt:** `granularia-a001` (strictly standalone under `Orraea-Odin/granularia-a001/`; all prior tiles untouched)  
**Authority:** `proposed` · **Qualification:** `HOLD` · **Review:** `ai_only_self_audit`  
**Static Hygiene (`src/*.odin`):** `float_hits=0`, `do_hits=0`, `src_div_hits=0`, `src_mod_hits=0`  
**Verification:** `det_ok=true`, `origin_root=0x075a96e1f7375c27`, `neg_clamps=0`, `elapsed=1,953.63 ms`, `GRANULARIA_A001_ORACLE_OK=True` (independent scalar integer + exact rational `fractions.Fraction` Python verification)

---

## 1. `G0` · Native Odin Resolution-Scaling Sweep (`16,384` Matched 3×3 Configs, `32` Ticks, Fixed `(out_p=4, out_m=5)`)

| Amplitude $A$ ($S = A/32$) | Fixed Scaled $\tau = 7S$ Vocab | `XOR` (Fixed) | Threshold-Enum Vocab | `XOR` (Enum) |
| ---: | ---: | ---: | ---: | ---: |
| `4` (`1/8`) | `1/16` | `0` | `2/16` | `0` |
| `8` (`1/4`) | `1/16` | `0` | `2/16` | `0` |
| `16` (`1/2`) | `6/16` | `0` | `11/16` | `0` |
| **`32` (`1`)** | **`8/16`** | **`1`** | `13/16` | **`6`** |
| **`64` (`2`)** | `7/16` | `0` | **`14/16`** | `2` |
| `128` (`4`) | `6/16` | `0` | `12/16` | `0` |
| `256` (`8`) | `6/16` | `0` | `11/16` | `0` |
| `512` (`16`) | `6/16` | `0` | `11/16` | `0` |
| `1024` (`32`) | `6/16` | `0` | `11/16` | `0` |

**Independently confirms Red 1's Goldilocks Granularity Curve:** Vocabulary peaks at intermediate resolution (`A = 32..64`, `14/16` at fixed `(4,5)`) and collapses monotonically back to the **`11/16`** linear continuum ceiling for $A \ge 256$ (`XOR` count drops `6 → 2 → 0`).

---

## 2. `G1` · Robust Multi-Amplitude & Multi-Time Frozen XOR Witness

Found a frozen 12-edge integer conductance vector on a 3×3 grid expressing exact **XOR (`0b0110`)** at a **single fixed threshold `tau = 1`**:
- **`K = [19, 80, 18, 89, 69, 45, 19, 20, 10, 32, 35, 10]`** (`out_p = 4, out_m = 5`, `tau = 1`)
- **Contiguous Amplitude Window:** **`A ∈ [63..70]` (`width = 8` consecutive amplitudes!)**
- **Contiguous Time Window:** **`t ∈ [29..37]` (`width = 9` consecutive ticks!)**
- **Response at `A = 68, t = 32`:** **`z = [0, 4, 4, 0]`** (**margin = `4`**, integer superposition defect **`Gamma_int = -8`**, exact rational **`Gamma_rat = 0`** verified by `verify_gr1.py`!)
- **Single-Edge Perturbation Stability (out of `24`):** **`±1: 21/24 (87.5%)` · `±2: 21/24 (87.5%)` · `±4: 18/24 (75.0%)` · `±8: 12/24 (50.0%)`**.
- **Precision-Upgrade Extinction:** **`extinct_at_S16 = true`** — multiplying both amplitude and threshold by `16×` destroys this `margin = 4`, `8`-amplitude, `9`-tick XOR witness!

---

## 3. `G2` · Local-Plasticity Acquisition from Uniform Virgin `K = 32` (Post-Reset $\mathcal{R}(S_H)$)

Starting every function from **100% uniform virgin `K = [32, ..., 32]`**, followed by destructive reset $\mathcal{R}(S_H) = (\theta_0, K_H, 0)$ and frozen fixed-threshold execution (`A = 64`):

| Acquisition Law | Learned (`/16`) | `XOR` Acquired? | `XOR` Steps | `H3a` Survive `16×` Precision (`S=16`) | `XOR` Survives `S=16`? | `H3b` Survive `8` Living Queries |
| --- | ---: | :---: | ---: | ---: | :---: | ---: |
| `A0_HEBBIAN_LOCAL` | `7/16` | `false` | `—` | `4/7` | `false` | `2/7` |
| **`A1_ELIG_3FACTOR`** | **`13/16`** | **`true`** | **`453`** | `5/13` | **`false`** | `2/13` |

- **Acquired `XOR` Witness (`A1_ELIG_3FACTOR`):** `K = [9, 26, 17, 58, 21, 28, 24, 33, 11, 70, 37, 61]`, **`z = [0, 1, 1, -1]`** at fixed `tau = 1` (independently verified in scalar Python!).
- **H3a Precision-Upgrade Failure Confirmed:** Upgrading precision `16×` broke **`8/13`** acquired functions, including **`XOR`** (`XOR_S16 = false`).
- **H3b Living-Execution Drift Confirmed:** Executing `8` unlabelled queries on a living medium eroded **`11/13`** acquired functions (`2/13` survived).

---

## 4. `G2-CONFLICT` · Red 1 Prediction #6 (Memory Loss vs. Functional Interference)

| State | Aggregate Mass $M(0)$ | `Acc(XOR)` | `Acc(AND)` |
| --- | ---: | ---: | ---: |
| After `f1 = XOR` | `347` | **`4/4`** | `—` |
| After conflicting `f2 = AND` on same gel | **`351` (`+4`)** | **`1/4`** | **`4/4`** |
| Quiet physical decay (`16` ticks) | **`178` (`-48.7%`)** | **`2/4`** | `—` |

Conflicting acquisition preserved **more physical memory** (`351 > 347 > 178`) while suffering **worse functional loss** (`1/4 < 2/4 < 4/4`) than 16 ticks of physical forgetting.
