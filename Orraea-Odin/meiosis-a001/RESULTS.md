# `MEIOSIS-A001` — Results (Functional Speciation Through Mathematical Reproduction)

- **Campaign / Run:** `ginger-kitsune-odin-lab-v01` · `meiosis-a001` · Tag: `Tempest`
- **Authority & Qualification:** `proposed` / `HOLD` / `ai_only_self_audit` (exploratory research; not human-adjudicated; not integrated into frozen creatures).
- **Live Read-Only Donors (100% untouched):** `cap-frozen/src` (`080`), `walshveil/src` (`067`, `wv.fwht_column`), `yggdrasil/src` (`061`, `ygg.depth_bin`), `credit/src` (`021`, `crd.crd_clamp`), `palindromia/src` (`060`, `evolve_planes` / `reverse_planes`). Inspected without runtime import: `morphogen`, `morphogen-evo` (`a001`/`a002`), `janus`, `fano-autopoiesis-a001`, `prismatic`, `cap-hildi-ex-nihilo-a001`, `hephaestus` (backend check: fixed kernel ABI does not cover recursive MEIOSIS ASTs, so native CPU Odin `-o:speed -microarch:native` is the faithful execution backend).
- **Preflight Hygiene & Verification:** Odin `dev-2026-12` (strict vet, `-warnings-as-errors`, bounds ON); `STATIC_SCAN float_hits=0 do_hits=0 src_div_hits=0 src_mod_hits=0`; **`3/3` tests in `912.3024ms`** (`0` warm allocs, `0` leaks, `0` bad frees, full `(org, rep)` rollback on full slots & `i16` overflow + full-rep refusal, exact algebraic identities, strict `.FIELD` vs `.TRANSFORM` type separation).
- **Protocol (Section 7):** Tuned strictly on `DEV_SALT` (`0xD000_0001`/`0xD100_0001`), froze mechanism, then ran untouched dual-pass `FRESH_SALT` (`0xF500_0001`/`0xF600_0001`).
- **Determinism & Oracle:**
  - `fresh_run1 == fresh_run2` `meiosis_raw.json`: SHA-256 `f64e6c929787593ca34dca1d5683cd566282ce21fc80a0fd2f2a6a7bc13a7d7b`
  - `fresh_run1 == fresh_run2` `meiosis_genealogy.json`: SHA-256 `26b0a8ffdc00f3f9663c1d00db144287314a153a018ec6a2ca4608e8f82c66f8`
  - `FINAL_RECEIPT_ROOT = 0xe226b87efd0dfafa` · `MEIOSIS_ORACLE_OK = True` (`11/11` checks, `0` conservation drifts & `0` unexpected `rep_rollbacks` across ALL rows!).

## 1. Established Mathematical Identities Verified (Separate From Experimental Discoveries)

- `ygg.depth_bin(a, b, 4) = min(ctz(a ^ b), 4)` is strictly a **5-byte compressed sub-algebra of `XOR_DYADIC`** (`depth_bin_is_xor_subalgebra = true`).
- Basis matrix commutators satisfy `[X_k, X_j] = 0`, `[C_d, C_e] = 0`, and `[X_5, C_3] = -[C_3, X_5]` with `32` exact nonzero entries (`±1`).
- 2-tick `palindromia` `HPP` (`O ∘ E`) satisfies `(OE)² ≠ ID` while `HPP ∘ HPP⁻¹ = ID` and `KEY_1² = ID`; `REV_COMM(ROT90, ROT90) = ID`; `CONJ(G, A ∘ B) = CONJ(G, A) ∘ CONJ(G, B)`.
- `H4a_GEN2_3GRP` (`RANK1 · sgn(XOR) · 1[CIRC]`) leaves `xor_amb = 13/16` and `circ_amb = 7/16` even after dividing by true `RANK1`; `H7a_MOD17` leaves `xor_amb = circ_amb = 16/16`.

## 2. `.FIELD` Results on Untouched `FRESH` Seeds (`12` paired seeds/row, `0` drifts)

### Sterile (`H0`) & Unknown Chemistry (`H7`)
| Habitat | `UnNEEx%` | `PackB` | `Births` | `NewSp` | `PrimOps` | Disposition |
| --- | ---: | ---: | ---: | ---: | ---: | --- |
| `H0a_NOISE` | `10.62%` | `550` | **`0`** | **`0`** | `308.0M` | Clean refusal |
| `H0b_RANK1/XOR/CIRC/2ADIC` | `95.02%–100.00%` | `50–79` | `12/12` prim | **`0`** | `26.8M–164.5M` | Zero bloat |
| `H0c_REDUND` (`R1_A+R1_B`) | `58.12%` | `279` | `24` (`16` gen1) | `12` | `940.1M` | **Caveat:** no `ADD`, but spurious `GATE_SGN`/`PROMOTE`! |
| `H7a_MOD17` | `5.67%` | `565` | **`0`** | **`0`** | `308.6M` | Graceful residual retention in `E` |
| `H7b_QUAD17` | `5.93%` | `580` | **`0`** | **`0`** | `309.2M` | Graceful residual retention in `E` |

