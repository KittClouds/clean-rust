# `heph-fano-mind-a001` · Staged Hephaestus Geometry & Fano Mind Factorial

- **Campaign / Run / Attempt:** `ginger-kitsune-odin-lab-v01` · `heph-fano-mind-a001` (`a001`)
- **Status:** `completed` · **Authority:** `proposed` · **Scientific Qualification:** `HOLD` · **Review:** `ai_only_self_audit` (Antigravity AI; not human-adjudicated)
- **Strict Inheritance (Zero Duplication, Zero Edits to Frozen Predecessors):**
  - Vulkan 1.3 runtime imported directly from frozen `hephaestus/src`.
  - Transport, routing, DRC, functional ports, immutable `Tw2_Anatomy`, and native ablations imported directly from frozen `tilewires/src` (`a001`) and `tilewires-a002/src` (`a002`).
  - Zero floats (`float_hits = 0` across `src/*.odin` and `shaders/fano_mind_factorial.comp`), zero `do` (`do_hits = 0`), zero `/` or `%` in `src/*.odin` (`src_div_hits = 0`, `src_mod_hits = 0`).

---

## 1. Execution, Hardware & Bit-Exact Parity Summary

| Metric | Verified Value |
| --- | --- |
| Vulkan Device | `NVIDIA GeForce RTX 3080` (`discrete = true`, `VRAM = 12,091 MiB`) |
| Vulkan Validation Errors | **`0`** |
| GPU ↔ CPU Bit-Exact Parity Audit | **`0 / 4,096` mismatches** (exact 32-byte `Cell_Result_32` match including `state_digest`) |
| TileWires-a002 Static DRC (`tw2_compile`) | **`1,800 / 1,800` valid** (`100%`) |
| Factorial Cells | **`1,800`** across 4 checkpointed geometry stages |
| Total 128-Tick Mind Episodes | **`139,640,832`** (`17,874,026,496` mind ticks) |
| Total Wall Time | **`31,597 ms`** (`31.6 s`, `gpu_kernel = 28,568.5 ms`, `546` Vulkan dispatches — well within the 5-minute budget) |
| Independent Oracle (`verify_hfm.py`) | **`HFM_ORACLE_OK = True`** (`11 / 11` gates passed) |
| Unit Tests (`odin test`, bounds ON) | **`2 / 2` passed** (`0` leaks, `0` bad frees, `0` warm allocs) |
| Dual-Run GPU Determinism (`run1` vs `run2`) | **`4 / 4` checkpoint cell arrays bit-exact**, `ROOT_MATCH = True` (`0x599a58d70df3030f`; `run1 = 31,597 ms`, `run2 = 31,529 ms`) |
| Final Receipt Root | `0x599a58d70df3030f` |

---

## 2. Four Checkpointed Geometry Stages (Ending in the Fano Factorial)

Each stage compiled every geometry × connection through live `TileWires-a002` (`tw2_compile` + `tw2_capture_anatomy`), executed on the RTX 3080 via `hephaestus`, and flushed an independent sealed JSON checkpoint to disk before proceeding to the next stage:

| Stage | Checkpoint File | Geometries | Connections | Cells | Episodes | Stage Wall | SHA-256 (first 16 hex) |
| --- | --- | --- | --- | ---: | ---: | ---: | --- |
| **Stage 1** | `ckpt_s1_chain_ring.json` (`97,730 B`) | `G_CHAIN_7`, `G_RING_DIR_7`, `G_RING_BIDIR_7` | 4 | 360 | 5,898,240 | 803 ms | `802821cc349b57d1` |
| **Stage 2** | `ckpt_s2_hub_serpent.json` (`65,603 B`) | `G_STAR_BIDIR_7`, `G_SERPENT_7` | 4 | 240 | 3,932,160 | 589 ms | `279d4c4cdec13a89` |
| **Stage 3** | `ckpt_s3_mesh_dense.json` (`65,451 B`) | `G_SPIDER_MESH_7`, `G_BUS_K7` | 4 | 240 | 3,932,160 | 1,342 ms | `c7856bb20f725102` |
| **Stage 4** | `ckpt_s4_fano_factorial.json` (`265,502 B`) | `FANO_DIR_14`, `FANO_CYCLIC_21`, `FANO_BIDIR_28`, `FANO_SPARSE_PRUNED_10` | **8** (`4 wire kinds × delay × width`) | **960** | **125,829,120** | **27,771 ms** | `0ceeff013d7a0236` |
| **Total** | `hfm_master.json` | **11 geometries** × **5 latent kinds** × **6 habitats** | 4–8 | **1,800** | **139,640,832** | **31,597 ms** | `0x599a58d70df3030f` |

