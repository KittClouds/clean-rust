# SYNAPTOGENESIS-`a002` — Results (`Great Debate · X` Follow-Up, `Tile-Tech #078`)

- **Campaign / Run / Attempt:** `ginger-kitsune-odin-lab-v01` · `synaptogenesis-a002` · `a002`
- **Status:** `completed` (`proposed` / **`HOLD`** / `ai_only_self_audit`)
- **Sealed Predecessor Untouched:** `synaptogenesis/src/sg_crucible.odin` SHA-256 `2986042a7c3386f7235b8e0352f768e8091e2b6e86608dd4f8a1007273835d47` (verified unchanged).
- **Hygiene / Tests / Determinism / Oracle:**
  - `STATIC_SCAN`: `float_hits=0`, `do_hits=0`, `src_div_hits=0`, `src_mod_hits=0`
  - `odin test src`: **`4/4` passed in `90.6522ms`** (`0` leaks, `0` bad frees, `0` warm allocs / `10,000` ops)
  - `run1 == run2`: byte-identical `sg2_raw.json` (SHA-256 `aa60f0c05f8561c1eb0417f84beeb58a510fd48fb243974b8bcc30bb86fa0f69`, `receipt_root=0x59da54c020cfbbda`)
  - Python 3 stdlib oracle: `SG2_ORACLE_OK=True`, `failed=[]`

## 1. All Three Catches Verified

1. **Catch 1 — Physically Realized Sparse Memory (Zero Hidden Dense Array):**
   - Dense `[64*8]i64`: **`4,096 B`**
   - `Gda2_Sparse_32` (SoA packed): **`360 B`** actual `size_of` (**`11.38×`** real reduction)
   - `Gda2_Sparse_64` (SoA packed): **`712 B`** actual `size_of` (**`5.75×`** real reduction)
   - Exact parity vs `attention/src.attn_gda2_step_q20` across 200 multi-step updates: **`0` mismatches, `0` L1 error**.
2. **Catch 2 — Real Live Donor Imports (Zero Lookalikes):**
   - `attention/src`: `attn_gda2_step_q20` (dense baseline & Catch-3 theorem)
   - `credit/src`: `crd_clamp`, `crd_rshift_sym`
   - `homeostasis/src`: `hm_isqrt_u128` (per-key L2 energy decay regulation)
   - `qst/v2` + `qst/src`: `one_hot_receipt_step` (real two-strike evidence selector)
   - `liquid_transducer-a003/src`: `Lst_Cell_640`, `lst_tick` (real contextual phase/error monitor)
   - *(Note: per-crystal QST lock counters, 16-tick sliding mismatch bitmask, and sparse GDA2 SoA kernel are explicitly declared campaign-local glue inside `synaptogenesis-a002/src/`.)*
3. **Catch 3 — True Cryostasis Invariance ($b=w=0 \implies S_t = \operatorname{Diag}(\alpha_t) S_{t-1}$):**
   - `b = 0, w = 0, α < 1` (`~0.9844`): **`drift = 1,247,214`** after `100` ticks (decays!)
   - `b = 0, w = 0, α = ATTN_Q20_ONE`: **`drift = 0`** after `1,000` ticks (bitwise exact!)

## 2. Three Plasticities (`8` seeds × `5` unannounced phases: `A → B10% → A → B10% → A`, `ctx=0`)

| Arm | `A1_End` | `B1_10%` | `Ret1_A` | `Ret_B2` | `Ret2_A` | `PhysB` | `NZ` | `Wakes` | `Births` |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `GDA2_FIXED` | 100.00% | 91.60% | 83.33% | 76.04% | 83.33% | 4,096 | 32 | 0 | 0 |
| `GDA2_HOMEO` | 100.00% | 90.62% | 83.59% | 72.66% | 83.59% | 4,096 | 32 | 0 | 0 |
| `GDA2_QST_DECAY` | 100.00% | 99.41% | 52.08% | 45.83% | 53.91% | 4,096 | 32 | 0 | 0 |
| `GDA2_QST_PINNED` | 100.00% | **99.80%** | 53.12% | 48.44% | 53.91% | 4,096 | 32 | 0 | 0 |
| `GDA2_PHYS_SPARSE` | 100.00% | 89.45% | **84.38%** | **77.08%** | **83.85%** | **712** | 32 | 0 | 0 |
| `GDA2_CTX_SHELTER` | 100.00% | 90.82% | 78.39% | 72.14% | 82.81% | 2,848 | 128 | 5 | 3 |
| **`GDA2_TRI_PLASTIC`** | **100.00%** | **99.02%** | **79.69%** | **73.70%** | **79.95%** | **2,848** | 120 | 3 | 3 |

### Hillclimb Log (`GDA2_TRI_PLASTIC`)

- **Iter 1 (global lock, decaying `miss_score`):** `B1_10%=96.09%`, `Ret1_A=71.88%`, `Ret_B2=59.38%`, `Ret2_A=61.20%` (`wakes=3, births=3`).
- **Iter 2 (ADOPTED — per-crystal QST locks + exact 16-tick sliding mismatch bitmask + mature-birth gate):** `B1_10%=99.02%` (`+2.93 pp`), `Ret1_A=79.69%` (`+7.81 pp`), `Ret_B2=73.70%` (`+14.32 pp`), `Ret2_A=79.95%` (`+18.75 pp`). Compared to `GDA2_QST_PINNED`, recovers **`+26.57 / +25.26 / +26.04 pp`** on unannounced returns while keeping **`99.02%`** noise immunity (`+7.42 pp` vs `GDA2_FIXED`) in **`2,848 B`** physically allocated (`4 × 712 B` crystal bank, zero hidden dense arrays!).

## 3. ALKAHEST Challenger: $C_t = D_{Q,t}^\top D_{K,t} + E_t$ (`8` seeds, rank-2 law + `8` exceptions, `25%` held-out)

| Arm | `TrainMAE` | **`UnseenMAE`** | **`ExcMAE`** | `NZ_Bef` | `NZ_Aft` | `FacCryst` | `L1_Drop` |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `RES_FACTORIZED_ONLY` | 2.554 | 2.854 | 8.234 | 0.0 | 0.0 | 0.00 | 0.0 |
| `RES_DIRECT_SPARSE_ONLY` | 0.000 | 3.998 | 0.000 | 195.1 | 195.1 | 0.00 | 0.0 |
| `RES_FACTOR_PLUS_SPARSE` | 0.000 | 4.152 | 0.000 | 195.1 | 195.1 | 0.00 | 0.0 |
| **`RES_CRYSTALLIZE`** | **0.000** | **0.821** | **0.000** | 195.1 | **76.4** | **1.38** | **607.9** |

- **`RES_CRYSTALLIZE` discovers shared structure directly from accumulated exceptions** without peeking at held-out pairs: cuts `UnseenMAE` **`4.87×`** vs direct sparse (`3.998 → 0.821`), **`3.48×`** vs pure low-rank (`2.854 → 0.821`), **`5.06×`** vs non-crystallizing factor+sparse (`4.152 → 0.821`), keeps **`ExcMAE = 0.000`**, and shrinks residual nonzeros **`-60.8%`** (`195.1 → 76.4`).
