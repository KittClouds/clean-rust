# CRYSTALLIS C00 · Independent Scientist Handoff Package

**Campaign:** `crystallis-c00-representation-native-encoder-v01`
**Disposition:** All Expeditions (`A..G`) executed against frozen local checkpoint `D:\phoenix-models\jina-embeddings-v5-text-nano-retrieval`; **Qualification remains `HOLD`** pending independent review. Zero production changes, zero model downloads, zero training, zero ORRÆA index mutations.

---

## Executive Synthesis: Answers to the 15 Scientific Exit Questions (§37)

1. **What is the actual frequently consumed weight population of Jina?**
   Local `model_fp16.onnx_data` holds `211,766,016` learned parameters (`403.91 MiB`, not `239M` which includes unmerged HF adapters). Of these, `98,500,608` params (`187.87 MiB`, `46.51%`) belong to sparse `embed_tokens`, leaving **`113,265,408` parameters (`216.04 MiB`)** in the frequently consumed dense transformer trunk (`113,246,208` linear projection weights + `19,200` RMSNorm params).

2. **Does the existing Q4 implementation already enter the desired cache regime?**
   **Yes in static size (`62.44 MiB` dense trunk in `model_q4f16.onnx_data`), No in end-to-end fidelity/throughput:** incumbent ORT `Q4F16` consumes `795 MiB` private committed host memory (`1,580 MiB` peak WS), drops to `0.96243` min query / `0.93588` min doc cosine (`nDCG@10 = 0.6967`, `-0.0187` vs FP16, `2/20` hard-negative flips), and runs `DOCS_24` slower than ORT CPU FP16 (`3,621.8 ms` vs `2,034.3 ms`).

3. **Do structured rotations improve actual Jina weight quantization?**
   **Yes decisively.** `SignedBlockHadamard(256)` reduces activation covariance anisotropy up to **`30,426,958×`** (Layer 0 Bus 0: `1.94e8 -> 6.37`), reduces L0 `q_proj` weight kurtosis (`7.392 -> 5.823`) and `max_abs` (`0.566 -> 0.355`), cuts 4-bit uniform weight MSE (`0.01326 -> 0.01197`) and Lloyd-Max MSE (`0.00977 -> 0.00889`), and preserves `1.00000` (`0.9999993`) cosine in the unquantized `C2_ROT_UNQUANT` control.

4. **Do nonuniform codebooks outperform uniform representations?**
   **Yes.** At equal `G=256` storage (`54.88 MiB`), rotated Gaussian Lloyd-Max cuts weight relative MSE by `25.7%` vs rotated uniform (`0.00889` vs `0.01197`), raises `min_cos_768` from `0.93327` (`C3`) to `0.95609` (`C5`) / `0.97017` (`C6B`), and matches an empirically fitted Jina Lloyd-Max codebook to `0.00001` MSE (`0.00889` vs `0.00888`).

5. **Does optimized scale fitting improve fidelity without additional storage?**
   **Yes.** Alternating $a^* = (c^T z)/(c^T c)$ + re-assignment requires zero extra bytes (`1` FP16 scale per `256` weights) yet lowers 4-bit Gaussian Lloyd-Max MSE from `0.00940` (`C4`) to `0.00889` (`C5`), boosts `nDCG@10` from `0.6912` (`3/20` flips) to **`0.7171` (`0/20` flips)**, and boosts `min_cos_768` from `0.95457` to `0.95609` (`doc min_cos` from `0.88147` to `0.93204`).

6. **Do activation statistics improve quantization decisions?**
   **Yes — once conditioned.** Diagonal activation scaling (`C6`) was slightly worse than `C5` (`min_cos 0.95279` vs `0.95609`), and undamped block covariance (`ActivationBlockCov`) initially blew up weight MSE (`0.01378`) due to empirical nullspace overfitting. Adding **5% diagonal ridge shrinkage** (`C6B_Q4_ACT_BLK`) produced our highest 4-bit parity arm across 507 docs + 20 queries (**`q_min = 0.97017`, `d_min = 0.94952`, `q_mean = 0.98043`**, beating incumbent ORT `Q4F16` on `54.88 MiB` vs `62.44 MiB`) and lifted 3-bit cosine from `0.7884` to `0.9024`.

7. **Where do three-bit and two-bit semantic quality cliffs appear?**
   **Immediately at 3 bits, catastrophically at 2 bits.** 3-bit (`41.38 MiB`) drops to `q_min = 0.7884` (`C7`) or `0.9024` (`C7A`, `-0.0469` nDCG); mixed `A4+M3` reaches `0.9342` (`-0.0497` nDCG). 2-bit (`27.88 MiB`, `C8`) collapses to `q_min = 0.3168`, `d_min = 0.0807`, `nDCG@10 = 0.5070` (`-0.2083`). **4-bit is the clear physical floor for this checkpoint.**

