# `HOLOTSUGI-AEGIS` (`a001`) — Inspection & Cleanup Receipt

## What Was Inspected
- **Predecessor family (100% read-only, untouched):** `holotsugi/src/sheet.odin`, `holotsugi/src/mend.odin`, `holotsugi/README.md`, `holotsugi-qst/src/body.odin`, `holotsugi-scale/src/grid.odin`, `holotsugi-scale/src/measure.odin`, `holotsugi-scale/README.md`.
- **Live read-only donors (100% untouched):** `walshveil/src` (`wv.fwht_column`), `boundary/src` (`bnd.bnd_kerdock_build_gen`, `bnd.bnd_kerdock_coset_mask`, `bnd.bnd_walsh_mask`), Odin stdlib `core:crypto/sha2` (`init_256`, `update`, `final`).
- **Self-code (`holotsugi-aegis/src/*.odin`, `cli/main.odin`, `oracles/verify_aegis.py`, `build.ps1`):**
  - `STATIC_SCAN float_hits=0 do_hits=0 src_div_hits=0 src_mod_hits=0`.
  - Zero warm heap allocations in `src/*.odin` (all `64 KiB` sheets and `Mend_Scratch` caller/static owned; tests allocate via `new`+`defer free` under `mem.Tracking_Allocator` with `0` leaks).
  - Zero oracle leakage: erased cells are explicitly zeroed in `g_recv` before calling healers; adversarial `45,568`-bit swaps and `131,071`-bit pushes are real corrupted sheets passed through the exact production readers.
  - `3/3` unit tests passed in `12.18 ms` (`0` leaks, bounds ON, strict vet, `-warnings-as-errors`).
  - Dual-pass determinism: `run1 == run2` SHA-256 `47b0fa80766d75e299f2120c74c5003a68feb01807ec6d307d5e3e2e0d19848f` (`3,829 B`, `6.996 s`), `final_receipt_root = 0x17105bfb504fc5a4`.
  - Independent Python 3 stdlib oracle: **`AEGIS_ORACLE_OK=True passed=11/11 failed=[]`** (bit-exact `SHA-256`, `1024 × 512` Rule-150 closure, `RM(1,10)` & `Kerdock K(10)` word-0 parity, zero false fills, zero seal/mixed/Kerdock miscorrections).

## Defects Discovered & Repaired
1. Three unused-variable vet warnings (`bits` import, `bchk`, `erased_in`) removed cleanly.
2. Moved `lost_copy: Sheet_1024` out of `mend_grad_dyadic` local stack into `Mend_Scratch.aux_lost` to guarantee zero large stack frames.
3. `aegis_test.odin` initially shared global `t_s1`/`t_scratch` across 3 parallel `odin test` threads, causing cross-thread data races; isolated each test with its own `new`+`defer free` buffers (`3/3` passed in `12.18 ms`, `0` leaks).
4. Upgraded `KERDOCK_TOP_K` from `8 → 32` and added explicit `miscorr_40pct` tracking (`3/4` rescued, `1/4` cleanly refused `.REFUSED_AMBIGUOUS`, `0` silent miscorrections).

## Unresolved / Follow-Up
- Multi-row candidate seeding for `KERDOCK_20` Stage 2 to lift `40%` rescue from `3/4 → 4/4`.
- Constant-rate `Expander-Tsugi` prototype for arbitrarily large `n >> 64 KiB` sheets where rate `R > 0` must remain constant rather than `2/w`.
- All frozen predecessors and donor trees remain 100% untouched.
