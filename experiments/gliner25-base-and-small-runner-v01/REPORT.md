# GLiNER 2.5 Base Optimization & GLiNER 2.5 Small Custom Rust Runner

**Experiment ID:** `gliner25-base-and-small-runner-v01`  
**Disposition:** `PROPOSED_EVIDENCE` (experimental, isolated workspace; **not** production-promoted into Phoenix or Memory Ascent)  
**Hardware / Runtime:** NVIDIA GeForce RTX 3080 (12,288 MiB, driver `610.88`), ONNX Runtime `1.30.0` GPU (CUDA 13 + cuDNN 9), `rustc 1.96.0`  
**Isolated Workspace:** `C:\code land\clean-rust\experiments\gliner25-base-and-small-runner-v01` (target dir `D:\phoenix-target-gliner25-small-v01`)

---

## 1. Executive Summary

We executed one focused optimization pass on **GLiNER 2.5 Base** (`fastino/gliner2.5-base-v1`, 194M parameters, DeBERTa-v3-base, `H=768`, 12 layers), then built and evaluated a custom Rust runner (`gliner25-fast-runner::FastBoundaryEngine`) for **GLiNER 2.5 Small** (`fastino/gliner2.5-small-v1`, 74M parameters, DeBERTa-v3-xsmall, `H=384`, 12 layers) as a drop-in replacement across all five requested experimental arms (**A–E**).

### Key Measured Outcomes

1. **Arm B (Optimized Base) — 4.18×–4.28× faster than baseline CUDA, 50.6×–51.8× faster than baseline CPU:**
   - Fusing `routed_gather` + `boundary_head` into a single dynamic-batch ONNX graph (`gather_boundary_L{bucket}`), removing unused `classifier`/`count_log_rates` heads, enabling length-sorted bucketed batching, keeping `last_hidden_state` GPU-resident via ORT `IoBinding`, and using **Hybrid Precision (`encoder_fp16.onnx` with FP32 output + FP32 `gather_boundary`)** cut Base Shortrun (`110` windows, `159,398 B`) latency from **`56,979.38 ms` (CPU A1)** and **`4,704.18 ms` (unmodified CUDA A2)** down to **`1,124.98 ms` (`10.23 ms/win` at `B=8`)** and **`1,099.82 ms` (`10.00 ms/win` at `B=16`)**.
   - Model load time dropped **93.9%** (`46,503.6 ms` -> `2,848.8 ms`), disk bundle dropped **46.3%** (`755.06 MiB` -> `405.75 MiB`), and GPU VRAM delta dropped **35.0%** (`+3,102 MiB` -> `+2,016 MiB`).
   - **Zero Batch Drift Solved:** Under strict FP32 (`tf32=false`), `B=1`, `B=4`, and `B=8` produced identical BLAKE3 `db3640531b5cb8e4` (`max_delta = 2.98e-6` on all `2,438/2,438` matched A1 mentions), resolving historical Forge F02 batch drift.
   - **Zero Quality Loss from Hybrid FP16:** On the 36-passage exploratory gold probe (`160` gold entities), `Base_Hybrid_FP16` matched `Base_FP32_Strict` identically (`P=0.409, R=0.831, F1=0.548, Type=0.895, NovelR=21/28`).