8. **Which layers and projections require greater precision?**
   Post-rotation, **sensitivity is remarkably uniform (`< 2%` variation):** across all 12 layers, 4-bit activation-weighted diagonal projection MSE ranges only from `0.00881` (`L02/L11`) to `0.00892` (`L07`), and across projections from `0.00878` (`k_proj`) to `0.00890` (`down_proj`). Protecting attention at 8 bits (`C9_MIXED_A8_M4`, `68.38 MiB`) yields `0/20` hard-neg flips and `-0.0092` nDCG delta (`q_min = 0.9690`), a modest improvement over uniform damped `C6B` (`54.88 MiB`, `q_min = 0.9702`, `1/20` flips, `-0.0114` nDCG).

9. **Can representation-native computation improve CPU inference?**
   **Yes on multi-document CPU batching (`DOCS_24`) and memory (`+190 MiB` commit vs ORT `795–1,152 MiB`), with headroom remaining.** `Q4_Avx2Int8Shuffle` (`vpshufb + vpmaddubs_epi16 + vpmaddwd`, `55.76 MiB` trunk, `FP16` host embed) runs `D24` in **`3,218.3 ms` (`799.8 tok/s`)**, already beating incumbent `ORT Q4F16` (`3,621.8 ms`, `710.7 tok/s`), and matches `Q4_F32RegLut` parity (`min_cos = 0.97221` vs `0.97239`) at `1.84×` its speed. `SQ (14t)` is `26.14 ms` (`8w`, `22.65 ms` warm isolated loop) vs ORT Q4F16 `23.24 ms`.

10. **Can it improve GPU memory or throughput economics?**
    **Memory/startup economics: Yes strongly; Bulk throughput: No (Sovereign CUDA FP16 wins).** `CRY_GPU_HOST_Q4` slashes GPU VRAM footprint from `~420+ MiB` (Sovereign FP16) / `374.0 MiB` (`CRY_GPU_DEV_Q4`) down to **`186.0 MiB`** (`0` embed VRAM) and accelerates cold startup **`7.0×`** (`169.7 ms` vs `1,182.9 ms`) with `1.906 ms` CUDA-graph query latency, but SIMT Q4 LUT decoding trails Ampere FP16 Tensor Cores (`cublasGemmEx`) on `Q32`/`D24` (`43.4 ms` vs `4.04 ms`).

11. **Does the active weight population survive realistic V-Cache reuse?**
    **Yes (`1.038×` cold/warm ratio: `22.65 ms` warm vs `23.51 ms` after `128 MiB` thrashing eviction).** More importantly, profiling revealed that Zen 3 `vpmaddwd` single-sequence GEMM executes at ~`2.4 GB/s` weight read rate—well inside both `87.1 GB/s` L3 and `23.7 GB/s` DDR4 ceilings—making CPU Q4 ALU/unpack-bound rather than L3-eviction-sensitive at small batch sizes.

12. **Does CRYSTALLIS preserve Matryoshka geometry?**
    **Yes.** Preserving the unrotated output basis maintains parity across all MRL dimensions (`C6B` `q_min_cos` = `0.9702` @ `768`, `0.9703` @ `512`, `0.9750` @ `256`; `C5` `nDCG@10` @ `768/512/256` = `0.7171/0.6664/0.6631` matching/slightly exceeding `C0` `0.7154/0.6635/0.6538`).

13. **Can it query the existing ORRÆA index without re-embedding the corpus?**
    **Yes (`CR-H11` confirmed).** Querying existing `phoenix-hybrid-01/indexes/phxq1/jina_v5_nano_q4f16.b4.phxq1` with CRYSTALLIS `Q4` query vectors achieves **`R@1 = 0.800` (matching C0 exact), `MRR@10 = 0.8572`, `nDCG@10 = 0.7088`, and `top1_agree = 0.900`**. On full `5,040`-span `h0_scale`, `CRYSTALLIS GPU Q4` scores `nDCG@10 = 0.5485` vs FP16 `0.5263` (`1/29` hard-neg flips).

14. **Does the resulting architecture improve whole-system operation?**
    **Yes.** Under **P4 Coexistence**, `CRYSTALLIS CPU Q4_Avx2Int8Shuffle` ran `4`-doc ingestion batches in `599.07 ms` vs `599.56 ms` isolated (`0.999×`, zero contention) while the RTX 3080 simultaneously executed `119` `Q32` GPU batches, enabling decoupled heterogeneous indexing alongside GPU generation.

