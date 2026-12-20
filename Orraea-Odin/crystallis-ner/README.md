# Crystallis-NER (`Orraea-Odin/crystallis-ner`)

Zero-ORT, pure Odin + raw CUDA PTX (`nvcuda.dll` via shared `Orraea-Odin/kitsune-cuda`) and AVX2 CPU fallback replacement for `FREEZE-01-SMALL-HYBRID-ARMD` (`GLiNER 2.5 Small`), with `B=8` microbatching, Tensor Core DeBERTa attention, streamed read-only crystal loading, and a direct `pharos-ingest` `.External_NER` Quarantine Wall seam.

## What Changed vs Legacy `FREEZE-01-SMALL-HYBRID-ARMD`

| Metric | Legacy `FREEZE-01-SMALL-HYBRID-ARMD` | Crystallis-NER (`FP16`, `B=8`) | Crystallis-NER (`Q8-Q8V`, `B=8`) | Diagnostic Q4 (`diagnostic/`) |
| --- | --- | --- | --- | --- |
| Asset count & disk footprint | 35 assets · 2.0 GB | 1 crystal (143.27 MiB) + EXE | **1 crystal (77.26 MiB) + EXE** | 67.14 MiB (`gliner25-small-q4-q8v.grbin01`, non-production) |
| ONNX Runtime / `cublasLt64_13.dll` | Required (476 MB `cublasLt64_13.dll` + ORT + cuDNN) | **Deleted (0 DLLs)** | **Deleted (0 DLLs)** | **Deleted (0 DLLs)** |
| Cold load time (Gold Probe / Census `B=8`) | 2,052 ms / 13,920.06 ms | 781.48 ms / 720.85 ms | **458.52 ms / 465.65 ms** | — |
| Resident VRAM (weights / scratch / delta) | ORT CUDA arena | 44.10 / 97.84 / **158.00 MiB** (`B=8`) | **24.49 / 96.36 / 128.00 MiB (`B=8`)** | — |
| Off-VRAM Host Vocab (`HostPinnedAsync`) | Full ORT model copy | 93.76 MiB (`FP16`) | **47.37 MiB (`Q8_0`)** | 47.37 MiB (`Q8_0`) |
| Gold Probe (`36` passages, `B=1`) F1 & speed | F1 = 1.000 (Oracle), 10.48 ms/p | **F1 = 1.000000 (325/325)**, **4.94 ms/p** | **F1 = 0.986047 (318/325)**, **3.99 ms/p** | F1 = 0.867742 (269/325) |
| `fast-census` (`shortrun.md`, 110 windows, 5 reps) | `1,559` mentions, `760.80 ms` (`B=8`), `1,166.36 MiB` PeakWS | **502.21 ms** median / `508.84 ms` p95 (`4.57 ms/win`, **F1 = 0.993293**), **`256.66 MiB` PeakWS** | **526.86 ms** median / `544.09 ms` p95 (`4.79 ms/win`, **F1 = 0.983596**), **`190.59 MiB` PeakWS** | — |
| `fast-census` (`B=1` baseline, 5 reps) | — | `805.08 ms` (`7.32 ms/win`, F1 = 0.993293, `66.00 MiB` VRAM delta) | `748.13 ms` (`6.80 ms/win`, F1 = 0.983596, `42.00 MiB` VRAM delta) | — |
| CPU AVX2 Fallback RAM & F1 | N/A | — | **40.68 MiB RAM, F1 = 0.986047**, 1,365.84 ms/p | 51.44 MiB RAM, F1 = 0.871126 (`vpshufb+u16`), 1,023.02 ms/p |

## Architecture Highlights