2. **Arm C (GLiNER 2.5 Small Drop-In Custom Rust Runner) — 76.2% smaller on disk, 58.2% less VRAM, 1.52× faster on batched GPU, 2.40× faster on CPU:**
   - **Size & VRAM:** Raw weights drop **-61.83%** (`281.88 MiB` vs `738.49 MiB`); full Hybrid FP16 ONNX bundle (encoder + 7 fused heads + tokenizer) drops **-76.2%** (`179.70 MiB` vs `755.06 MiB` Base FP32); encoder alone is **`143.02 MB`** (-80.6% vs Base FP32). Live GPU VRAM delta at `B=8` drops **-58.2%** (`+1,296 MiB` vs `+3,102 MiB` Base FP32).
   - **Speed:** On `docs/shortrun.md` (`110` windows), Small runs in **`23,757.18 ms` on CPU** (**2.40×** faster than Base CPU), **`996.64 ms` on strict CUDA FP32 `B=8`** (sub-second, zero batch drift vs `B=1`), **`821.84 ms` on Hybrid FP16 `B=8`** (`709.97 ms` in VRAM run), and **`725.86 ms` on Hybrid FP16 `B=16`** (`6.60 ms/win`, **78.5×** faster than Base CPU, **6.48×** faster than baseline Base CUDA, **1.52×** faster than optimized Base `B=16`).
   - **Critical `B=1` GPU Floor Confirmed:** At `B=1` on GPU, Small (`3,825.27 ms` FP32; `4,722.71 ms` Hybrid FP16) is *slower* than Base (`3,491.03 ms`; `4,227.72 ms`) because Small retains all 12 encoder layers and is kernel-launch bound at batch size 1 — directly confirming the owner's caution. **Dynamic batching (`B=8`/`B=16`) is mandatory to realize Small's GPU advantage.**
   - **PyTorch Parity Verified:** `verify_small_parity.py` confirmed **`60/60` exact entity matches** (`0` PyTorch-only, `0` Rust-only) between `fastino/gliner2.5-small-v1` PyTorch and Rust `FastBoundaryEngine` (both CPU and CUDA) on the checked probe passages, and `325/325` identical predictions between Rust Small CPU and CUDA across all 36 probe passages.

3. **Arms D & E (Deterministic Rescue & Pharos-Guided Selective Routing) — Small + Rescue outperforms raw Base on BOTH precision and recall while preserving 100% of novel-entity recall:**
   - **Exploratory 36-Passage Gold Probe Caveat:** `probe/gold.json` (`160` gold entities; `132` registered in the R05 Shortrun registry, `28` novel) is a **single-annotator exploratory probe**, not human-adjudicated ground truth.
   - **Standalone Small vs Base:** Standalone Small matches Base's exact **Novel-Entity Recall (`21/28 = 75.0%`)**, scores **+0.121 higher precision (`0.530` vs `0.409`)** and **+0.081 higher F1 (`0.629` vs `0.548`)** by avoiding Base's generic-noun over-extraction, while trailing Base on raw recall (`0.775` vs `0.831`, missing 9 more registered entities) and type accuracy (`0.879` vs `0.895`).
   - **Arm D (`Small + Deterministic Registry Rescue`):** Adding sub-millisecond Aho-Corasick exact rescue over the R05 entity registry closes Small's registered-entity gap completely: **Recall jumps `0.775 -> 0.919`** (beating raw Base's `0.831` by `+8.8` pts), **F1 jumps `0.629 -> 0.705`** (`+15.7` pts over raw Base), **Novel Recall stays `21/28 (75.0%)`**, and full Shortrun (`110` windows) completes in **`678.24 ms` (`6.17 ms/win` at `B=16`)** — **84.0×** faster than Base CPU and **6.94×** faster than baseline Base CUDA.
   - **Arm E (`Small + Pharos-Guided Selective Routing`):** Screening windows deterministically and routing only windows with `>= min_novel_to_route` unanchored capitalized candidates to neural Small yields a clean Pareto frontier:
     - **`min_novel=1`:** Skips `6/36` probe passages (`16.7%`) and `6/110` Shortrun windows (`5.5%`) with **zero Recall loss (`0.919`) and zero Novel-Entity Recall loss (`21/28 = 75.0%`)**, while **improving Precision (`0.572 -> 0.618`) and F1 (`0.705 -> 0.739`)** by eliminating spurious neural false positives on known passages (`727.08 ms` on Shortrun at `B=8`).
     - **`min_novel=2` / `min_novel=3`:** Cuts neural invocations by **41.7% / 72.2%** on the probe (`21/36`, `10/36`) and **15.5% / 30.9%** on Shortrun (`93/110`, `76/110`; **`590.91 ms`**, `5.37 ms/win`), lifting overall F1 to `0.796` / `0.841` — at the explicit, measured cost of Novel-Entity Recall dropping to **`18/28 (64.3%)`** and **`12/28 (42.9%)`**.

---

