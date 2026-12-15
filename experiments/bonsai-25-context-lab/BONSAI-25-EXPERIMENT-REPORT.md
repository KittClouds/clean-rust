# Bonsai 2.5 Uncensored Heretic — Asymmetric Context & Tiered Co-Execution Experiment Report

**Experiment Workspace:** `C:\code land\clean-rust\experiments\bonsai-25-context-lab`  
**Status:** Complete · Proposed experimental evidence (no production promotion)  
**Target Model:** `OS-Software/Ternary-Bonsai-2.5-27B-Uncensored-Heretic-GGUF` (`Ternary-Bonsai-2.5-27B-Uncensored-Heretic-PTQ1_0-mtp.gguf`, `6,232,818,944 B`, SHA-256 `9b27a5d65c38ab6e2d0f8a16e04468ac1713176ee779d270dff33e4282d8c97f`)  
**Runtime:** PrismML `llama.cpp` Windows CUDA build `prism-b12368-cefef7c` (`0.7.0-dev`, build `12368`, commit `cefef7c9d`)  
**Host Hardware:** NVIDIA GeForce RTX 3080 (`12,288 MiB` VRAM, PCIe Gen 4 ×16, driver `610.88`) + AMD Ryzen 7 5800X3D (`8C/16T`, AVX2/FMA/F16C, `96 MiB` 3D V-Cache, `32 GiB` DDR4)

---

## 1. Executive Summary & Core Architectural Discovery

Bonsai 2.5 (`Qwen3.8-27B` ternary `PTQ1_0` + Multi-Token Prediction drafting head) combines **48 Gated DeltaNet linear-attention layers** (fixed recurrent state) with only **16 full GQA attention layers** (`24 Q`, `4 KV`, `d = 256`, `6:1` GQA), keeping `Q4_0` KV growth down to **`18,432 B/tok`** (`18 KiB/tok`, vs. `65,536 B/tok` in `FP16`).

Empirical measurements across the RTX 3080, PCIe Gen 4 ×16 bus, and 5800X3D CPU memory hierarchy reveal a clear hardware crossover that differs materially from dual-socket AVX-512/AMX Xeon servers studied in `TileKV` (`arXiv:2612.12029v1`):

1. **Multi-Token Prediction (`draft-mtp`) works reliably across long contexts:** With `--spec-type draft-mtp --spec-draft-n-max 3`, draft acceptance stayed at **83.3%–100%** across tool calls, strict JSON, and 22K–97K needle retrieval, lifting GPU decode throughput up to **`98.6 tok/s`** (`22K FP16`) and **`88.0 tok/s`** (`42K Q4_0`) — **`1.28×–1.35×` faster** than autoregressive (`73.1–75.0 tok/s`).
2. **GPU-resident `Q4_0` fits up to `98K` tokens cleanly on RTX 3080 12 GB:** `llama-bench` verified `-ctk q4_0 -ctv q4_0` up to `98,304` context depth at **`34.91 tok/s` AR** (`42.87 tok/s` AR at `65,536`).
3. **Above the 5800X3D `96 MiB` 3D V-Cache ceiling, PCIe Gen 4 CUDA VMM (`--kv-vram-cells`) beats DDR4 CPU prefix attention:**
   - Measured 5800X3D raw read ceilings (`16T`): **`87.1 GB/s`** inside L3 (`64 MiB`), dropping to **`23.7 GB/s`** in dual-channel DDR4 (`288 MiB`).
   - Measured RTX 3080 pinned PCIe Gen 4 ×16 bandwidth: **`25.97 GB/s` H2D** and **`25.48 GB/s` D2H** (`11.63 ms` for `288 MiB`).
   - Inside L3 (`<= 88 MiB` / `<= ~4,900` `Q4_0` prefix tokens), the custom AVX2/F16C `TileKV-Zen3` micro-engine sweeps 16 layers in **`3.88–9.74 ms`** (`q=1`) or **`8.95–30.46 ms`** (`q=4`, `7.62 ms/tok` amortized) with zero PCIe KV traffic.
   - Once prefix KV spills to `23.7 GB/s` DDR4, AVX2 `TileKV-Zen3` at `16,384` tokens takes **`33.28 ms` (`q=1`)** / **`117.95 ms` (`q=4`)** (`~2.0 ms / 1K tok` `q=1`, `~7.2 ms / 1K tok` `q=4`). In contrast, PrismML's native `--kv-vram-cells 4096` + `Q4_0` streams prefix KV over PCIe Gen 4 ×16 into RTX 3080 Tensor/CUDA FlashAttention and achieves **`38.50 tok/s` (`25.97 ms/tok`) at `42,477` tokens** and sustains **`23.30 tok/s` (`42.92 ms/tok`, `3/3` exact retrieval) at `97,070` tokens** (`-c 131072`) while holding VRAM at **`10,392–10,528 MiB`**.