---

## 3. Five Remarkable Findings (Beyond Picking a Single "Best")

### Remarkable Finding 1 — Emergent Reverberatory Cycle Memory (`H3_MASKED_OCCLUSION`)
When sensory channels alternate blind/masked (`H3_MASKED_OCCLUSION`), an explicit `UNKNOWN` clear propagates down the wiring.
- On **acyclic / 1-way 1D geometries** (`G_CHAIN_7`, `G_RING_DIR_7`), memoryless `L0_VISIBLE` collapses to **`43.01%`** in the masked window (`41.29%` honest abstention; `28.89%` overall / `53.89%` masked on `d=1`), and adding masked epigenetic chromatin state (`L2_EPIMASK_GATE`) recovers **`+9.38 pp`** across all connections (`52.39%`, and **`+12.49 pp`** at `d=1`, `66.38%`).
- On **cyclic / bidirectional geometries** (all 4 Fano variants, `G_RING_BIDIR_7`, `G_SPIDER_MESH_7`, `G_STAR_BIDIR_7`, `G_BUS_K7`), even completely memoryless **`L0_VISIBLE` sustains `92.30%` mean (`100.00%` at `d=1`!) in the masked window** (abstention collapses from `41.29%` to `5.89%`). **Closed graph cycles act as structural reverberatory working memory without a single extra hidden register.**

### Remarkable Finding 2 — True Functional Niche Split Across the 5 Latent / Hidden / Masked Mechanisms
Inside the 960-cell, 125.8M-episode Stage 4 Fano Factorial, **no single latent mechanism dominates all six habitats** — each hidden representation carves out an orthogonal survival niche:

| Latent Mechanism | `H0_CLEAN` | `H1_NOISY_25` | `H2_ABA` | `H3_MASK` (Ret) | `H4_SCRIBBLE` (Ret) | `H5_PHASE` | Dominant Niche |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | --- |
| `L0_VISIBLE` | **64.43%** | 13.66% | 58.50% | 63.89% (92.30%) | 60.20% (71.97%) | 32.99% | Zero-overhead baseline on clean sync |
| `L1_SHADOW_REV` | **64.43%** | 13.65% | 58.50% | **64.44%** (**93.35%**) | **64.43%** (**91.60%**) | 32.99% | **Silent state corruption (`+19.63 pp` burst recovery; `100.00%` peak on `FANO_BIDIR_28`)** |
| `L2_EPIMASK_GATE` | **64.43%** | 13.66% | **63.11%** | **64.43%** (**93.35%**) | 60.19% (71.97%) | 33.00% | **Unannounced `A → B → A` regime switching (`+4.61 pp` mean; `81.22%` peak on `FANO_CYCLIC_21`) + acyclic occlusion (`+9.38 pp`)** |
| `L3_HOLO_VEIL` | 47.36% | **19.80%** | 41.17% | 46.12% (78.92%) | 47.32% (75.92%) | 24.96% | **Heavy 25% bit noise (`+6.14 pp` / `+45%` relative; `30.88%` peak on `FANO_BIDIR_28|TUB_D1_W1`) + `+3.95 pp` scribble mitigation**, paying a `-17.07 pp` clean latency tax |
| `L4_QUANT_PHASE_VEIL` | **64.43%** | 13.66% | 58.50% | 63.89% (92.30%) | 60.20% (71.98%) | **65.58%** (`TUB`) / **0.00%** (classical) | **Hidden $\mathbb{Z}[\zeta_8]$ octant interference (`82.42%` peak over `TUBULINA_REWIND`, `0.00%` honest decoherence abstention over classical wires)** |

