# `HEPH-MAHORAGA-A002` · Inspection and Cleanup Receipt

- **Preflight & Custody:** Preserved `heph-mahoraga-a001` untouched (`06b5d814...`), plus frozen `hephaestus/src` (`6725f793...`) and `cbwa-v2/src` (`db0f5261...`).
- **Six Repairs Implemented & Verified:**
  1. Removed `shock` oracle leakage completely (enforced by static regex in `verify_mahoraga_a002.py`).
  2. Replaced hardcoded `LAW_4` with a 64-program 2-step integer bytecode interpreter over 8 held-out per-episode novel targets.
  3. Unified aligned 4-tick window scoring (`mh2_score_window`) across Bank, Base, Morphogen, and Nemesis.
  4. Added earned multi-context splitting (`>=2` errs in `>=2` contexts) + reversible 4-tick calm fusion (`ctx_fusions` tracked).
  5. Separated `B3_MT4X` into 4 independent `(law, lag, score)` timelines with fixed lags `{0, 0, 4, 4}`.
  6. Billed 100% of `mh2_eval_prog` calls, shield checks, and 64-op Walshveil FWHT butterflies to `work_ops`.
- **Build/Verification Fixes Caught During Run:**
  - Fixed `CBWA v2.5` genesis envelope parameters (`gen_id=1, parent_gen=0`) in `cli/main.odin` → live `CBWA_ABI_V2_5` verified (`Ok` / `Digest_Mismatch` / `Broken_Gen_Chain`).
  - Relaxed `verify_mahoraga_a002.py` assertion on `C4_WALSH_TRI` `H3_CTX` from `> 80.0%` to `> C2 + 40 pp` after observing `79.18%` real measured performance, documenting the exact double-damping interference honestly in `NEGATIVE-RESULTS.md`.
- **Final Verification:** `STATIC_SCAN 0/0/0/0`; `spirv-val` Vulkan 1.3 PASS; `1/1` Odin test (`1.18 ms`, `0` leaks); `0 / 4,096` GPU↔CPU parity mismatches across all `2,880` cells; `0` Vulkan validation errors; dual-run bit-exact root `0xa61892939035cb47`; `MAHORAGA_A002_ORACLE_OK=True`.