4. **Host slot parking (`--slot-save-path`) delivers `17×` faster session resumption:** Saving an active `42,523`-token session (`1,430,844,808 B`) took `23.95 s`, while restoring it took **`2.33 s`** (vs. `39.53 s` recomputing `42,477` prompt tokens).

---

## 2. Phase 0 — Hardware Observatory Measurements

Measured via `python/hw_observatory.py` (`torch 2.11.0+cu128`, `cudaMemGetInfo` free `11,671,699,456 B`) and `crates/bonsai-lab-harness` (`16T` raw read ceiling):

| Interconnect / Memory Tier | Payload | Measured Latency (`p50`) | Measured Throughput |
|---|---|---|---|
| PCIe Gen 4 ×16 H2D (pinned) | `24,672 B` (1L K=0 Q+LSE) | `33.4 us` | `0.74 GB/s` |
| PCIe Gen 4 ×16 D2H (pinned) | `24,672 B` (1L K=0 Q+LSE) | `30.9 us` | `0.80 GB/s` |
| PCIe Gen 4 ×16 H2D (pinned) | `98,688 B` (1L K=3 Q+LSE) | `37.6 us` | `2.62 GB/s` |
| PCIe Gen 4 ×16 H2D (pinned) | `393,216 B` (16L batched K=0) | `42.8 us` | `9.19 GB/s` |
| PCIe Gen 4 ×16 H2D / D2H | `16 MiB` | `694.8 / 691.3 us` | `24.15 / 24.27 GB/s` |
| PCIe Gen 4 ×16 H2D / D2H | `288 MiB` (16K Q4_0 KV) | `11.63 / 11.85 ms` | **`25.97 / 25.48 GB/s`** |
| 5800X3D L3 3D V-Cache (`16T`) | `64 MiB` sequential read | `0.77 ms` | **`87.1 GB/s`** |
| 5800X3D DDR4 (`16T`) | `288 MiB` sequential read | `12.74 ms` | **`23.7 GB/s`** |

---

## 3. Standalone `TileKV-Zen3` AVX2/FMA/F16C Benchmarks (`Phase 2` Micro-Engine)

After replacing per-layer `std::thread::scope` spawns with a persistent worker pool (`TileKvThreadPool`), vectorizing 6-row GQA read-sharing dot products, adding AVX2 degree-5 minimax `fast_exp8_sum_avx2`, and batching 4-token V accumulation (`fma_v4_256_avx2`), 16 distinct layer buffers measured (`tilekv_zen3_standalone_bench.json`, `16T` p50):

| Format | Prefix Tokens | All-16L Size | `96 MiB` L3 Fit | `q=1 (M=6)` 16L Latency | `q=4 (M=24)` 16L Latency (Amortized/tok) | Effective `q=1` BW |
|---|---:|---:|:---:|---:|---:|---:|
| `Fp16` | `1,024` | `64.0 MiB` | Yes | `4.02 ms` | `8.41 ms` (`2.10 ms`) | `16.7 GB/s` |
| `Fp16` | `4,096` | `256.0 MiB` | No (DDR4) | `12.86 ms` | `32.69 ms` (`8.17 ms`) | **`20.9 GB/s`** |
| `Q8_0` | `1,024` | `34.0 MiB` | Yes | `3.93 ms` (`8T: 3.88 ms`) | `8.59 ms` (`2.15 ms`) | `9.1 GB/s` |
| `Q8_0` | `4,096` | `136.0 MiB` | No (DDR4) | `9.21 ms` | `31.00 ms` (`7.75 ms`) | `15.5 GB/s` |
| `Q4_0` | `1,024` | `18.0 MiB` | Yes | `3.88 ms` | `8.95 ms` (`2.24 ms`) | `4.9 GB/s` |
| `Q4_0` | `4,096` | `72.0 MiB` | Yes | **`9.74 ms`** | `30.46 ms` (`7.62 ms`) | `7.8 GB/s` |
| `Q4_0` | `8,192` | `144.0 MiB` | No (DDR4) | `20.27 ms` | `55.22 ms` (`13.81 ms`) | `7.4 GB/s` |
| `Q4_0` | `16,384` | `288.0 MiB` | No (DDR4) | **`33.28 ms`** | **`117.95 ms`** (`29.49 ms`) | `9.1 GB/s` |