### Remarkable Finding 3 — Edge-Matched Projective Geometry Advantage & Hub Shortcut Tradeoff
Comparing all 11 geometries across the common `CRC_D1_W1` and `TUB_D1_W1` connection set:

| Stage | Geometry | Wires | Mean Acc (matched) | Msgs / Ep (unweighted) | Notable Pairwise Comparison |
| --- | --- | ---: | ---: | ---: | --- |
| S1 | `G_CHAIN_7` | 6 | 25.28% | 750.1 | Acyclic baseline; loses `-49.29 pp` vs Fano under `H3` occlusion |
| S1 | `G_RING_DIR_7` | 7 | 25.27% | 876.4 | 1-way ring fails identically to chain on 2-sensor binding |
| S2 | `G_SERPENT_7` | 10 | 26.06% | 1,251.7 | Sequential skip-loops fail to bridge sensory nodes `0` & `3` cleanly |
| **S4** | **`FANO_SPARSE_PRUNED_10`** | **10** | **43.43%** | **1,261.8** | **Edge-matched `10` wires: crushes `G_SERPENT_7` by `+17.37 pp` at identical wire/message budget!** |
| S2 | `G_STAR_BIDIR_7` | 12 | 70.20% | 1,507.8 | Virtually ties `G_BUS_K7` (`70.27%`) at `3.52×` fewer messages (because readout node `6` is hub — 1 hop from both sensors; single-point-of-failure caveat!) |
| S1 | `G_RING_BIDIR_7` | 14 | 52.51% | 1,767.8 | Edge-matched `14` wires: ties `FANO_DIR_14` (`52.21%`), `+27.2 pp` above 1-way ring |
| **S4** | **`FANO_DIR_14`** | **14** | **52.21%** | **1,767.8** | Directed projective lines match bidirectional ring without reverse links |
| S3 | `G_SPIDER_MESH_7` | 21 | 60.61% | 2,651.8 | Edge-matched `21` wires: matches `FANO_CYCLIC_21` (`60.58%`) |
| **S4** | **`FANO_CYCLIC_21`** | **21** | **60.58%** | **2,651.8** | **Matches `FANO_BIDIR_28` (`61.03%`) within `0.45 pp` at `25%` fewer wires AND wins `H2_ABA_FORGET` outright (`81.22%`)!** |
| **S4** | **`FANO_BIDIR_28`** | **28** | **61.03%** | **3,543.8** | Highest Fano mean (`55.16%` across all 8 connections) and peak on `H0/H1/H3/H4/H5` |
| S3 | `G_BUS_K7` | 42 | 70.27% | 5,315.8 | All-to-all crossbar upper bound (`3.52×` star traffic, `2.00×` `FANO_CYCLIC_21` traffic) |

### Remarkable Finding 4 — Connection Main Effects: Fast-Narrow Crushes Slow-Wide (`-14.34 pp`)
Connections were a first-class factor in the Stage 4 Fano Factorial (`4 wire kinds × delay × width`):
- **Wire kind main effect (Stage 4 mean):** `TUBULINA_REWIND (4)` **`49.55%`** > `AXON_CRC (1)` **`47.32%`** ≈ `AXON_3VC (2)` **`47.28%`** > `DENDRITE_CREDIT (3)` **`41.81%`**.
- **Timing × Width interaction:** Fast-narrow wires (`delay = 1, width = 1`, `2,306` msgs/ep) average **`53.66%`**, whereas slow-wide wires (`delay = 2..3, width = 2`, `4,583` msgs/ep) drop to **`39.32%`** (**`-14.34 pp`**!). Doubling packet width does **not** compensate for pipeline transit skew on a 16-tick dynamic stream.
- **Projective density buffers phase-delay decoherence (`H5_PHASE_INTERF`, `L4` over `TUBULINA_REWIND`):** Increasing wire delay `d = 1 → 2` drops `FANO_SPARSE_PRUNED_10` by **`-23.43 pp`** (`59.00% → 35.56%`) and `FANO_DIR_14` by **`-17.59 pp`** (`70.70% → 53.12%`), while `FANO_CYCLIC_21` (`82.41% → 70.70%`, `-11.71 pp`) and `FANO_BIDIR_28` (`82.42% → 70.70%`, `-11.73 pp`) cut the delay sensitivity in half.

