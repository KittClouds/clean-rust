# FROZEN-PYTHON-SEEKER-UNI-FANG-VICTY-a001 — Bit-Exact Pure-Python Freeze & Parity Report

- **Campaign:** `ginger-kitsune-odin-lab-v01` / `frozen-python-seeker-uni-fang-victy-a001`
- **Authority:** `proposed` · **Scientific qualification:** `HOLD` · **Review:** `ai_only_self_audit`
- **Frozen Odin Roots:** `FROZEN_PRE ok mallabor=10 ml2=9 fang=15 uni=8 victy=8` · `FROZEN_POST ok` (zero mutations)
- **Python Hygiene:** `FP_HYGIENE float_hits=0 sibling_tile_imports=0` (stdlib only, no `random`/`float`/`math`, run with `python -I -B`, zero `__pycache__` files)
- **Ocellus ABI slots used:** `0` (`Cold-H` ABI `0x00020500`)
- **Exporter Binary:** `C:/orraea-odin-target/frozen-python/export_fixtures.exe` (`566,272` B, SHA-256 `510dcccd2718f5de9e47423b5180091533d4591d8d89510279ffd92d50b1e799`)
- **Determinism:** `FP_DET_OK` (`RUN-01 == RUN-02`, `FROZEN-PY-PARITY-RECEIPT.json` SHA-256 `dd6ddbc7cae9307c7eef2c334c8d76559099ba7301b0d80b59b4561deca64aa2`)

## Parity Gates (Lockstep Against Odin Binary Fixtures)

| Frozen Python Copy | Mirror Source | Episodes | Ticks Checked | Tick Mismatches | Ablation / Alerts / Mobius | Verdict |
| --- | --- | :---: | :---: | :---: | --- | :---: |
| **`seeker/`** | `mallabor/src` (`a001`) | `38/38` | `1,679` | `0` | Mother SHA `e1adacbf…` exact | **PASS** |
| **`uni/`** | `uni/` (`a001`) | `38/38` | `1,679` | `0` | `calls=[1679,1679,1679,1679]`, `cost=[1679,0,0,0]`, `alerts=0`, `abl_mm=0`, `I(W3,W1)=+29` | **PASS** |
| **`fang/`** | `fang-of-victory/` (`ml2`) | `30/30` | `4,846` | `0` | `cold-h-capsule/` byte-exact copy; `prev_internal_contra` masked (not in `ml2`) | **PASS** |
| **`victy/`** | `victy/` (`a001`) | `30/30` | `4,846` | `0` | `calls=[4846,4846,4846,4846]`, `cost=[4846,0,874,0]`, `alerts=874`, `abl_mm=0`, `I(W3,W1)=+29` | **PASS** |

- **Fixtures:**
  - `parity/fixtures/seeker_uni_fixture.bin`: `78,420` B, SHA-256 `fe2632f189e9ee2b7d9a72f60d96d6e77b80b53e424e845309cf307410629130`
  - `parity/fixtures/fang_victy_fixture.bin`: `226,644` B, SHA-256 `596706c1a665206eeb2a2791dee181271f2e6ba1e013d59fb22b9cdae38648b7`
- **Cross-Language `Cold-H` (`0x00020500`) Byte-Exact Check:**
  - `seeker`, `uni`, `fang`, and `victy` Python writers produce `gen_0000.cold_H.bin` and `MANIFEST.active` **byte-identical** to Odin's `w3_cold_write` and frozen `fang-of-victory/cold-h-capsule/` (`capsule_sha256 = c09e55a550b36ca6a2792b0af1eda0909c23fed1f4ced63fa47dc3fd55be58a5`).
  - Odin `uni_tiled_seeker_a001.exe --cold-verify` accepted Python-written `uni_py_cold` (`COLD_VERIFY_OK H=0 inc_r=2 reopen_bytes=0 sha_checks=0 handles=0 digest=c09e55a550b36ca6`).
  - Odin `victy_tiled_fang_a001.exe --cold-verify-dir` accepted Python-written `victy_py_cold` (`COLD_LOAD_OK abi=0x00020500 mother=e1adacbf1109c7b3 capsule=c09e55a550b36ca6`) and rejected byte-flipped `victy_py_corrupt` (`ODIN_VICTY_CORRUPT_PY_REFUSED exit=4`).
  - Python caught both capsule lineage tampering (`tamper_caught=true`) and byte-flip corruption (`python_byteflip_refused=true`).

## Benchmarks (`FROZEN-PY-BENCH.csv`, single-host wall-time)

- `seeker_uni_38eps_plus_abl`: `265,066,100 ns` (`265.07 ms`)
- `fang_victy_30eps_plus_abl`: `352,786,800 ns` (`352.79 ms`)

## Honest Notes & Scope Caveats

- Pure Python `cold_h.py` verifies `gen_0000.cold_H.bin` sequentially in memory rather than using Windows overlapped lazy paging; `reopen_payload_bytes=0`, `reopen_payload_sha_checks=0`, `max_live_handles=0` in `ColdLoadResult` reflect the open-phase ABI contract fields (the real zero-handle lazy open check was executed cross-language by the Odin `uni` and `victy` binaries on the Python-written capsules).
- In `verify_parity.py`, `prev_internal_contra` (byte offset inside the Victy tick record) is masked when checking `fang/` because frozen `mallabor-a002` does not have Victy's internal contradiction-echo state; all other 13 tick fields matched with `0` mismatches across `4,846` ticks.
- `seeker/cold_h.py` is duplicated verbatim into `fang/`, `uni/`, and `victy/` so each frozen package is standalone with zero cross-package imports.
- `W1` regulatory edges remain neutral (`edge_count=0`) inside frozen `uni/` and `victy/`, matching the frozen Odin originals 1:1.
- Exploratory single-host AI-only self-audit; qualification remains `HOLD`.
