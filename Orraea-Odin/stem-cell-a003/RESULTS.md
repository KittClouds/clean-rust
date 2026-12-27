# STEM-CELL-A003 · Membranogenesis: Why a Computational Cell Needs a Membrane — Results

- **Campaign / Attempt:** `stem-cell-v01` / `stem-cell-a003`
- **Authority / Qualification / Review:** `proposed` · **`HOLD`** · `ai_only_self_audit`
- **TwinTsugi Used:** **NO** (`twintsugi_hits = 0`)
- **Cloned GMN Architecture:** Directly cloned `gmn-a001`'s 2D `Gmn_Pool` physics into `src/gmn_clone.odin` (preserving frozen `gmn-a001`, `stem-cell-a001`, and `stem-cell-a002` 100% SHA-256 untouched!), with exact integer energy conservation across all 4 membrane modes (`max_lerr = 0`, `neg_clamps = 0`, `eval_scars = 0`, `wave_leaks = 0`).
- **Runtime, Hygiene & Oracle:** `347 ms` / `408 ms`, `39,522,016` ops, `STATIC_SCAN`: `float_hits=0 do_hits=0 src_div_hits=0 src_mod_hits=0 twintsugi_hits=0`, `odin test`: **1/1 PASS** (`502 ms`, `0` leaks), dual-pass byte-identical `origin_root = 0xb4ec2dccde74f4d1`, independent Python 3 oracle **`STEM_CELL_A003_ORACLE_OK = true` (6/6)**.

---

## Core Conjecture Verdicts (Lacey's Membranogenesis Conjecture 🔴🦊)

| Conjecture | Verdict | Measured Evidence |
|---|---|---|
| **1. Developmental interference breaks open continuous tissue at `N = 4, 8`** | **CONFIRMED** | Under genuine **sample-by-sample** online local development (`A0_OPEN`), `N = 4` stalls at **`3/4`**, `N = 8` stalls at **`5/8`**, and even identical epithelium `OR × 4` collapses to **`1/4`**! |
| **2. Acquired boundaries rescue `N = 4, 8` with fewer walls than predefined partitions** | **CONFIRMED** | Isotropic opposing-stress membranogenesis (`A3_SELECT`) hits **`4/4` (`35` acquired edges vs `56` predefined)** and **`8/8` (`82` acquired edges vs `120` predefined)** — ALL zero-bit cells, ZERO batch truth-table loss, ZERO predefined walls! |
| **3. Selective permeability is strictly required to solve BOTH competition AND cooperation** | **CONFIRMED** | On cooperative multicellular `XOR` (`C0 = OR, C1 = AND → C2 = XOR` across the acquired seam), `A0_OPEN` fails (`3/4`), `A1_PREDEF` fails (`2/4`, `z = [0,0,0,0]`), `A2_ACQ_WALL` fails (`2/4`, `z = [0,7,-21,-75]`), and **ONLY `A3_SELECT` hits `4/4` exact (`z = [0, 27, 24, -3]`)**! |

---

## Gate-by-Gate Summary (`SC3-G0`–`SC3-G7`)

### SC3-G1 & SC3-G2 · Genuine Sample-by-Sample Online Population Scaling (Zero Batch Loss!)

| Mode | `N = 1` (`8×2`) | `N = 2` (`8×4`) | `N = 4` (`8×8`, 4 distinct) | `N = 8` (`8×16`, 6 distinct) | `Ident4` (`OR × 4`) |
|---|---:|---:|---:|---:|---:|
| `A0_OPEN` (no membrane) | `1/1` | `2/2` | `3/4` (`0` mem) | `5/8` (`0` mem) | **`1/4`** (`0` mem) |
| `A1_PREDEF` (hard walls, control) | `1/1` | `2/2` | `4/4` (`56` mem) | `8/8` (`120` mem) | `4/4` (`56` mem) |
| `A2_ACQ_WALL` (acquired impermeable) | `1/1` | `2/2` | **`4/4` (`31` mem)** | **`8/8` (`78` mem)** | **`4/4` (`52` mem)** |
| **`A3_SELECT` (acquired selective pore)** | `1/1` | `2/2` | **`4/4` (`35` mem)** | **`8/8` (`82` mem)** | **`4/4` (`52` mem)** |

