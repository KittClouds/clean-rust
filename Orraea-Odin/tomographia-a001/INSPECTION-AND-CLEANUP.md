# TOMOGRAPHIA-A001 · Inspection and Cleanup Receipt

**Campaign:** `physis-mycelium-v01` · **Attempt:** `tomographia-a001` · **Authority:** `proposed` / `HOLD` / `ai_only_self_audit`

- **Custody:** Created strictly standalone under `Orraea-Odin/tomographia-a001/`; `071-physis` (`a001`) and `physis-a002..a004` preserved 100% untouched.
- **Observation Separation Audit:** Confirmed `T0`/`T1` aggregate spectroscopy (`silent_unit_relax_curve`) is strictly isolated from `T2`/`T3` boundary-only probing (`boundary_probe`), which reads ONLY perimeter cells (`r in {0,7}` or `c in {0,7}`) and never accesses `(kh, kv)`.
- **Repairs & Refinements:**
  1. Calibrated `boundary_probe` from `A0 = 192` (decayed to 0 at distance 7) to `A0 = 512` with perimeter readout, exposing both `96/96` adaptive frozen recovery and the living-medium measurement-disturbance collapse (`96/96 → 48/96`, `L2_quad 46/50 → 12/50`).
  2. Adjusted `T4`'s `8×8` `COLLISIO` target from distance 6 (`64p`) to distance 4 (`(1,1)->(3,3)` and `(1,0)->(3,2)`), revealing `TERO_FLUX`'s all-or-nothing silent-collision gate (`64p → 4–5p`).
  3. Updated `verify_tm1.py` to test real invariants without inflating `T2`'s honest `30/60` `L3` result.
- **Verification:** `float_hits=0 do_hits=0 src_div_hits=0 src_mod_hits=0`; `neg_clamps=0`; `det_ok=true` (`0x4314d833b82e36be`); `TOMOGRAPHIA_A001_ORACLE_OK=True`.
