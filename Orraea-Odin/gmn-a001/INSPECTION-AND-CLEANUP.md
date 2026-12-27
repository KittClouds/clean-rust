# GMN-A001 · Inspection and Cleanup Receipt

Mandatory receipt per repository `AGENTS.md`.

## 1. What Was Inspected
- Preflight read of `tilewires/src/tw_chip.odin`, `tilewires-a002/src/tw2_endpoints.odin`, `tilewires-a002/src/tw2_phase_drc.odin`, `tilewires-a002/RESULTS.md`, and live donor `cap-hildi-ex-nihilo-a001/src`.
- Audited `src/gmn_types.odin`, `src/gmn_pool.odin`, `src/gmn_mesh.odin`, `src/gmn_suite.odin`, `tests/gmn_test.odin`, `cli/main.odin`, `oracles/verify_gmn.py`, and `build_and_run.ps1`.
- Verified live direct imports of unmodified `cap-hildi-ex-nihilo-a001/src` and `tilewires/src` (zero edits to any prior/frozen directory).

## 2. Defects Discovered & Repaired
1. **Removed backup vertical stub leakage (`src/gmn_mesh.odin`):** Caught before first run that carving vertical stubs at TX/RX between primary row `y` and backup row `y+2` would leak primary wave energy into the standby lane. Removed stubs so primary and backup are strictly `K=2`-isolated (`0` crosstalk).
2. **Unused variable (`src/gmn_pool.odin`):** Removed unused `nh` in `gmn_pool_autoscale_2d`.
3. **Real physics seam caught by unit test (`B1` `HYBRID` vs `PHYSIS` stealth):** `gmn_test.odin` caught `b1_pre_cut_scars = 55` on `.HYBRID` (`TERO` flux self-refreshed the carved `K=104` core while leaving `K=2` cladding untouched). Switched `B1` strict stealth pool to `.PHYSIS` (`b1_pre_cut_scars == 0`) and logged the `HYBRID` self-refresh law honestly in `NEGATIVE-RESULTS.md`.
4. **Adversarial audit of `B2` dead-relay failover:** Added explicit assertions on `b2_relay_failovers >= 1` and `b2_relay_autoscales >= 2` in both `gmn_test.odin` and `verify_gmn.py` to prove relay kill `r=12` genuinely stalled `r=6` and triggered autonomous `6 -> 3` bypass (`failovers = 1, autoscales = 2`).

## 3. Verification Rerun After Repairs
- Static hygiene scan (`src/*.odin`): `float_hits=0 do_hits=0 src_div_hits=0 src_mod_hits=0`.
- `odin test`: `2/2 PASS` (`57.39 ms`), `0` memory leaks.
- Release build (`gmn_a001.exe`, `495,616` B): clean, zero warnings (`-vet -vet-nil-deref -vet-uninitialized -warnings-as-errors`).
- Dual-run determinism: `run1 == run2` excluding `elapsed_ms`, `origin_root = 0x6042746d39c720e4` (`11 ms`, `2.54M` ops).
- Dual conservation: `max_lerr = 0`, `neg_clamps = 0`, `total_cap_drifts = 0`.
- Oracle (`oracles/verify_gmn.py`): `GMN_A001_ORACLE_OK = true` (`9/9` checks).

## 4. What Remains Unresolved
- Per-pool independent CAP banks (currently 1 shared `Ex_Canonical_State` per `Gmn_Mesh`) and larger pool dimensions (`32×32`, `8×8×8`) belong in `gmn-a002`.
- Periodic background refresh for idle standby backup lanes in long-lived living pools belongs in `gmn-a002`.
- Qualification remains **`HOLD`** (`ai_only_self_audit`).