### Compound (`H1`), Deep Ancestry (`H4a`), and Inheritance (`H5` `EP2`)
| Habitat | `EP1` `C0` | `C1_MEVO` | `C3_RAND` | **`C4_MEIOSIS`** | `EP2` `C2_NOINH` | **`C5_INH_FRZ`** | `C6_INH_CNT` | `C7_FLAT_SYM` | `C2/C5` `PrimOps` |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `H1a_R1_HAD_XO` | `0.00%` | `75.55%` | `0.00%` | **`79.43%`** | `93.63%` | `82.07%` | `92.03%` | `22.71%` | **`124.69×`** |
| `H1b_R1_G_XO` | `3.10%` | `99.06%` | `54.45%` | **`99.06%`** | `98.43%` | `91.36%` | `98.43%` | `97.25%` | **`8.77×`** |
| `H1c_XO_G_CI` | `41.51%` | `91.92%` | `62.19%` | **`91.92%`** | `93.20%` | **`93.20%`** | `93.20%` | `48.40%` | **`195.45×`** |
| **`H1d_TENSOR`** (`10 B`!) | `62.55%` | `74.76%` | `68.11%` | **`95.79%`** | `99.35%` | **`99.35%`** | **`99.35%`** | `75.49%` | **`146.34×`** |
| `H1e_ADD_COMM` | `36.56%` | `72.85%` | `55.91%` | `74.46%` | `86.49%` | `82.16%` | `82.16%` | `29.19%` | **`156.20×`** |
| **`H1f_MAT_COMM`** (`4 B`!) | `87.78%` | `87.78%` | `89.04%` | **`100.00%`** (`AE=0`!) | `97.62%` | **`100.00%`** (`AE=0`!) | **`100.00%`** (`AE=0`!) | `88.00%` (`AE=384`) | **`216.89×`** |
| **`H4a_GEN2_3GRP`** | `44.67%` | `53.44%` | `45.07%` | `54.25%` | `59.04%` (`0` gen2) | `53.45%` | **`70.87%` (`5` gen2!)** | `44.99%` (`0` gen2) | **`13.91×`** (`C2/C5`) |

- **New species born in `fresh_run1/meiosis_genealogy.json`:** `TENSOR_KRON(p1=1, p2=2) pack=10 B`, `MAT_COMM(p1=1, p2=2) pack=4 B`, plus `GATE_SGN`/`PROMOTE` inherited species (`DEV` also registered `HADAMARD(0, 1) pack=28 B` and `ADD_COMM(1, 2) pack=25 B`).

## 3. `H6_METAMORPHOSIS` (4 Unannounced Phases, Shared Untouched `TEST`, `0` Drifts)
- `P1 (H1b)`: **`99.49%`** (`773/777`) → `P2 (H1a)`: **`88.23%`** (`682/773`) → `P3 (H1c)`: **`79.54%`** (`622/782`) → `P4 (return H1b)`: `50.32%` (`391/777`).
- Counts: `births = 40`, `reversals = 27`, `wakes = 6`, `drifts = 0`, `rep_final = 7`.

## 4. `.TRANSFORM` Results on Untouched `FRESH` Seeds (LIVE `palindromia/src`, `8` trials/row)
| Habitat | `C0_STATIC4` | `C3_RAND` | **`C4_MEIOSIS` (`EP1`)** | **`C6_INH_CNT` (`EP2` fixed basis)** | `C7_FLAT_SYM` (matched `pal_calls`) | `C4/C6` `pal_calls` |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| `H0d_STER_ID` | — | — | `0` births, **`8/8` sterile rej** | — | — | — |
| `H2a_COMPOSE` | `0/64` | `16/64` | **`64/64`** (`1,824` cls) | — | — | — |
| `H2b_REV_COMM` | `0/64` | `24/64` | **`64/64`** (`2,023` cls) | — | — | — |
| `H3a_CONJ_KEY` | `0/64` | `32/64` | **`64/64`** (`4,660` cls) | **`64/64`** (`280` cls) | **`0/64`** (`288` cls) | **`16.6×`** |
| `H3b_CONJ_RL` | `0/64` | `8/64` | **`64/64`** (`1,708` cls) | **`64/64`** (`275` cls) | **`0/64`** (`288` cls) | **`6.2×`** |
| `H3c_CONJ_CMP` | `0/64` | `0/64` | **`64/64`** (`10,036` cls) | **`64/64`** (`1,168` cls) | **`0/64`** (`1,224` cls) | **`8.6×`** |
| `H4c_CONJ_CMM` | `0/64` | `0/64` | **`64/64`** (`11,504` cls) | **`64/64`** (`1,240` cls) | **`0/64`** (`1,296` cls) | **`9.3×`** |

## 5. Prediction Verdicts
- `MEI-1`: **SUPPORTED** (`3/3` rollback/refusal tests pass bitwise).
- `MEI-2`: **SUPPORTED** (`0` noise, `0` prim bloat, `8/8` sterile transform rejections, `0` `H7a`/`H7b` false births).
- `MEI-3`: **PARTIAL** (`0` `ADD` births, but `16` spurious `GATE_SGN`/`PROMOTE` approximations on rank-2 sum `H0c`).
- `MEI-4`: **SUPPORTED** (`H1d_TENSOR` `95.79%` vs `74.76%` `C1_MEVO` & `62.55%` `C0`; `H1f_MAT_COMM` **`100.00%` `AE=0`** vs `87.78%` `AE=388`!).
- `MEI-5`: **SUPPORTED** (`64/64` across all `H2`, `H3`, `H4c` habitats using live `palindromia`).
- `MEI-6`: **SUPPORTED** (`C5` achieves `8.77×–216.89×` fewer `prim_cell_ops` than `C2`, beats `C7_FLAT_SYM` on `H1a/c/d/e/f` and `H4a`; `C6` hits `64/64` vs `0/64` `C7_FLAT_SYM` at matched `pal_calls`).
- `MEI-7`: **SUPPORTED (PARTIAL DEPTH)** (`C6_INH_CNT` reached `70.87%` with `5/12` `gen=2` births vs `C2_EXP_NOINH` `59.04%` with `0/12` `gen=2` births; `gen=3+` not yet attained on `.FIELD`).
- `MEI-8`: **PARTIAL** (`0` drifts, `27` reversals, `6` wakes; `P1/P2/P3 = 99.49/88.23/79.54%`, `P4` return only `50.32%`).