- **Mean-bias rescue under `+4.0` channel shift (`128` tokens):** Uncalibrated `Q4_0` yielded `mean_l2_error_vs_fp16 = 0.008847` (`max = 0.018058`). Subtracting `KeyMeanBias` reduced L2 error **5.59×** to `0.001582` (`max = 0.004697`). Uncalibrated `Q8_0` scored `0.000184`.

---

## 4. `llama-bench` & Live `llama-server` Matrix (`Phase 1` & Tiered PCIe)

### 4.1 `llama-bench` (`-ngl 99 -fa 1 -p 512 -n 64`, AR without MTP)

| Depth | `FP16` Prefill / Decode (`tok/s`) | `Q4_0` Prefill / Decode (`tok/s`) |
|---:|---:|---:|
| `0` | `1,256.6` / `77.75` | `1,375.3` / `75.20` |
| `4,096` | `639.2` / `49.07` | `1,237.2` / `72.00` |
| `16,384` | `1,101.7` / `73.92` | `1,098.5` / `64.78` |
| `32,768` | `940.7` / `66.58` | `1,041.9` / `56.69` |
| `65,536` | — | `814.6` / `42.87` |
| `98,304` | — | `665.5` / `34.91` |

### 4.2 Heretic `llama-kv-mean-center` Calibration & Perplexity

Important PrismML runtime finding: running `llama-kv-mean-center.exe` without `-ctk q4_0` records `(measured with K rotation inactive)` and causes `llama-server -fa on -ctk q4_0` to reject the bias file unless `-ctk q4_0 -ctv q4_0 -fa on` is passed at calibration time (`bonsai25_heretic_kv_bias_q4rot.gguf`, `66,400 B`).

On a held-out 4-chunk (`-c 512`) technical + Rust + SQL corpus (`ppl_eval_corpus.txt`):
- `f16` reference: `PPL = 4.6321 +/- 0.64979`
- `q4_0` (rotation on, uncalibrated): `PPL = 4.4717 +/- 0.61703`
- `q4_0` (rotation on, Heretic `--kv-mean-center`): `PPL = 4.6947 +/- 0.66179`
- `q4_0` (rotation disabled `LLAMA_ATTN_ROT_DISABLE=1`, uncalibrated / centered): `4.6740` / `4.8757`

All five short-chunk estimates fall within overlapping `+/- 0.65` standard error, confirming Hadamard K-rotation already controls short-context quantization spread without perceptible degradation on short text, while keeping `--kv-mean-center` validated on full 27K–97K needle runs.

### 4.3 Live `llama-server` End-to-End Parity & Tiered PCIe Comparison

All arms passed `tool_calling`, `strict_json_math`, and `3/3` multi-needle retrieval with zero malformed outputs (`thinking_off` profile: `temp=0.7, top_p=0.8, presence_penalty=1.5`):

