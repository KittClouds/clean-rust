# NEGATIVE & NULL RESULTS LEDGER (`SBP-10R` — Zero Suppression)

| Experiment / Cell | Outcome Type | Exact Reported Result | Why It Matters |
|---|---|---|---|
| `XII Parent Stage F (F2)` | Preserved Gate `6D` Failure | `CCOR 0.07759` vs `fixed+inq 0.07375` (`-5.20%`) | Preserved immutable; proves global-only switching fails under unseen revocations |
| `Stage A insuff_stationary` | Zero Headroom | `H = 0.00000/step (0.0%)` | Fixed optimal baseline equals exact DP `L*` |
| `Stage A insuff_static_hybrid` | Zero Headroom | `H = 0.00000/step (0.0%)` | Properly placed static hybrid leaves zero dynamic headroom |
| `Stage A insuff_low_contrast` | Below Gate Headroom | Exact DP cannot beat `+0.02/step` threshold | Preserved intact as bounded non-viable adaptive cell |
| `Stage C2 fixed_count_uniform` | Null Adaptive Gain | No gain for `cap=1,2` vs `opt_static_hybrid` | Uniform fault distribution removes locality benefit |
| `Stage D public_indistinguishable` | Null Adaptive Gain | `0.05434` vs `0.01456` | Equal public observations force equal causal performance |
| `Stage D rapid_oscillation` | Guard / Bounded Cell | `0.04160` vs `0.01464` | Dwell shorter than migration break-even |
| `Stage E4_shared_global_coupled` | Closure Collapse | `EFO` moves `2048.0 B` == `streaming_global` `2056.5 B` | Star-coupled conflict turns local into global migration |
| `Stage E5_blocked_tight_cap` | Cap-Blocked Adaptive | `efo` blocked=`12.10` | Global/heavy transitions blocked at `1024 B`; preserves service cleanly (`cov=0.7950`) |
