# `MIRRORVEIL-A002` — The Five Abyssal Reactions & Source-Level Causal Audit

- **Campaign / Run:** `ginger-kitsune-odin-lab-v01` · `mirrorveil-a002`
- **Predecessor:** `mirrorveil-a001` (`research:run:ginger-kitsune-odin-lab-v01:mirrorveil-a001:184b34c62ab4d275afcb`) — **100% untouched**
- **Authority / Qualification / Review:** `proposed` · `HOLD` · `ai_only_self_audit`
- **Live Read-Only Donors (zero reimplementation, zero edits):** `walshveil/src`, `cap-frozen/src`, `prismatic/src`, `palindromia/src`, `janus/src`, `synaptogenesis-frozen/src`, `credit/src`
- **Build & Hygiene:** Odin `dev-2026-12` (`-o:speed -microarch:native -vet -vet-nil-deref -vet-uninitialized -warnings-as-errors`, bounds ON) · `STATIC_SCAN float_hits=0 do_hits=0 src_div_hits=0 src_mod_hits=0` · `2/2` tests passed (`2.68 s`, `0` leaks)
- **Determinism & Oracle:** `run1 == run2` SHA-256 `f1b0edb0b365c8f0135e95af73dfa08f737994a6bfdd637d348b40f22312202f` (`13,969 B`) · `final_receipt_root = 0xc048f1343b62d955` · **`MV2_ORACLE_OK=True passed=12/12 failed=[]`** (`8.125 s` runtime)

---