## 2. Source Custody & Model Footprints

| Asset | Path / ID | Size | SHA-256 |
|---|---|---:|---|
| Shortrun corpus | `C:\code land\clean-rust\docs\shortrun.md` | `159,398 B` | `46e0435a6946baa60b00ba15ea30d222e78c04078cab02095477695bdb3fa7e3` |
| Small weights | `D:\phoenix-models\gliner2.5-small-v1-source\model.safetensors` | `295,567,700 B` (`281.88 MiB`) | `4ee982787ace270d4bf15dbcb28ced38e0aa201372347114ceedd6336055de2b` |
| Small config | `D:\phoenix-models\gliner2.5-small-v1-source\config.json` | `4,225 B` | `1b4e63ac964dc4204165bd1420735cd4c2e4bce97394d0b69fa3f7ea192a8e97` |
| Small tokenizer | `D:\phoenix-models\gliner2.5-small-v1-source\tokenizer.json` | `8,653,759 B` | `cbc8ae6037812709c9c26f2a160f8dc48b0440bcb79c8141804259ae2d6adac3` (**byte-identical to Base**) |
| Base weights | `D:\phoenix-models\gliner2.5-base-v1-source\model.safetensors` | `774,366,564 B` (`738.49 MiB`) | — |
| R05 entity registry | `C:\phoenix-data\phoenix-shortrun-component-probe-20261205\run-004\entity-registry-v1.json` | `86` entities (`144` exact surfaces) | — |

### Measured Disk Bundles & Live RTX 3080 VRAM (`nvidia-smi`)

| Configuration | Encoder | 7 Fused Heads | Total Disk Bundle | Disk vs Base FP32 | Peak GPU VRAM Delta (`B=8`) | VRAM vs Base FP32 |
|---|---:|---:|---:|---:|---:|---:|
| **Base FP32 (`fast`)** | `735.96 MB` | `47.16 MB` | `755.06 MiB` | baseline | `+3,102 MiB` | baseline |
| **Base Hybrid FP16 (`fast`)** | `369.68 MB` | `47.16 MB` | `405.75 MiB` | **-46.3%** | `+2,016 MiB` | **-35.0%** |
| **Small FP32 (`fast`)** | `283.50 MB` | `36.79 MB` | `313.67 MiB` | **-58.5%** | `+1,830 MiB` | **-41.0%** |
| **Small Hybrid FP16 (`fast`)** | **`143.02 MB`** | `36.79 MB` | **`179.70 MiB`** | **-76.2%** | **`+1,296 MiB`** | **-58.2%** |
| **Small Hybrid FP16 (`B=16`)** | `143.02 MB` | `36.79 MB` | `179.70 MiB` | **-76.2%** | `+2,082 MiB` | -32.9% |

---

## 3. Full Shortrun Benchmark Matrix (`110` Chapter-Bounded `384/64` Windows)

All warm GPU runs executed with `--warmup 1 --runs 3` (medians reported; separate profiling runs excluded from timings).

