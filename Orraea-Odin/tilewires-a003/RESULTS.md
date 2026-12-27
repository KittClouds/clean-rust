# TILEWIRES-A003 (TileWires V3) — Confirmation Results

**Campaign:** `tilewires-v3-v01` · **Attempt:** `tilewires-a003`  
**Disposition:** `proposed` · `HOLD` · `ai_only_self_audit`  
**Deterministic Artifact:** `C:\orraea-odin-target\tilewires-a003\tilewires_a003_run1.json` == `run2.json`  
**Dual-Run SHA-256:** `3438ee011b06ff994eefc8623731615f4d84fbcdb924d0ed4e75e7ab2902874c` (`0.030–0.032 s/run`)  
**Regression & Unit Tests:** V1 `3/3` PASS (`928.8 µs`), V2 `5/5` PASS (`5.14 ms`), V3 `8/8` PASS (`38.60 ms`, `0` leaks, strict `-vet -warnings-as-errors`)  
**Source Hygiene (`src/*.odin`):** `files=5`, `float_hits=0`, `do_hits=0`, `src_div_hits=0`, `src_mod_hits=0`, `alloc_hits=0`  
**Frozen Donor Custody:** `5/5` imported trees (`tilewires`, `tilewires-a002`, `chiralia-a001`, `holonomia-a001`, `gmn-a001`) `0` modified files

---

## Seven-Crucible Confirmation Scoreboard

| Crucible | What Was Verified | Measured Result |
| --- | --- | --- |
| **1. V2 Exact Parity** | `QUANT_MEASURE_R0`, `QUANT_MEASURE_R4`, `SERPENT_CELL_4`, `SPIDER_CELL_4`, `FANO_NEURO_7` run identically on V2 vs V3 | **`5 / 5` bit-identical** (`delivered`, `refused`, `drc.digest`, `origin_root`, `tip_len`, `cap.last_pred`) |
| **2. V3 Static DRC Matrix** | Compile-time rejection of V2 quantum leak, Chiral bad sublattice parity, GOO unsafe stealth (`amp >= 256`), GMN Hybrid-stealth trap (`theta_q <= 55`), GOO `w=2` cladding dilution, GOO `r=8` relay cliff, STEM-CELL un-pored membrane | **`7 / 7` illegal schematics rejected** with exact `Tw3_Drc_Code` |
| **3. Live `CHIRALIA` Wire** | Progressive live crater ablation (`d = 0 → 6 → 12 → 15 → 16` on `H = 16`) | **`8 / 8` delivered** for `d = 0..15`, automatic crater depth sensor exact **`0 / 6 / 12 / 15`**; **`2 / 2` clean guillotine U-turns** at `d = 16` |
| **4. Live `HOLONOMIA` Bus** | Continuous zero-key RAM camouflage + `8` mid-flight Byzantine single-edge forgeries + `4` dead `6×6` crater interior wipes | **`12 / 12` exact 64-bit payloads**, **`2,039 / 2,048 B` (`99.56%`)** RAM mutated/hop, **`8 / 8` forgeries auto-localized & healed**, **`4 / 4` Stokes crater reads** |
| **5. Live GOOnomics Lanes** | `w=1` `K=2` cladded Dirichlet-252 stealth lane + `STEM-CELL-A003` voltage-gated selective pore (`theta = 80`) | Stealth clad: **`8 / 8` delivered, `0` scars, `lerr = 0`**; Selective pore: **`4 / 4` supra-threshold passed, `4 / 4` sub-threshold blocked, `lerr = 0`** |
| **6. Live GOO 31-Hop Trunk** | Adaptive `cold (r=6, thr=1) → warm (r=3, thr=2)` relay inversion + live mid-trunk relay `12` kill (`tw3_ablate_goo_relay`) | **`4 / 4` delivered**, latency **`247 → 39` ticks (`6.33×` faster)**, post-kill survival **`37` ticks**, `warm_promotions = 1`, **`lerr = 0`** |
| **7. Unified V3 Hybrid Organism** | Single compiled `Tw3_Chip`: V2 `PHYSIS → TUBULINA → HOLOTSUGI →` V3 `HOLONOMIA_EP →` V2 `CAP` across V2 `.QUANT_PHASE`/`.TUBULINA_REWIND` + cratered `CHIRALIA (d=5)` + forged `HOLONOMIA` + stealth `GOO` + V2 `freeze_plasticity` | `drc=true`, `chiral=16 (sensed d=5)`, `gauge=16 (healed=1)`, `goo=16 (lerr=0)`, `holonomia_ep: 37 camo ticks, 100% exact`, `v2_freeze_ablation_ok=true`, `v3_root = 0x39d8a7331e9ff029` |
