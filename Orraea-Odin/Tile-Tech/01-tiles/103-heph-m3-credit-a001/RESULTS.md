# `heph-m3-credit-a001` · The M3 Credit Factorial

- **Campaign / Run / Attempt:** `ginger-kitsune-odin-lab-v01` · `heph-m3-credit-a001` (`a001`)
- **Status:** `completed` · **Authority:** `proposed` · **Scientific Qualification:** `HOLD` · **Review:** `ai_only_self_audit` (Antigravity AI; not human-adjudicated)
- **Strict Inheritance (Zero Edits to Frozen Predecessors):**
  - Imports frozen `hephaestus/src` (Vulkan 1.3), `tilewires/src` (`a001`), `tilewires-a002/src` (`a002`), and `heph-fano-mind-a001/src` (all 11 geometries × 5 latent materials).
  - `STATIC_SCAN float_hits=0 do_hits=0 src_div_hits=0 src_mod_hits=0` (`src/*.odin` + GLSL 460 shader).

---

## 1. Scale, Hardware, Parity & Determinism

| Metric | Verified Value |
| --- | --- |
| Nominal Factorial Core | **`8` credits × `11` geometries × `5` latents = `440` conditions** (all 440 covered) |
| Full Run Matrix (`× 5 habitats × 2 wire profiles`) | **`4,400` cells** (`22/22` live `TileWires-a002` DRC valid) |
| Total Episodes / Mind Ticks | **`18,022,400` 128-tick episodes** (`2,306,867,200` ticks) |
| Hardware & Validation | `NVIDIA GeForce RTX 3080` · **`0` Vulkan validation errors** |
| GPU ↔ CPU Bit-Exact Parity | **`0 / 4,096` mismatches** (exact 32-byte `M3_Result_32` match) |
| Wall Time | **`2,627 ms`** (`2.63 s`, `gpu_kern = 1,745.0 ms`, `881` dispatches) |
| Unit Tests (`odin test`, bounds ON) | **`2 / 2` passed** (`457.4 µs`, `0` leaks, `0` bad frees) |
| Independent Oracle (`verify_m3.py`) | **`M3_ORACLE_OK = True`** (`11 / 11` gates passed) |
| Final Receipt Root | `0xf2d5bdd012392a74` |

### Four Geometry Stage Checkpoints

| Stage | Checkpoint File | Cells | Episodes | Wall | SHA-256 (first 16 hex) |
| --- | --- | ---: | ---: | ---: | --- |
| S1 | `ckpt_s1_chain_ring.json` (`370,515 B`) | 1,200 | 4,915,200 | 555 ms | `67bfc57941a40210` |
| S2 | `ckpt_s2_hub_serpent.json` (`249,363 B`) | 800 | 3,276,800 | 332 ms | `40f11f04559dbf76` |
| S3 | `ckpt_s3_mesh_bus.json` (`249,327 B`) | 800 | 3,276,800 | 727 ms | `59a45ce985736a72` |
| S4 | `ckpt_s4_fano_pg22.json` (`501,653 B`) | 1,600 | 6,553,600 | 1,000 ms | `20c845b1cf0e01a1` |

---

## 2. Credit Mechanism × Habitat Accuracy (Mean Across All 11 Geometries × 5 Latents)

| Credit Mechanism | `H0_CLEAN` | `H1_DELAYED` (`D_fb=4`) | `H2_COOP_XOR` | `H3_ABA_SWITCH` | `H4_CORRUPT` |
| --- | ---: | ---: | ---: | ---: | ---: |
| `C0_HARNESS_RESIDUAL` (prescribed ctrl) | 61.00% | 60.99% | 60.99% | 60.18% | 42.97% |
| `C1_UNIFORM_GLOBAL` (unguided ctrl) | 0.00% | 35.72% | 0.00% | 0.27% | 7.85% |
| `C2_INT_ELIGIBILITY` (single-scale) | 15.51% | 35.73% | 15.52% | 41.70% | 12.90% |
| `C3_CAUSAL_ANCESTRY` (wire-carried 7-bit) | 29.03% | **61.00%** | 29.03% | **60.19%** | 18.04% |
| `C4_DYADIC_ELIGIBILITY` (multiscale) | **61.00%** | **61.00%** | **61.00%** | 60.18% | 35.64% |
| `C5_LOCAL_PERTURBATION` (acquired potency) | **61.00%** | **61.00%** | **61.00%** | 60.18% | 38.14% |
| `C6_COOPERATIVE_ATTRIBUTION` (synergy) | **61.00%** | **61.00%** | **61.01%** | **60.19%** | **43.99%** |
| `C7_CIRCULATING_HYBRID` (anc+dyad+pert) | **61.00%** | 60.99% | **61.00%** | **60.55%** | 43.96% |

