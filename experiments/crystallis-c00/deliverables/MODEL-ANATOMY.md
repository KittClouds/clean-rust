# CRYSTALLIS C00 · Model Anatomy & Physical Memory Disaggregation

**Campaign:** `crystallis-c00-representation-native-encoder-v01`
**Checkpoint:** `D:\phoenix-models\jina-embeddings-v5-text-nano-retrieval` (`jinaai/jina-embeddings-v5-text-nano-retrieval`, immutable)
**Qualification:** `HOLD`

## 1. Recovered Architecture vs Public Specification

Independent inspection of [CUSTODY-MANIFEST.json](file:///C:/code%20land/clean-rust/experiments/crystallis-c00/deliverables/CUSTODY-MANIFEST.json) and [TENSOR-MANIFEST.json](file:///C:/code%20land/clean-rust/experiments/crystallis-c00/deliverables/TENSOR-MANIFEST.json) recovers the exact merged local retrieval checkpoint (`EuroBertModel`):

- **Layers / Geometry:** `12` bidirectional transformer layers, `hidden_size = 768`, `intermediate_size = 3072`, `num_attention_heads = 12` (`12` KV heads, `head_dim = 64`), `rms_norm_eps = 1e-5`, `rope_theta = 1000000`, `max_position_embeddings = 8192`.
- **Vocabulary / Embeddings:** `vocab_size = 128,256` (`model.embed_tokens.weight`, `[128256, 768]`).
- **Task & Output Contract:** `"Query: "` / `"Document: "` prefixes (`tokenizer.json`, `Query:` / `Document:` explicit prefixes used per benchmark & retrieval caller), **LastToken** pooling (selecting the last non-padding token), **L2 normalization**, and **Matryoshka truncation** at `768`, `512`, and `256` dimensions with independent post-truncation L2 normalization.
- **Public `239M` vs Local `211,766,016` Parameter Count:** The upstream model card cites ~239M parameters including unmerged PEFT/LoRA adapter weights. The frozen merged local checkpoint contains **211,766,016 learned parameters** across `124` initializers in `onnx/model_fp16.onnx_data`:

| Component Class | Formula | Parameters | FP16 Bytes | Fraction |
|---|---|---:|---:|---:|
| Sparse Token Embeddings (`embed_tokens`) | `128,256 × 768` | `98,500,608` | `197,001,216` (`187.87 MiB`) | `46.51%` |
| Dense Attention Projections (`q, k, v, o` × 12) | `12 × 4 × 768 × 768` | `28,311,552` | `56,623,104` (`54.00 MiB`) | `13.37%` |
| Dense MLP Projections (`gate, up, down` × 12) | `12 × 3 × 768 × 3072` | `84,934,656` | `169,869,312` (`162.00 MiB`) | `40.11%` |
| RMSNorm Weights (25 vectors) | `25 × 768` | `19,200` | `38,400` (`0.04 MiB`) | `0.01%` |
| **Dense Hot Transformer Trunk Total** | Attn + MLP + Norm | **`113,265,408`** | **`226,530,816` (`216.04 MiB`)** | **`53.49%`** |
| **Total Learned Parameters** | Sparse + Dense Trunk | **`211,766,016`** | **`423,532,032` (`403.91 MiB`)** | `100.00%` |
| Precomputed RoPE cos/sin caches | non-learned constant buffers | `524,288 elems` | `1,048,576` (`1.00 MiB`) | — |

On-disk model completeness:
- `onnx/model_fp16.onnx` + `model_fp16.onnx_data` (`424,580,608 B`, SHA-256 `1564cc22...ebc3b51`) — complete.
- `onnx/model_q4f16.onnx` + `model_q4f16.onnx_data` (`123,503,104 B`, SHA-256 `6857e07e...114229c`) — complete (`56,945,664 B` quantized `embed_tokens` + `65,470,464 B` (`62.44 MiB`) `MatMulNBits` `bs=32` dense trunk + `1,086,976 B` norms/RoPE).
- `onnx/model_quantized.onnx` + `model_quantized.onnx_data` (`247,006,208 B`, SHA-256 `ee7870eb...c2f2f9c`) — complete INT8 ONNX variant (`113,891,328 B` embed + `130,940,928 B` trunk).
- `onnx/model.onnx` (`90,982 B`) — graph-only (`model.onnx_data` absent locally).

## 2. Physical Information Disaggregation (CR-H01)

`CR-H01` is **confirmed**: a forward pass reads every weight of the `113,265,408`-parameter dense trunk for every sequence token row, whereas `embed_tokens` (`98,500,608` params, `187.87 MiB`) is an $O(\text{seq\_len})$ gather table touching at most tens of KiB per query.

By keeping `embed_tokens` exact in FP16 host RAM and quantizing the `113,246,208` linear projection weights to rotated 4-bit (`G = 256` with FP16 scales):
- Active packed linear trunk: `57,547,776 B` (**`54.88 MiB`**) on GPU (`SoA Q4`) and `58,466,304 B` (**`55.76 MiB`** including unpacked/AVX2 sign helpers and scales + norms) on CPU.
- Total active transformer working weights (`~55–56 MiB`) fit well below the Ryzen 7 5800X3D's `96 MiB` L3 V-Cache alongside `embed_tokens` lookups in ordinary system RAM.

## 3. Process Memory Taxonomy (Serialized Size vs Runtime Footprint)

Observed Win32 `PROCESS_MEMORY_COUNTERS_EX` snapshots ([D:\crystallis-c00-artifacts\exp_a_parity.json](file:///D:/crystallis-c00-artifacts/exp_a_parity.json) and [CACHE-SURVIVAL-ATLAS.json](file:///C:/code%20land/clean-rust/experiments/crystallis-c00/deliverables/CACHE-SURVIVAL-ATLAS.json)):

| Runtime Configuration | Serialized Data Size | Peak Working Set | Private Committed | Active Hot Trunk | VRAM Dedicated (`embed + trunk + scratch`) |
|---|---:|---:|---:|---:|---:|
| ORT CPU FP16 (`model_fp16.onnx`) | `404.9 MiB` | `1,655,140,352 B` (`1,578 MiB`) | `1,207,844,864 B` (`1,152 MiB`) | `216.04 MiB` | `0` |
| ORT CPU Q4F16 (`model_q4f16.onnx`) | `117.8 MiB` | `1,656,766,464 B` (`1,580 MiB`) | `833,896,448 B` (`795 MiB`) | `62.44 MiB` | `0` |
| CRYSTALLIS CPU (FP16 host embed baseline delta) | `—` | `1,117,265,920 B` (`1,066 MiB`) | `693,714,944 B` (`662 MiB`, `+190.3 MiB` over process baseline `471.3 MiB`) | `55.76 MiB` | `0` |
| CRYSTALLIS GPU (`CRY_GPU_DEV_Q4`, device FP16 embed) | `—` | — | — | `54.88 MiB` | `187.88 + 54.88 + 108.80 = 351.56 MiB` (`free: 11,131 -> 10,757 MiB`, `-374.0 MiB`) |
| CRYSTALLIS GPU (`CRY_GPU_HOST_Q4`, host-pinned embed) | `—` | — | — | `54.88 MiB` | `0 + 54.88 + 108.80 = 163.68 MiB` (`free: 11,131 -> 10,945 MiB`, `-186.0 MiB`) |

Notice why serialized size misleads: ORT CPU Q4F16 is only `117.8 MiB` on disk, yet allocates `795 MiB` private commit and `1,580 MiB` peak working set during inference, whereas CRYSTALLIS `CRY_GPU_HOST_Q4` consumes only **`186.0 MiB` GPU VRAM delta** (`163.68 MiB` tensors + runtime overhead) with full `1,622 B -> 0 B` embed VRAM elimination.
