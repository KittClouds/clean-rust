# CRYSTALLIS C00 · Matched Performance, Coexistence & Pareto Atlas

**Matched Evaluation Inputs:** `phoenix-jina-bench` benchmark corpora (`1` Single Query = `14` tokens, `QUERY_32` = `32` queries / `496` tokens, `DOCS_24` = `24` documents / `2,574` tokens), `507`-span `authorized_corpus.json` (`20` queries), and `5,040`-span `h0_scale_corpus.json` (`30` queries). End-to-end timings exclude model initialization (`LOAD_MS` reported separately).

## 1. Matched System Comparison Matrix (`P0..P4`)

Sources: [PARETO-ATLAS.json](file:///C:/code%20land/clean-rust/experiments/crystallis-c00/deliverables/PARETO-ATLAS.json), [MACHINE-ATLAS.json](file:///C:/code%20land/clean-rust/experiments/crystallis-c00/deliverables/MACHINE-ATLAS.json), [CACHE-SURVIVAL-ATLAS.json](file:///C:/code%20land/clean-rust/experiments/crystallis-c00/deliverables/CACHE-SURVIVAL-ATLAS.json).

| Mode | Configuration | Active Trunk | Embed Location | VRAM Used (`free Δ`) | Load Latency | SQ (14t) | Q32 (496t) | D24 (2,574t) | Min Cos vs FP16 |
|---|---|---:|---|---:|---:|---:|---:|---:|---:|
| `P0` | ORT CPU FP16 (`model_fp16.onnx`) | `216.04 MiB` | Host (`fp16`) | `0 MiB` | `1,395.5 ms` | `27.60 ms` | `342.09 ms` | `2,034.28 ms` (`1,265 tok/s`) | `1.00000` |
| `P0b` | ORT CPU Q4F16 (`model_q4f16.onnx`, `g=32`) | `62.44 MiB` | Host (`4-bit`) | `0 MiB` | `1,036.9 ms` | **`23.24 ms`** | **`438.13 ms`** | `3,621.80 ms` (`710.7 tok/s`) | `0.97284` |
| `P1` | Sovereign CUDA FP16 + Graphs | `216.04 MiB` | Device VRAM | `~420+ MiB` | `1,157.0 ms` | **`0.960 ms`** | **`4.038 ms`** (`122,833 tok/s`) | **`26.881 ms`** (`95,757 tok/s`) | `0.999998` |
| `P2a` | CRYSTALLIS CPU `Q4_F32RegLut` (`8w`) | `55.76 MiB` | Host FP16 | `0 MiB` | — | `48.11 ms` | `1,070.85 ms` (`463 tok/s`) | `5,889.45 ms` (`437 tok/s`) | `0.97239` |
| `P2b` | CRYSTALLIS CPU `Q4_Avx2Int8Shuffle` (`8w`) | `55.76 MiB` | Host FP16 | `0 MiB` | — | `26.14 ms` (`536 tok/s`) | `569.79 ms` (`870 tok/s`) | **`3,218.32 ms`** (`799.8 tok/s`) | `0.97221` |
| `P2c` | CRYSTALLIS CPU `Q3_PackedLut` (`8w`) | `42.26 MiB` | Host FP16 | `0 MiB` | — | `204.29 ms` | `6,984.54 ms` | `39,362.44 ms` | `0.89427` |
| `P2d` | CRYSTALLIS CPU `Q2_SignMagBitPlane` (`8w`) | `55.76 MiB` | Host FP16 | `0 MiB` | — | `84.77 ms` | `2,551.26 ms` | `13,289.20 ms` | `0.39405` |
| `P3a` | CRYSTALLIS GPU `CRY_GPU_DEV_Q4` (Graph) | `54.88 MiB` | Device FP16 | `374.0 MiB` | `1,182.9 ms` | **`1.857 ms`** | `42.468 ms` (`11,679 tok/s`) | `251.532 ms` (`10,233 tok/s`) | **`0.97236`** |
| `P3b` | CRYSTALLIS GPU `CRY_GPU_HOST_Q4` (Graph) | `54.88 MiB` | **Host Pinned** | **`186.0 MiB`** | **`169.7 ms`** | `1.906 ms` | `43.377 ms` (`11,435 tok/s`) | `231.799 ms` (`11,104 tok/s`) | **`0.97236`** |

## 2. Token × Worker Sweep & V-Cache Survival (`Exp D`)

From [CACHE-SURVIVAL-ATLAS.json](file:///C:/code%20land/clean-rust/experiments/crystallis-c00/deliverables/CACHE-SURVIVAL-ATLAS.json):
- `Q4_Avx2Int8Shuffle` worker scaling (`t = 8` to `512` tokens):
  - `t = 8`: `31.70 ms (1w)` -> `18.21 ms (4w)` -> `14.56 ms (8w)` -> `12.73 ms (16w)`
  - `t = 32`: `123.72 ms (1w)` -> `59.25 ms (4w)` -> `41.97 ms (8w)` -> `40.03 ms (16w)`
  - `t = 128`: `535.93 ms (1w)` -> `253.47 ms (4w)` -> `180.95 ms (8w)` -> `165.42 ms (16w)`
  - `t = 512`: `2,680.58 ms (1w)` -> `1,448.36 ms (4w)` -> `1,144.81 ms (8w)` -> `1,065.24 ms (16w)`
- **V-Cache Survival (`14` tokens, `8w`):** `warm = 22.65 ms` vs `128 MiB` explicit streaming eviction before each forward = `23.51 ms` (`+0.86 ms`, `1.038×`). Execution is ALU/unpacking compute-bound on Zen 3 rather than L3-DDR bandwidth-bound.

## 3. Coexistence & GPU Econometrics (`Exp E` / `P4`)

- **P4 Simultaneous Execution (`MACHINE-ATLAS.json`):** Running `CRYSTALLIS CPU Q4_Avx2Int8Shuffle` (`4`-doc document ingestion batches) concurrently with an unthrottled background `CRYSTALLIS GPU Q32` loop:
  - Isolated CPU 4-doc median: **`599.56 ms`**
  - CPU 4-doc median while GPU simultaneously executed **119 `Q32` batches**: **`599.07 ms`** (`0.999×`, zero interference).
- **GPU Host-Pinned Advantage:** Eliminating device `embed_tokens` (`CRY_GPU_HOST_Q4`) cuts load time **`7.0×`** (`1,182.9 -> 169.7 ms`), halves VRAM delta (`374.0 -> 186.0 MiB`), and preserves identical `0.97236` cosine and `1.906 ms` graph single-query latency.
- **5,040-Span End-to-End Throughput (`Exp F`):** Encoding `5,040` documents + `30` queries took `9,854.5 ms` via `Sovereign CUDA FP16` vs `88,336.5 ms` via `CRYSTALLIS GPU Q4` (`SIMT LUT` lacks Tensor Core MMA, making Sovereign CUDA FP16 the clear batch ingestion winner whenever VRAM allows `~420+ MiB`).

## 4. Expedition G Planner Held-Out Evaluation

From [PREDICTION-ATLAS.json](file:///C:/code%20land/clean-rust/experiments/crystallis-c00/deliverables/PREDICTION-ATLAS.json) (linear OLS roofline fit on `tokens in {8, 32, 128, 512}` at `w = 8` (`alpha = -43.91 ms`, `beta = 2.291 ms/tok`), tested on held-out `{16, 64, 256}`):
- `t = 64`: actual `113.92 ms` vs predicted `102.72 ms` (`9.84%` error)
- `t = 256`: actual `412.83 ms` vs predicted `542.61 ms` (`31.44%` error — nonlinear batching efficiency lowers per-token cost at `t = 256`)
- `t = 16`: actual `25.36 ms` vs predicted `-7.26 ms` (`128.6%` error — linear affine OLS fails near $t \to 0$ without fixed dispatch floor `>= 10 ms`!).
- **Recommended Interpretable Policy:** Route to Sovereign CUDA FP16 (`~420 MiB` free VRAM) for bulk throughput (`95k–123k tok/s`); route to `CRYSTALLIS GPU HOST Q4` (`~186 MiB` free VRAM, `170 ms` load, `1.91 ms` query) when VRAM is tight; route to `CRYSTALLIS CPU Q4_Avx2Int8Shuffle` (`0 MiB` VRAM, zero interference) during concurrent GPU LLM/generative load.
