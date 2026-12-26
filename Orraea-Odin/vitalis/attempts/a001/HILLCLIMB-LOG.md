# VITALIS · `vitalis-a001` Hill-Climb Log

Authority: `proposed` · Qualification: `HOLD` · Review: `ai_only_self_audit`.

| Step | Change | Measured Result | Disposition |
| --- | --- | --- | --- |
| `VT-PY-R01` | `V8-A` surprise-only regulator (no exploration-yield feedback) | `stable=7007` (`lux=83, p=7`), `switch=4366`, `hidden=4121`, `partial=4714`, `drought=7004` | Superseded — over-explores on calm/unpredictable worlds |
| `VT-PY-R02` | `V8-A` + empirical `expl_gain_ema` feedback (retreats when exploration repeatedly loses, expands on productive surprise) | **`stable=7494` (`+487`, `lux=28, p=24`), `switch=4475` (`+109`), `hidden=4298` (`+177`), `partial=4888` (`+174`), `drought=7421` (`+417`, `5,639` Lux ops)** | **Kept & ported bit-exact to Odin** |
| `VT-PY-R03` | `V8-D` developmental investment gate at `seen_thr = 6` | `recurring_96=+30,208` (`0` false ref), **`transient_8=-14,848` (`512/512` false inv)**, `b_40=+1,536` | Superseded — invests prematurely on transient contexts |
| `VT-PY-R04` | `V8-D` developmental investment gate raised to `seen_thr = 12` | **`recurring_96=+27,136` (`512/512` inv, `0` false ref), `transient_8=0` (`0/512` false inv)**; boundary `b_40=-1,536` | **Kept & ported bit-exact to Odin** (boundary trade-off logged) |
| `VT-OD-R05` | Stage 2 `V9-C` `PRISM` BFS deduplication: 64-bit FNV-1a hash (`seen_st[j] == hh`) → exact structural equality (`cur_p2[j] == np && cur_amp[j] == na`) | `prism_vol_h3` corrected from **`44` → `45`**, matching Python BFS `[1, 5, 16, 45]` and clearing `5/5` Odin tests + `10/10` `verify_vt.py` | **Kept in `vt_aether_gov.odin`** |