| Arm / Config | Model | Device / Precision | Batch | IoBind | Load (ms) | Median (ms) | ms/win | Speedup vs A1 CPU | Speedup vs A2 CUDA | Mentions | Neural Wins | Parity / Notes |
|---|---|---|---:|---|---:|---:|---:|---:|---:|---:|---:|---|
| **A1** (Baseline) | Base | CPU FP32 (8t) | 1 | no | 16,709.7 | **56,979.38** | 517.99 | 1.0× | 0.08× | 2,438 | 110/110 | Reference (`959b7190...`) |
| **A2** (Baseline) | Base | CUDA FP32 (TF32 on) | 1 | no | 46,503.6 | **4,704.18** | 42.77 | 12.1× | 1.00× | 2,442 | 110/110 | Jaccard `0.99836` vs A1 (Forge F01 TF32 drift) |
| **B1** (`iob`) | Base | CUDA FP32 (`tf32=off`) | 1 | yes | 4,062.4 | 3,491.03 | 31.74 | 16.3× | 1.35× | 2,440 | 110/110 | `2438/2438` A1 exact (`max_delta=3e-6`) + 2 extra `Ryan` |
| **B1** (`no-iob`) | Base | CUDA FP32 (`tf32=off`) | 1 | no | 3,651.4 | 3,314.43 | 30.13 | 17.2× | 1.42× | 2,440 | 110/110 | Identical BLAKE3 `db364053...`; `B=1` copy < bind overhead |
| **B2** (`b4`) | Base | CUDA FP32 (`tf32=off`) | 4 | yes | 3,278.0 | 1,781.06 | 16.19 | 32.0× | 2.64× | 2,440 | 110/110 | **Zero batch drift** (`db364053...`, `max_delta=5e-6`) |
| **B2** (`b8`) | Base | CUDA FP32 (`tf32=off`) | 8 | yes | 3,279.0 | **1,686.43** | 15.33 | **33.8×** | **2.79×** | 2,440 | 110/110 | **Zero batch drift** (`db364053...`, `max_delta=3e-6`) |
| **B4** (`tf32`) | Base | CUDA FP32 (`tf32=on`) | 8 | yes | 3,373.9 | 1,428.68 | 12.99 | 39.9× | 3.29× | 2,438 | 110/110 | Jaccard `0.99836` vs A1 (`max_delta=0.0040`) |
| **B5** (`b1`) | Base | CUDA Hybrid FP16+FP32 | 1 | yes | 2,786.5 | 4,227.72 | 38.43 | 13.5× | 1.11× | 2,440 | 110/110 | FP16 Cast overhead > GEMM gain at `B=1` |
| **B5** (`b4`) | Base | CUDA Hybrid FP16+FP32 | 4 | yes | 3,092.3 | 1,334.89 | 12.14 | 42.7× | 3.52× | 2,440 | 110/110 | Jaccard `0.99509` vs A1 |
| **B5** (`b8`, iob) | Base | CUDA Hybrid FP16+FP32 | 8 | yes | 2,848.8 | **1,124.98** | **10.23** | **50.6×** | **4.18×** | 2,444 | 110/110 | Jaccard `0.99510` vs A1; **`-77.4 ms` vs `no-iob`** |
| **B5** (`b8`, no-iob) | Base | CUDA Hybrid FP16+FP32 | 8 | no | 3,064.7 | 1,202.41 | 10.93 | 47.4× | 3.91× | 2,444 | 110/110 | Proves real GPU `IoBinding` gain at `B=8` (`11 MB` tensor) |
| **B5** (`b16`) | Base | CUDA Hybrid FP16+FP32 | 16 | yes | 2,868.4 | **1,099.82** | **10.00** | **51.8×** | **4.28×** | 2,445 | 110/110 | Best Base throughput |
| **C0** (Small CPU) | Small | CPU FP32 (8t) | 1 | no | 2,751.7 | **23,757.18** | 215.97 | **2.40×** | — | 1,572 | 110/110 | Small CPU reference (`6f068da4...`) |
| **C1** (Small `b1`) | Small | CUDA FP32 (`tf32=off`) | 1 | yes | 3,206.7 | 3,825.27 | 34.78 | 14.9× | 1.23× | 1,560 | 110/110 | Launch-bound at `B=1`; Jaccard `0.99110` vs C0 |
| **C2** (Small `b8`) | Small | CUDA FP32 (`tf32=off`) | 8 | yes | 3,398.2 | **996.64** | 9.06 | **57.2×** | **4.72×** | 1,560 | 110/110 | **Zero batch drift vs C1** (`041c31fc...`) |
| **C3** (Small TF32) | Small | CUDA FP32 (`tf32=on`) | 8 | yes | 3,358.3 | 864.53 | 7.86 | 65.9× | 5.44× | 1,560 | 110/110 | Jaccard `0.98983` vs C0 |
| **C4** (`b1`) | Small | CUDA Hybrid FP16+FP32 | 1 | yes | 2,734.0 | 4,722.71 | 42.93 | 12.1× | 1.00× | 1,560 | 110/110 | Launch + Cast bound at `B=1` |
| **C4** (`b8`, iob) | Small | CUDA Hybrid FP16+FP32 | 8 | yes | 2,977.5 | **821.84** | 7.47 | **69.3×** | **5.72×** | 1,559 | 110/110 | (`709.97 ms` in VRAM run; `778.60 ms` `no-iob`) |
| **C4** (`b16`, iob) | Small | CUDA Hybrid FP16+FP32 | 16 | yes | 3,032.4 | **725.86** | **6.60** | **78.5×** | **6.48×** | 1,556 | 110/110 | (`634.46 ms` in VRAM run) — **1.52× faster than Opt Base** |
| **D** (`b8` Rescue) | Small | CUDA Hybrid FP16 + Aho | 8 | yes | 2,971.8 | **754.41** | 6.86 | **75.5×** | **6.24×** | 1,913 | 110/110 | `+354` rescued mentions over C4; `+0 ms` rescue overhead |
| **D** (`b16` Rescue) | Small | CUDA Hybrid FP16 + Aho | 16 | yes | 3,036.8 | **678.24** | **6.17** | **84.0×** | **6.94×** | 1,911 | 110/110 | Fastest full-coverage configuration |
| **E** (`n=1` Route) | Small | CUDA Hybrid FP16 + Route | 8 | yes | 3,071.2 | **727.08** | 6.61 | **78.4×** | **6.47×** | 1,880 | 104/110 | `5.5%` windows skipped; Jaccard `0.9776` vs Arm D |
| **E** (`n=2` Route) | Small | CUDA Hybrid FP16 + Route | 8 | yes | 2,544.2 | **697.15** | 6.34 | **81.7×** | **6.75×** | 1,834 | 93/110 | `15.5%` windows skipped; Jaccard `0.9445` vs Arm D |
| **E** (`n=3` Route) | Small | CUDA Hybrid FP16 + Route | 8 | yes | 2,525.0 | **590.91** | **5.37** | **96.4×** | **7.96×** | 1,749 | 76/110 | `30.9%` windows skipped; Jaccard `0.8799` vs Arm D |

