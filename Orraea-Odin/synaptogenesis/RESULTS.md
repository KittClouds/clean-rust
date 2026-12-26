# SYNAPTOGENESIS `a001` — Results Summary (`Tile-Tech #077`)

- **Campaign / Run / Attempt:** `ginger-kitsune-odin-lab-v01` · `synaptogenesis-a001` · `a001`
- **Status:** `completed` (`proposed` / **`HOLD`** / `ai_only_self_audit`)
- **Inspiration:** Goodfire, *"Neuron-Based Attention Might Just Work"* (Dec 2026). The bilinear interaction rewrite $q^\top k = z_Q^\top C z_K$ ($C = D_Q^\top D_K$), plastic synaptic graph $C_{ab}(t+1)=C_{ab}(t)+\Delta C_{ab}(t)$, and Tile-Tech regulator wiring are **our proposed research interpretation**, not claims attributed to Goodfire.
- **Live Frozen Donors Imported Read-Only:** `attention/src` (**real `attn_gda2_step_q20`**, `arXiv:2605.22791v2`), `credit/src` (`crd_clamp`, `crd_rshift_sym`). Zero edits to any predecessor directory.

## Hygiene, Tests, Determinism & Oracle

- **Static Scan (`src/*.odin`):** `float_hits=0`, `do_hits=0`, `src_div_hits=0`, `src_mod_hits=0`.
- **Tests (`odin test src`):** `3/3` passed in `20.388ms` (`Sg_Receipt_64` `64 B` align `64`, `0` leaks, `0` bad frees, `0` warm allocs / `10,000` ops; `0/1,000` bilinear mismatches; `0/500` label-leakage diffs).
- **Dual-Pass Determinism:** `run1 == run2` byte-identical `synaptogenesis_raw.json` (SHA-256 `a88cd5be007041d95dfd8b8994e2cdd4abbccd3c80f1602e63303d4d73fe7cf5`, `receipt_root=0xfb73867a022f052e`).
- **Python 3 Stdlib Oracle (`oracles/verify_sg.py`):** `SG_ORACLE_OK=True`, `failed=[]`.

## 1. Exact Goodfire Bilinear Seam (`M=256, d=128, |A_Q|=12 [4.7%], |A_K|=15 [5.9%]`)

- `dense q^T k` vs `sparse active-graph sum_{a in A_Q, b in A_K} z_a^Q C_{ab} z_b^K`: **`0/1,000` integer mismatches**
- Active edge MACs (with precomputed $C$): **`180` vs `65,536` (`364.09×` reduction)**

## 2. Reaction Crucible (`8` seeds × `4` habitats × `13` arms, unannounced `H4` switch `ctx_b=0`)

| Arm | `H1_Rec` | `H2_Ind` | `H3_Ctx` | `H4_A` | `H4_B10%` | `H4_RetA` | `H4_EndA` | `NZ` | `Bytes` |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `NBA_STATIC_RAND` | 25.00% | 11.91% | 11.72% | 15.82% | 10.35% | 16.41% | 13.28% | 1,806 | 32,768 |
| `NBA_FACTORIZED_FIXED` | 18.75% | 17.48% | 10.45% | 10.16% | 14.45% | 12.30% | 13.09% | 8,017 | 9,216 |
| `NBA_FACTORIZED_PLASTIC` | 100.00% | 78.61% | 100.00% | 100.00% | 91.80% | 87.50% | 100.00% | 8,117 | 9,216 |
| `SYN_SPARSE_RAW` | 100.00% | 80.57% | 100.00% | 100.00% | 88.28% | 88.09% | 100.00% | 192 | 32,768 |
| `SYN_SPARSE_HOMEO` | 96.09% | 78.03% | 99.32% | 99.80% | 89.84% | 82.03% | 99.22% | 576 | 32,768 |
| `SYN_SPARSE_QST` | 100.00% | 82.91% | 100.00% | 100.00% | 96.09% | 62.89% | 100.00% | 448 | 32,768 |
| `SYN_SPARSE_DENDRITE` | 100.00% | 77.15% | 100.00% | 100.00% | 87.70% | 88.09% | 100.00% | 224 | 6,656 |
| `SYN_FULL_ORGAN` | 90.62% | 79.69% | 93.85% | 96.88% | 87.70% | 69.34% | 97.46% | 704 | 66,048 |
| `GDA2_FIXED` | 100.00% | 75.98% | 100.00% | 100.00% | 90.62% | 87.50% | 100.00% | 32 | 4,096 |
| `GDA2_HOMEO` | 100.00% | 79.98% | 100.00% | 100.00% | 89.65% | 88.28% | 100.00% | 32 | 4,096 |
| `GDA2_QST` | 90.62% | 84.47% | 100.00% | 100.00% | 99.41% | 64.45% | 100.00% | 32 | 4,096 |
| `GDA2_DENDRITE` | 100.00% | 79.00% | 100.00% | 100.00% | 92.19% | 88.28% | 100.00% | 32 | 320 |
| **`GDA2_FULL`** | **100.00%** | **86.72%** | **100.00%** | **100.00%** | **99.80%** | **64.84%** | **100.00%** | **32** | **320** |

## Key Findings

1. **Gated DeltaNet-2 (`attention/src.attn_gda2_step_q20`) has native orthogonal sockets** for `HOMEOSTASIS` (`alpha_t`), `QST` (`b_t` erase, `w_t` write), and `DENDRITE` (row/edge mask on `S_t`): `GDA2_FULL` beats `GDA2_FIXED` by **`+10.74 pp`** on induction (`H2_Ind`), **`+9.18 pp`** under 10% label noise (`H4_B10%`), and shrinks state footprint **`12.8×`** (`4,096 B → 320 B`, `32` nonzero synapses).
2. **Factorized vs Direct Sparse:** `NBA_FACTORIZED_PLASTIC` preserves low-rank structure (`9,216 B`, `8,117` nonzero weights) and performs strongly, while `SYN_SPARSE_DENDRITE` reaches parity with only `224` nonzero edges (`6,656 B`).
3. **Next scientific step (`SYNAPTOGENESIS-v2`):** Combine `GDA2_FULL` with an `LST-a003`-style multi-slot **shelter (`Vernalis` wake)** so locked keys retain `99.80%` noise resistance *and* recover quickly on unannounced `A → B → A` switches.
