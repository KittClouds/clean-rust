# ABLATION-AND-RESCUE-LEDGER · FIREFLY X (`SBP-08 Stage D2`)

Oracle rescue is segregated (`deployable=False`) and explicitly contrasted against unrescued ablations and sham metadata strip.

| Condition | Norm Utility | Notes |
| --- | ---: | --- |
| `full` | +0.0833 | Intact `ID-RES -> AUTH-REV -> FEAS-GATE` |
| `sham_ablation` (`STRIP_IRREL_HEADER`) | +0.0833 | Exact parity with `full` (`0.0000` causal delta) |
| `ablate_auth` | -0.1667 | Dropping authority lets stale proposals commit -> severe harm |
| `ablate_feas` | -0.1667 | Dropping feasibility admits infeasible proposals -> harm |
| `oracle_rescue_on_auth_ablation` (`deployable=False`) | +0.0833 | Ground-truth rescue restores utility, proving causal role of lost state |
