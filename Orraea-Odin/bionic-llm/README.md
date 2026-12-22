# bionic-llm (`Orraea-Odin/bionic-llm`)

Native Odin GGUF LLM inference engine running on **raw `vendor:vulkan` 1.3 compute shaders** with embedded SPIR-V (`#load("../shaders/*.spv")`). No `vendor:wgpu`, no CUDA DLLs, no `mmap` model loads, and zero host heap allocations during steady-state token decode.

> **Status (`bionic-llm-a001`):** Proposed Sprint 1 engineering baseline (`HOLD`, AI-only review). Verified on RTX 3080 (`sm_86`, Vulkan `1.4.341`) against `MiniCPM5-2B-Q8_0.gguf` (`llama` architecture, 42 layers, `Q8_0` + `F32`).

## Architecture

- **Vulkan 1.3 compute context** ([vk_context.odin](src/vk_context.odin)): dynamically loads `vulkan-1.dll`, probes `VK_KHR_buffer_device_address` (BDA), `f16`/`i8`, 8/16-bit storage, scalar block layout, `synchronization2`, `VK_KHR_shader_integer_dot_product` (`dp4a`), dynamic `gl_SubgroupSize`, `VK_KHR_cooperative_matrix`, hardware timestamps, and optional `VK_LAYER_KHRONOS_validation`, with a reusable `64 MiB` host-visible staging ring.
- **Zero-`mmap` GGUF loader** ([gguf.odin](src/gguf.odin)): parses GGUF v2/v3 headers and streams tensors via Windows `OVERLAPPED ReadFile` in batched copies (`MAX_BATCH_COPIES = 128`) into `<= 1 GiB` `DEVICE_LOCAL` VRAM slabs. Supports interleaved RoPE (`llama`/`mistral`/`gemma`/`gemma2`), NeoX half-split RoPE (`qwen2`/`qwen3`/`qwen3vl`), optional QK-Norm (`qwen3`), and tied/untied `output.weight`.
- **GGUF-native BPE tokenizer** ([tokenizer_gguf.odin](src/tokenizer_gguf.odin)): flat-arena open-addressed ByteLevel BPE table built directly from GGUF metadata (`tokens`, `merges`, `token_type`).
- **Single-command-buffer decode engine** ([engine.odin](src/engine.odin)): records embed lookup, all transformer layers (fused `rmsnorm_q8_1`, QKV, optional QK-Norm, RoPE + KV append, parallel Flash-Decode GQA, fused `Q8_0` residual `add_out`, SwiGLU), final norm, LM-head, and argmax into one `vkQueueSubmit` using BDA push constants and `vkCmdPipelineBarrier2`.
- **15 embedded SPIR-V compute shaders** ([shaders/](shaders/)):
  - Quantized & float matvec: `F32`, `F16`, `Q8_0`, `Q4_0`, `Q4_K`, `Q6_K`
  - Decoder ops: `embed_lookup`, `rmsnorm`, `rmsnorm_q8_1`, `quantize_q8_1`, `rope_kv_append`, `flash_decode_gqa`, `swiglu`, `elem_add`, `argmax`
  - Subgroup safety: `flash_decode_gqa.comp` iterates V-accumulation in waves of 4 subgroups (`for (uint wave = 0u; wave < n_sg; wave += 4u)`) with uniform `barrier()` and sums `min(n_sg, 4u)` partial slots, keeping both narrow-subgroup (`n_sg > 4`) and Wave64 (`n_sg == 2`) paths safe while keeping Wave32 at a single pass.

## Build & Test

