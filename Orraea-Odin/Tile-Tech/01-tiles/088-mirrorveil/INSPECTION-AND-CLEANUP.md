# `MIRRORVEIL-A001` — Inspection & Cleanup Receipt

## What Was Inspected
- **Live read-only donors (100% untouched):** `walshveil/src` (`wv.labels_make`, `wv.holo_frame`, `wv.holo_unpack`), `cap-frozen/src` (`cap.cap_build_world`, `cap.cap_observe_online`, `cap.cap_try_crystallize_step`, `cap.cap_byte_cost`, `cap.cap_snapshot_omega`, `cap.cap_verify_omega`), `prismatic/src` (`pr.observer_init`, `pr.observe`, `pr.par`), `palindromia/src` (`pal.cell_init`, `pal.cell_evolve`, `pal.cell_reverse`, `pal.reverse_planes`, `pal.origin_index_to_planes`, `pal.VAULT_4X4`, `pal.ORIGIN_MASS`).
- **Self-code (`mirrorveil/src/*.odin`, `cli/main.odin`, `oracles/verify_mv.py`):**
  - Confirmed zero oracle access (`pk.is_dup` / `pk.is_poison` used strictly for evaluator tallying, never read by admission or learning!).
  - Confirmed zero floats, zero `do`, zero `/` or `%` operators in `src/*.odin` (`STATIC_SCAN float_hits=0 do_hits=0 src_div_hits=0 src_mod_hits=0`).
  - Confirmed `0` heap allocs, `0` leaks, `0` bad frees (`mem.Tracking_Allocator`, `3/3` tests in `258.9314ms`).
  - Confirmed `0` conservation drifts across ALL `16 × 16 = 256` runs (`conserve_drifts = 0`).
  - Confirmed exact integer parity between Odin `mv_yates_i64` and independent Python `yates_py` across all `16 × 3 = 48` factorial terms!

## Defects Discovered & Repaired
- Zero compile defects, zero runtime defects, zero oracle defects on first execution!
- Adversarial review note logged honestly in `NEGATIVE-RESULTS.md`: `D = PALINDROMIA` is orthogonal to `UnNEEx%`/`UnMAE` (`+0.00 pp`); its `+6.25 pp` `Stellar` contrast comes from the conjunctive `Stellar` metric, while the genuine super-additive learning interaction is **`A × B` (`+36.09 pp` / `-1.692 MAE`)** and **`A × B × C` (`+10.24 pp` / `-0.481 MAE`)**, alongside the negative **`0110(CP)` hallucination amplifier (`+0.891 MAE` worse than `0000`)**.

## Unresolved / Out-of-Scope
- Coupling `PALINDROMIA` directly into `Cap_Omega` / support recovery so `D` also drives `UnNEEx%` non-additively remains an exciting follow-up (`mirrorveil-a002`).
- Frozen/donor trees untouched; zero git commits/pushes; build outputs strictly under `C:\orraea-odin-target\mirrorveil\`.
