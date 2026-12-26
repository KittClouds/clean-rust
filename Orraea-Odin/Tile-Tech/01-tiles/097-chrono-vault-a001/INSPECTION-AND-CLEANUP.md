# `CHRONO-VAULT-A001` — Inspection & Cleanup Receipt

## What Was Inspected
- **Live read-only donors (100% untouched):** `palindromia/src`, `anamnesis_kodi/src`, `tubulina/src`, `tubulina-v2/src`, `entropia/src`, `holotsugi/src`, `hephaestus/src` (`palindromia_rev.spv`), Odin stdlib `core:crypto/sha2`.
- **Self-code (`chrono-vault-a001/src/*.odin`, `cli/main.odin`, `oracles/verify_cv.py`):**
  - `STATIC_SCAN float_hits=0 do_hits=0 src_div_hits=0 src_mod_hits=0` (`cv_sweep.odin`).
  - `1/1` unit test passed in `15.60 ms` (`0` leaks, bounds ON, strict vet, `-warnings-as-errors`).
  - Live RTX 3080 Vulkan (`VK_LAYER_KHRONOS_validation`): **`val_errors = 0`, `live_leaks = 0`, `cpu_gpu_mm = 0`** across `1,048,576` timelines (`134,217,728` transitions at `H = 64`).
  - Dual-pass determinism: `run1 == run2` SHA-256 `bd48779e267bdd9b20cd7a90258be76aa1d5c46c2a13fe52c86d1826b5912a63` (`8,329 B`, `327 ms`), `final_receipt_root = 0xaa58d625ad18b670`.
  - Independent Python 3 oracle: **`CV_ORACLE_OK=True passed=8/8 failed=[]`**.

## Defects Discovered & Repaired
1. Minor signature fixes on first compile (`PAL_RULES`/`PAL_HORIZONS` locals, `_, rc := pal.pal_decode_bounded(...)`, `g.note[10]`, unused `bits` import).
2. Caught a real `defer`-ordering telemetry bug where `rep.live_leaks = ctx.live_device_b + ctx.live_host_b` was sampled **before** `defer heph_buf_destroy` ran (reporting `16,777,280 B` instead of `0`); moved explicit buffer+pipeline destroys before sampling `rep.live_leaks` → verified **`0` bytes leaked**.
3. Scaled Hephaestus GPU sweep up from `262,144 → 1,048,576` parallel timelines (`134.2M` transitions at `H = 64`) in **`2.53–2.55 ms`** with **`0` mismatches**.

## Unresolved / Follow-Up
- Add multi-threaded SIMD CPU timing comparison alongside RTX 3080 Vulkan.
- Frozen predecessors and all donor packages remain 100% untouched.
