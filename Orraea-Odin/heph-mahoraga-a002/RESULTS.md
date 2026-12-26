# `HEPH-MAHORAGA-A002` (Tile #105) · Repaired Mahoraga Wheel Factorial + Walshveil & CBWA v2.5

- **Campaign / Run / Attempt:** `ginger-kitsune-odin-lab-v01` · `heph-mahoraga-a002`
- **Predecessor (frozen, untouched):** `heph-mahoraga-a001` (Tile #104, `src` SHA-256 `06b5d8140f5f991fb95a9c7af0417ebaaa284624a10272a2227b55d336e3902b`)
- **Live Frozen Donors Verified:** `hephaestus/src` (`6725f793...`), `cbwa-v2/src` (`db0f5261...`), `heph-mahoraga-a001/src` (`06b5d814...`)
- **Authority / Qualification / Review:** `proposed` · `HOLD` · `ai_only_self_audit`
- **Static Hygiene:** `STATIC_SCAN float_hits=0 do_hits=0 src_div_hits=0 src_mod_hits=0` (`src/*.odin` + GLSL 460 shader) · `0` `shock` oracle variable references.

---

## 1. All Six Audit Seams Repaired & Verified

| Seam | Defect in `a001` | Repair in `a002` | Measured Verification |
| --- | --- | --- | --- |
| **1. Ambush Knowledge** | `C1_JESTER2` read environment `shock == 1` | Removed `shock` completely (enforced by Python static check); pure blind calm-streak echo guard | Blind `C1` still beats `C0` (`85.93%` vs `84.77%` marginal, `93.0%` peak on `A1\|B0\|C1\|D1`) |
| **2. Nemesis Novelty** | `LAW_4` was a hardcoded dictionary entry | Replaced with 64-program 2-step integer bytecode interpreter over **8 held-out per-episode novel targets** (none in Base4 `0..3`) | `A3_CW+NEM \| B1_JANUS \| C3_QMIND \| D2_MORPH` hits **`90.04%` clean-5** (`94.8%` / `92.2%` post on `H4`); `A3\|B1\|C2\|D2` hits **`95.9%` (`94.5%` post)** |
| **3. Morphogen Alignment** | Historical window scoring did not apply `lag` consistently | Single shared `mh2_score_window(pid, active_lag, ...)` used across Bank, Base, Morphogen, and Nemesis | `B1_JANUS` lifts `H2_RETRO` to **`93.01%`**; `A1\|B1\|C3\|D2` lifts all-10 to **`84.56%`** (`88.90%` clean, `80.21%` noisy-20) |
| **4. QMIND Split/Fuse** | 2 failing contexts caused a permanent irreversible split | Earned split (`>=2` errs in `>=2` contexts) + **reversible fusion** after 4 calm agreeing ticks | `C3_QMIND` hits **`94.58%`** on `H3_CTX` (`0.00` false fusions) AND fuses back on `H1` (`1.37` fusions/ep), lifting `H0` `79.7% -> 88.6%` |
| **5. MT4X Accounting** | Single timeline rewarded on `hit_now \|\| hit_lag` | 4 strictly independent `(law, lag, score)` timelines with fixed lags `{0, 0, 4, 4}` | `B3_MT4X` beats `B0_FWD` by **`+36.45 pp`** on `H2_RETRO` (`64.50%` vs `28.05%`), yet explicit `B1_JANUS` (`93.01%`) still wins |
| **6. Complete Compute Ops** | Historical window evals were unbilled | Every `mh2_eval_prog` call, shield check, and 64-op Walshveil FWHT butterfly billed directly to `work_ops` | True ops revealed: `A1\|B1\|C3\|D2` = `941.3` ops/ep vs `A3\|B1\|C3\|D2` = `4,052.7` ops/ep (`C2_LIQ_VISC` halves `A3` ops to `1,921.6`) |

---

## 2. Scale, Hardware, Parity, Determinism & Live CBWA v2.5 Gate

- **Scale:** `4` Core × `4` Temporal × `5` Shield (`C0..C4`) × `3` Memory × `2` Noise = **`480` architectures** × `6` Habitats = **`2,880` cells** × `4,096` episodes = **`11,796,480` episodes (`1,509,949,440` ticks)**
- **Hardware & Validation:** `NVIDIA GeForce RTX 3080` (`12,091 MiB`) · **`0` Vulkan validation errors** (`val=true`)
- **Timing:** `1,430.8 ms` Run 1 wall · `2,510.5 ms` GPU kernel total across 2 full runs (`181` dispatches)
- **Bit-Exact Parity & Determinism:** **`0 / 4,096` GPU↔CPU mismatches** (all `2,880` cells covered) · dual-run bit-exact `final_receipt_root = 0xa61892939035cb47`
- **Live `CBWA v2.5` Gate (`ABI 0x00020500`):** `verified = true` (`Ok` seal, `Ok` verify, `Digest_Mismatch` on tamper, `Broken_Gen_Chain` on forged parent) · `envelope_digest = 96e76f88e0f43f19...`
- **Tests & Oracle:** `1/1` Odin unit test (`1.18 ms`, `0` leaks) · **`MAHORAGA_A002_ORACLE_OK=True`** (`43` Pareto-optimal architectures)

---

## 3. Repaired Range of Top Mahoraga Options (`43` Pareto-Optimal Architectures)

| Archetype | Architecture (`A \| B \| C \| D`) | All-10 | Clean-5 | Noisy-20 | `H0` Fast | `H1` Ambush | `H2` Retro | `H3` Ctx | `H4` Comp *(post)* | True Ops/ep | `H5` Thrash | `H1` Fus |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| **1. All-Weather Balanced (#1 All-10)** | `A1_CW15 \| B1_JANUS \| C3_QMIND \| D2_MORPH` | **`84.56%`** | `88.90%` | **`80.21%`** | `88.6%` | `89.5%` | `93.6%` | **`94.8%`** | `78.0%` *(57.8%)* | `941.3` | `38.02` | `1.37` |
| **2. Clean-Stream Synthesizer Titan** | `A3_CW+NEM \| B1_JANUS \| C3_QMIND \| D2_MORPH` | `78.83%` | **`90.04%`** | `67.63%` | `86.0%` | `88.2%` | `88.4%` | `92.7%` | `94.8%` *(92.2%)* | `4,052.7` | `105.99` | `1.43` |
| **3. Novel Synthesis + Anti-Thrash** | `A3_CW+NEM \| B1_JANUS \| C2_LIQ_VISC \| D2_MORPH` | `72.84%` | `78.61%` | `67.08%` | `89.6%` | `90.0%` | `88.7%` | `28.8%` | **`95.9%`** *(94.5%)* | `1,921.6` | `28.36` | `0.00` |
| **4. Blind Ambush & Retro Duelist** | `A3_CW+NEM \| B1_JANUS \| C1_JESTER2 \| D2_MORPH` | `71.20%` | `76.63%` | `65.77%` | `87.1%` | **`91.8%`** | **`95.6%`** | `14.1%` | `94.5%` *(92.4%)* | `4,675.4` | `105.96` | `0.00` |
| **5. Walshveil Tri-Shield (`CW15`)** | `A1_CW15 \| B1_JANUS \| C4_WALSH_TRI \| D2_MORPH` | `74.58%` | `81.55%` | `67.61%` | `84.4%` | `76.3%` | **`95.7%`** | `81.9%` | `69.4%` *(42.0%)* | `2,630.1` | `10.40` | `0.38` |
| **6. Zero-Thrash Minimalist** | `A0_STATIC \| B2_SPLICE \| C2_LIQ_VISC \| D2_MORPH` | `72.47%` | `76.64%` | `68.30%` | `91.2%` | `89.4%` | `92.2%` | `32.6%` | `77.8%` *(57.5%)* | `1,456.8` | **`9.29`** | `0.00` |
| **7. Lean Budget Specialist** | `A0_STATIC \| B0_FWD \| C3_QMIND \| D0_REG1` | `73.57%` | `76.52%` | `70.62%` | `92.3%` | `90.4%` | `36.8%` | `95.3%` | `67.8%` *(37.5%)* | **`645.8`** | `38.28` | `1.30` |
| *Baseline (Bare Kakashi Control)* | `A0_STATIC \| B0_FWD \| C0_NONE \| D0_REG1` | *59.59%* | *60.59%* | *58.60%* | *93.9%* | *91.9%* | *36.6%* | *12.5%* | *68.1% (37.9%)* | *697.4* | *38.31* | *0.00* |
