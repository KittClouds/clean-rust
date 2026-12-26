# PHYSIS-A004 · Inspection and Cleanup Receipt

**Campaign:** `ginger-kitsune-odin-lab-v01` · **Attempt:** `physis-a004` · **Authority:** `proposed` / `HOLD` / `ai_only_self_audit`

- **Custody:** Strictly standalone under `Orraea-Odin/physis-a004/`; `071-physis`, `physis-a002`, and `physis-a003` untouched.
- **Repairs & Refinements:**
  1. Replaced per-tick `rx = 1` floor (which erased `A_ONLY_AGED` in 108t) with a 4-tick slow relaxation clock so `A_ONLY_AGED` retained `dK = +674` at exact matched age (`147t`).
  2. Moved probes from distance `6` (`(5,5)` unreachable in 12p) to distance `4` (`(4,4)` diagonal, `(4,3)` L-turn) and distance `3` (`(2,5)`/`(5,2)` straight) inside the carved intersection zone.
  3. Updated `verify_ph4.py` to test first-arrival latency unlock (`pulses_to_hit`), super-additive `I_AB > 0`, power-splitting tax, exact transpose mirror (`mirror_exact_ok`), and positive ghost refraction (`excess_kh > 0`) while documenting the `COLD` vs `A_THEN_B` 12-pulse diffusive-sink duality honestly in `NEGATIVE-RESULTS.md`.
- **Verification:** `float_hits=0 do_hits=0 src_div_hits=0 src_mod_hits=0`; `neg_clamps=0`; `wmid==0 && wend==0` on all 6 arms; `det_ok=true` (`0x674cc3e9de745699`); `PHYSIS_A004_ORACLE_OK=True`.
