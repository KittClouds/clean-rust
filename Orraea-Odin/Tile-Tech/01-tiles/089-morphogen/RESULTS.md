# `MORPHOGEN-A001` — Results (Residual-Directed Organogenesis)

- **Campaign / Run:** `ginger-kitsune-odin-lab-v01` · `morphogen-a001` · Tag: `Tempest`
- **The Orbital Shot (Lacey):** *"What if the organism's residual doesn't merely tell it what to learn, but tells it what kind of computational organ it needs to grow?"*
- **Live Read-Only Donors (100% untouched):** `cap-frozen/src` (`080`), `walshveil/src` (`067`, live `wv.fwht_column`), `yggdrasil/src` (`061`, live `ygg.depth_bin`), `credit/src` (`021`, live `crd.crd_clamp`).
- **Build & verification:** Odin `dev-2026-12` (`-o:speed -microarch:native -vet -vet-nil-deref -vet-uninitialized -warnings-as-errors`, bounds ON); `STATIC_SCAN float_hits=0 do_hits=0 src_div_hits=0 src_mod_hits=0`; `2/2` tests in `63.3091ms` (`0` warm heap allocs, `0` leaks, `0` bad frees); **`0` conservation drifts across ALL `7 × 8 × 16 = 896` runs**.
- **Determinism & oracle:** `run1 == run2` SHA-256 `608c69b1d5e05027356ba68fb7f6353c854db78022cd91613ed2b03af98cbf12` (`21,925 B`), `FINAL_RECEIPT_ROOT = 0xe374c39e4f017e08`, `MG_ORACLE_OK=True failed=[]` (`11/11`).
- **Authority & qualification:** `proposed` / `HOLD` / `ai_only_self_audit`.

## Final Run (`Elias-gamma Bit-MDL` + `12.5%`-tail Trimmed Mean + Range-Free `R1` + Backfit Guard)

| World | Arm | `UnNEEx%` | `NE_MAE` | `AllMAE` | `PackB` | `Births` | `Rev` | `Drft` | `Born[R1,XO,CI,2A]` | `P1/P2/P3` (`W6`) |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | --- | --- |
| `W0_NOISE` | `DIRECT_SP` | `11.61%` | `2.171` | `2.171` | `546` | `0.00` | `0.0` | `0` | `[0,0,0,0]` | - |
| `W0_NOISE` | `MORPH_BLND` | `10.43%` | `2.233` | `2.233` | `535` | `0.69` | `0.0` | `0` | `[10,0,0,1]` | - |
| **`W0_NOISE`** | **`MORPH_FULL`** | **`11.61%`** | **`2.171`** | **`2.171`** | `546` | **`0.00`** | `0.0` | `0` | **`[0,0,0,0]`** | - |
| `W1_RANK1` | `DIRECT_SP` | `0.00%` | `4.000` | `4.098` | `602` | `0.00` | `0.0` | `0` | `[0,0,0,0]` | - |
| **`W1_RANK1`** | **`MORPH_FULL`** | **`100.00%`** | **`0.000`** | **`0.204`** | **`56`** | `1.00` | `0.0` | `0` | **`[16,0,0,0]`** | - |
| `W2_XOR` | `MONO_R1` | `6.19%` | `1.826` | `2.004` | `582` | `0.44` | `0.0` | `0` | `[7,0,0,0]` | - |
| **`W2_XOR`** | **`MORPH_FULL`** | **`97.21%`** | **`0.049`** | **`0.254`** | **`70`** | `1.00` | `0.0` | `0` | **`[0,16,0,0]`** | - |
| `W3_CIRC` | `MONO_XOR` | `22.02%` | `1.756` | `1.931` | `467` | `0.75` | `0.0` | `0` | `[0,12,0,0]` | - |
| **`W3_CIRC`** | **`MORPH_FULL`** | **`97.06%`** | **`0.067`** | **`0.284`** | **`72`** | `1.00` | `0.0` | `0` | **`[0,0,16,0]`** | - |
| `W4_2ADIC` | `MONO_XOR` | `96.77%` | `0.068` | `0.256` | `75` | `1.00` | `0.0` | `0` | `[0,16,0,0]` | - |
| **`W4_2ADIC`** | **`MORPH_FULL`** | **`100.00%`** | **`0.000`** | **`0.193`** | **`51`** | `1.00` | `0.0` | `0` | **`[0,0,0,16]`** | - |
| `W5_TRIPLE` | `DIRECT_SP` | `9.00%` | `4.326` | `4.434` | `558` | `0.00` | `0.0` | `0` | `[0,0,0,0]` | - |
| `W5_TRIPLE` | `MONO_R1` | `12.10%` | `3.251` | `3.395` | `549` | `0.94` | `0.0` | `0` | `[15,0,0,0]` | - |
| `W5_TRIPLE` | `MONO_XOR` | `10.00%` | `4.240` | `4.353` | `551` | `0.12` | `0.0` | `0` | `[0,2,0,0]` | - |
| `W5_TRIPLE` | `MONO_CIRC` | `8.70%` | `4.327` | `4.438` | `558` | `0.06` | `0.0` | `0` | `[0,0,1,0]` | - |
| `W5_TRIPLE` | `MONO_2AD` | `9.20%` | `4.263` | `4.369` | `555` | `0.06` | `0.0` | `0` | `[0,0,0,1]` | - |
| `W5_TRIPLE` | `MORPH_RND` | `17.50%` | `3.496` | `3.620` | `517` | `0.50` | `0.0` | `0` | `[4,2,1,1]` | - |
| **`W5_TRIPLE`** | **`MORPH_FULL`** | **`65.50%`** | **`1.536`** | **`1.733`** | **`258`** | `1.38` | `0.0` | `0` | **`[11,10,0,1]`** | - |
| `W6_META` | `MONO_R1` | `36.71%` | `1.302` | `1.413` | `601` | `1.44` | `1.4` | `0` | `[23,0,0,0]` | `100/8/2%` |
| `W6_META` | `MONO_XOR` | `41.18%` | `1.912` | `2.013` | `453` | `2.00` | `1.0` | `0` | `[0,32,0,0]` | `3/95/25%` |
| `W6_META` | `MORPH_RND` | `35.07%` | `1.829` | `1.935` | `356` | `2.06` | `1.2` | `0` | `[5,7,12,9]` | `24/37/45%` |
| **`W6_META`** | **`MORPH_FULL`** | **`94.36%`** | **`0.107`** | **`0.236`** | **`107`** | `3.25` | `2.0` | `0` | **`[16,19,17,0]`** | **`100/95/88%`** |

