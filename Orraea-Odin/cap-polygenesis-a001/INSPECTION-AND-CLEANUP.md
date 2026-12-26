# CAP-POLYGENESIS-a001 · Mandatory Inspection & Cleanup Receipt

**Campaign:** `cap-polygenesis-a001`  
**Policy:** `AGENTS.md` Mandatory · Inspect & Clean Up (Preflight, Post-Implementation, Engineering Cleanup & Final Adversarial Self-Review)  
**Standing:** `proposed` · **Qualification:** `HOLD` · **Review:** `ai_only_self_audit`

---

## 1. What Was Inspected

1. **Frozen Donor Source Code (actual `.odin` & `.py`, not summaries):**
   - `cap-frozen/src/{cap_types,cap_kernels,cap_scenarios}.odin`, `cap-frozen/oracles/verify_cap.py`
   - `cap-a002/src/{cap2_types,cap2_kernels,cap2_test}.odin`
   - `cbwa-v2/src/continuation_envelope.odin`
   - `credit/src/crd_kernels.odin`
   - `alkahest-symbiosis-a017/`, `alkahest-allostery-a020/`, `alkahest-allostery-a020-r2/`
   - Searched disk and ORRÆNIX R02 archive for Pylara's CAP V4 dual-pool file (confirmed absent).
2. **All 5 Newly Authored Odin Source Files (`cap-polygenesis-a001/src/*.odin`):**
   - Execution paths of `poly_observe_online`, `poly_try_crystallize`, `poly_tx_apply_factors`, `poly_cbwa_seal_and_reopen`, `poly_measure_susceptibility`, `poly_select_causal_objective`, `poly_joint_pair_opt_omega_a`, `run_poly_preflight`, and `run_reference_reactor`.
3. **Independent Python Oracle & Raw Measurements:**
   - Bit-exact world generation parity (`verify_polygenesis.py` vs 6 exported native JSON fixtures), static hygiene regex scan (`0` floats, `0` `do`, `0` scenario leaks), conservation telemetry (`0` drifts across `156,606` transactions), live donor call counts, and 129-file SHA-256 donor custody baseline.

---

## 2. Defects Discovered During Inspection & Execution

1. **Inherited Privileged Scenario Leakage (`cap-frozen/src/cap_scenarios.odin:293`):** `allow_partial := sc == .S3_OVERLAPPING_RANK3` injected ground-truth habitat identity into the learner.
2. **Inherited Silent Residual Clamping & Unchecked `E` Writes (`cap-frozen/src/cap_kernels.odin:171,785`):** Updates were silently clamped to `±256` and sparse `E` capacity errors discarded.
3. **Inherited 16-bit Counter Wrap Risk (`cap-frozen`):** `tick` and `next_fac_id` used `u16` (wrapping at `65,535`).
4. **Inherited Column-Blinding Split-Hash Aliasing (`poly_split_half`):** The 1-multiply split hash aliased rows `0..3` identically and mapped columns `b = 3, 10, 15` 100% into `Omega_B` (`0/16` in `Omega_A`), blinding discovery on 3/16 of all columns!
5. **Missing Out-of-Sample Binomial Coherence Gate on Pair Coalitions (HC0):** Caused `2/8` false noise births on `S2` in Preflight `G10`.
6. **Algebraic Rank-1 Collapse in Initial `H19` Fixture (HC0):** Flipping only `u_bits` without `v_bits` collapsed `f0 + f1` to a rank-1 $4\times 16$ block instead of a genuine rank-2 opposing-cancellation pair.
7. **Small-Support Gaussian Underestimation (HC0.5):** `d^2 >= 15 * tot_b` rejected pure $14/14$ small local blocks ($p = 2^{-14}$), causing `G12` to miss the $8\times 8$ local block on `H18`.
8. **Unscaled Crystallization Cadence at $N=128$ (HC1):** Fixed `cryst_interval = 48` caused 256 crystallization calls per `H08` trial (~20 s/trial).
9. **Static `OBJ_ADAPTIVE_AUTO` Tracking Bug & Fixed Trim Clipping on `H14` (HC1):** Comparing identical `l1b` across 5 objectives prevented switching, and fixed `trim = 10` clipped true `scale = 37` factors in `H14`.
10. **Heterogeneous-Dimension Selection Distortion in `select_frozen_roster` (HC1):** Raw cell-weighted `un_sum / un_n` weighted `H08_N128` (`12,288` test cells) 192× heavier than `S1` (`64` test cells).