---

## 3. Five Key Findings Testing the M3 Hypotheses

1. **Sparse Serpent + Acquired Credit vs Dense Networks (`H1`):**
   - `G_SERPENT_7` (10 wires) + `C6_COOPERATIVE_ATTRIBUTION` hits **`29.54%`** (vs `C1` `0.35%`) — **beating `G_BUS_K7` (42 wires) + `C1_UNIFORM_GLOBAL` (`19.38%`) by `+10.16 pp` and `FANO_BIDIR_28` (28 wires) + `C1` (`16.95%`) by `+12.59 pp`!**
   - `FANO_SPARSE_PRUNED_10` (10 wires) + `C6` reaches **`51.40%`** (`+34.45 pp` above `FANO_BIDIR_28 | C1`).
   - Against the **prescribed `C0_HARNESS_RESIDUAL` champion** (`G_BUS_K7` `78.56%`), **`C7_CIRCULATING_HYBRID` (`79.04%` on `G_BUS_K7` and `G_STAR_BIDIR_7`)** edges past `C0` (`+0.48 pp`).
   - **Why keeping losing/all geometries mattered:** `C3_CAUSAL_ANCESTRY` hits **`65.67%` on `FANO_CYCLIC_21` and `G_SPIDER_MESH_7`**, yet drops to **`32.66%` on `FANO_BIDIR_28`** — dense bidirectional cycles pollute the 7-bit ancestry mask with false-positive participants under negative errors! `C7_CIRCULATING_HYBRID` recovers **`70.58%`** on `FANO_BIDIR_28`.
2. **Recurrence Carries Delayed Responsibility Without a History Buffer (`H1_DELAYED_CREDIT`, `D_fb=4`):**
   - `C2_INT_ELIGIBILITY` (`35.73%`) gives zero lift over `C1_UNIFORM_GLOBAL` (`35.72%`).
   - **`C3_CAUSAL_ANCESTRY` (`61.00%`, `+25.27 pp`)** carries causal responsibility directly on wire-borne 7-bit masks without any history buffer.
3. **Cooperative Synergy Discovered (`H2_COOPERATIVE_XOR`):**
   - `C0..C5` record **`0.00`** cooperative synergy score across all 11 geometries.
   - **`C6_COOPERATIVE_ATTRIBUTION` (`220.82`)** and **`C7_CIRCULATING_HYBRID` (`220.83`)** explicitly discover joint partner contributions (`61.01%` / `61.00%` vs `C1` `0.00%`, `C2` `15.52%`, `C3` `29.03%`).
4. **Spontaneous Latent Material Specialization (`H4_CORRUPT_CREDIT_STRESS` & `H3`):**
   - **`L1_SHADOW_REV`**: cuts `C5_LOCAL_PERTURBATION` probe ops **in half (`890.4` vs `1,780.8` ops/ep)** and lifts `H4` accuracy from `32.96%` (`L0`) to **`34.89%`** (`+1.93 pp`).
   - **`L3_HOLO_VEIL`**: protects credit state via `8×4` Rule-150 mending (**`34.88%`** vs `L0` `32.96%`, **`+1.92 pp`**).
   - **`L2_EPIMASK_GATE`**: wins **`H3_ABA_RESP_SWITCH`** outright (**`68.46%` overall / `61.03%` Return-A** vs `66.50%` / `57.75%` for `L0/L1/L3` — **`+3.28 pp` Return-A** via error-spike context switching with zero oracle regime cue!).
   - **`L4_QUANT_PHASE_VEIL`**: **`32.96%` over `TUBULINA_REWIND`** vs **`0.00%` honest decoherence** over classical `AXON_CRC`.
5. **Responsibility Loss & Recovery (`H3_ABA_RESP_SWITCH`):**
   - Across `C3/C4/C6/C7`, Organ A's learned responsibility `g_wt[0]` drops cleanly from **`13.50 / 15` (Regime A) → `0.00 / 15` (Regime B) → `15.00 / 15` (Return-to-A)**!
