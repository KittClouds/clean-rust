# `CHRONO-VAULT-A001` — Massive Iron-Clad Time-Rewind Memory Custody Sweep

- **Campaign / Run:** `ginger-kitsune-odin-lab-v01` · `chrono-vault-a001`
- **Authority / Qualification / Review:** `proposed` · `HOLD` · `ai_only_self_audit`
- **Live Read-Only Donors (zero edits, zero reimplementation):** `palindromia/src`, `anamnesis_kodi/src`, `tubulina/src`, `tubulina-v2/src`, `entropia/src`, `holotsugi/src`, `hephaestus/src` (`palindromia_rev.spv`), `core:crypto/sha2`
- **Build & Hygiene:** Odin `dev-2026-12` (`-o:speed -microarch:native -vet -vet-nil-deref -vet-uninitialized -warnings-as-errors`, bounds ON) · `STATIC_SCAN float_hits=0 do_hits=0 src_div_hits=0 src_mod_hits=0` (`cv_sweep.odin`) · `1/1` unit test in **`15.60 ms`** (`0` leaks)
- **Determinism & Oracle:** `run1 == run2` SHA-256 `bd48779e267bdd9b20cd7a90258be76aa1d5c46c2a13fe52c86d1826b5912a63` (`8,329 B`, **`327 ms`** full CPU + RTX 3080 Vulkan sweep!) · `final_receipt_root = 0xaa58d625ad18b670` · **`CV_ORACLE_OK=True passed=8/8 failed=[]`**

---

## 1. Stage 1 — `PALINDROMIA` Solo Expansion (`5` Rules × `5` Horizons = `25` Configs) & Multi-Rule Ensemble
- **Tier-1 exact rewind catch (`pal_verify_origin`, `64` trials/cell):** Every rule caught **`64/64` (100%)** of `2, 4, 8, 16, 32, 40`-bit flips across all horizons (`FEISTEL2X2 H=1`: `62/64` at `1` flip; `64/64` for `H ≥ 2`).
- **1-bit rewind avalanche (`64` trials sum):**
  - `HPP H=16`: `96` (`1.5 b/trial`) · `CRITTERS H=16`: `98` (`1.5 b/trial`) · `ROT90 H=16`: `216` (`3.4 b/trial`) · `BBM H=16`: `484` (`7.6 b/trial`) · **`FEISTEL2X2 H=16`: `8,051` (`125.8 b/trial`!)**
- **Erasure retrodiction (`pal_retrodict`, `8` erased cells):** `FEISTEL2X2` hit **`64/64`** for `H = 4, 8, 16`; `BBM` hit `64/64` for `H = 4, 16`; `ROT90` hit `64/64` at `H = 16`.
- **Honest Tier-1 limit:** `t1_swap_caught = 0/64` across all `25` configs (legal codeword swaps always pass vault+mass!).
- **`FEISTEL2X2 H=16` Tier-2 (`d_min = 82`, `radius = 40`):** **`32/32` repaired, `0` miscorr** at `8, 16, 24, 32, 40` flips; **`0/32` repaired, `32/32` cleanly refused, `0` miscorr** at `44, 48` flips!
- **Expanded Multi-Palindromia (`FEISTEL2X2 + BBM + ROT90`, `96 B` total):** Against single-bank strikes up to **`64` flipped bits**: **`64/64` caught, `64/64` healed, `0` miscorr** at every level (`1, 4, 8, 16, 32, 64`!).

---

## 2. Stage 2 — `ANAMNESIS-KODI` (`dyn_codebook` `8×8` CA + `5`-Qubit Stabilizer Code)
| CA Steps | `d_min` | Radius | Rev Err | `T1` (`1` / `4` flips) | Decode @ Radius | Past Radius (`+2`) `ok / ref / mc` | Fiber `e4 / e8` (`64`) |
| ---: | ---: | ---: | ---: | :---: | :---: | :---: | :---: |
| `2` | `1` | `0` | `0` | `64/64` / `64/64` | — | `0 / 63 / 1` | `63 / 55` |
| `4` | `3` | `1` | `0` | `64/64` / `64/64` | `64/64` (`0` mc) | `0 / 64 / 0` | `64 / 64` |
| `8` | `16` | `7` | `0` | `64/64` / `64/64` | `64/64` (`0` mc) | `0 / 64 / 0` | `64 / 64` |
| `12` | `14` | `6` | `0` | `64/64` / `64/64` | `64/64` (`0` mc) | `0 / 64 / 0` | `64 / 64` |
| `16` | `15` | `7` | `0` | `64/64` / `64/64` | `64/64` (`0` mc) | `0 / 64 / 0` | `64 / 64` |
| `24` | `16` | `7` | `0` | `64/64` / `64/64` | `64/64` (`0` mc) | `0 / 64 / 0` | `64 / 64` |
| `32` | `15` | `7` | `0` | `64/64` / `64/64` | `64/64` (`0` mc) | `0 / 64 / 0` | `64 / 64` |