15. **What reusable numerical and computational organs emerged?**
    Six modular crates documented in [ORGAN-INVENTORY.md](file:///C:/code%20land/clean-rust/experiments/crystallis-c00/deliverables/ORGAN-INVENTORY.md): exact Rust ONNX EuroBert loader, AVX2/Scalar Block-Hadamard engine, Lloyd-Max + Ridge Block-Cov + Bitplane quantizer, `Avx2Int8Shuffle` Q4 CPU organ, SM 8.6 SoA Q4 + Host-Pinned async GPU engine, and frozen `.phxe1/.phxq1` ORRÆA seam harness.

---

## Reproducible Build & Execution Instructions

All predecessor crates remain clean. To reproduce tests and suites inside [crystallis-c00](file:///C:/code%20land/clean-rust/experiments/crystallis-c00):

```powershell
Set-Location "C:\code land\clean-rust\experiments\crystallis-c00"
$env:PATH = "C:\Users\shuga\AppData\Local\Programs\Python\Python313\Lib\site-packages\torch\lib;C:\code land\clean-rust\node_modules\@huggingface\transformers\node_modules\onnxruntime-node\bin\napi-v6\win32\x64;$env:PATH"
cargo test --offline --workspace
cargo build --offline --release --bin crystallis-cli
D:\cargo-targets\crystallis-c00\release\crystallis-cli.exe exp-ab
D:\cargo-targets\crystallis-c00\release\crystallis-cli.exe exp-c
D:\cargo-targets\crystallis-c00\release\crystallis-cli.exe exp-defg
```

Primary Evidence & Deliveries:
- [CUSTODY-MANIFEST.json](file:///C:/code%20land/clean-rust/experiments/crystallis-c00/deliverables/CUSTODY-MANIFEST.json) · [PREDECESSOR-INHERITANCE-MAP.md](file:///C:/code%20land/clean-rust/experiments/crystallis-c00/deliverables/PREDECESSOR-INHERITANCE-MAP.md) · [MODEL-ANATOMY.md](file:///C:/code%20land/clean-rust/experiments/crystallis-c00/deliverables/MODEL-ANATOMY.md) · [TENSOR-MANIFEST.json](file:///C:/code%20land/clean-rust/experiments/crystallis-c00/deliverables/TENSOR-MANIFEST.json)
- [QUANTIZATION-MATHEMATICS.md](file:///C:/code%20land/clean-rust/experiments/crystallis-c00/deliverables/QUANTIZATION-MATHEMATICS.md) · [WEIGHT-DISTRIBUTION-ATLAS.json](file:///C:/code%20land/clean-rust/experiments/crystallis-c00/deliverables/WEIGHT-DISTRIBUTION-ATLAS.json) · [ACTIVATION-COVARIANCE-ATLAS.json](file:///C:/code%20land/clean-rust/experiments/crystallis-c00/deliverables/ACTIVATION-COVARIANCE-ATLAS.json) · [LAYER-SENSITIVITY-ATLAS.json](file:///C:/code%20land/clean-rust/experiments/crystallis-c00/deliverables/LAYER-SENSITIVITY-ATLAS.json)
- [FIDELITY-PROTOCOL.md](file:///C:/code%20land/clean-rust/experiments/crystallis-c00/deliverables/FIDELITY-PROTOCOL.md) · [SEMANTIC-FIDELITY-ATLAS.json](file:///C:/code%20land/clean-rust/experiments/crystallis-c00/deliverables/SEMANTIC-FIDELITY-ATLAS.json) · [MATRYOSHKA-FIDELITY.json](file:///C:/code%20land/clean-rust/experiments/crystallis-c00/deliverables/MATRYOSHKA-FIDELITY.json) · [ORRAEA-COMPATIBILITY-ATLAS.json](file:///C:/code%20land/clean-rust/experiments/crystallis-c00/deliverables/ORRAEA-COMPATIBILITY-ATLAS.json)
- [CPU-KERNEL-SPEC.md](file:///C:/code%20land/clean-rust/experiments/crystallis-c00/deliverables/CPU-KERNEL-SPEC.md) · [GPU-KERNEL-SPEC.md](file:///C:/code%20land/clean-rust/experiments/crystallis-c00/deliverables/GPU-KERNEL-SPEC.md) · [MACHINE-ATLAS.json](file:///C:/code%20land/clean-rust/experiments/crystallis-c00/deliverables/MACHINE-ATLAS.json) · [CACHE-SURVIVAL-ATLAS.json](file:///C:/code%20land/clean-rust/experiments/crystallis-c00/deliverables/CACHE-SURVIVAL-ATLAS.json)
- [PERFORMANCE-ATLAS.md](file:///C:/code%20land/clean-rust/experiments/crystallis-c00/deliverables/PERFORMANCE-ATLAS.md) · [PARETO-ATLAS.json](file:///C:/code%20land/clean-rust/experiments/crystallis-c00/deliverables/PARETO-ATLAS.json) · [PREDICTION-ATLAS.json](file:///C:/code%20land/clean-rust/experiments/crystallis-c00/deliverables/PREDICTION-ATLAS.json) · [PARITY-RECEIPTS.json](file:///C:/code%20land/clean-rust/experiments/crystallis-c00/deliverables/PARITY-RECEIPTS.json)
- [RAW-MEASUREMENTS.jsonl](file:///C:/code%20land/clean-rust/experiments/crystallis-c00/deliverables/RAW-MEASUREMENTS.jsonl) · [NEGATIVE-RESULTS.md](file:///C:/code%20land/clean-rust/experiments/crystallis-c00/deliverables/NEGATIVE-RESULTS.md) · [ORGAN-INVENTORY.md](file:///C:/code%20land/clean-rust/experiments/crystallis-c00/deliverables/ORGAN-INVENTORY.md) · [SHA256SUMS](file:///C:/code%20land/clean-rust/experiments/crystallis-c00/deliverables/SHA256SUMS)
