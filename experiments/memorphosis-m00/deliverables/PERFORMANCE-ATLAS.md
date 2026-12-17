# PERFORMANCE ATLAS · MEMORPHOSIS M00 vs PrismML

## 1. End-to-End Parity Summary
- Verified parity receipts passed: **21 / 21**

## 2. MEMORPHOSIS End-to-End Decode & Context Scaling (RTX 3080 12GB + 5800X3D)

| Engine Family / Regime | Context | Throughput (tok/s) | Notes |
|---|---:|---:|---|
| `F` MEMORPHOSIS Eager AR (no CUDA Graph) | 64 | 43.58 | Host-pinned token_embd + 1.75 bpw SoA |
| `G` MEMORPHOSIS CUDA Graph AR (`tg64`) | 64 | 47.15 | Immutable 64-layer DAG + dynamic pos |
| `G` MEMORPHOSIS CUDA Graph AR (`c=512`) | 512 | 38.94 | GPU resident FP16 KV |
| `G` MEMORPHOSIS CUDA Graph AR (`c=1024`) | 1024 | 35.05 | GPU resident FP16 KV |
| `G` MEMORPHOSIS CUDA Graph AR (`c=2048`) | 2048 | 24.97 | GPU resident FP16 KV |
| `G` MEMORPHOSIS CUDA Graph AR (`c=3584`) | 3584 | 18.93 | GPU resident FP16 KV |
| `H` Hybrid GPU-Suffix + CPU-L3 Prefix (`c=512`) | 512 | 33.94 | CPU AVX2 L3 prefix + GPU LSE merge (negative vs all-GPU) |
| `H` Hybrid GPU-Suffix + CPU-L3 Prefix (`c=1024`) | 1024 | 29.89 | CPU AVX2 L3 prefix + GPU LSE merge (negative vs all-GPU) |
| `F_memorphosis_eager_ar` (G1_W1_prose) | prompt | 46.51 | No CUDA graph |
| `G_memorphosis_cuda_graph_ar` (G1_W1_prose) | prompt | 46.97 | Immutable 64-layer CUDA Graph |
| `G_memorphosis_mtp_k1` (G1_W1_prose) | prompt | 36.93 | MTP k=1 accept=7/8, rate=0.88 |
| `F_memorphosis_eager_ar` (G1_W2_json) | prompt | 47.05 | No CUDA graph |
| `G_memorphosis_cuda_graph_ar` (G1_W2_json) | prompt | 49.98 | Immutable 64-layer CUDA Graph |
| `G_memorphosis_mtp_k1` (G1_W2_json) | prompt | 23.38 | MTP k=1 accept=3/7, rate=0.43 |
| `F_memorphosis_eager_ar` (G1_W3_code) | prompt | 39.77 | No CUDA graph |
| `G_memorphosis_cuda_graph_ar` (G1_W3_code) | prompt | 50.35 | Immutable 64-layer CUDA Graph |
| `G_memorphosis_mtp_k1` (G1_W3_code) | prompt | 33.09 | MTP k=1 accept=11/13, rate=0.85 |

## 3. Live PrismML Baseline (`D:\tools\prism-llama-b12368`)

| PrismML Family / Invocation | Metric | Throughput (tok/s) | Notes |
|---|---|---:|---|
| `A` PrismML `llama-bench` FP16 | `pp128` | 1249.47 | Hand-tuned CUDA MMQ |
| `A` PrismML `llama-bench` FP16 | `tg64` | 86.33 | Hand-tuned CUDA MMQ |
| `C` PrismML `llama-bench -ctk q4_0 -ctv q4_0` | `pp128` | 1259.01 | Quantized KV |
| `C` PrismML `llama-bench -ctk q4_0 -ctv q4_0` | `tg64` | 78.20 | Quantized KV |
| `A` PrismML `llama-completion` default (`n_ctx=62720`) | `tg32` | 15.25 | Default unguarded allocation triggers WDDM VRAM spill |
| `A` PrismML `llama-completion -c 4096 -fa on` | `tg32` | 73.11 | VRAM-resident constrained context |
| `E` PrismML `--kv-vram-cells 256` | `tg32` | 75.98 | PrismML tiered host/VRAM KV |

## 4. Session Checkpoint (Live 27B State)
- Host RAM Export: **32.75 ms**, Import: **20.08 ms** (total 52.83 ms)
- Disk Write: **130.99 ms**, Read: **58.92 ms** (total 189.91 ms)