*(Orthogonal control: applying Rescue and Selective Routing `n=3` to Optimized Base Hybrid FP16 `B=8` gave `1,235.28 ms` / `2,739` mentions and `854.57 ms` / `2,319` mentions at `76/110` neural windows.)*

---

## 4. Exploratory 36-Passage Gold Probe (`probe/gold.json`, 160 Gold Entities)

> **Honest Epistemic Label:** `probe/gold.json` is a single-annotator exploratory benchmark (`132` registered entities from the R05 Shortrun registry + `28` novel entities absent from the registry). These metrics are **exploratory evidence**, not human-adjudicated ground truth.

| Arm | Neural Passages | Elapsed (ms) | ms/pass | Precision | Recall | F1 | Type Acc | Registered Recall (`132`) | Novel Recall (`28`) | Char P / R |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| `Base_FP32_Strict` | 36/36 | 318.75 | 8.85 | 0.409 | 0.831 | 0.548 | **0.895** | 0.848 (112/132) | **0.750 (21/28)** | 0.844 / 0.968 |
| `Base_Hybrid_FP16` | 36/36 | 690.14* | 19.17* | 0.409 | 0.831 | 0.548 | **0.895** | 0.848 (112/132) | **0.750 (21/28)** | 0.836 / 0.968 |
| `Base_Hybrid_Rescue` | 36/36 | 300.50 | 8.35 | 0.440 | **0.944** | 0.600 | 0.834 | **0.985 (130/132)** | **0.750 (21/28)** | 0.841 / 1.000 |
| `Small_FP32_Strict` | 36/36 | 244.35 | 6.79 | 0.530 | 0.775 | 0.629 | 0.879 | 0.780 (103/132) | **0.750 (21/28)** | 0.954 / 0.874 |
| `Small_Hybrid_FP16` | 36/36 | 245.26 | 6.81 | 0.530 | 0.775 | 0.629 | 0.879 | 0.780 (103/132) | **0.750 (21/28)** | 0.954 / 0.874 |
| **`Small_Rescue_ArmD`** | 36/36 | 271.98 | 7.56 | 0.572 | **0.919** | **0.705** | 0.830 | **0.955 (126/132)** | **0.750 (21/28)** | **0.958 / 0.968** |
| **`Small_Select_n1_ArmE`** | **30/36** | 244.25 | 6.78 | **0.618** | **0.919** | **0.739** | 0.837 | **0.955 (126/132)** | **0.750 (21/28)** | **0.958 / 0.968** |
| `Small_Select_n2_ArmE` | 21/36 | 170.05 | 4.72 | 0.713 | 0.900 | 0.796 | 0.840 | 0.955 (126/132) | 0.643 (18/28) | 0.968 / 0.958 |
| `Small_Select_n3_ArmE` | 10/36 | **86.84** | **2.41** | **0.825** | 0.856 | **0.841** | 0.839 | 0.947 (125/132) | 0.429 (12/28) | 0.989 / 0.958 |

