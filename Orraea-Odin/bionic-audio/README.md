# bionic-audio (`Orraea-Odin/bionic-audio`)

Native Odin, zero-`mmap`, raw **`vendor:vulkan` 1.3** audio substrate replacing `phoenix-breeze-voices-worker.exe` and `phoenix-qwen-worker.exe` without CUDA DLLs, ONNX Runtime, external shader files, or `/STACK:` overrides.

> **Status (`bionic-audio-a001`):** Proposed Step 1 milestone (`HOLD`, AI-only review). Covers local GGUF audio schema audit, pure-Odin `BRZV` / `QWNV` voice asset readers, 17 embedded SPIR-V Vulkan compute shaders, streaming `Qwen3-TTS-Tokenizer-12Hz` vocoder, WAV writer, and optional `--play` WASAPI playback.

## Phase 0 Schema Audit: Qwen 12Hz vs. Breeze 2

Streamed via Windows `OVERLAPPED ReadFile` (zero `mmap`) into `G:\bionic-audio-a001-target\GGUF-AUDIO-SCHEMA-AUDIT-A001.json` (`73,643 B`, SHA-256 `608d48321f8d0ca7edfa0889bddf5e9da1d6deec269688ad0e1a8028e99f72f6`):

- **1-to-1 Codec Decoder Match (`architecture_identical: true`, `253 == 253` decoder tensors):**
  - `rvq_and_pre_conv`: `20` Qwen (`tok_dec.vq_first.*`, `tok_dec.vq_rest.*`, `tok_dec.pre_conv.*`) == `20` Breeze (`codec.dq.*`, `codec.dpre.*`)
  - `pre_transformer`: `93` Qwen (`tok_dec.pre_tfm.*`) == `93` Breeze (`codec.dtf.*`)
  - `upsample_convnext`: `22` Qwen (`tok_dec.upsample.*`) == `22` Breeze (`codec.dup.*`)
  - `dac_seanet`: `118` Qwen (`tok_dec.dec.*`) == `118` Breeze (`codec.dhead.*`, `codec.dblk.*`, `codec.dfin.*`)
  - *(All 15 checked hyperparameters match exactly: `24000 Hz`, `1920` samples/frame, `hidden=512`, `8` layers, `16/16` heads, `head_dim=64`, `ffn=1024`, `rms_eps=1e-5`, `rope_theta=10000.0`, `sliding_window=72`, `latent_dim=1024`, `decoder_dim=1536`, `upsample_rates=[8,5,4,3]`, `upsampling_ratios=[2,2]`.)*
- **Packaging differences handled for Step 3:**
  - Qwen stores `1x1 out_proj` as `[1,256,512]` `F32`, ConvNeXt `dwconv` as `[7,1,1024]` `F16`, and `conv`/`conv_t` weights as `F16` (`pre_tfm` / `pwconv` in `Q8_0`).
  - Breeze stores `out_proj` as `[256,512]` `Q8_0`, `dwconv` as `[1024,7]` `F32`, and `conv`/`conv_t` as `F32` (`pre_tfm` / `pwconv` / `vq_proj` in `Q8_0`).
- **Voice Asset Memory Layouts (verified empirically on enrolled local files):**
  - `BRZV` (`24 B` header + UTF-8 transcript + `i32` codes `< 2048`): **`[frame][book]`** (`codes[f*16 + b]`).
  - `QWNV` (`28 B` header + UTF-8 transcript + finite `f32` speaker + `i32` codes `< 2048`): **`[book][frame]`** (`codes[b*frames + f]`).
  - Both transpose into canonical `[frame][16]` via `voice_to_canonical_frame_major`.

## Architecture & Shaders

