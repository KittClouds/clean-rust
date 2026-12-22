# `Orraea-Odin/bionic-nli` (`bionic-nli-a001`)

Native, pure-Odin **raw `vendor:vulkan` 1.3** compute runtime and offline **`UBRT01`** crystal compiler for **`tasksource/UltraBERT-150M-nli`** — built with zero CUDA DLLs, zero ONNX Runtime, zero `mmap`, zero Python at runtime, default **`1 MiB` Windows PE stack (`1,048,576 B`)**, `coopmat2` explicitly disabled, and **`0` steady-state host heap allocations**.

> **Status (`bionic-nli-a001`):** `authority = proposed`, `scientific_qualification = HOLD`, `review_kind = ai_only`, Workbench status = **`partial`**. All runtime/parity/custody/tokenizer/zero-alloc gates pass (`8/8` tests in `11.65 s`, `0` validation errors, `0` warm allocs/leaks). The 200-pair offline `UBRT01` 4-bit fidelity gate (`>= 98.0%`, `mean_kl <= 0.015`) is **honestly recorded as below target** (`94.50%`, `mean_kl = 0.035023` Arm B / `0.043256` Arm A); see [Honest 4-Bit Fidelity & Ablation Findings](#honest-4-bit-fidelity--ablation-findings) for the exact root-cause breakdown and `a002` `Q8_0` blueprint.

## Audited Ground-Truth Architecture (`tasksource/UltraBERT-150M-nli`)

Verified directly against `D:\phoenix-models\UltraBERT-150M-nli\{config.json,modeling_ultrabert.py,tokenizer.json,model.safetensors}` (`model.safetensors = 604,164,876 B`, SHA-256 `0ec1c5231fa10400716fc8c47ff611d7a43ec76f2cbb8e9bf90cbfe9f5c643b3`, `220` F32 tensors, `151,034,883` params):

| Parameter | Audited Value |
|---|---|
| Dimensions | `vocab = 49,152`, `hidden = 768`, `intermediate = 1,024`, `layers = 24`, `heads = 6`, `head_dim = 128`, `max_pos = 2,048` |
| Attention Schedule | Global (`attention_windows[l] == null`) on `{2, 5, 8, 11, 14, 17, 20, 23}` (`global_layer_mask = 0x924924`); remaining 16 layers local |
| Local Attention Mask | Exact `tril(128).triu(-128)` -> inclusive radius **`\|q - k\| <= 128`** (span `257`), not `W/2` |
| Dual RoPE (NeoX half-split) | `local_rope_theta = 10,000.0`, `global_rope_theta = 2,560,000.0` |
| Norms & Biases | Standard RMSNorm (`eps = 1e-6`, no `1+w` offset), no QK-Norm, no Q/K/V/O/MLP biases |
| Pooling & Head | Token `0` (`<\|endoftext\|>`) -> single `nn.Linear(768, 3)` (`classifier.weight` + `classifier.bias`) |
| `label2id` | `entailment = 0`, `neutral = 1`, `contradiction = 2` (mapped via packed header `label_map_packed`) |
| Tokenizer | GPT-2 `ByteLevel` BPE (`49,152` vocab, `48,900` merges, `17` added tokens, `ignore_merges = false`); pair template `[<\|endoftext\|>(0)] + A + [<\|sep\|>(15)] + B` |

## Package Layout

- `tools/compile_ubrt01.py` — offline-only crystal compiler (`SignedBlockHadamard(256)` + 5% ridge-damped `C6B_Q4_ACT_BLK` + `Q8_0` bookends + off-VRAM `VOCAB_Q8` + 288-pair calibration / disjoint 200-pair + `QS25`–`QS28` audit).
- `tools/b3sum/main.odin` — fast native Odin BLAKE3-256 stamping helper called offline by `compile_ubrt01.py`.
- `shaders/` — 10 Vulkan 1.3 GLSL compute shaders compiled with `glslc --target-env=vulkan1.3 -O`, validated with `spirv-val --target-env vulkan1.3`, and embedded directly via `#load`:
  - `embed_rmsnorm_fwht`, `skip_rmsnorm_fwht`, `fused_swiglu_fwht`, `fwht_256_inplace`, `rope_dual`, `gemm_c6b_q4_simt`, `gemm_c6b_q4_coopmat` (`VK_KHR_cooperative_matrix` `coopmat1` `16x16x16` FP16→FP32, `coopmat2` off), `gemm_q8_0`, `varlen_sliding_flash_attn`, `nli_head_softmax`.
- `src/` — `types.odin`, `blake3.odin`, `vk_context.odin`, `shaders.odin`, `crystal_ubrt01.odin` (zero-`mmap` `OVERLAPPED ReadFile` + streaming BLAKE3 verification), `tokenizer.odin`, `belnap_nli.odin`, `engine_cpu_ref.odin`, `engine_vulkan.odin`, `golden_eval.odin`, `bionic_nli_test.odin` (`8` tests).
- `cli/main.odin` — headless receipt/benchmark CLI plus interactive `--premise ... --hypothesis ...` Belnap 4-valued adjudication mode.
- `build-a001.ps1` — compiles & validates all 10 SPIR-V shaders, builds CLI + tests with `-o:speed -microarch:native -vet`, checks default `1 MiB` PE stack & zero CUDA/ONNX DLL imports, runs static hygiene scan, double-runs CLI for byte-identical receipt, and validates all JSONs.

## Verification Gates (`BN1-G1` .. `BN1-G6`)

| Gate | Status | Measured Result |
|---|---|---|
| `BN1-G1` Hygiene, Caps & Stack | **PASS** | RTX 3080 (`sg=32`, `coopmat1_16x16x16=true`, `cm2_enabled=false`), `0` validation errors, `PE_STACK_RESERVE = 1,048,576 B` on both exes, `DLL_SCAN_OK`, `0` forbidden calls (`mmap`/`MapViewOfFile`/`CreateFileMapping`/`coopmat2`/CUDA/ONNX) |
| `BN1-G2` Custody, VRAM & 200-Pair Audit | **Custody/VRAM PASS; Fidelity BELOW_TARGET** | Arm A: `93.214 MiB` (`55.927 MiB` VRAM), Arm B: `98.207 MiB` (`60.919 MiB` VRAM), 1-byte tamper rejected with `Custody_Mismatch`. 200-pair audit: Arm A `94.5%` / `kl=0.043256`, Arm B `94.5%` / `kl=0.035023` (target `>= 98.0%`, `kl <= 0.015`). |
| `BN1-G3` Pure-Odin Tokenizer | **PASS** | `24/24` golden eval + `4/4` `QS25`–`QS28` probes exact token-ID match vs HF Python `tokenizers` |
| `BN1-G4` CPU-vs-Vulkan Shader Parity | **PASS** | `emb=0.000002`, `skip=0.000001`, `swiglu=0.000000`, `q4_simt=0.000002`, `q4_coop=0.000921` (`coop_vs_simt=0.000921`), `q8_0=0.000023`, `attn_loc=0.000000`, `attn_glb=0.000000`, `head=0.000001`, `prob=0.000000`; e2e `coopmat1` vs `SIMT` (incl. `len=1295`): `agree=5/5`, `max_dlogit=0.002161`, `max_dprob=0.000257` |
| `BN1-G5` Golden Eval & Belnap Seam | **PASS** | Arm A: `24/24 (100.00%)`, `mean_kl=0.006223`, `max_dp=0.109223`. Arm B: `23/24 (95.83%)`, `mean_kl=0.007946`, `max_dp=0.168236`. Live Belnap: `Supported (0.992)`, `Opposed (0.942)`, `Unknown (1.000)`. |
| `BN1-G6` Zero-Alloc & Determinism | **PASS** | `100` warm `B=8` batches: `allocs=0`, `leaks=0`, `bad_frees=0`. Double-run CLI produced byte-identical `BIONIC-NLI-A001-RECEIPT.json` (`b5b629ef448d87a93c95f332d60bdb0d0c17e12b558b5a85262a62437aaf8d82`). |

## Honest 4-Bit Fidelity & Ablation Findings

Calibration on 288 disjoint pairs (`max_len = 758`) proved `SignedBlockHadamard(256)` collapses `L0` channel anisotropy mean from **`690,533,260.92` → `11.87`** (max **`1,410,130,558.75` → `20.71`**). However, on the 200-pair disjoint evaluation (`120` balanced + `40` adversarial negation/role-swap + `40` long `512–1,295` tok needle):

| Variant | Overall | `mean_kl` | `balanced` | `adversarial` | `long_512_1536` | Weight VRAM |
|---|---:|---:|---:|---:|---:|---:|
| `FP16` norms + head only | `100.00%` | `0.00000` | `100.00%` | `100.00%` | `100.00%` | — |
| `VOCAB_Q8` only | `99.50%` | `0.00303` | `99.17%` | `100.00%` | `100.00%` | `0` (host) |
| `ALL_24_Q8_0 + VOCAB_Q8` | **`99.50%`** | **`0.00319`** | `99.17%` | `100.00%` | `100.00%` | `~116 MiB` (est.) |
| Data-free `Q4_fast + VOCAB_Q8` | `96.50%` | `0.03391` | `95.83%` | `97.50%` | `97.50%` (`kl=0.04981`) | `55.93 MiB` |
| Data-free `Q4_ALS10 + VOCAB_Q8` | `94.00%` | `0.03411` | `94.17%` | `100.00%` | `87.50%` (`kl=0.04759`) | `55.93 MiB` |
| **Arm A (`5%` ridge Gram CD `C6B_Q4`)** | `94.50%` | `0.04326` | `95.00%` | `100.00%` | `87.50%` (`kl=0.14114`) | `55.93 MiB` |
| **Arm B (`L0/L23 Q8_0` + `C6B_Q4`)** | `94.50%` | `0.03502` | `96.67%` | `97.50%` | `85.00%` (`kl=0.11285`) | `60.92 MiB` |

Projection-group ablations (`ALL_QKV_Q8` `kl=0.02176`, `ALL_GU_Q8` `kl=0.02613`, `ALL_DOWN_Q8` `kl=0.02325`, `ALL_O_Q8` `kl=0.03491`) confirmed two clear lessons:
1. The `5%`-ridge Gram CD overfit the narrow calibration filler covariance on `long_512_1536` (`kl=0.14114` vs `0.04981` data-free).
2. Even data-free 4-bit across 24 deep layers sits around `mean_kl = 0.034`, distributed across all four projection families. **`bionic-nli-a002` blueprint:** promote `ALL_24_Q8_0 + VOCAB_Q8` (`~116 MiB` VRAM, `99.50%` agreement, `mean_kl=0.00319`) and vectorize `u32` packed loads in the GEMM shader to slash `B=16` trunk time below `54.4 ms`.

### `QS25`–`QS28` Real H0-SCALE Abstention Probes (Arm B, Odin Vulkan)

| Probe | Jina Top-1 Cos | FP32 Label | Odin Label | Belnap | `ent` / `neu` / `con` |
|---|---:|---|---|---|---|
| `QS25` | `0.5121` | `contradiction` | `contradiction` | `Unknown` | `0.1475 / 0.3632 / 0.4893` |
| `QS26` | `0.5322` | `neutral` | `neutral` | `Unknown` | `0.1154 / 0.5719 / 0.3127` |
| `QS27` | `0.4367` | `neutral` | `neutral` | `Unknown` | `0.0351 / 0.7582 / 0.2067` |
| `QS28` | `0.4147` | `contradiction` | `contradiction` | `Opposed` | `0.1482 / 0.2343 / 0.6175` |

## RTX 3080 Performance (`TIMING-SIDECAR-A001.json`, Arm B, `coopmat1`)

- Load time: `750.226 ms` (second run `724.3 ms`); Peak working set: `190.844 MiB` (`VOCAB_Q8` `36.09 MiB` strictly off-VRAM); GPU weights: `60.919 MiB`.
- Single pair: `8.5226 ms` wall / `6.3610 ms` GPU (`8.38 ms` wall on run 2).
- `B=16` varlen batch (`476` tokens): `56.9043 ms` wall / `54.4699 ms` GPU (`281.17 pairs/s`, `8,364.93 tok/s`):
  - `h2d_gather`: `0.0611 ms`
  - `embed_norm_gpu`: `0.0341 ms`
  - `trunk_gpu`: `54.4281 ms`
  - `head_gpu`: `0.0077 ms`

## Artifacts (`G:\bionic-nli-a001-target\`)

| File | Bytes | SHA-256 |
|---|---:|---|
| `BIONIC-NLI-A001-RECEIPT.json` | `2,017` | `b5b629ef448d87a93c95f332d60bdb0d0c17e12b558b5a85262a62437aaf8d82` |
| `TIMING-SIDECAR-A001.json` | `582` | `5f7bf9a28f695d8bb40e2427e9e8ae5da320a434895dca177152b87df277c07b` |
| `FIDELITY-AUDIT-A001.json` | `8,285` | `67faecf9a7948ca054e95395134855ca88b474c93c41be5cca7c4548672da6ea` |
| `MODEL-CUSTODY-A001.json` | `1,812` | `1b2182063d4f3aef8ee594a6cf55ff1e3291a7027b206ab194dbcb9f06152e2e` |
| `golden_fp32_eval.bin` | `90,836` | `d4d322d45de52fee36c7a4c0e1e7c197e3e2aa13144cbdf4de0120e0e481e3e8` |
| `ultrabert-nli-allq4.ubrt01` | `97,742,400` | `cc3d10488cc54266fe06d0b33ccf780473c89f49e04a74550bcab6b11d683996` (BLAKE3 `73acdb98...6693eb7c`) |
| `ultrabert-nli-bookendq8.ubrt01` | `102,977,088` | `2718351bd0b91af5148be7b8e5dfcdda842c53994c621658d1cf67a5f39405a3` (BLAKE3 `be60fe9e...83c630041`) |
| `bionic-nli-a001-cli.exe` | `593,920` | `c912b0c1ba07bdef927c08035e1186baf56e13f0fd4dfa13f2e084dd0d9c63c6` |
| `bionic-nli-a001-tests.exe` | `931,328` | `8bcd4c909feb4092b8c25aa9832fcae0be0f48ab0aa335612114cc53149b6a01` |
| `build-log-a001.txt` | `7,906` | `b637c020942d6869a753631dc160d60276ee9f4b53dd2c39805a686c2650da0c` |
| `compile-ubrt01-log.txt` | `5,200` | `6c473d9d214c22835fbbfb281843f1b93911dbcafed3e79f71a2ff4cfcbaf9aa` |

## Usage

```powershell
# Rebuild, validate SPIR-V, run 8/8 tests, verify stack/DLL/hygiene & double-run receipt
powershell -NoProfile -ExecutionPolicy Bypass -File "C:\code land\clean-rust\Orraea-Odin\bionic-nli\build-a001.ps1"

# Interactive Belnap 4-valued adjudication (pure Odin + Vulkan, zero Python)
G:\bionic-nli-a001-target\bionic-nli-a001-cli.exe `
  --premise "The reactor shut down safely after the cooling valve opened." `
  --hypothesis "The cooling valve opened and the reactor performed a safe shutdown."
```

Add `--simt` to force the subgroup-SIMT fallback path, or `--crystal <path.ubrt01>` to select Arm A vs Arm B explicitly.

## Honest Limitations

- AI-only engineering verification (`proposed` / `HOLD`); no human-adjudicated NLI evaluation or production cutover.
- `BN1-G2` 200-pair audit fell short of `>= 98.0%` / `mean_kl <= 0.015` at 4-bit (see table above); `ALL_24_Q8_0` is recommended for `a002`.
- `gemm_c6b_q4_coopmat.comp` currently uses scalar byte loads; `B=16` trunk (`54.4 ms`) has large optimization headroom.
