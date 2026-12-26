# GRANULARIA-A001 · Inspection and Cleanup Receipt

**Campaign:** `physis-mycelium-v01` · **Attempt:** `granularia-a001` · **Authority:** `proposed` / `HOLD` / `ai_only_self_audit`

- **Custody:** Strictly standalone under `Orraea-Odin/granularia-a001/`; `071-physis`, `physis-a002..a004`, and frozen `tomographia-a001` remain 100% untouched.
- **Independent Verification:** `verify_gr1.py` independently re-implemented scalar integer 3×3 diffusion AND exact rational `fractions.Fraction` linear diffusion, confirming exact bit-for-bit match on both the `G1` robust XOR witness (`z=[0,4,4,0]`, `Gamma_int=-8`, `Gamma_rat=0`) and the `G2` acquired XOR witness (`z=[0,1,1,-1]`).
- **Hygiene & Determinism:** `float_hits=0 do_hits=0 src_div_hits=0 src_mod_hits=0`; `neg_clamps=0`; `det_ok=true` (`0x075a96e1f7375c27`); `GRANULARIA_A001_ORACLE_OK=True`.
