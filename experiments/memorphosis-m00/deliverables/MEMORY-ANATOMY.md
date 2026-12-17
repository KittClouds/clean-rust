# MEMORY ANATOMY · Ternary-Bonsai-2.5-27B

**Hadamard runtime tax:** Verified in ref_eval_callback.txt: PrismML dispatches 4,309 ggml nodes per forward step including MUL_MAT(prism.hadamard.1024) dense 1024x1024 FP32 GEMMs before folded ternary weights and ssm_out PERMUTE+CONT.

## GGUF Tensor Storage Breakdown

| GGML Type | Count | Bytes | MiB |
|---|---:|---:|---:|
| `Ptq1_0_trunk` | 400 | 5321523200 | 5075.00 |
| `Ptq1_0_vocab_embd` | 1 | 278118400 | 265.23 |
| `Ptq1_0_lm_head` | 1 | 278118400 | 265.23 |
| `F32_norms_and_ssm` | 449 | 104953856 | 100.09 |
| `Q4_0_and_F32_mtp_blk64` | 15 | 238983168 | 227.91 |

## Physical Object Classes

| Class | Count | Bytes | Lifetime | Mutation Rule |
|---|---:|---:|---|---|
| `weights.trunk.ptq1_0` | 400 | 5321523200 | `ModelImmutable` | Strictly immutable |
| `weights.vocab.token_embd` | 1 | 278118400 | `ModelImmutable` | Strictly immutable |
| `weights.vocab.lm_head` | 1 | 278118400 | `ModelImmutable` | Strictly immutable |
| `weights.trunk.f32_norms_and_ssm` | 449 | 104953856 | `ModelImmutable` | Strictly immutable |
| `weights.mtp.blk64_q4_0` | 15 | 238983168 | `ModelImmutable` | Immutable |
| `state.deltanet.recurrent_s` | 48 | 150994944 | `TurnRollingInPlace` | In-place authoritative commit ONLY upon verification; transactional scratch during MTP verify |
| `state.deltanet.conv1d` | 48 | 5898240 | `TurnRollingInPlace` | Transactional 3-slot ring; revert pointer on speculative reject |
| `state.full_attn.kv_cache` | 16 | 603979776 | `ContextAppendImmutablePrefix` | Append-only immutable prefix; uncommitted MTP suffix truncated on reject |
| `scratch.prism_hadamard.1024` | 4 | 4308992 | `ModelImmutable` | Immutable scratch |
| `scratch.activations.step` | 1 | 4612096 | `LayerTransientActivation` | Overwritten every layer (zero persistence) |