- **`src/blake3.odin`**: Pure-Odin constant-stack streaming BLAKE3-256 (`0` heap allocs), verified against official `""`/`"abc"` vectors and real multi-chunk enrolled `.breeze`/`.qwen` filenames.
- **`src/voice_asset.odin`**: Zero-`mmap` strict `BRZV`/`QWNV` parser & validator matching `phoenix-tts-native/src/voice.rs`.
- **`src/gguf_audio_probe.odin`**: Zero-`mmap` GGUF v2/v3 metadata & tensor auditor (`OVERLAPPED ReadFile`).
- **`src/vk_context.odin`**: Standalone raw `vendor:vulkan` 1.3 compute context (`BDA`, `f16`/`i8`, `s8`/`s16`, `scalar_block_layout`, `sync2`, `dp4a`, dynamic `gl_SubgroupSize`, hardware timestamps, **`coop_matrix2_enabled = false`**).
- **`src/vocoder_vulkan.odin`**: Streams `tok_dec.*` (`201,273,860 B` uploaded into one `DEVICE_LOCAL` slab), repacks Conv1d/ConvTranspose1d weights to coalesced `[OC, K, IC]`, folds SnakeBeta `a = exp(alpha)` / `inv_b = 1/(exp(beta)+1e-9)`, and executes each `1..64`-frame chunk in one command buffer submit with persistent left-context rings, overlap carries, and `80`-slot KV ring (`>= 72 + 4`).
- **17 embedded SPIR-V shaders** ([shaders/](shaders/)): `rvq_sum_embed`, `causal_conv1d` (dense + depthwise + dilated), `ring_update`, `causal_conv_transpose1d` (1-pass gather + carry), `snake_beta_pcm`, `layernorm`, `gelu`, `rmsnorm`, `rmsnorm_q8_1`, `quantize_q8_1`, `linear_q8_0`, `linear_f32`, `linear_f16`, `rope_kv_ring`, `sliding_attn`, `swiglu`, `elem_add`.
  - Workgroup axis `.x` carries `t` / `r` (`> 65,535` safe for `dec.4` at `122,880` samples) and `.y` carries channel tiles.
- **`src/wav_wasapi.odin`**: Deterministic `24 kHz` mono `s16le` WAV writer plus optional `--play` native Windows WASAPI shared-mode playback.

## Verification Gates (`BA1-G1` .. `BA1-G6`)

