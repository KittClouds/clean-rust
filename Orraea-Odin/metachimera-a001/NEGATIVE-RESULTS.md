# METACHIMERA-A001 — Negative Results, Boundaries & Developmental Strikes

This document records honest negative boundaries, limitations, and intermediate failures discovered during development of `METACHIMERA-A001`.

## 1. Confirmed Negative Boundary: `M6` Majority Corruption (`> 50%`)

- When **`9/16` (`56.25%`)** of cellular bytecode programs AND **`9/16`** held-out witness buffers are corrupted simultaneously, the healing-blind 5-peer quorum identifies the **cancer digest** as the local majority.
- Result: Immune recovery fails completely (`final_cancer_cells = 16 / 16`, `final_healthy_cells = 0`), `recovery_succeeded = false`, `false_certification = false`.
- **Implication:** Self-repair strictly depends on a `< 50%` honest local quorum majority; past that threshold, peer voting actively accelerates takeover rather than resisting it.

## 2. Subtlety in `B4_THREE_HAND` (`M4`): Persistent Soliton vs Full `16/16` Takeover

- In `B4_THREE_HAND`, we kept the comparison **strictly symmetric** (giving ALL `16` cells — healthy AND cancer — `max_hands_per_cell = 3`, rather than handicapping healthy cells to `1` hand).
- Under symmetric 3-hand physics on the 16-cell ring with a 2-cell adjacent seed `{5, 6}`:
  - Cancer **never dies** (`b4_cancer_final = 2`, `b4_cancer_peak = 2`) and executes **`96` `INFECT_PEER` writes** (`32×` more than `METACHIMERA`'s `3` writes).
  - However, it behaves as a **travelling 2-cell cancer soliton** orbiting the ring (`{5,6} -> {7,8} -> ...`) rather than expanding to `16/16` saturation.
  - Because the soliton orbits past cell `5` right before tick 16's end-of-tick retention check, `b4_t1_retention_pm` reads `1000` at the tick-16 snapshot even though cancer remains permanently alive and periodically re-infects cell `5`. We report that snapshot value honestly without hiding or re-seeding `B4`.

## 3. Achilles' Heel (`M5`): `NO_RENT` Ablation & Complexity Penalty Interaction

- With unseen-test rent enabled (`rent_enabled = 1`), `METACHIMERA` rejects `13` spurious guard tightenings, quarantines `26` contradictions, admits `0` extra guards, and maintains `1000 pm` clean accuracy under 12% single-tick outlier noise.
- Under the `NO_RENT` ablation (`rent_enabled = 0`), only **`1`** extra guard was memorized (lowering clean accuracy from `1000 pm` to `937 pm = 15/16` contexts) rather than `12`, because the linear complexity edit penalty `c_tg_edit = 4 + 4 * guard_edits` grows to `8` after the first guard, making `QuarantineObs` (`2 + 4*1 = 6`) cheaper thereafter.
- **Implication:** Both mechanisms work together — unseen-holdout rent prevents even the *first* spurious exception guard, while growing `C_edit` bounds worst-case guard memorization.

## 4. Real-Execution Bottlenecks Discovered & Resolved During Build

1. **4-sample cold-start GF(2) aliasing (first run: M1/M2/M3/M4 failed):** Early synthesis triggered at `rn >= 4` picked spurious 6-bit alias masks that collapsed accuracy after warmup (e.g., `B2_FIXED_CLOSED` dropped to `437 pm` on `T1` in `M3`, and `M1` preserved only `2/3` unaffected laws). **Resolution:** Raised `RECENT_CAP` from `8` to `16`, added MDL `popcount6` tie-breaking, required `full_rn >= 14` for cold start and `all_rec_err >= 10` for shift synthesis.
2. **3-peer quorum poisoning (first run: `M4` stayed at `2` cancer cells):** Tracing the actual VM vote tallies showed healthy cell `3` scanning `target = 4` formed the 3-voter quorum `{3(H), 5(C), 6(C)}` and wasted its sole write hand attempting `4 <- 5` (overwriting healthy `4` with cancer `5`!). **Resolution:** Upgraded `vm_quorum_scan` to a strictly healing-blind 5-peer symmetric majority quorum (`>= 3` of `5`), restoring 2-tick healing to `0` cancer cells while leaving `M6` to flip cleanly to `16/16`.
3. **Zero-delta cooperation plateau (second run: `M3` stopped at `A[1][3]=4, A[3][1]=6`):** Once `T3` copied `T1`'s law, subsequent proposals had `err_before == err_after == 0`, giving `sgn(0) = 0` and leaving the cooperative lane in witness-gated mode. **Resolution:** Defined `trust_signal = +1` confirmation when `witness_len > 0 && err_before == 0 && err_after == 0`.
4. **Live-tick ordering in `M4` masking `B3` bleed:** Calling `feed_obs` after `mc_propose_transfer` allowed `B3_NO_MENDING` to re-wake `T1` before `eval_accuracy_pm`, masking its `16` real bleed events. **Resolution:** Moved `feed_obs` before `mc_vm_tick` + `mc_propose_transfer` so end-of-tick `t1_retention_pm` honestly exposes `B3`'s `0 pm` live collapse.
5. **Unwired watchdog summary counters (adversarial audit):** `run_all_crucibles` initially left `total_auth_viols` and `total_mat_viols` at default `0` instead of summing from the per-crucible `Metachimera_Core` instances. **Resolution:** Propagated `auth_subset_violations` and `authority_violations` from every `Metachimera_Core` instance in `M1`–`M6` into `Full_Report`.

## 5. Known Scope Limitations (Not Tested Here)

- Laws are currently restricted to single-atom 6-bit GF(2) affine parity functions (`y = bias + scale * parity(feat & mask)`), not multi-atom compositional trees or continuous functions.
- Cell topology is a single 16-node 1D ring; 2D meshes, dynamic graphs, and sparse asynchronous scheduling are untested.
- `M1`–`M6` use fixed deterministic seeds rather than multi-seed Monte Carlo sweeps (recommended for a follow-on `a002` campaign).
- `M4` cancer uses a single canonical replicating payload; polymorphic / mutating cancer payloads are untested.