- **`GRBIN01` Single-File BLAKE3 Crystal & Streamed Load (`src/crystal.odin`)**: `TOKBIN01` double-array Unigram trie, `VOCAB` (`FP16` or per-row `Q8_0`), FP32 LayerNorms & DeBERTa relative-position embeddings, 12-layer encoder weights (`FP16`, `Q8_G128`, or Hadamard-rotated `H*D` + 4-bit Lloyd-Max codebook `Q4_Had128`), and 1 shared FP32 boundary head collapsing all 7 duplicate `L64..L512` head ONNX graphs into one parameterized kernel pipeline. GPU callers (`keep_device_sections = false`) verify BLAKE3 over read-only file mappings (`MapViewOfFile`), retain only host-resident `TOKBIN01 + VOCAB` bytes, and stream device sections directly into VRAM before unmapping (`Q8-Q8V B=8` PeakWS = `190.59 MiB`).
- **Shared CUDA Driver Package (`Orraea-Odin/kitsune-cuda`)**: Generic `nvcuda.dll` bindings, device/pinned allocation helpers, PTX loading, and CUDA Graph / stream primitives live in `Orraea-Odin/kitsune-cuda/src`, while GLiNER-specific `NER_PTX_BYTES` and `Ner_Kernels` live in `src/engine_gpu.odin`.
- **Zero-ORT GPU Execution + Tensor Core Attention + `B=8` Microbatching (`src/engine_gpu.odin`, `src/microbatch.odin`, `src/kernels.cu`)**: Precompiled CUDA PTX (`src/crystallis_ner.ptx`, NVRTC `compute_86`). Length-sorted `B=8` microbatching (`gpu_extract_windows_batched`) packs active rows into pooled `d_shared_arena` VRAM (`< 160 MiB` total delta at `B=8`), runs Tensor Core `m16n8k16` DeBERTa attention (`k_deberta_rel_proj_mma`, `k_deberta_qk_scores_mma`, `k_deberta_softmax_inplace`, `k_deberta_pv_mma`) with FP32 attention logits and parallel bitonic top-`POOL_SIZE` pooling, and captures `B=8` CUDA Graphs (`3` graphs across `shortrun.md`) with `0` steady-state host allocations.
- **CPU AVX2 Fallback (`src/engine_cpu.odin`)**: Pre-allocated workspace (~40.68 MiB `Q8_G128`, ~51.44 MiB `Q4` with transposed 32-row slabs using biased-`u8` `vpshufb` + `u16` accumulation and SIMD `Q8_G128`).
- **Direct `pharos-ingest` Seam (`src/ingest_seam.odin`)**: Emits `External_Proposal` records (`source = .External_NER`) directly into `pharos_ingest.ingest_external_proposal` with `sub.Text_Handle` byte-bound Quarantine Wall enforcement (`172/172` accepted across 8 batched windows in Gate N5, `0` leaks).

## Build & Verify

```powershell
# Build benchmark executable (`C:\crystallis-ner-target\crystallis-ner-bench.exe`),
# verify strict `-vet-packages:kitsune_cuda,crystallis_ner`, stamp GRBIN01 crystals with BLAKE3,
# and run both `kitsune-cuda` (1/1) and `crystallis-ner` (6/6) unit tests with memory tracking:
powershell -ExecutionPolicy Bypass -File "C:\code land\clean-rust\Orraea-Odin\crystallis-ner\build.ps1"
```

### Benchmark Commands

```powershell
$bench = "C:\crystallis-ner-target\crystallis-ner-bench.exe"
$passages = "C:\code land\clean-rust\experiments\phoenix-gliner25-eval\probe\passages.jsonl"
$oracle = "C:\crystallis-ner-target\oracle\armd_gold_probe.jsonl"

# GPU parity + latency (with CUDA Graph capture)
& $bench gold-probe "C:\crystallis-ner-target\gliner25-small-fp16.grbin01" $passages $oracle
& $bench gold-probe "C:\crystallis-ner-target\gliner25-small-q8-q8v.grbin01" $passages $oracle

# CPU AVX2 fallback parity + latency (Q4 quarantined under diagnostic\)
& $bench cpu-probe "C:\crystallis-ner-target\gliner25-small-q8-q8v.grbin01" $passages $oracle
& $bench cpu-probe "C:\crystallis-ner-target\diagnostic\gliner25-small-q4-q8v.grbin01" $passages $oracle

# Document census benchmark (shortrun.md, 110 windows, 11 labels, 5 reps, B=1 vs B=8)
& $bench fast-census "C:\crystallis-ner-target\gliner25-small-q8-q8v.grbin01" `
  "C:\code land\clean-rust\docs\shortrun.md" `
  "C:\phoenix-bin\phoenix-library-shell-integrated-20261203-r06\FREEZE-01-SMALL-HYBRID-ARMD\story-v1.json" `
  --oracle "C:\crystallis-ner-target\oracle\armd_shortrun_story_v1.jsonl" --batch-size 8
```