Build, shader validation, tests, PE stack check, static hygiene scan, and double-run determinism:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File "C:\code land\clean-rust\Orraea-Odin\bionic-audio\build-a001.ps1"
```

- **`BA1-G1` Hygiene & Stack:** `PE_STACK_RESERVE = 1,048,576 B` on both `bionic-audio-a001-cli.exe` (`798,208 B`) and `bionic-audio-a001-tests.exe` (`996,864 B`); `0` forbidden calls (`mmap`, `MapViewOfFile`, `CreateFileMapping`, `cooperativeMatrix2`, worker `.exe` spawns); `coop_matrix2 = false`; `validation_errors = 0`.
- **`BA1-G2` Voices:** Strict `BRZV`/`QWNV` roundtrip & negative rejection tests passed; parsed real local `BRZV` (`29650c9f...breeze`, `126` frames) and `QWNV` (`ed74203d...qwen`, `189` frames, `speaker_dim=1024`) with exact BLAKE3-256 filename match.
- **`BA1-G3` Audit:** Deterministic `GGUF-AUDIO-SCHEMA-AUDIT-A001.json` byte-identical across runs.
- **`BA1-G4` Shader Parity (`max |vk - cpu| <= 1e-3`):**
  - `rvq_sum_embed`: `0.000000`
  - `snake_beta`: `0.000001`
  - `pcm16_clamp`: `0` LSB
  - `layernorm`: `0.000000`
  - `gelu`: `0.000000`
  - `rope+sliding_attn (seq=80, win=72)`: `0.000000`
  - `linear_q8_0 (+bias+scale)`: `0.000004`
  - `causal_conv1d` dilated chunked `(3x4)` vs full CPU: `0.000000`
  - `causal_conv_transpose1d` chunked `(3x4)` vs full CPU: `0.000000`
- **`BA1-G5` Real 12Hz Vocoder (`RTX 3080`, `qwen-tokenizer-12hz-Q8_0.gguf`, `64` frames / `122,880` samples = `5.12 s`):**
  - `rms_full = 0.212764`, `rms_streamed = 0.212764`, `non_finite = 0`
  - **Streaming (4-frame) vs. single-pass `SNR = 136.0304 dB`** (gate `>= 40.0 dB`)
  - Vocoder load: `308.825 ms`
  - 4-frame streaming GPU: **`3.5387 ms/frame` (`22.607×` RTF)**; wall: `4.1378 ms/frame` (`19.334×` RTF); warm `100×4f`: `4.1545 ms/frame` (`19.256×` RTF).
  - Stage breakdown across 64 streamed frames (`226.478 ms` total GPU): `dac_blocks` `211.775 ms` (93.5%), `pre_tfm` `6.707 ms`, `upsample` `3.555 ms`, `dac_pre` `3.314 ms`, `dac_post_pcm` `0.681 ms`, `pre_conv` `0.233 ms`, `rvq` `0.213 ms`.
- **`BA1-G6` Zero Warm Allocs & Determinism:** `100` warm `4`-frame chunks recorded `allocs=0`, `leaks=0`, `bad_frees=0`. Double-run CLI produced byte-identical:
  - `BIONIC-AUDIO-A001-RECEIPT.json` (`1,390 B`, SHA-256 `8c8806497c03e080a69e9f098b8acf963584dd0afa83689b2c1cdc3855e5e7ca`)
  - `reconstructed_voice_a001_streamed.wav` (`245,804 B`, SHA-256 `49986d0cad20a9da88b756e172829457e2d6fd509cf2e85d6ad07f56bef8507a`)
  - `GGUF-AUDIO-SCHEMA-AUDIT-A001.json` (`73,643 B`, SHA-256 `608d48321f8d0ca7edfa0889bddf5e9da1d6deec269688ad0e1a8028e99f72f6`)

## Step 2 & Step 3 Handoff Notes

- **Play the reconstructed voice locally:** `G:\bionic-audio-a001-target\bionic-audio-a001-cli.exe --play` (or add `--breeze-voice` to test the real `.breeze` `BRZV` voice).
- **Step 2 (`bionic-audio-a002` — Qwen3-TTS 0.6B Base):** Pair `qwen-talker-0.6b-base-Q8_0.gguf` (`28L` Qwen3 talker `hidden=1024, ffn=3072, heads=16/8, hd=128, M-RoPE [24,20,20]` + `5L` Code Predictor × 15 steps) directly with this vocoder and `QWNV` speaker/ICL codes.
- **Step 3 (`bionic-audio-a003` — Bionic Breeze 2):** Add the `26L` T5Gemma2 bidirectional text encoder + `12L` Depth Decoder + optional batch=2 CFG and add a tensor-name alias + `Q8_0` `vq_proj` quantize path to reuse this exact vocoder on `breeze-tts-2-q8_0.gguf`.
- **Optional optimization:** `dac_blocks` dominates `93.5%` of vocoder GPU time (`211.8 ms` / `64` frames); cooperative-matrix / tiled Conv1d & ConvTranspose1d would push RTF past `60–100×` if ever needed.

---

## Step 2 (`bionic-audio-a002`): Live End-to-End Qwen3-TTS 0.6B Base (Raw Vulkan 1.3)

> **Status (`bionic-audio-a002`):** Proposed Step 2 milestone (`HOLD`, AI-only review). All `a001` sources, shaders, `.spv` binaries, `build-a001.ps1`, and `G:\bionic-audio-a001-target\*` receipts remain preserved untouched.

Pairs `C:\phoenix-tts\qwen3-tts-0.6b\qwen-talker-0.6b-base-Q8_0.gguf` (`28L` Talker + `5L × 15` Code Predictor, `632,026,240 B` uploaded into one `DEVICE_LOCAL` slab; `spk_enc.*` skipped; `330.6 MB` `talker.text_embd.weight` streamed per-row from disk via `OVERLAPPED ReadFile`) with `a001`'s `12Hz` streaming Vulkan vocoder on the **same `vk.Device`/queue** — zero `phoenix-qwen-worker.exe`, zero CUDA/ONNX DLLs, zero `mmap`, `coop_matrix2 = false`.

### New Files (`a002`)

- **`shaders/{silu, embed_q8_0, sample_gpu}.{comp,spv}`** — 3 new validated Vulkan 1.3 SPIR-V compute shaders (`#load` embedded via `src/qwen_tts_shaders.odin`, leaving `src/shaders.odin` untouched).
- **`src/qwen_tts_tokenizer.odin`** — Zero-`mmap` GGUF-native GPT-2/Qwen3 ByteLevel BPE tokenizer (`151,676` vocab, `151,291` merges, single-digit `\p{N}` matching `qwentts.cpp/src/bpe.h`) + exact dual-track ICL prompt builder (`role[3] + codec_left[6] + T_icl[1+ref_T]`, fail-closed `ctx <= 1280`).
- **`src/qwen_tts_sampler.odin`** — Zero-alloc deterministic sampler (`apply_suppress` `[2048, 3072)` keeping `codec_eos = 2150`, HF repetition penalty `1.05`, `temperature`, `top_k`, `top_p`, SplitMix64 `u01_from_seed` shared with `sample_gpu.comp`).
- **`src/qwen_tts_cpu_ref.odin`** — Pure `f32` CPU reference (plus `Q8_1`-activation CPU mirror to isolate shader error from `dp4a` activation quantization).
- **`src/qwen_tts_talker_vulkan.odin`** — Shared-device Talker (`28L`) + single-submit Code Predictor (`5L × 15` steps + GPU sampling) feeding every `4` frames (`320 ms`) straight into `vocoder_decode_chunk` with `0` warm host heap allocations.
- **`src/bionic_audio_a002_test.odin`**, **`cli-a002/main.odin`**, **`build-a002.ps1`**.

