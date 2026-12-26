# DMO-00A Discovered Witnesses

All witnesses were emitted deterministically by `src/witness_search.odin` (`run_witness_discovery(512)`) without hand-crafting the discovered FSMs or destructive probe tables (except `redundant_plasticity` and `beneficial_forgetting`, which cross-reference `M7` and `M9` directly).

| Target | Found | Tested | Key Metric | `dyn` | Seed (hex) | Summary |
|---|---:|---:|---:|---:|---|---|
| `hidden_development` | `true` | `512` | `wit_k = 1` | `4` | `9e3779ba50a67c16` | Same `k=0` output, splits at `k=1` |
| `delayed_divergence` | `true` | `512` | `stab_horizon = 4` | `6` | `850d3ff52d32b830` | All `6` states distinguishable, refinement keeps splitting through `k=4` |
| `incompatible_acq` | `true` | `10` | `wit_k = 2` | `4` | `8ff34786256b6cbe` | Random 2-bit destructive table where `AB` yields `4` classes while `BA` yields `<= 2` |
| `redundant_plasticity` | `true` | `4` | `wit_k = 1` | `2` | `0000000000007777` | `M7` dual-counter control: single deletions `V = 0`, dual deletion `V_u = 3,501,951` |
| `dev_compensation` | `true` | `512` | `wit_k = 1` | `6` | `e6d5c63bade83c1b` | State `1` cannot reach original state `0`, can reach alternative state `4` (`out = 1`) |
| `beneficial_forgetting` | `true` | `7` | `wit_k = 1` | `7` | `0000000000009900` | `M9`: `D1`/`D3`/`D4`/`D6` start at exact `p_0 = 0.5` and beat `D0` on `E_HELDOUT_MIX` (`D5` threshold-blind) |
