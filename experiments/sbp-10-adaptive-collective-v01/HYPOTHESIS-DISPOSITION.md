# HYPOTHESIS-DISPOSITION · FIREFLY XII (`SBP-10`)

| ID | Hypothesis | Disposition | Evidence |
| --- | --- | --- | --- |
| `XII-R1` | Conservation of functional distinctions | **SUPPORTED** | Verified across `A1..A4`: lossless `4`-mode round-trip (`0` violations), unrecoverable `(0,1)/(1,0)` sum collapse (`0.50` err), `16/16` conservative vs `4/16` optimistic containment, and safe rollback. |
| `XII-R2` | Collective instability | **SUPPORTED** | Verified across `B1..B4`: `rho(A)=rho(B)=0.5` yet `rho(BA)=1.45710678` (`26.5498` `T=16`), dwell `tau*=5.0284`, coupled positive feedback (`rho=1.20` -> `35.42`), and delay=8 oscillations. |
| `XII-R3` | Collective resource regulation | **SUPPORTED** | Verified across `C1..C5`: fixed priority starves `R1` (`0/100`), uncoordinated collides (`1.00`), mutual deferral deadlocks (`0/100`), EDF/RR eliminate starvation (`1.0000` worst-role in skewed demand). |
| `XII-R4` | Organizational economy | **SUPPORTED (NEGATIVE FOR ADAPTATION HERE)** | `Stage D & F2`: because `M2_grouped_cow` covers dense+fault phases cleanly without migration/EMA ramp-up penalties, net adaptive gain does NOT clear complete costs (`+2.82` regret in `D`, `-5.20%` in `F2`). |
| `XII-R5` | Adaptive dependency grouping | **SUPPORTED (SCOPED)** | Exact `Var(N) = p(1-p) sum k_j^2` verified across `k in {1,2,4,8}` (`D3`); grouping `k=2` (`M2`) cuts fault loss sharply relative to single shared `M1`, while dynamic regrouping stays bounded by migration overlap caps. |
| `XII-R6` | Adaptive diagnosis | **SUPPORTED** | `Stage E`: `0.9781` public diagnostic accuracy (`8` categories); `E2` proves mode switch gives `0.0000` conflict-cliff improvement while probe raises coverage `0.6471->0.9640`; `2x2` `E11` shows `+0.0392` joint / `+0.0117` interaction. |
| `XII-R7` | Integrated collective regulation (`CCOR` Gate `6D`) | **REJECTED AGAINST STRONGEST FIXED+INQUIRY (NULL VALID)** | `CCOR_candidate` (`0.07759`) fails `>= 10%` & `>= 0.02` gain gate (`-5.20%` vs `fixed_plus_inquiry` `0.07375`), ties `simple_adaptive_plus_inquiry` (`0.07753`) with `66%` fewer switches (`8.44` vs `25.08`), and preserves stationary guard (`6F=True`). |
