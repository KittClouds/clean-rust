# AETHER-MNEMOSYNE · `aether-mnemosyne-a001` Baseline Fairness Audit

Authority: `proposed` · Qualification: `HOLD` · Review: `ai_only`.

- **Exact capacity strength of `Σ0` KV logged honestly:** At `N <= 32` static exact-key lookup (`d = 64`), `Σ0` Packed KV achieves `100.00%` (`8,192/8,192` → `32,768/32,768`), beating `Σ1` (`92.06%` at `N=32`) and `Σ1+` (`93.07%` at `N=32`). `Σ1+`/`Σ3`/`Σ4` win specifically on **capacity saturation (`N=48`)**, **contradictory overwrite**, **structured zero-shot generalization (`Σ3`)**, **compositional operators (`Σ4A`)**, and **multi-hop noisy recall with abstention (`Σ4B`)**.
- **No ground-truth peeking:** Runtime stopping checks in `am_witness.odin` inspect only `am_mean_abs_q4` and `(prev1, prev2)` cycle equality. `V2-I` `LOO` selector inspects only the `4` training pairs.
- **Held-out confirmation:** `tri_hop` (`500/640/800`) was validated on `128` fresh unseen seeds (`20000..20127`, `512` valid + `512` bogus), separate from the `32` charter seeds (`9000..9031`).
- **Timing quarantine:** All microsecond timings reside solely in `AM-A001-TIMING-SIDECAR.json`.