## Full Iteration History (Preserved Honestly)

| Iteration | Change | `W0` Births | `W2_XOR` | `W3_CIRC` | `W5_TRIPLE` (`Born`) | `W6_META` |
| --- | --- | ---: | ---: | ---: | --- | ---: |
| Iter 1 | `nz` Byte-MDL + trimmed median | `0.00` | `99.28%` | `99.71%` | `34.50%` (`[1,9,2,1]`, `NE_MAE 3.992`) | `95.87%` |
| Iter 2 | Elias-gamma Bit-MDL + range-free `R1` + backfit | `0.00` | `99.28%` | `99.71%` | `48.10%` (`[6,14,1,0]`, `NE_MAE 3.388`) | `97.11%` |
| **Iter 3 (final)** | **`12.5%`-tail trimmed mean + `+8`-bit backfit swap guard** | **`0.00`** | **`97.21%`** | **`97.06%`** | **`65.50%` (`[11,10,0,1]`, `NE_MAE 1.536`)** | **`94.36%`** |

## Prediction Verdicts
- `M-1`: **SUPPORTED** (`16/16` exact species diagnosis on all 4 single-species worlds `W1..W4`, incl. `W4` `5 B` `ULTRA_2ADIC` beating `16 B` `XOR`/`CIRC` purely by Occam Bit-MDL).
- `M-2`: **SUPPORTED** (`0.00` births on `W0_NOISE` vs `0.69` hallucinated by `MORPH_BLND`, which worsened `NE_MAE` `2.171 → 2.233`).
- `M-3`: **SUPPORTED SCOPED** (`65.50%` / `1.536` `NE_MAE` / `258 B` vs `8.7–12.1%` / `3.251–4.327` / `549–558 B` for every monoculture, and `17.50%` / `3.496` for `MORPH_RND`).
- `M-4`: **SUPPORTED** (`100/95/88%`, `94.36%` overall, `2.0` reversals/seed, `[16,19,17,0]` vs `MONO_R1 100/8/2%`).
- `M-5`: **SUPPORTED** (`0` conservation drifts across all `896/896` runs).
