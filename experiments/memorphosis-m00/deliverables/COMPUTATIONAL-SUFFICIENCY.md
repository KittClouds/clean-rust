# COMPUTATIONAL SUFFICIENCY BOUNDARIES · MEMORPHOSIS M00

This document specifies the minimal sufficient mathematical interfaces that decouple upstream physical territories from downstream consumers across Ternary-Bonsai-2.5-27B.

## 1. Gated DeltaNet Recurrent State (48 Layers)
- **Sufficiency Boundary:** `S[48, 128, 128]` (`3,145,728 B/layer`, `150.99 MB` total) + `conv_state[3, 10240]` (`122,880 B/layer`, `5.90 MB` total).
- **Invariance:** Once computed through position `pos`, token history `0..=pos` has zero direct residual dependence on past token embeddings or Q/K/V projections; rollback to any prior checkpoint `c` requires restoring only `(S, conv_state)` without recomputing `0..=c`.

## 2. Full Attention Partitioned LogSumExp Boundary (16 Layers)
- **Partition Composition:** Given disjoint prefix `A` (`[0..p)`) and suffix `B` (`[p..T)`):
  - Prefix emits `(O_A: [24, 256], m_A: [24], l_A: [24])` on CPU (`TileKV` AVX2/FMA/F16C) or PCIe VMM tier.
  - Suffix emits `(O_B: [24, 256], m_B: [24], l_B: [24])` on GPU (`gqa_flash_decode_fp16_f32`).
  - Exact merge: `m = max(m_A, m_B)`, `w_A = exp(m_A - m)`, `w_B = exp(m_B - m)`, `O = (w_A*O_A + w_B*O_B)/(w_A*l_A + w_B*l_B) * sigmoid(gate)`.
- **Transferred Payload:** Only `24,768 B` per full-attention layer (`396 KiB/token` total across 16 layers), independent of prefix context length `p`.
- **Parity Receipt:** `hybrid_gpu_suffix_plus_cpu_l3_prefix_6tok` passed bit-identically against all-GPU execution.

## 3. Orthogonal Block-1024 Hadamard Chunk Independence (`FWHT-1024`)
- Because `prism.hadamard.1024` is block-diagonal across disjoint `1024`-element slices (`5` chunks for `5120`, `6` for `6144`, `17` for `17408`), each `1024`-point Sylvester butterfly closes entirely in 4 KiB SMEM (`0` cross-chunk dependencies, `0` 4 MiB matrix DRAM reads).

## 4. Fused Vocab LM-Head Block Argmax
- Greedy decoding needs only `argmax_i(w_i . x)` rather than the materialized `[248,320]` FP32 logit tensor (`993 KB`). Each CTA reduces its 128 rows in warp registers + 4-element SMEM to `(max_val, max_idx)` (`1940` pairs -> single `4`-byte `i32` output via `reduce_block_argmax_f32`).