- **Unexpected biological parallel (`SC3-G2`):** Even `4` *identical* cells (`OR × 4`) suffer severe polar short-circuiting (`1/4` in `A0_OPEN`) where one cell's `-` rail abuts the next cell's `+` rail — explaining why even homogeneous biological epithelia require cell membranes!

### SC3-G3 · Cooperative Multicellular `XOR` Across Acquired Selective Membranes

| Mode | Upstream `(C0=OR, C1=AND)` | Acquired Seam (`row 3↔4`) | Downstream `C2_XOR` (`b = 0`) | `z2 = [00, 01, 10, 11]` | `lerr` |
|---|---|---|---|---|---:|
| `A0_OPEN` | `(4/4, 4/4)` | `0/8` | `3/4` (bleed fails!) | `[0, 15, 28, -4]` | `0` |
| `A1_PREDEF` | `(4/4, 4/4)` | `8/8` | `2/4` (wall blocks!) | `[0, 0, 0, 0]` | `0` |
| `A2_ACQ_WALL` | `(4/4, 4/4)` | `3/8` | `2/4` (wall blocks!) | `[0, 7, -21, -75]` | `0` |
| **`A3_SELECT`** | **`(4/4, 4/4)`** | **`3/8`** | **`4/4` EXACT!** | **`[0, 27, 24, -3]`** | **`0`** |

### SC3-G4 · Two-Timescale Separation (Addressing A002 Red Marker #2)
Evaluated on the same trained `N = 4` `A3_SELECT` cloned GMN tissue (`16` cell-input pairs):
- **`FROZEN_PURE`** (`dw_eval = 0`, zero mutation during eval): **`16/16` (`4/4` exact)**
- **`ELASTIC_TRANSIENT_TERO`** (labeled two-timescale structural `K` + transient `kk` TERO): **`14/16`**
- **`PERSISTENT_LIVE_K`** (NO `kk` copy! 16 consecutive unlabelled living queries): **`.PHYSIS = 10/16`**, **`.TERO = 11/16`**, **`.HYBRID = 11/16`** (honest continuous living drift!).

### SC3-G5 · Causal Membrane Ablation & Transplantation (`N = 4` `A3_SELECT`)
- **Baseline (`K + mem`):** **`4/4` (`16/16`)**
- **Dissolve Acquired Membrane (`mem → false`, seam `K → 48`, interior `K` intact!):** collapses to **`1/4` (`13/16`)**!
- **Membrane-Only Transplant (`mem` onto uniform virgin `K = 48`):** **`0/4` (`10/16`)**!
- **Full Tissue Transplant (`K + mem` to virgin `0`-bit cells):** **`4/4` (`16/16`)**!
- **Causal Verdict:** Neither sculpted interior `K` alone (`1/4`) nor acquired membranes alone (`0/4`) hold multicellular specialization — **both `K` and the acquired selective membrane are causally necessary (`4/4`)**.

### SC3-G6 · Sample-by-Sample Online vs Labeled Truth-Table HC Comparator (Addressing A002 Red Marker #1)
- Single `0`-bit cell online sample-by-sample `XOR`: **`1/4`** (honest negative — linear single-cell online flux cannot acquire `XOR` alone!)
- Labeled Truth-Table HC expressivity control (`3×3` frozen `K_WIT_XOR`): **`4/4`** (expressivity only)
- **Genuine sample-by-sample multicellular composition (`C0 = OR, C1 = AND → C2 = XOR` across `A3_SELECT`):** **`4/4`** (`0` individual bits, `0` batch loss, `0` hillclimbing!).

### SC3-G7 · Complete Bit Accounting (`A3_SELECT`)
- **`N = 4` (`8×8` cloned GMN):** `cell_bits = 0`, `k_bits_packed = 784` (`112 × 7`), `mem_bits = 112` (`112 × 1`), `stress_bits = 448` (`112 × 4`, developmental), `volatile_wave_bits = 2,048` (flushed to `0` before every frozen eval).
- **`N = 8` (`8×16` cloned GMN):** `cell_bits = 0`, `k_bits_packed = 1,680` (`240 × 7`), `mem_bits = 240`, `stress_bits = 960`, `volatile_wave_bits = 4,096`.