| Arm | Context Config | VRAM Loaded (`MiB`) | Short Tool / JSON Decode (`tok/s`) | `~22K–27K` Needle Decode (`tok/s`) | `~42.5K` Needle Decode (`tok/s`) | `~97K` Needle Decode (`tok/s`) | MTP Accept |
|---|---|---:|---:|---:|---:|---:|---:|
| `B25-A0_fp16_ar` | `-c 24576` `f16` AR | `10,357` | `78.5 / 75.0` | `73.1` (`22.3K`) | — | — | N/A |
| `B25-A1_fp16_mtp` | `-c 24576` `f16` MTP | `10,959` | `87.0 / 95.9` | **`98.6`** (`22.3K`) | — | — | `83.3%–97.9%` |
| `B25-B0_q4_uncal_mtp` | `-c 65536` `q4_0` MTP | `11,246` | `81.8 / 86.0` | `73.5` (`27.2K`) | `67.2` (`914 pp/s`) | — | `83.3%–100%` |
| `B25-B1_q4_heretic_bias_mtp` | `-c 65536` `q4_0`+KMC+MTP | `10,983` | `81.7 / 84.7` | `85.4` (`27.2K`) | **`88.0`** (`1074 pp/s`) | — | `83.3%–97.9%` |
| `B25-TIERED_4k_fp16_pcie_mtp` | `-c 65536` `--kv-vram-cells 4096` `f16` | `10,105` | `80.2 / 90.9` | `33.3` (`27.2K`) | `23.0` (`738 pp/s`) | — | `83.3%–97.9%` |
| `B25-TIERED_4k_q4_pcie_128k` | `-c 131072` `--kv-vram-cells 4096` `q4_0`+KMC | `10,392` | — | — | `38.5` (`739 pp/s`) | **`23.3`** (`597 pp/s`) | **`94.4%`** |

Note on `B25-C0` slot host parking (`B25-B1`, `42,523` active tokens):
- `POST /slots/0?action=save`: `23.95 s`, `1,430,844,808 B` (`1.33 GiB` covering `Q4_0` KV + 48 recurrent DeltaNet states).
- `POST /slots/0?action=restore`: **`2.33 s`** (`613 MB/s`, **`17.0×` faster** than re-prefilling `42,477` tokens).

---

## 5. Recommended Operating Profiles & Disposition

1. **Interactive Workstation Default (`<= 24K` context):** `B25-A1` (`PTQ1_0-mtp`, `f16` KV, `-fa on`, `--spec-type draft-mtp --spec-draft-n-max 3`, `--chat-template-kwargs '{"enable_thinking": false}'` for structured/tool coding). Delivers **`87–98.6 tok/s`**.
2. **Extended GPU-Resident Context (`24K–96K` context):** `B25-B1` / `B25-B0` (`-ctk q4_0 -ctv q4_0`, optional `--kv-mean-center` calibrated with `-fa on -ctk q4_0 -ctv q4_0`). Delivers **`84–88 tok/s`** at `42K` and fits **`98K`** AR cleanly in 12 GB VRAM.
3. **Deep Context Beyond VRAM (`64K–131K+` or constrained desktop VRAM):** PrismML **`--kv-vram-cells 4096 -ctk q4_0 -ctv q4_0`** sustains **`38.5 tok/s`** at `42K` and **`23.3 tok/s` at `97K`** under `10.5 GiB` total VRAM, outperforming dual-channel DDR4 CPU attention on 5800X3D.
4. **Role of `TileKV-Zen3` CPU Offload (`B25-D1` Adaptive Residency Controller):** Calibrated in `tilekv-zen3` (`read_time_predictor.rs`) to recruit CPU AVX2 prefix splitting strictly within the **`<= 88 MiB` (`96 MiB` L3 3D V-Cache) window** (`<= ~4,900` overflow `Q4_0` prefix tokens, `4–10 ms`), routing larger DDR4 overflows to `PcieCudaVmmTiered` on dual-channel PCIe Gen 4 workstations.
5. **Predecessor Custody:** Bonsai 2 check did not locate a local `.gguf` on scanned workstation roots; `Ternary-Bonsai-2.5-27B-Uncensored-Heretic-PTQ1_0-mtp.gguf` is verified and pinned at `D:\models\bonsai-2.5-heretic\`.

---

## 6. Verification & Artifacts

- `cargo clippy --all-targets -- -D warnings`: clean exit `0`
- `cargo test --release`: `2/2` integration parity tests passed (`lse_split_merge_and_avx2_parity`, `q4_mean_bias_reduces_quantization_error_and_parking_sizes_exact`)
- Deliverable files in `C:\code land\clean-rust\experiments\bonsai-25-context-lab`:
  - `BONSAI-25-EXPERIMENT-REPORT.md`
  - `artifacts/hw_observatory.json`
  - `artifacts/tilekv_zen3_standalone_bench.json`
  - `artifacts/bonsai25_gpu_eval.json`
  - `artifacts/bonsai25_q4_and_tiered_eval.json`
  - `artifacts/bonsai25_kmc_and_128k_eval.json`
  - `artifacts/bonsai25_heretic_kv_bias_q4rot.gguf`
