# MYCELIUM-SIGNAL-A001 · Inspection and Cleanup Receipt

Mandatory receipt per repository `AGENTS.md`.

## 1. What Was Inspected
- Preflight read of `mycelium-scale-a001/src/ms1_scale.odin`, `mycelium-scale-a001/RESULTS.md`, `mycelium-scale-a001/NEGATIVE-RESULTS.md`, `physis-a003/RESULTS.md`, `physis-a004/RESULTS.md`, and `tomographia-a001/RESULTS.md`.
- Verified all prior labs remain 100% untouched (standalone greenfield directory `Orraea-Odin/mycelium-signal-a001/`).
- Audited `src/msig_core.odin`, `cli/main.odin`, `tests/msig_test.odin`, `oracles/verify_msig.py`, and `build_and_run.ps1`.

## 2. Defects Discovered & Repaired
1. **Inline modulo placeholder (`src/msig_core.odin`):** Caught `(t % 1) == 0 &&` in `eval_s4_relay` before compiling and removed it cleanly (`STATIC_SCAN: src_mod_hits=0`).
2. **Array capacity mismatch (`src/msig_core.odin`):** Caught `s1: [105]S1_Row` before compiling (`3 * 3 * 5 * 7 = 315`) and updated to `[315]S1_Row`.
3. **Under-powered initial `S3` (`d=10, cap=240`) and `S5b` (`d=8, cap=240`) regimes:** Refined to `d=6, cap=512` (still equal `E_in=2,048`) to expose nonzero cladding efficiency curves and `k_bulk=16` adjacent-lane coupling; documented the initial deadzones honestly in `NEGATIVE-RESULTS.md`.
4. **Extended `S5a` `T_bit` sweep:** Added `48, 64` so the entire passive vs active-reset `BER=0/15` transition is visible (`T_bit=32` passive, `T_bit=24` active reset).
5. **Terminology check (`S5c`):** Clarified in `RESULTS.md` and `NEGATIVE-RESULTS.md` that `carve_ok` checks arrival at `col 8` during Phase 1 whereas warm `fwd` probes `(4,3)->(4,7)` (`4` hops).

## 3. Verification Rerun After Repairs
- Static hygiene scan: `float_hits=0 do_hits=0 src_div_hits=0 src_mod_hits=0`.
- `odin test`: `1/1 PASS` (`323.28 ms`), `0` memory leaks.
- Release build (`mycelium_signal_a001.exe`, `422,400` B): clean, zero warnings.
- Dual-run determinism: `run1 == run2` excluding `elapsed_ms`, `origin_root = 0xbe4c15826519feb3`.
- Oracle (`oracles/verify_msig.py`): `MYCELIUM_SIGNAL_A001_ORACLE_OK = true`, `400/400` ledger rows `lerr = 0`, `recheck_errors = 0`, `neg_clamps = 0`, `7/7` trap checks passed.

## 4. What Remains Unresolved
- `S5b` showed `rx_B = 0` everywhere (no finite BER crosstalk curve yet); measuring non-zero crosstalk requires a higher-energy/lower-damping bulk regime in `a002`.
- `S5a` `eye_open = +1` at `E_per_bit = 128`; higher-energy eye diagrams and differential/bipolar signaling remain open for `a002`.
- Qualification remains **`HOLD`** (`ai_only_self_audit`).