- **Quantum-inspired `code5_repair` (exact `Z[ζ₈, 1/√2]`):** **`15/15 (100%)`** single-qubit `X/Y/Z` faults repaired; **`0/90`** double-qubit faults repaired (`90/90` fooled syndrome — exact perfect-code boundary!).

---

## 3. Stage 3 — Quantum-Inspired `DFS` + `TUBULINA-V2` + `HOLOTSUGI 8×8`
- **`ENTROPIA` Decoherence-Free Subspace (`8` octants):** Collective dephasing: **`8/8 (100%)` intact**; unencoded: `0/8`; independent dephasing: `0/8`.
- **`TUBULINA-V2` (`104 B` lattice, `64` ticks, `2 B/tick` log, zero backup copy!):**
  - `1, 2, 4, 8, 12, 16` unknown-time flips: **`64/64 (100%)` repaired exact, `0` silent wrong** at every level!
  - `2` flips on the **same tick** (adversarial): **`64/64` honestly refused, `0` silent wrong**!
  - Corrupted `2 B/tick` note (`g.note[10] ^= 1`): **`32/32` caught**!
- **`HOLOTSUGI 8×8` (`64 B`):** Erasures `12, 23, 28`: **`64/64` each**; unmarked scribbles `1, 2, 3`: **`64/64` each**; `6` scribbles: `54/64`.

---

## 4. Stage 4 — The Iron-Clad Vault (`PALINDROMIA FEISTEL2X2 H=16` + `SHA-256` Seal)
| Flips | Trials | Healed + Auth OK | Refused Safe | Silent Wrong | Rewind Rescues |
| ---: | ---: | :---: | :---: | :---: | ---: |
| `1, 4, 8, 16, 32, 40` | `32` ea | **`32/32 (100%)`** | `0` | **`0`** | `32` |
| `48, 64` | `32` ea | `0/32` | **`32/32`** | **`0`** | `0` |
| **Forged Legal Codeword Swap** | `32` | — | **`32/32 (100%)` caught!** | **`0`** | — |

---

## 5. Stage 5 — `HEPHAESTUS` Live RTX 3080 Vulkan GPU (`1,048,576` Parallel Timelines!)
Device: `NVIDIA GeForce RTX 3080` (Vulkan `1.4.341`), shader: `palindromia_rev.spv`, **`val_errors = 0`**, **`live_leaks = 0`**:

| Horizon `H` | Parallel Timelines | Total Reversible Transitions | Clean Round-Trip | CPU/GPU Mismatch | 1-Bit Corrupt Detected | GPU E2E (`ms`) | CPU Est. (`ms`) | Speedup |
| ---: | ---: | ---: | :---: | :---: | :---: | ---: | ---: | ---: |
| `4` | `1,048,576` | `8,388,608` | `1,048,576 / 1,048,576` | **`0`** | `1,048,576 / 1,048,576` | `3.50–3.73` | `7.88–7.96` | `2.1–2.3×` |
| `16` | `1,048,576` | `33,554,432` | `1,048,576 / 1,048,576` | **`0`** | `1,048,576 / 1,048,576` | `2.36–3.00` | `36.86–37.17` | `12.3–15.8×` |
| **`64`** | **`1,048,576`** | **`134,217,728`** | **`1,048,576 / 1,048,576`** | **`0`** | **`1,048,576 / 1,048,576`** | **`2.53–2.55`** | **`216.67–247.06`** | **`85.6–96.9×`** |
