# CBWA-V2.1 Negative Results & Scope Notes

1. **Fuzz-Caught & Fixed Chain-Tail Auto-Spillover (H5):** Arbitrary DAGs that assign concurrent events to the same `stream_id < 16` violate the chain invariant of prefix-count clocks. `poset_finalize_event` now detects when `chain_tails[stream_id]` is not in `down(ev)` and auto-spills before prefix counting, yielding `0` clock errors across 2,000 posets.
2. **Fuzz-Caught & Fixed #SAT `u_free` Double-Counting (H3):** Branching on single-component CNF formulas originally multiplied by `1 << u_free` at every recursion level. Restricting `1 << u_free` to pure-XOR leaves and multi-component factoring yielded `0/500` mismatches against brute-force enumeration.
3. **Honest T10 Regime-Shift Economics:** In `T10_regime_shift` (where candidate laws 4..7 were admitted at task 0 and went useful only at task 250), `Rent_Gated_CBWA` already evicted stale/unused candidates during `0..249` (`evicted=40`), finishing at `net=4028` (`breakeven=55`) vs `Fixed_Core` `net=2000`, `Equal_Budget_Local` `net=780`, and `Always_On_Learner` `net=-43012`. In regimes where `acq_cost + verify_cost` exceeds reuse horizon `< 55` tasks, `Fixed_Core` remains cheaper.
4. **H4 Radar Scope Boundary:** `Join_Key{scope_or_family_id, parity_bit}` covers same-entity and declared multi-entity rule families at `0.000` distractor FP; undeclared cross-entity pure XOR remains outside linear/family radar scope and belongs to the exact solver.
5. **H2 Precision Advisory:** When condition ratio `kappa > 1e12` (`±10^15` cancellation leaving `0.03125`), Double-Double EFT preserves exact sign and `< 1e-10` relative error while emitting `.Decay_Precision_Degraded`.

## Source SHA-256 Digests
- `src/types.odin`: `41c37b6ea366e76ef67757418ffb5dfb1c20ba5d57bb516a366f584bc11a3ba7` (3871 B)
- `src/provenance.odin`: `5aaa2514c670e46d215e16e0c1116936f18435a9294d5ed06638e2f38842fe6b` (19162 B)
- `src/poset_decay.odin`: `eacb4a811a6a21d11e85d0bbe7ad2cf3ddc704ca1a8a709c29c628fa5b2a4076` (9381 B)
- `src/radar_join.odin`: `4455c14bf7244b505621d9e68f474672e97335a0e121a6f48de25c833625b177` (3000 B)
- `src/laws.odin`: `b3d2c23b98881a375b48082f59b3b9b6265259aba1dec465934a8af70094d31d` (8584 B)
- `src/cbwa_test.odin`: `b26a3392fb9a90593489658623f4031acc6ecc387ee6ce47a6ab51d138c8593d` (29496 B)
- `bench/rent_bench.odin`: `c53a7a6b43b83c6902adc63cd9434ba6c00515b9fb8436b3fe61931684f0491d` (428 B)