### Remarkable Finding 5 — All 6 Native Ablations on `FANO_DIR_14` Prove Real Causal Roles
Every single targeted intervention produced a clean, strictly negative causal impact (`6 / 6`):

| Ablation (`FANO_DIR_14`) | Latent / Habitat | Baseline | Ablated | Causal Delta | Interpretation |
| --- | --- | ---: | ---: | ---: | --- |
| `DELAY_1_TO_4_PHASE_H5` | `L4_QUANT_PHASE_VEIL` / `H5` | 70.71% | 17.98% | **`-52.73 pp`** | Phase interference collapses under long transit skew |
| `FREEZE_PLASTIC_EPIMASK_H2` | `L2_EPIMASK_GATE` / `H2` | 69.74% | 45.41% | **`-24.32 pp`** | Chromatin gating drives continual `A → B → A` survival |
| `SEVER_2_FANO_LINES_H0` | `L0_VISIBLE` / `H0` | 71.35% | 60.15% | **`-11.20 pp`** | Removing 2 of 7 projective lines measurably degrades clean binding |
| `DISABLE_REPAIR_SHADOW_H4` | `L1_SHADOW_REV` / `H4` | 71.39% | 64.81% | **`-6.58 pp`** | Feistel shadow check causally repairs silent state scribbles |
| `DISABLE_REPAIR_HOLOVEIL_H4` | `L3_HOLO_VEIL` / `H4` | 53.90% | 47.41% | **`-6.50 pp`** | Rule-150 `8×4` parity sheet causally recovers scribble corruption |
| `DISABLE_REPAIR_TUBWIRE_H1` | `L3_HOLO_VEIL` / `H1` | 22.75% | 20.93% | **`-1.82 pp`** | Tubulina wire repair adds incremental denoising under 25% noise |

---

## 4. Measured Economics (Reported Honestly, Unweighted in Scientific Ranking)

- **Shared Immutable Anatomy (`tw2.Tw2_Anatomy`):** **`1,048 B`** constant across all 11 geometries (separated from mutable per-organ state via `TileWires-a002`).
- **7-Organ Starter Mind State (`WALSH + QST + HOLO + HOLOTSUGI + PALINDROMIA + TUBULINA + CAP`):**
  - `L0_VISIBLE`: **`8,408 B`**
  - `L1_SHADOW_REV`: **`8,422 B`** (`+14 B`, 7 × 2 B Feistel shadow)
  - `L2_EPIMASK_GATE`: **`8,436 B`** (`+28 B`, 7 × 4 B gene pair + chromatin mask)
  - `L3_HOLO_VEIL`: **`8,450 B`** (`+42 B`, 7 × [4 B `8×4` Rule-150 sheet + 2 B QST integrator])
  - `L4_QUANT_PHASE_VEIL`: **`8,520 B`** (`+112 B`, native `Tw2_Physis_Ep` octant phase source)
- **Wire & Packet Traffic Range:** `6` wires / `750.1` msgs/ep (`G_CHAIN_7`) up to `42` wires / `5,315.8` msgs/ep (`G_BUS_K7`); Fano spans `10` wires / `1,261.8` msgs/ep (`FANO_SPARSE_PRUNED_10`), `14` / `1,767.8` (`FANO_DIR_14`), `21` / `2,651.8` (`FANO_CYCLIC_21`), `28` / `3,543.8` (`FANO_BIDIR_28`).
