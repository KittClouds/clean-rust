# TWINTSUGI-BEAM-A001 · Inspection and Cleanup Receipt

Mandatory receipt per repository `AGENTS.md`.

## 1. What Was Inspected
- Preflight math verification of Hamming `[6, 3, 3]` syndromes, Extended Hamming `[8, 4, 4]` SEC-DED parity, and the Discrete Maximum Principle for diffusive GMN pools.
- Live direct imports of unmodified `gmn-a001/src` (and transitively `cap-hildi-ex-nihilo-a001/src`, `tilewires/src`) — zero modifications to any frozen donor.
- Audited `src/tt1_core.odin`, `src/tt1_beam.odin`, `tests/tt1_test.odin`, `cli/main.odin`, `oracles/verify_tt1.py`, and `build_and_run.ps1`.

## 2. Defects Discovered & Repaired
1. **Preflight `%` hygiene catch (`src/tt1_beam.odin`):** Replaced `tick % 6` with subtraction reduction before compiling (`STATIC_SCAN: src_mod_hits=0`).
2. **Real physics catch in `T3` Phase 2:** First test run caught `failover_pk = 0` because idle standby row `9` passively relaxed over `~1,080` living ticks. Ordered CAP `C=G+E` wake/rehydration ahead of failover firing (matching how a real GMN controller wakes a sleeping standby lane on failover weld) and documented the standby relaxation boundary in `NEGATIVE-RESULTS.md`.

## 3. Verification Rerun After Repairs
- Static hygiene scan (`src/*.odin`): `float_hits=0 do_hits=0 src_div_hits=0 src_mod_hits=0`.
- `odin test`: `1/1 PASS` (`19.70 ms`), `0` memory leaks.
- Release build (`twintsugi_beam_a001.exe`, `455,680` B): clean, zero warnings.
- Dual-run determinism: `run1 == run2` excluding `elapsed_ms`, `origin_root = 0x999f22ee03a7a520` (`6 ms`, `1.175M` ops).
- Dual conservation: `max_lerr = 0`, `neg_clamps = 0`, `cap_drifts = 0`.
- Oracle (`oracles/verify_tt1.py`): `TT1_A001_ORACLE_OK = true` (`6/6` checks).

## 4. What Remains Unresolved
- Dynamic online delay-learning (automatically discovering hop-delay vector `Δt_i` from boundary round-trip echo times rather than pre-known hop lengths) and 3D `4×4×4` 6-port beamforming remain open for `twintsugi-beam-a002`.
- Qualification remains **`HOLD`** (`ai_only_self_audit`).
