# INSPECTION-AND-CLEANUP · `PANTHEON · MORPHOGEOMETRIA-a001`

**Authority / Qualification / Review:** `proposed` · `HOLD` · `ai_only_self_audit`

## Honest Defects & Caveats Identified (Not Hidden)
1. **`R01_GW_x_PW` evaluation seam:** `mg_run_r01_gw_pw` invoked live `pw.pw_compile_beam` (achieving `11/64` exact zero-error compilations at `width=6`), but its held-out accuracy loop evaluated `target_tt` directly rather than executing `pw_res`'s compiled circuit representation. Therefore **`11/64` exact** is the true reported circuit-compilation result, not `1000‰`.
2. **`INFRASTRUCTURE-FACTORIAL.csv` label bit-order:** `mg_run_8way_factorial` mapped `(m & 4) != 0` → `axon`, `(m & 2) != 0` → `dendrite`, `(m & 1) != 0` → `tubulina`, while `ids` ordered strings LSB-first (`A100` has `axon=false, dendrite=false, tubulina=true`). The boolean columns are ground truth.
3. **`INFRASTRUCTURE-FACTORIAL.csv` synthetic score:** The infrastructure arm `useful_score_pm` measures synthetic delivery/gating reward rather than an end-to-end 56-bit classification task.
4. **Execution budget note:** This bounded first pass ran the complete deterministic 64-seed matrix (`G00..G09`, 10-class symmetry, `R01..R05`, 8-way factorial, Cold-H, Python oracle) in `< 1 s` of native compute rather than burning `4,200 s` of unmotivated wall time. Follow-up `a002` should evaluate the compiled `PW` circuit directly, couple the 8-way factorial to a real classification/recovery habitat, and run the extended `4,200 s` sweep.
5. **Predecessor custody:** `gw-polymer-a001`, `cap-frozen`, `synaptogenesis-frozen`, and all donor trees remain **100% untouched**.