### Build & Run

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File "C:\code land\clean-rust\Orraea-Odin\bionic-audio\build-a002.ps1"
```

Interactive WASAPI audition (not executed in headless verification):

```powershell
G:\bionic-audio-a002-target\bionic-audio-a002-cli.exe --text "Hello from raw Vulkan." --voice "<path.qwen>" --seed 42 --out "G:\bionic-audio-a002-target\audition.wav" --play
```

### Verification Gates (`BA2-G1` .. `BA2-G6`)

- **`BA2-G1` Custody, Hygiene & Stack:** Preserved `a001` receipt (`8c880649...5e7ca`) and schema audit (`608d4832...f72f6`) verified pre/post; `9/9` inherited `a001` tests + `6/6` new `a002` tests (`15/15` total in `10.92 s`, `-define:ODIN_TEST_THREADS=1`); `PE_STACK_RESERVE = 1,048,576 B` on both `bionic-audio-a002-cli.exe` (`851,968 B`) and `bionic-audio-a002-tests.exe` (`1,299,968 B`); `0` forbidden calls; `0` Vulkan validation errors; `coop_matrix2_enabled = false`.
- **`BA2-G2` Tokenizer & ICL Framing:** Loaded `151,676` vocab / `151,291` merges from GGUF, exact roundtrip across ASCII/contractions/digits/punctuation/specials, verified audited special token IDs (`im_start=151644`, `im_end=151645`, `tts_pad=151671`, `tts_bos=151672`, `tts_eos=151673`, `codec_pad=2148`, `codec_bos=2149`, `codec_eos=2150`, `english=2050`), `t_ctx=199 <= 1280`, fail-closed on `max_ctx=32`.
- **`BA2-G3` Talker & Code Predictor Parity (honest `dp4a` vs `f32` breakdown):**
  - `text_proj` 2-layer MLP vs pure `f32`: `max_abs = 0.000348` (`<= 1e-3`), `4/4` top-1 match, `0` NaN/Inf.
  - Talker `blk.0` (QK-Norm + NeoX RoPE + GQA 16/8 + SwiGLU): vs `Q8_1`-act CPU mirror `max_abs = 0.000000`; vs pure `f32` `max_abs = 0.016257` (`cos = 0.999989`), exact top-1 match (`49 == 49`).
  - Code Predictor `5L + lm_head.0`: isolated L0 probes `rmsnorm_max = 1.43e-6`, `q_proj_vs_q8 = 0.001497` (1-ULP `inversesqrt` tie flip in `Q8_1`); full 5L vs pure `f32` `max_abs = 0.445746` (`cos = 0.998652`), vs `Q8_1`-act CPU mirror `max_abs = 0.590487` (`cos = 0.997986`), exact top-1 match (`cpu_top = 672 == gpu_top = 672 == c1 = 672`).
- **`BA2-G4` Live End-to-End Speech (`QWNV` `ed74203d...qwen`, `seed=42`, `chunk=4`):**
  - Sentence: `"The glass remembers every path the light has taken, and returns it without a single lost note."`
  - Terminated cleanly on `codec_eos = 2150`: **`83` frames (`159,360` samples = `6.64 s`)**, `rms = 0.191013`, `peak = 0.957396`, `clipped = 0.0000%`, `zcr = 0.121938`, `non_finite = 0`.
  - 0.25 s RMS envelope shows natural two-clause English cadence (`0.000` lead-in, `0.073–0.322` clause 1, `0.003` comma pause, `0.029–0.268` clause 2, `0.001` EOS decay). *(AI-only objective metrics; human listening check recommended for final subjective intelligibility.)*
- **`BA2-G5` Zero Warm Frame Allocs & Latency (`RTX 3080`, `TIMING-SIDECAR-A002.json`):**
  - Tracking allocator across entire synthesis loop (Talker + `15×` Code Predictor + `4`-frame streaming vocoder): **`allocs = 0`**, **`leaks = 0`**, **`bad_frees = 0`**.
  - Final run timings: `load = 1,070.1 ms`, `prefill = 69.5 ms`, `ttfa = 200.2 ms`, `total = 2,996.5 ms` (**`2.22×` e2e RTF**; prior pass `2,726.6 ms` = `2.44×` RTF), `talker_gpu = 4.41 ms/f` (`wall = 7.24 ms/f`), `code_pred_gpu = 13.64 ms/f` (`wall = 23.22 ms/f`), `vocoder_gpu = 3.72 ms/f` (`wall = 4.26 ms/f`), `host_sample = 0.11 ms/f`, `peak_working_set = 192.11 MiB`.
- **`BA2-G6` Double-Run Determinism (byte-identical):**
  - `BIONIC-AUDIO-A002-RECEIPT.json` (`1,569 B`, SHA-256 `6846091a74e091b60620569814d57f0b3145f6807de592182fd0785fc240d4f4`)
  - `generated_codes_a002.bin` (`5,312 B`, SHA-256 `64375c6338d3d3c6710804671ec8df6fd5b98037c5a55d6fda1af6cdb837948e`)
  - `qwen3_tts_live_a002.wav` (`318,764 B`, SHA-256 `248348e89621598c81d7b6e9dc46b301e813fe279c23cf079e2869bda41af02b`)

---

## Step 3 (`bionic-audio-a003`): Live End-to-End Bionic Breeze 2 (Raw Vulkan 1.3)

> **Status (`bionic-audio-a003`):** Proposed Step 3 milestone (`HOLD`, AI-only review). All `a001` and `a002` sources, shaders, `.spv` binaries, build scripts, and `G:\bionic-audio-a00{1,2}-target\*` receipts remain preserved untouched. Both `phoenix-qwen-worker.exe` (`a002`) and `phoenix-breeze-voices-worker.exe` (`a003`) now have native pure-Odin raw-Vulkan replacements.

Loads `C:\phoenix-tts\breeze-native-20260906\breeze-tts-2-q8_0.gguf` (`3,568,844,480 B`, single-file including bundled `codec.d*` 12Hz vocoder) onto the **same `vk.Device`/queue** — zero `phoenix-breeze-voices-worker.exe`, zero CUDA/ONNX DLLs, zero `mmap`, `coop_matrix2 = false`. Uploads `2,800,782,848 B` (4 slabs `<= 1 GiB`: `TE`, `BB0`, `BB1`, `DD`) plus `317,507,332 B` bundled codec while streaming `te.token_embd.weight` (`320.9 MB`) and reference `audio_embd` rows via Windows `OVERLAPPED ReadFile` (`peakWS = 299.9 MiB`).

### Ground-Truth Architecture (Verified vs. `breeze-native-20260906/source/src/*`)

- **All norms (incl. `te.*`)** are standard `rms_norm(x, w, eps)` (NO `1.0 + w` offset).
- **Tokenizer (`breeze-bpe`):** `262,158` vocab, `514,906` merges, `24` specials (`[S0]=262146..[S9]=262155`, `<ins_bos>=262156`, `<ins_eos>=262157`, `<|AUDIO|>=262144`, `<|audio_eos|>=262145`), `U+2581` space marker, `<0x00>..<0xFF>` byte fallback.
- **T5Gemma2 Text Encoder (`26L`):** `hidden=1152, ffn=6912, heads=4/1, hd=256, eps=1e-6`, `emb_scale=33.941124`, pre+post RMSNorm, QK-Norm, `GeGLU` (`ggml_gelu` tanh-approx), full layers `{5,11,17,23}` (`theta=1e6, freq_scale=0.125`), sliding layers `theta=1e4, win=512`, `te.output_norm -> te.proj [1152,2048]`.
- **Backbone (`28L`) + Depth Decoder (`12L x 15`):** Backbone `2048/6144, 16/8, hd=128, eps=1e-6, theta=1e6`, QK-Norm, SwiGLU, `bb_eos=2051` (`[2048,2051)` suppressed); Depth `1024/8192, 8/2, hd=128, eps=1e-5, theta=500000`, NO QK-Norm, Llama3 `freq_factors` RoPE, `F32 dd.codebooks_head [15,2051,1024]`, fused GPU CFG sampling (`cfg_scale == 1.0` single-branch or `cfg_scale > 1.0` dual-branch).
- **Bundled Codec Adapter (`src/breeze_codec_adapter.odin`):** Reuses `a001`'s untouched `Vocoder_Engine` across all `253` `codec.d*` tensors (lossless `Q8_0->F32` on the two `codec.dq.*.out_proj.weight` tensors; GGML `[C, K]` -> `[C, K]` row-major transpose on `codec.dup.*.dw.weight`).

### New Files (`a003`)

- **`shaders/{geglu, rope_ext_ring, bidir_attn, breeze_sample_cfg}.{comp,spv}`** — 4 validated Vulkan 1.3 SPIR-V shaders (`#load` embedded via `src/breeze_shaders.odin`; `a001`/`a002` `.spv` untouched).
- **`src/breeze_codec_adapter.odin`**, **`src/breeze_tokenizer.odin`**, **`src/breeze_cpu_ref.odin`**, **`src/breeze_engine_vulkan.odin`**.
- **`src/bionic_audio_a003_test.odin`**, **`cli-a003/main.odin`**, **`build-a003.ps1`**.

### Build & Run

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File "C:\code land\clean-rust\Orraea-Odin\bionic-audio\build-a003.ps1"
```

Interactive WASAPI audition (not executed in headless verification):

```powershell
G:\bionic-audio-a003-target\bionic-audio-a003-cli.exe --mode clone --text "Hello from Bionic Breeze 2." --voice "<path.breeze>" --cfg 1.0 --seed 42 --out "G:\bionic-audio-a003-target\clone.wav" --play
G:\bionic-audio-a003-target\bionic-audio-a003-cli.exe --mode design --text "Hello from Bionic Breeze 2." --instruction "A warm, steady, clear narrator voice with natural pacing." --cfg 2.0 --seed 42 --out "G:\bionic-audio-a003-target\design.wav" --play
```

### Verification Gates (`BA3-G1` .. `BA3-G6`)

- **`BA3-G1` Custody, Hygiene & Stack:** Preserved `a001` receipt (`8c880649...5e7ca`), `a001` schema audit (`608d4832...f72f6`), and `a002` receipt (`6846091a...d4f4`) verified pre/post; `15/15` inherited tests + `6/6` new `a003` tests (**`21/21` passed in `39.80 s`**, `-define:ODIN_TEST_THREADS=1`); `PE_STACK_RESERVE = 1,048,576 B` on both `bionic-audio-a003-cli.exe` (`882,176 B`) and `bionic-audio-a003-tests.exe` (`1,523,200 B`); `0` forbidden calls; `0` Vulkan validation errors; `coop_matrix2_enabled = false`.
- **`BA3-G2` Breeze Tokenizer & Bundled Codec:** Exact `262,158` vocab / `514,906` merges / `24` specials (`[S0]=262146`, `<ins_bos>=262156`, `<ins_eos>=262157`), exact roundtrip encode/decode; real local `BRZV` voice (`29650c9f...breeze`, `64` frames) reconstructed via Breeze 2's bundled `codec.d*` (`302.80 MiB`): **`SNR = 132.2558 dB`** (gate `>= 40.0 dB`), `rms = 0.1172`, `peak = 0.6574`, `clip = 0.000%`.
- **`BA3-G3` CPU `f32` & `Q8_1`-Mirror Parity:**
  - Isolated primitives: `geglu = 0.000000`, `bidir_attn` (windowed & full) `= 0.000000`.
  - T5Gemma2 `te.blk.0` (sliding): vs `f32` `0.930618` (`cos = 0.999981`), vs `Q8_1` `0.416222` (`cos = 0.999994`).
  - T5Gemma2 `te.blk.5` (full, `fs=0.125`): vs `f32` `4.468658` (`cos = 0.999918`), vs `Q8_1` `1.745285` (`cos = 0.999985`). *(Norm weights mean `+7..+9` amplify absolute residual scale; cosine holds `> 0.9999`.)*
  - Backbone `bb.blk.0`: vs `f32` `0.035038` (`cos = 0.999973`), vs `Q8_1` `0.000608` (`cos = 1.000000`), top-1 `1886 == 1886`.
  - Depth Decoder `12L + dd.codebooks_head[0]`: vs `f32` `0.255676` (`cos = 0.999538`), vs `Q8_1` `0.205373` (`cos = 0.999463`), top-1 `884 == 884 == 884`.
- **`BA3-G4` Live End-to-End Synthesis (`seed=42`, `chunk=4`, `RTX 3080`):**
  - **Mode A (`BRZV` clone, `cfg=1.0`):** `61` frames (`4.88 s`), `eos=true` (`2051`), `rms=0.065616`, `peak=0.581625`, `clip=0.0000%`, `zcr=0.137227`, `non_finite=0`. Natural cadence with `0.004` comma pause.
  - **Mode B (voice design, `cfg=1.0`):** `67` frames (`5.36 s`), `eos=true` (`2051`), `rms=0.095315`, `peak=0.503887`, `clip=0.0000%`, `zcr=0.130473`, `non_finite=0`.
  - **Guided `CFG=2.0` probe (`max_frames=32`):** `32` frames (`2.56 s`), `rms=0.095942`, `peak=0.506642`, `clip=0.0000%`, `non_finite=0`, `logit_max_diff = 0.339747` (unit test `prefill diff = 0.7964`). *(AI-only objective metrics; human listening check recommended for final subjective intelligibility.)*
- **`BA3-G5` Zero Warm Frame Allocs & Latency (`TIMING-SIDECAR-A003.json`, `1,539 B`):**
  - Tracking allocator across synthesis loop in all three modes + dedicated test: **`allocs = 0`**, **`leaks = 0`**, **`bad_frees = 0`**.
  - `load = 2,569.1 ms`, `peak_working_set = 299.89 MiB`.
  - Mode A clone (`cfg=1.0`): `enc = 120.9 ms`, `pf = 229.9 ms`, `ttfa = 555.6 ms`, `total = 3,539.0 ms` (**`1.38×` e2e RTF**), `bb_gpu = 8.73 ms/f` (includes prefill), `dd_gpu = 22.51 ms/f` (`wall = 39.63 ms/f`), `voc_gpu = 3.57 ms/f`.
  - Mode B design (`cfg=1.0`): `enc = 31.4 ms`, `pf = 44.5 ms`, `ttfa = 278.4 ms`, `total = 3,518.6 ms` (**`1.52×` e2e RTF**), `bb_gpu = 4.52 ms/f` (includes prefill), `dd_gpu = 22.86 ms/f` (`wall = 39.74 ms/f`), `voc_gpu = 3.59 ms/f`.
  - `CFG=2.0` probe: `enc = 52.1 ms`, `pf = 71.2 ms`, `ttfa = 472.1 ms`, `total = 2,931.1 ms` (**`0.87×` e2e RTF**), `bb_gpu = 9.21 ms/f` (includes prefill), `dd_gpu = 36.61 ms/f` (`wall = 69.60 ms/f`), `voc_gpu = 3.55 ms/f`.
  - *(Note: `depth_wall - depth_gpu` is `~17–33 ms/f` of Vulkan command-buffer recording overhead over `12L x 15 = 180` layers; secondary command buffer / dispatch fusion is an obvious future speedup for `CFG >= 2.0` real-time headroom.)*
- **`BA3-G6` Double-Run Determinism (all 7 outputs byte-identical):**
  - `BIONIC-AUDIO-A003-RECEIPT.json` (`3,114 B`, SHA-256 `1b8a654103f37c0d3bd3879d0f9889ec0b4f183709b9ae36c0f0204e1ec59790`)
  - `breeze2_clone_a003.wav` (`234,284 B`, SHA-256 `f52aff60244bb7f833acacfc1b897a289afb16fcbea9e424322e4c1dfef9472d`)
  - `breeze2_clone_codes_a003.bin` (`3,904 B`, SHA-256 `06f1ddf0ec8e32c8552d63e86e0f8b143f08897849dcf664a5a97eb1874efff8`)
  - `breeze2_design_a003.wav` (`257,324 B`, SHA-256 `b53317b21ea5ca0a479f1c3557c76205cf511c8b7fe8f6bb0c4bbe9a011003b7`)
  - `breeze2_design_codes_a003.bin` (`4,288 B`, SHA-256 `9dd77b53f12041c6c013f9849732aad66efc0482f82222d9fe6f0fea038b629a`)
  - `breeze2_cfg2_probe_a003.wav` (`122,924 B`, SHA-256 `fd863ad79d7efc646a050ef96ddaaa8b497e9323c3bf20675c94b61434912a9d`)
  - `breeze2_cfg2_codes_a003.bin` (`2,048 B`, SHA-256 `fb97b8c826042632d40315a1b347929cf3e5b4b4fdb6a6a2671185d74f49aeeb`)
