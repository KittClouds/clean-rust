# SEVEN-LAW-MINDS-A001 — Negative Results & Honest Boundaries

- **Campaign:** `seven-law-minds-v01` · **Attempt:** `a001`
- **Standing:** `proposed` · **Scientific Qualification:** `HOLD` · **Review:** `ai_only_self_audit`

## 1. Honest Cross-Organ Boundaries Verified in Live Execution

1. **Symbolic Transmutation Ceiling (`R03`, `R10 · W5`):**
   - `ACT-LAW.transmute_table` cleanly compresses 1D piecewise-linear/step tables emitted by `MIMESIS` (`R02`: `1` exact law, `res=0`), **but honestly refuses** (`ok=false, status=OK_REFUSED_NOISE`) when handed either a converged `GLASSWING` 2-input XOR table (`R03`) or a 6-wire bent function table (`R10 · W5`). Boolean XOR and quadratic bent functions lie outside `ACT-LAW`'s 1D `C0/C1/C2/C3` 2-law table grammar.
2. **Non-Invertible Commuting Ambiguity Under `STAGE_CLAMP` (`R10 · W3` audit finding):**
   - During self-audit of `R10 · W3`, corrupting stage 0's *additive* offset before `STAGE_CLAMP` caused `CREDIT-LAW.selective_target_prop_localize_and_repair` to return `OK_CONTESTED (2)` rather than `OK_REPAIRED (1)` because additive shifts commute with `max(0, x - c)` on unclamped inputs (`x >= 40`), making stage 0 and stage 1 genuinely observationally indistinguishable! Only a non-commuting fault (corrupting stage 0's XOR key `0x2A → 0x55`) restores unique localization (`OK_REPAIRED = 1`). Meanwhile, `strict_reversible_target_prop` always fails closed (`REFUSED_NON_INVERT = 4`) on any pipeline containing `STAGE_CLAMP`.
3. **Training-Split Identifiability in `CREDIT-LAW` Compound Repair (`R05` audit finding):**
   - When `CREDIT-LAW.localize_and_repair_graph_compound` ran on points where even training rows only sampled even `x` values, boundary thresholds `bnd = 1` and `bnd = 2` tied on training loss (`0`), leaving `l1 = 15` on odd holdout rows (`114 → 15`). Exact `0` holdout repair (`176 → 0`) requires training rows to cover the candidate boundary coordinates.
4. **Odin Link-Unit Seam for `eye_10_quantum_mind` (`wave2_bedrock` duplicate packages):**
   - `orraea-eyes/wave2_bedrock/` vendors duplicate copies of `package cbwa_v2`, `mnemosyne_bc01`, `dragonfly_spanner`, and `kitsune_trace`. To preserve zero donor modifications, `eye_10_quantum_mind` executes live in companion binary `slm_eye_a001.exe` and is cross-verified against top-level `cbwa-v2` by the independent Python oracle.
5. **Noisy Training Window Variance (`R07`):**
   - On seed `907` under `12.5%` label noise, `PHX_WingV3` scored `914 pm` during the final 256 noisy ticks (not `1,000 pm` live), even though its converged snapshot already contained the exact `0`-mistake XOR circuit extracted by `MIMESIS`.

## 2. Scope Limits

- Synthetic symbolic, Boolean, reversible-pipeline, and Peres-Mermin workloads; `ai_only_self_audit`; qualification remains **`HOLD`**.