Requires Odin (`dev-2026-12`) and the Vulkan SDK (`glslc` + `spirv-val`, tested with `1.4.370.0`). Outputs are placed in `C:\bionic-llm-target`.

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File "C:\code land\clean-rust\Orraea-Odin\bionic-llm\build.ps1"
```

Commands exposed by `C:\bionic-llm-target\bionic-llm.exe` (`606,720 B`):

```powershell
C:\bionic-llm-target\bionic-llm.exe probe
C:\bionic-llm-target\bionic-llm.exe info <model.gguf>
C:\bionic-llm-target\bionic-llm.exe tokenize <model.gguf> "<text>"
C:\bionic-llm-target\bionic-llm.exe bench <model.gguf> "<prompt>" 128 [--validate] [--json <out.json>]
```

## Sprint 1 Verification (`bionic-llm-a001`)

All 5 Odin tests passed with `-o:speed -microarch:native -vet -vet-packages:bionic_llm`, memory tracking enabled, `0` leaked bytes, and `0` Vulkan validation errors in `2.619s` ([build-log-a001.txt](results/build-log-a001.txt)):

- `test_vulkan_context_and_caps`: RTX 3080 (`11.81 GiB` VRAM, `sg=32 [32..32]`, `ts=1.00 ns`, `BDA`/`f16`/`i8`/`dp4a`/`coopmat`/`validation` enabled), `15/15` pipelines loaded ([probe-a001.txt](results/probe-a001.txt)).
- `test_quant_matvec_and_embed_parity_all_6_types` (`quantize_q8_1 max_err vs cpu = 0`):
  - `F32`: `max |vk - cpu_exact| = 0.000001` (`cos = 1.000000`)
  - `F16`: `max |vk - cpu_exact| = 0.000001` (`cos = 1.000000`)
  - `Q8_0`: `max |vk - cpu_exact| = 0.000015` (`cos = 0.999995`)
  - `Q4_0`: `max |vk - cpu_exact| = 0.000004` (`cos = 0.999995`)
  - `Q4_K`: `max |vk - cpu_exact| = 0.000008` (`cos = 0.999988`)
  - `Q6_K`: `max |vk - cpu_exact| = 0.000023` (`cos = 0.999995`)
- `test_flash_decode_gqa_and_rope_parity` (`seq=160 > 128` tile boundary, `rope_dim=48 < head_dim=64`, GQA `4/2`):
  - `mode=0` (NeoX half-split): `max_rope_err=0.000023`, `max_att_err=0.000000`
  - `mode=1` (Interleaved): `max_rope_err=0.000026`, `max_att_err=0.000001`
- `test_decoder_element_ops_parity`: `RMSNorm`, `SwiGLU`, and `Argmax` matched CPU references.
- `test_minicpm5_header_tokenizer_and_zero_alloc_decode`: `0` host heap allocations per generated token across 8 tracked decode steps; 1-token GPU total `4.991 ms` (`200.4 tok/s`), `val_errs=0`.

### Paired Benchmark: `MiniCPM5-2B-Q8_0.gguf` (`2,679,710,688 B`, prompt `"The capital of France is"`)

Single paired run per configuration captured after the final shader edit ([minicpm5-a001-48.json](results/minicpm5-a001-48.json), [minicpm5-a001-128.json](results/minicpm5-a001-128.json), [llama-cpp-minicpm5-128.txt](results/llama-cpp-minicpm5-128.txt)):

| Engine | Binary / GPU Runtime | Load (ms) | Peak Host WS | Wall Decode | Raw GPU Decode | Output Parity |
| --- | --- | --- | --- | --- | --- | --- |
| `bionic-llm` (48 tok) | `606,720 B` exe + `vulkan-1.dll` | `1,435.3` (`header=248.1`, `upload=1,187.2`) | `138.49 MiB` | `166.65 tok/s` (`6.001 ms/tok`) | `197.83 tok/s` (`5.055 ms/tok`) | matches 48-tok prefix |
| `bionic-llm` (128 tok) | `606,720 B` exe + `vulkan-1.dll` | `1,164.1` (`header=44.0`, `upload=1,120.0`) | `138.59 MiB` | `145.17 tok/s` (`6.889 ms/tok`) | `172.34 tok/s` (`5.803 ms/tok`) | exact 128-tok match |
| `prism-llama-b12368` CUDA (128 tok) | `ggml-cuda.dll` (`844.76 MiB`) + `cublasLt64_12.dll` (`451.61 MiB`) + `cublas64_12.dll` (`95.40 MiB`) | `2,837.91` | not recorded | `174.10 tok/s` (`5.74 ms/tok`, `127` runs) | CUDA graphs (`USE_GRAPHS=1`) | reference |

GPU stage breakdown at 128 tokens (`avg 5.803 ms/tok`, 4 profiled tokens): `ffn_gate_up_swiglu` `1.539 ms` (26.5%), `attention` `1.433 ms` (24.7%), `ffn_down_add` `0.976 ms` (16.8%), `o_proj_add` `0.428 ms` (7.4%), `qkv_proj` `0.404 ms` (7.0%), `lm_head` `0.328 ms` (5.7%), `attn_norm` `0.274 ms` (4.7%), `ffn_norm` `0.271 ms` (4.7%), `rope_kv` `0.093 ms` (1.6%), `argmax` `0.043 ms` (0.7%), `final_norm` `0.006 ms` (0.1%), `qk_norm` `0.005 ms` (0.1%), `embed` `0.002 ms` (0.0%).

## Known Limitations & Sprint 2 (`a002`) Targets

- **Single-run timing:** Numbers above reflect one paired run per setting after the final edit; cold OS paging caused `header_ms=248.1` on the 48-tok run vs `44.0 ms` on the 128-tok run.
- **CPU command-buffer recording gap (`~1.09 ms/tok`):** `engine_step_token` re-records the full 42-layer command buffer every token. Pre-recorded or secondary command buffers (or cached templates) target closing the gap to `llama.cpp`'s CUDA graphs.
- **Split-KV Flash-Decode:** At `seq ~ 133`, `attention` takes `24.7%` of GPU time because `n_heads=16` occupies 16 of 68 RTX 3080 SMs. Splitting KV across workgroups removes that scaling wall.
- **Prefill & quant coverage:** Prompt prefill currently steps token-by-token; `VK_KHR_cooperative_matrix` tiled prefill, tiled FlashAttention-2, quantized KV cache, sampling (`top-k`/`top-p`/`min-p`), and additional quant formats (`Q5_K`, `IQ4_XS`) are deferred to Sprint 2.
- **Live model coverage:** End-to-end token parity has only been tested on `MiniCPM5-2B-Q8_0.gguf` (`llama`, pure `Q8_0`+`F32`). `Q4_0`/`Q4_K`/`Q6_K`/`F16` and NeoX RoPE are covered by synthetic unit parity tests, not yet a live `Q4_K_M` or `qwen3` GGUF end-to-end run.