---

## 3. What Was Repaired, Removed, or Consolidated

- **Repaired all 10 defects above** cleanly in `poly_types.odin`, `poly_worlds.odin`, `poly_kernels.odin`, and `poly_reactor.odin` (verified by `15/15` preflight + `6/6` bit-exact Python world parity + `ORACLE-VERIFY.json`).
- **Removed** all temporary `[G11 DIAG]` diagnostic prints and disposable DEV hillclimb scratch directories (`C:\orraea-odin-target\cap-polygenesis-a001\scratch_hc1`, `scratch_hc2`) after recording their metrics in `HILLCLIMB-GENEALOGY.md`.
- **Preserved** all 129 frozen donor files completely untouched (`0/0/0`).

---

## 4. What Mathematics or Interfaces Changed

- Replaced 1-multiply `poly_split_half` with a full 3-round SplitMix64 avalanche hash.
- Added exact 4-state coupled alternating pair optimization + integer 2×2 Cramer's rule joint scale solve + 3-pass bipartite nonzero closure seeding (`CAP-POLY`).
- Upgraded `poly_coherence_gate_b` to exact $d^2 \ge 15\,\text{tot}_B$ plus exact small-support pure binomial tail (`11/11`, `13/14`) applied uniformly to singles and coalitions.
- Added live `cbwa-v2` `Revision_Capable_Crystal` binary serializer/deserializer (`poly_serialize_state` / `poly_cbwa_seal_and_reopen`) and 10-category memory accounting (`poly_mem_accounting`).
- Switched DEV roster selection to exact integer Equal-Habitat-Weighted Macro MAE.

---

## 5. Experiments Re-Run & Verified After Final Code State

- Rebuilt binary cleanly (`660,992 B`, SHA-256 `ed2355fee70da2a125a6f729cfed7992248d6bb5e3624edf27c518bc5a1b1511`) with `-o:speed -microarch:native -vet -vet-nil-deref -vet-uninitialized -warnings-as-errors`.
- Executed 15/15 causal preflight (`PREFLIGHT-RECEIPT.json`).
- Executed full **606,766 ms (600 s target)** 5-phase Reference Reactor (`50,676` trials, `85,079,449` observations, `156,606` transactions, `0` drifts).
- Executed independent Python oracle (`verify_polygenesis.py --mode=full`): **ALL PASS**.

---

## 6. Adversarial Self-Review — What Remains Unresolved (Honest Disclosure)

No unresolved defect is silently classified as closed:
1. **`CAP-POLY` vs `CAP-TOPO` preemption on `H19`/`H07`/`H16` (NR-03):** On blind holdout, `Greedy_Single` (with `CAP-TOPO`) beat `Champ0` on `H19` (`0.000` vs `0.612`), `H07` (`0.444` vs `1.119`), and `H16` (`0.075` vs `0.462`) because `CAP-POLY` occasionally committed a noisy global pair before `CAP-TOPO` could extract cleaner local blocks.
2. **Weak secondary `scale=1` recall under `±9` exceptions (NR-02):** `Champ0` (`Clipped_Huber`) scored `0.859` on `S1` vs `cap-frozen 0.000` and `Greedy 0.551` (trade-off for `0 / 3,413` false noise births and global Huber robustness on `H14`/`H11`).
3. **Unidentifiable equivalence-class extrapolation (`H26`, NR-01):** All factor learners extrapolate into unobserved zero cross-quadrants (`3.733` MAE vs `Direct_Sparse 0.000`); explicit abstention on unobserved off-diagonal blocks remains open for future research.
4. **Over-capacity slot contention (`H24`, NR-05):** `3.043` MAE under 8 planted laws when active slots are capped.
5. **External CAP V4 donor file (NR-07):** Absent from repository and R02 archive; dual-pool implementation is native to `cap-polygenesis-a001`.
6. **Review level:** `ai_only_self_audit`; scientific qualification remains **`HOLD`**.
