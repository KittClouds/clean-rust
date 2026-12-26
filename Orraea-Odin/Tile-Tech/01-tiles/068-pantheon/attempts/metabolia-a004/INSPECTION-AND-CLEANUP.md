# INSPECTION-AND-CLEANUP · `PANTHEON-METABOLIA-a004` (`VIVARIUM`)

**Campaign:** `pantheon-metabolia` · **Attempt:** `a004`  
**Authority:** `proposed` · **Qualification:** `HOLD` · **Review:** `ai_only_self_audit`

## What Was Inspected
- Prior `metabolia-a003` runtime (`mb3_net.odin`, `mb3_types.odin`, `mb3_coldh.odin`) — confirmed the `addr_{t-1}` stale readout defect, unused `BIT`/`GAIN` receiving paths, overwritten `QST` upstream `WORD` input, and missing `valid_mask`.
- All 12 live donor source packages (`liquid_transducer-a003`, `qst-v3`, `qst/v2`, `synaptogenesis-a002`, `act`, `crossbar`, `chronocyte`, `homeostasis`, `credit`, `holo`, `palindromia`, `walshveil`).
- Complete `metabolia-a004` implementation (`mb4_types.odin`, `mb4_net.odin`, `mb4_coldh.odin`), preflight test suite (`mb4_test.odin`), CLI (`cli/main.odin`), and `VIVARIUM-A004-RESULTS.json`.

## Defects Repaired vs. `metabolia-a003`
1. **Two-phase Query + Adaptation transaction:** Implemented pure read-only `mb4_query_pre(rt, addr, ctx_id, &scratch)` evaluating current `addr_t`/`ctx_id` without consuming `obs_y`, mutating state, advancing clocks, or double-popping delay buffers. Verified byte-identical runtime digest before/after query (`test_pf1_pf2_single_learner_current_address`).
2. **Repaired port contracts:** Added `valid_mask` (absent ≠ zero), repaired `BIT`/`GAIN` consumption in `LST`/`SG2`, repaired `QST2`/`QST3` upstream `WORD` preservation via XOR-blend instead of overwrite.
3. **Expanded to 12 live native donors** (added `QST3`, `SG2`, `ACT`, `XBAR`).
4. **Tarjan SCC cycle detection & real subgraph duplication** preserving internal edges, configs, delays, and ports.
5. **Validated Cold-H (`37,188 B`, `CBWA_ABI_V2_5`):** Explicitly rejects bad magic, incompatible cross-kind state sharing, and corrupted pending signal flags; verified fresh-process 128-tick resumed execution parity.

## Honest Remaining Limitations & Negative Results
- **Selection-vs-confirmation variance:** `Best_Overall` scored `829‰` during single-seed selection vs. `761‰` on untouched 32-seed confirmation (`+19‰` over single-donor `LST = 742‰`, `+129‰` over `QST3 = 632‰`, `+265‰` over `SG2 = 496‰`).
- **Causal sparsity:** In `Best_Overall`, `3/10` nodes were prediction-changing and strictly beneficial (`max_benefit_pm = +257‰`, `0` harmful); `state_changing_nodes` reported `0` because the compact `end_hash` only hashed `rt.slots[0]` (`LST`/`QST3`/`mem_word`/`sg2_sp.cnt`) — downstream-only state mutations in `slots[1..9]` are under-reported by that hash (documented honestly, NOT hidden).
- **Specialist trade-off:** `Best_Abrupt_H2` reached `895‰` on `H2_abrupt` (real 5-node SCC) but collapsed to `296‰` overall (`2` harmful nodes).
- **Hygiene:** `float_hits=0, do_hits=0` in executable `src/*.odin` lines. Frozen donor `cbwa-v2` uses `do`, so `-disallow-do` was omitted globally.
- **Unresolved boundary:** Expand `end_hash` in `mb4_eval_graph` to hash **all** `0..n_nodes-1` slots so `state_changing_nodes` captures every non-slot-0 state mutation.