*\*`Base_Hybrid_FP16` had a one-off cold GPU clock ramp on its 1-passage warmup; `Base_Hybrid_Rescue` ran the exact same model in `300.50 ms` (`8.35 ms/passage`).*

### Why Small + Deterministic Surroundings Works So Well

- Standalone Small is **much more conservative than Base** (`325` vs `434` predictions on the probe; `1,560` vs `2,438` on Shortrun). It avoids generic-noun noise (`highway`, `front door`, `briefcase`, `tank truck`) — cutting character FPs from `17` to `4` (`0.954` precision) — while matching Base's exact `21/28` novel-entity discovery (`Plymouth Fury` was actually caught by Small and missed by Base!).
- Where standalone Small loses recall (`0.775` vs `0.831`) is almost exclusively on **already-registered story entities** (`Ryan`, `Wrangler`, `Wyvern`, `New Rome`, `Bliss`).
- In Memory Ascent, **Pharos + Chrysalis already own exact, structural, and alias acquisition for registered entities**. Wrapping Small in deterministic rescue (Arm D) recovers `+23` registered TPs (`103 -> 126/132`), raising Character Recall to `0.968` (tying Base) at `0.958` precision (+11.4 pts over Base), and adding conservative Pharos-guided routing (`min_novel=1`, Arm E) avoids `16.7%` of neural calls with zero recall or novel-entity loss!
- Note on `Type Acc` (`0.895 -> 0.830` under rescue): the deterministic registry matcher tags rescued surfaces using the R05 registry's coarse `kind` (`person -> character`, `concept`, etc.), which occasionally disagrees with single-annotator gold labels on multi-faceted story nouns (`Bliss` / `Dynamo` / `Il Migliore`), whereas pure neural span-type prediction matches the annotator slightly more often on already-extracted spans.

---

## 5. Provider Placement, Negative Findings & Rejected Attempts (Preserved)

Every failure and negative finding was root-caused and preserved in `receipts/`:

1. **Rejected — Full FP16-IO Boundary Head (`B3a/B3b/B3c`, `receipts/armB3*`):**
   - Converting `gather_boundary_L{bucket}` to FP16 dropped mentions from `2,438` to `1,148` (Jaccard `0.465`, `1,300` lost mentions).
   - Isolated component testing proved `encoder_fp16` was clean (`max_abs = 0.0122`), while `Head16(Enc16)` vs `Head32(Enc32)` suffered **`logit_max_diff = 205.26`** from FP16 overflow on `-1e9` masking/scatter logits inside the boundary head.
   - **Resolution:** Hybrid `Fp16EncFp32Head` (`encoder_fp16.onnx` with `keep_io_types=True` outputting FP32 `last_hidden_state` on GPU into FP32 `gather_boundary`), preserving 50% weight/VRAM savings on the 99%-dominant encoder with `0.9951` Shortrun Jaccard and `0.000` gold-probe F1 delta.

2. **Rejected — ORT CUDA Graph Capture (`B6_cudagraph_probe`):**
   - ORT `1.30` rejected `cuda_graph=true` at session initialization: *"This session cannot use the graph capture feature as requested by the user as the model has control flow nodes which can't be supported by CUDAExecutionProvider"* (DeBERTa-v3 ONNX exports contain `If` control-flow nodes).

