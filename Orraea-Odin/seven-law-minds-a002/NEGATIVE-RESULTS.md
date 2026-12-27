# SEVEN-LAW-MINDS-A002 — Negative Results & Open Architectural Boundaries

- **Campaign:** `seven-law-minds-v01` · **Attempt:** `a002`
- **Standing:** `proposed` · **Scientific Qualification:** `HOLD` · **Review:** `ai_only_self_audit`

## 1. Honest Remaining Boundaries

1. **Multi-Channel World Coupling (Symbolic vs. Binary):**
   - World $W$ shares one regime clock ($A_1 \to B \to A_2$), one `run_organism(cfg)` loop, and one held-out test set for `CREDIT-LAW` Shapley attribution, but exposes a symbolic integer channel (`Y_sym`, read by `FORAGE`/`ACT`/`CREDIT`) alongside a coupled 3-wire parity channel (`Y_bin`, read by `GLASSWING`/`MIMESIS`/`CBWA`/`EYE`). Unifying them further so `GLASSWING` also learns directly from `FORAGE-LAW`'s probe stream (or vice versa) without blowing `FORAGE-LAW`'s 128-probe budget remains an open design seam.
2. **Process-Boundary Handoff to `QUANTUM MIND EYE`:**
   - Unlike `a001` (where the Eye ran a standalone self-check), `a002` genuinely passes the organism's **live Mimesis-extracted GF(2) equations and regime history tags** via `handoff_eqs.txt` into `slm2_eye_a002.exe`, which actively diagnoses the organism's Regime $A$ (`Classical_Consistent`), Mixed $A+B$ untagged (`Impossible_Tapestry_Certified`), and Mixed $A+B$ tagged (`Hidden_History_Stratified`). However, it still executes across a serialized file boundary rather than inside one Odin link unit because frozen `orraea-eyes/wave2_bedrock/` vendors duplicate package names (`cbwa_v2`, `mnemosyne_bc01`, `dragonfly_spanner`, `kitsune_trace`).
3. **Sample-Coverage Sensitivity of `FORAGE-LAW → ACT-LAW` Coupling (Observed During Audit):**
   - When `FORAGE-LAW`'s hypothesis pool only varied on one branch (`x0 >= 2`) or had `min_clean_coords <= 40` on a 48-pin pool, `FORAGE-LAW`'s cost-minimax picker concentrated probes on the high-signal branch, leaving `ACT-LAW` without enough holdout points on `x0 < 2` to pass its 32-bit MDL gate (`unseen L1 = 150..369`). Reaching `0` unseen L1 required both-branch hypothesis competition and `min_clean_coords = 52` on a 64-pin pool.
4. **Vault Arming & Swap-Threshold Sensitivity in `PHX_WingV3` (Observed During Audit):**
   - `PHX_WingV3` requires BOTH contexts (`c in {0, 1}`) to reach `commit_at = 96` before arming its shift detector and Vault, and requires a shift exceeding `abrupt_thresh4 = 34` bits over 4 ticks (`> 8.5` bits/tick). A single-context stream or an 8-bit partial flip failed to trigger Vault archiving (`vh = 0`, `B = 0`) until `c = t & 1` and a 12-bit Regime-$B$ flip were used.
   - Even with Vault ON, the mandatory 32-tick exact Vault verification window bounds first-256-tick resurrection accuracy to `863 pm` (`221/256`, vs `589 pm` with Vault OFF).
5. **Linear-Only GF(2) Extraction from `MIMESIS`:**
   - `extract_linear_gf2_from_mask` extracts degree-1 affine parity constraints from `MIMESIS` `.FORMULAS` masks; quadratic/bent ANF terms (degree $\ge 2$) cannot be expressed as linear `CBWA-V2` XOR equations without auxiliary linearization variables.

## 2. Scope Limits

- Single deterministic world family and seed stream (`ai_only_self_audit`, qualification **`HOLD`**).