## 0. Source-Level Causal Audit of `MIRRORVEIL-A001` `0110(CP)` False Births
Verified directly across `cap-frozen/src/cap_kernels.odin`, `walshveil/src/wv_holo.odin`, and `mirrorveil/src/mv_core.odin`:
- `H_4` applied block-wise along columns preserves rank-2 row structure (`c_walsh(r, c) = 4 u_0(r) (H_4 v_0)(c) + 1 u_1(r) (H_4 v_1)(c)`).
- In `0100(C)`, `8` duplicates + `6` poisoned packets cap distinct coverage at **`96.0` entries** (right on `cap_passes_mdl_and_prequential`'s `< 96` floor) with `25%` poisoned groups (`active_f = 5/16 = 0.31/seed`).
- In `0110(CP)`, `PRISMATIC` lifts clean distinct coverage to **`128.0` entries**, letting `CAP-FROZEN` legitimately pass its split-`Omega` Byte-MDL gate (`active_f = 18/16 = 1.125/seed`).

| Cell (`16` seeds, `2,048` unseen) | `Ω/seed` | `AvgF` | `raw_ae` (`zero=8,532`) | `walsh_ae` (`zero=14,678`) |
| --- | ---: | ---: | ---: | ---: |
| `0100(C)` | `96.0` | `0.31` | `11,182` (`+31.1%` vs zero) | `17,610` (`+20.0%` vs zero) |
| **`0110(CP)`** | **`128.0`** | **`1.125`** | **`10,338` (`+21.2%` vs zero)** | **`11,638` (`-20.7%` vs zero!)** |

`0110(CP)` was **NOT** crystallizing random noise — it crystallized **real predictive structure in the Walsh-transformed column basis** (`-20.7%` better than zero in Walsh space, `-33.9%` vs `0100(C)`), which catastrophically degraded raw-space truth (`+21.2%` worse than zero)!

---

## 1. `R1 · EPISTEMOGENESIS` (Insufficient Evidence vs. Insufficient Math vs. Noise)
2-fold block-level internal CV (`24` train groups = `96` entries, `8` val groups = `32` entries) evaluated strictly in common delivered space (zero peeking at unseen cells):

| World (`16` seeds) | `EPI_DATA_ONLY` (`ok / ae`) | `EPI_BLIND_GROW` (`ok / ae / grew`) | **`EPI_DIAGNOSTIC`** (`ok / ae / grew / exact / diag`) |
| --- | --- | --- | --- |
| `W0_IDENTITY` | `1,929 / 1,014` | `1,883 / 1,286 / 9` | **`1,929 / 1,014 / 3 / 13`** |
| **`W1_WALSH4`** | `511 / 11,414` | `581 / 7,810 / 16` | **`571 / 8,122 (-28.8% AE!) / 15 / 13`** |
| `W2_DIFF4` *(honest limit)* | `472 / 7,082` | `394 / 6,965 / 15` | `511 / 6,960 / 2 / 0 / noise_refuse=14` |
| `W3_SIGN_ALT` | `1,896 / 1,120` | `1,896 / 1,014 / 9` | `1,896 / 1,120 / 3 / 1` |
| **`W4_INSUFF_DATA` (`48 < 96`)** | `414 / 23,972` | `414 / 23,972 / 0` | **`asked_data = 16/16, grew = 0/16`** |
| **`W5_PURE_NOISE`** | `230 / 4,616` | `230 / 4,616 / 0` | **`noise_refuse = 16/16, grew = 0/16, fake_births = 0`** |

---

## 2. `R2 · PARALLAX` (7 Contradictory Mathematical Observers, Lossy Firewall)
`O0_RAW`, `O1_WALSH4`, `O2_TDIFF`, `O3_SIGN_ONLY` (lossy trap!), `O4_SWAP_PAIR`, `O5_SIGN_ALT`, `O6_H2_SPLIT`:

| World (`16` seeds) | `PAR_RAW_ONLY` (`ok / ae`) | `PAR_MAJORITY_VOTE` (`ok / ae`) | **`PAR_DISAGREEMENT_CAP`** (`ok / ae / lossy_rej`) |
| --- | --- | --- | --- |
| `RAW` | `1,741 / 1,977` | `588 / 4,546` | **`1,741 / 2,073 / 16/16`** (`O0:12, O4:4`) |
| **`WALSH4`** | `271 / 12,674` | `231 / 13,040` | **`398 / 8,588 (-32.2% AE!) / 16/16`** (`O1:14, O0:1, O4:1`) |
| `SIGN_ALT` | `1,803 / 1,733` | `476 / 4,815` | **`1,803 / 1,815 / 16/16`** (`O0:6, O5:6, O4:4`) |
| **`H2_SPLIT`** | `468 / 9,668` | `483 / 9,561` | **`776 (+65.8%!) / 6,366 (-34.2% AE!) / 16/16`** (`O2:12, O0:2, O6:2`) |

---

## 3. `R3 · ANTIMORPHIA` (Jester Truthful Traps vs. Live `WALSHVEIL` 2D FWHT)
**ZERO poisoned values, ZERO noise — 100% truthful `96`-entry subsets:**
- Random truthful `Ω`: `un_ae = 1,674`, **`2,152 / 2,472 (87.1%)` exact**, `active_f = 29/32`, mean mask peak `14.4‰` (`230/16`)
- Jester truthful trap `Ω`: **`un_ae = 16,444` (`9.82×` worse!)**, **`269 / 2,472 (10.9%)` exact**, `active_f = 32/32`, mean mask peak **`308.9‰` (`4,942/16`, `21.5×` higher!)**
- **Untouched held-out test split (seeds `8..15`, `thr = 163‰` fitted strictly on seeds `0..7`):** **`15 / 16 (93.75%)`** — `TP = 7/8`, `FN = 1`, `TN = 8/8`, `FP = 0/8`!
- Key nuance: The trap signature lived **in the sampling mask `1_Ω`** (`230` vs `4,942`, **`21.5×`**), NOT in observed values `P_Ω(truth)` (`248` vs `285`, only `1.15×`).

---

## 4. `R4 · TRANSMUTATIO` (Live `JANUS` Bidirectional Bridge Discovery)
Discovers missing `(F_A, M, F_B)` between two grammars (`16 × 6 × 16 = 1,536` combos, 2 training pairs, **8 strictly held-out pairs = `128` total**):

| Arm | Bridgeable (`16` seeds) | Held-out (`128`) | Evals | Unbridgeable Control `false_accepts` |
| --- | ---: | ---: | ---: | ---: |
| `TRN_NO_BRIDGE` | `0 / 16` | `0 / 128` | `512` | `0 / 16` |
| `TRN_FWD_ONLY_CAP` (`256` cap) | `2 / 16` | `16 / 128` | `3,723` | `0 / 16` |
| **`TRN_JANUS_BIDIR`** (`J_Mitm_Table`) | **`16 / 16 (100%)`** | **`128 / 128 (100%)`** | **`394` (`9.45×` fewer!)** | **`0 / 16`** |

---

## 5. `R5 · SPECTROGENESIS` (Live `WALSHVEIL` Spectral Anatomy of Forgetting → `SYNAPTOGENESIS`)
8 skills (`4` hidden regimes, `256`-tick discovery trajectory → exact live `wv.spectral_forward` `m=8`, untouched `256`-tick future continuation `256..511`, `4`-organ budget of `size_of(Gda2_Sparse_64) = 712 B`):

| Arm | Resident Bytes | Future All (`32,768`) | Future Periodic (`16,384`) | Future Noisy Clean (`8,192`) | Organs Periodic | Organs Noisy Waste | Spectral Class Acc |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `SG_HOMEO_ONLY` | `712 B` | `30,054 (91.72%)` | `15,744 (96.09%)` | `6,118` | `0` | `0` | — |
| `SG_SCALAR_GROW` | `3,560 B` | `30,482 (93.02%)` | `16,194 (98.84%)` | `6,096` | `32 / 64` | **`32 / 64`** | — |
| **`SG_SPECTROGENESIS`** | **`3,560 B`** | **`30,572 (93.30%)`** | **`16,262 (99.26%)`** | **`6,118`** | **`64 / 64`** | **`0 / 64`** | **`128 / 128 (100%)`** |

Seed-0 live `WALSHVEIL` spectral fingerprints (`non_dc == 0` → `STATIC`; `peak_pm >= 200` → periodic at exact discovered clock `delta`; `< 200` → `NOISY_CHAOS`):
- `STATIC` (`k=0,5`): `scalar_err = 1`, `non_dc = 0`, `peak_pm = 0‰` → `grew = 0`
- `NOISY_CHAOS` (`k=1,7`): `scalar_err = 106–121`, `non_dc = 1,382–3,004`, **`peak_pm = 13–14‰`** → `grew = 0`
- `PERIODIC_FAST` (`k=2,6`): `scalar_err = 16`, `non_dc = 256`, **`peak = 256 @ delta = 16` (`1,000‰`)** → `grew = 1`
- `PERIODIC_SLOW` (`k=3,4`): `scalar_err = 4`, `non_dc = 256`, **`peak = 256 @ delta = 64` (`1,000‰`)** → `grew = 1`

Independent Python 3 oracle verified **bit-exact** `oracle_fwht_256 == fwht_py(oracle_traj_256)`.
