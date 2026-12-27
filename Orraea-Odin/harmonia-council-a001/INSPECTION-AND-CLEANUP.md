# INSPECTION-AND-CLEANUP — `harmonia-council-a001`

**Standing:** `proposed` · **`HOLD`** · Review: `ai_only_self_audit` · Novelty: `unassessed`

## What Was Inspected

- **All sealed donors untouched:** `harmonia`, `harmonia-a002`, `harmonia-invents-a001`, `harmonia-lack-a001`, `harmonia-friends-a001`, `harmonia-trio-a001`, `ferryman`, `prismatic`, `phantomwing-a003`, `orraea-eyes`, `spectre`, `phase-warper-tile`, `blastema-a002`, `cbwa-v2`, `morphogenesis-relevance-a002`.
- **Namespace collision seam discovered:** `orraea-eyes/quantum_mind_ocellus/src` imports vendored `wave2_bedrock/{cbwa-v2,dragonfly-spanner,kitsune-trace,mnemosyne-bc01}`, which collide in Odin package namespace with top-level copies imported live by `prismatic/src`. Resolved cleanly without modifying any donor via `src/qm_clifford_adapter.odin` (mirroring `quantum_mind_ocellus/v2/quantum_mind_v2.odin` lines 16–160, SHA-256 `5b269c9a90711374383e8e9e7ace8537e7fca364107fdabc16e37250aec8b45b`).
- **Real execution path verified:** Every council organ executes live computation; `COUNCIL_CLAD` (`K=2`) physically cuts off all 5 lanes (`rx_valid = 0.00/5`) and returns exact `organs` baseline (`27.3% == 27.3%`), proving zero backdoor teleportation around `M2_Gel`.
- **Zero floats / zero `do`:** Static scan on `src/*.odin` verified (`STATIC_SCAN_HITS=0`).

## Defects Discovered & Repaired

1. **`count_right_pw` / `count_right_split` tail-slice overflow:** On `switch calm-leak-lot`, initial 1-life probe scored all `1,024` ticks and multiplied by `norm_scale = 2` (`1874/1024`), caught immediately by `oracles/verify_council.py`. Fixed by threading `tail_from` into both helpers.
2. **`PLUS_PW` clobbering working `BASE`:** Initial 1-life probe compared `PW` fresh voice error against raw `stretch[1]`, causing regressions on `leaking` (`95.9 -> 88.9`), `by lot` (`79.5 -> 69.2`), and `by lot then leaking` (`84.6 -> 78.7`). Fixed by comparing against `base.idea`'s *dressed* `stretch[1]` with a `5%` margin requirement.
3. **Weak `quadratic crosstalk` recovery:** Added `pw_pick_quad_kernel` (5 compact local degree-2 Boolean kernels evaluated strictly by unsupervised voice distance + fresh validation), lifting `quadratic crosstalk` from `44.2%` to **`67.1%` (`+23.95 pp`, `t = +8.91`)**.
4. **CBWA 2-window hysteresis test:** Aligned `test_cbwa_guard_and_rent_eviction` to `cbwa-v2`'s actual `negative_window_run >= 2` contract instead of assuming 1-tick eviction.

## Verification Executed

- **Unit tests (`tests/council_test.odin`):** `6/6` pass (`1.24 ms`, `0` leaks).
- **Full evaluation (`396` lives, `22` tiles × `9` worlds × `2` lives):** exit `0`, `77.8 s` on `8` threads.
- **Python oracle (`oracles/verify_council.py`):** `HARMONIA_COUNCIL_A001_ORACLE_OK=true rows=396` (`sp_nviol == 0`, `gel_max_ledger_err == 0`, `FLAT_CLAD_rxv == 0`, `COUNCIL_CLAD == organs`, `asked <= 8` on all rows).
- **Determinism (`parity_1life.csv` vs rows `0..197`):** verified via `DUAL_RUN_PARITY`.

## Remaining Unresolved Limits

1. `PLUS_QM` (`-0.23 ± 0.16 pp`) and `PLUS_SP` (`-0.04 ± 0.07 pp`) did not beat `FRIENDS_BASE` on accuracy in this crucible (kept honestly as neutral/negative ablations).
2. `pw_flat` WHT noise flag triggered `0/44` times on `a foreign tongue`.
3. `by lot then checkered` improved `+9.39 pp` (`17.7 -> 27.1%`) but remains well below `told` (`96.2%`).
4. `switch calm-leak-lot` improved `+37.62 pp` (`11.9 -> 49.5%`) but remains limited by remaining `ALLOWED = 8` question budget after the calm phase and `512`-tick head buffer.
5. `wave2_bedrock` vendored copies duplicate top-level Odin packages; a repo-level unification is out of scope here.
6. No human adjudication, Lean proof, or literature comparison performed (`HOLD`).
