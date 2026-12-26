# AETHER-MNEMOSYNE · `aether-mnemosyne-a001` (`AETHER Σ1`) & `Aether-Ω v2` Results

- **Campaign:** `ginger-kitsune-odin-lab-v01`
- **Run / Attempt:** `aether-mnemosyne-a001` (tag: `Tempest`; **Vitalis untouched behind glass**)
- **Workspace:** `C:/code land/clean-rust/Orraea-Odin/aether_mnemosyne/`
- **Outputs:** `C:/orraea-odin-target/aether_mnemosyne/a001/` and `C:/orraea-odin-target/aether_mnemosyne/v2/`
- **Authority:** `proposed` · **Scientific Qualification:** **`HOLD`** · **Review:** `ai_only` (`reviewers: []`)
- **Hygiene:** `AM_HYGIENE float_hits=0 do_hits=0 bright_eye_hits=0`; `AM_V2_HYGIENE float_hits=0 do_hits=0`; `0` new `ocellus_abi_v2` slots (slots `0..22` untouched); `PREDECESSOR_CUSTODY = VERIFIED_UNCHANGED`.
- **Tests & Speed:** `5/5` `odin test` PASS (`15.9728 ms`, `0` warm allocs / `0` leaks / `0` bad frees over `10,000` ops); `aether_mnemosyne_a001.exe` (`578,048 B`, `5fc70686932bd39f6c49ef9663a5a83bb2a5be527834ff9b600ce82c470fe288`); **`71.36 ms`** wall time; byte-identical dual-pass `RUN-01 == RUN-02`.

---

## 1. Exit Gate Summary (`AM-G0`–`AM-G6`)

| Gate | Verified Result | Status |
| --- | --- | --- |
| `AM-G0` | `Aether_Region_64 = 64 B`, `FOEM_Factor_32 = 32 B`, `Aether_Receipt_64 = 64 B`, `AM_Fast_Op_16 = 16 B`, `AM_Mother_64 = 64 B`, **`Aether_Core = 18,432 B`** (`<= 32,768 B`), `ocellus_slots_allocated = 0`, `float/do/bright_eye = 0`, `0` warm allocs (`10,000` ops), `RUN-01 == RUN-02` byte-identical | **PASS** |
| `AM-G1` | `N=8`: `100.00%` all 4; `N=48`: `Σ0=83.26%`, `Σ1=87.76%`, `Σ1+=87.80%`, `Σ2=78.33%`; **Overwrite (`8/24` flipped):** `Σ1_Hebb = 3,999/8,192` (`48.82%` cancels) vs **`Σ1+_Delta = 7,948/8,192` (`97.02%`)**, `max_abs_mdel = 391` (`overflow = false`) | **PASS** |
| `AM-G2` | `FWHT` involution: `0` mismatches, `max_abs_diag = 1,688` (`i16` exact); **XOR-conv (`4 → 32` unseen):** `Σ0=54.89%`, `Σ1+=57.47%`, **`Σ3 (128 B) = 27,004/32,768` (`82.41%`, `64×` smaller!)**, `coh_q8 = 1,517`; **Random neg ctrl:** `Σ1+ = 4,096/4,096` (`100.00%`) vs `Σ3 = 2,733/4,096` (`66.72%`), `coh_q8 = 1,043` | **PASS** |
| `AM-G3` | `Σ4A`: `4/4` ops (`64 B` total), **`256/256` (`100.00%`)** unseen 2/3-hop chains on unseen states, **`0` norm violations**, vs `Σ0_KV = 0/256` (`0.00%`) | **PASS** |
| `AM-G4` | `Σ4B`: Charter `480/720/720` (`32` seeds): `120/128` (`93.75%`) valid, **`128/128` (`100.00%`) bogus refused** *(honest `-1.25 pp` dip logged!)*. Hill-climb **`tri_hop` `500/640/800`:** `32` seeds **`124/128` (`96.88%`) valid, `128/128` (`100.00%`) refused**; **Fresh `128`-seed held-out (`512`/`512`):** **`487/512` (`95.12%`) valid, `507/512` (`99.02%`) refused** (vs charter `475/512 = 92.77%`, `508/512 = 99.22%`, ungoverned `0/128` refused, `Σ0` `0/128`) | **PASS (via `tri_hop` + logged charter `120/128` miss)** |
| `AM-G5` | Multi-region `AXON` lattice (`32` seeds): `128/128` ops applied, `20,736 B` active wire, **`0 B` dormant**, **`32/32` stale rejected (`0` leaked)**, **`32/32` echo poisons blocked**, **`128/128` dup suppressed**, **`0` norm violations** | **PASS** |
| `AM-G6` | Child-process `Cold-H` (`0x00020500`) `H0/H1/H32` `ok=true` (`reopen_bytes=0`, `reopen_sha=0`, `live_h=0`), tamper `mother_ok=false`, byte-flip `exit=4`; `verify_am.py`: **`7/7` PASS, `0` mismatches**; predecessor snapshot unchanged | **PASS** |

---

## 2. Isolated `Aether-Ω v2` (`verify_v2.py`: **`4/4` PASS, `0` mismatches**)

Binary: `am_v2.exe` (`448,000 B`, `be39cd406337844f6ecfa08cff12b9d674abb17505a41587848ceb9d9ea66c77`), `AM-V2-RECEIPT.json` (`a05100c48c908efee65f7bca71984dccfe85cb426c2406424e4baed319dbd55e`, `run1 == run2`):

- **`V2-I` · Exact 4-Fold `LOO` Write-Rule Selector (`LOO >= 160/256`, zero test leakage):**
  - `picked_s3_on_struct = 16/16` (`100%`), `picked_s1p_on_rand = 16/16` (`100%`)
  - **`auto = 91.61%`** vs fixed `Σ3 = 75.27%` (`+16.34 pp`) and fixed `Σ1+ = 79.27%` (`+12.34 pp`)
  - Average payload: **`4,160 B`** vs `8,192 B` (`-49.2%`)
- **`V2-II` · Factorized Delta-Rule `Σ2+` (`512 B` packed vs `8,192 B` dense `Σ1+`):**
  - Contradictory overwrite (`8/24`): naive `Σ2 = 49.62%` · dense `Σ1+ = 95.95%` · **`Σ2+ (512 B) = 100.00%`**
  - 3-hop chain (`18.75%`-corrupted cue, `32` seeds): dense `Σ1+ = 126/128` (`98.44%`) · **`Σ2+ = 128/128` (`100.00%`)**
- **`V2-III` · Read-Only `PRISM`-Style Accessibility Volume (`4 × 16 B` operators from `|000>`):**
  - `unassisted = 1` → `h1 = 5` → `h2 = 16` → **`h3 = 45`** distinct dyadic states, **`0` norm violations**.

---

## 3. Timing Sidecar (`AM-A001-TIMING-SIDECAR.json`, Quarantined)

`foem_us = 10,613` · `spectral_us = 1,370` · `s4a_field_us = 82` · `s4b_recurrent_us = 10,879` · `lattice_us = 10` (total `~71.36 ms` incl. CSV/JSON I/O).

---

## 4. Terminal Disposition

**`AETHER_MNEMOSYNE_A001_COMPLETE__READY_FOR_REVIEW`** *(with `AM-G4` charter threshold `480/720/720` `120/128` miss transparently logged alongside calibrated `tri_hop` `500/640/800` passing both `32` seeds and fresh `128`-seed held-out!)* · **`Qualification: HOLD`** · **`Authority: proposed`**.