3. **Fixed Defect — Synthetic Trailing Period Mismatch (Initial `B1`/`B2`):**
   - Initial `fast_engine.rs` appended `.` when a window lacked terminal punctuation, creating `21` boundary diffs vs unmodified `gliner25-rs::BoundaryEngine`. Removing it restored **`2,438/2,438` matched A1 mentions with `max_delta = 2.98e-6`** (plus `2` extra `0.999`-confidence `Ryan` mentions in chunks 6 and 40).

4. **Observed Residual — Small CPU (`C0`) vs Small CUDA Strict FP32 (`C1/C2`) on `shortrun.md`:**
   - While Small CPU and CUDA matched **`325/325` identically on all 36 probe passages** and `C1 (B=1) == C2 (B=8)` bit-for-bit (`041c31fc...`), on full 384-word `shortrun.md` windows `C0 (CPU)` emitted `1,572` mentions vs `1,560` on `C1/C2 (CUDA)` (`1,559` exact, `13` CPU-only, `1` CUDA-only, Jaccard `0.9911`, median matched score delta `< 3e-6`, with 1 overlapping-chunk tie on `Bloodstream` chunk 78/79 producing a `0.2586` dedup-winner delta). Documented honestly as an open ORT CPU-vs-CUDA `TopK`/unstable-sort residual at `L=384`.

5. **Verified Operator Placement (Separate Non-Timed Diagnostic Runs):**
   - **Base FP32 (`B1`):** `100%` of heavy compute ops (`MatMul`, `FusedMatMul`, `Add`, `Transpose`, `Div`, `Tile`) ran on `CUDAExecutionProvider` (`377,520` encoder ops / `18.96 s` profiled; `14,528` head ops / `769.7 ms` profiled, `93.0%` of head time). Only DeBERTa scalar shape ops (`Slice`, `Unsqueeze`, `Squeeze`, `Concat`, `Gather`) ran on CPU.
   - **Small Hybrid FP16 (`C4_profile_diag`, `B=8`):** `CUDAExecutionProvider` executed `26,032` ops (`1,949.7 ms`, **83.1%** of op time) vs `14,352` CPU shape ops (`397.5 ms`, **16.9%**).

---

## 6. Recommendation for Memory Ascent / Reality V

**Adopt GLiNER 2.5 Small (`fastino/gliner2.5-small-v1`) in the custom Rust `FastBoundaryEngine` using Hybrid `Fp16EncFp32Head` + length-sorted dynamic batching (`B=8` default, `B=16` bulk) + Arm D/E Pharos-guided deterministic rescue & conservative selective routing (`min_novel=1`) as the experimental NER appendage for Reality V.**

- **Drop-in verdict:** **YES — conditional on batched execution (`B >= 4`) and deterministic Pharos/Chrysalis rescue.**
- Do **not** deploy Small at `B=1` on GPU expecting speedup (it loses to Base due to 12-layer launch latency), and do **not** run full-FP16 boundary heads (use Hybrid `encoder_fp16` + `gather_boundary_fp32`).
- Keep Optimized Base Hybrid FP16 (`405.75 MiB`, `1,125 ms` at `B=8`) as the matched high-capacity fallback whenever cold-start zero-registry recall is prioritized over footprint/speed.

---

## 7. Primary Artifacts

- Summary receipt (all runs, parity checks, VRAM, disk footprints, rejected attempts): [`RECEIPT-SUMMARY.json`](RECEIPT-SUMMARY.json)
- Gold-probe full scoring & per-class breakdown: [`receipts/gold_probe_scores.json`](receipts/gold_probe_scores.json)
- Live VRAM & disk measurements: [`receipts/vram_measurements.json`](receipts/vram_measurements.json)
- Custom Rust runner source: [`src/fast_engine.rs`](src/fast_engine.rs), [`src/rescue.rs`](src/rescue.rs), [`src/main.rs`](src/main.rs)
- Fused ONNX exporter & hybrid converter: [`python/export_fast_boundary.py`](python/export_fast_boundary.py), [`python/convert_hybrid_fp16_encoder.py`](python/convert_hybrid_fp16_encoder.py)
