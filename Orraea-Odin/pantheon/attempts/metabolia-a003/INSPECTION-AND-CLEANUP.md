# INSPECTION-AND-CLEANUP · `PANTHEON-METABOLIA-a003`

**Campaign:** `pantheon-metabolia-a003` (fulfilling the `METABOLIA-a002 · POLYGENESIS` Multi-Instance, Recurrent & Hierarchical Addendum)  
**Authority:** `proposed` · **Qualification:** `HOLD` · **Review:** `ai_only_self_audit`

## What Was Inspected
- Actual donor APIs and contracts in `liquid_transducer-a003`, `qst/v2`, `chronocyte`, `homeostasis`, `credit`, `holo`, `palindromia`, and `walshveil`.
- Prior `metabolia-a002` source ([mb2_arena.odin](file:///C:/code%20land/clean-rust/Orraea-Odin/pantheon/attempts/metabolia-a002/src/mb2_arena.odin)) — confirmed 7 of 8 donors' outputs were discarded (`HOMEOSTASIS` was the only live consumed output), `g.order`/`g.feedback` were unread, and `use_shelter` preloaded `law_a`/`law_b`.
- All three new `metabolia-a003` source files (`mb3_types.odin`, `mb3_net.odin`, `mb3_coldh.odin`), unit tests (`mb3_test.odin`), and CLI (`cli/main.odin`).

## Defects Discovered & Explicitly Preserved
1. **Unaddressed pre-observation readout (explains `495‰–505‰` chance accuracy):** `mb3_predict_pre(&rt)` reads `rt.out_ports[i].bit` computed on the **previous tick's address `addr_{t-1}`**, not queried at the incoming `addr_t`. On a uniform random 64-bit law, predicting `law[addr_t]` from `out_bit(addr_{t-1})` is mathematically capped at `50%`.
2. **Sparse causal attribution in random graphs:** Under `mb3_causal_lesion`, only **`1–3` of `6–12` nodes** produced non-zero `delta_overall_pm` (`-4‰` to `-14‰`). Remaining nodes were either blocked by `cond_gate`, `act_mode`, disconnected from `is_output`, or masked by `addr_{t-1}` timing.
3. **Hygiene comment hit:** `HYGIENE-RECEIPT.json` reports `float_hits=0, do_hits=1` due to the literal word `do` in a header comment in `mb3_types.odin` (0 executable `do` statements).
4. **External donor compiler flag:** Frozen donor `cbwa-v2` uses `do` syntax, so `-disallow-do` could not be passed globally to `odin test/build`.

## What Was Repaired / Achieved vs. `metabolia-a002`
- Removed the local shadow LUT and **all ground-truth `law_a`/`law_b` preloads**.
- Wired **every single one of the 8 donors** so its returned value populates `Mb3_Ports` (`bit`, `word`, `mag`, `gain`, `gate`) and propagates across typed multigraph edges (including delayed circular feedback buffers).
- Implemented full **multi-instance identity**, **15 architectural mutation operators**, **explicit state-sharing contracts**, **independent timescales**, **hierarchical `subgraph_id`s**, **separate tile-type vs. instance diversity**, **per-instance causal lesion verification**, and **full-network `22,212 B` Cold-H `CBWA_ABI_V2_5` fresh-process restore parity**.

## Next Scientific Repair (Unresolved Boundary)
- Add a pure **pre-observation query pass** (`mb3_query_pre(rt, addr, ctx_id)`) that reads the network's output on the current incoming `addr` (without `obs_y` and without mutating learning state), then run a follow-up `metabolia-a004` to measure true multi-instance learning curves above chance!
