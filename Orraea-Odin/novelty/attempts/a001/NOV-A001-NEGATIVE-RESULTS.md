# NOVELTY-CHASSIS-a001 — Negative Results, Defects Caught & Preserved Broken Versions

All defects encountered during engineering and DEV hillclimbing were preserved verbatim under `novelty/experiments/broken_preserved/` and never hidden or overwritten.

## 1. Preserved Broken / Superseded Versions

1. **`v0_bug1_mid_phase_a_crash_skip`** (`experiments/broken_preserved/v0_bug1_mid_phase_a_crash_skip/`):
   - **Defect:** `Crash_Point.Mid_Phase_A` fired on hardcoded topological index `idx == 5` (`.Attention`) after skipping sleeping organs. Under Stage 3 (`.Attention` sleeping), the crash never triggered, leaving `in_transaction == true` and failing `test_nov_zero_warm_alloc_shadow_parity_and_crashes` (`3` assertions).
   - **Fix:** Trigger `Mid_Phase_A` on the first active non-Ocelli organ (`active_seen == 1`).
2. **`v1_bug2_3_translation_dag_and_wake_tx`** (`experiments/broken_preserved/v1_bug2_3_translation_dag_and_wake_tx/`):
   - **Defect #2 (DAG Translation Seam):** `nov_phase_a_start` routed every organ directly from `ocelli_frame` instead of its DAG parent frame (`Synapse -> ACT -> Attention`, `Boundary -> HOLO`, `Glasswing -> Phantomwing`, `DO_CALC -> FORAGE`, `Crossbar -> Homeostasis`), and `NOV_TRANSLATION_RULES` lacked 4 parent->child entries. The immutable translation table properly failed closed on tick 0 (`G7 = false`, `novelty_full exits = 0`).
   - **Defect #3 (XOR Associativity Root Collision):** `orchard_run_wake_progression` used `nov_mix64(seed ~ u64(st), u64(k) + 1)`; because `nov_mix64` begins with `h ~ v`, `(seed ~ 1) ~ 2 == (seed ~ 2) ~ 1` collided on Stage 2 `k=0` and tripped `.Duplicate_Root`.
   - **Fix:** True DAG parent->child frame propagation + 22 immutable translation rules + nested non-associative `nov_mix64(nov_mix64(seed, u64(st) << 32), u64(k) + 1)`.
3. **`v2_interference_and_stale_bias`** (`experiments/broken_preserved/v2_interference_and_stale_bias/`):
   - **Finding (7/7 gates passed, real DEV negative result):** On DEV (`1000..1031`), `ablate_aether_holo` (`6,795` exits) beat `novelty_full` (`6,771` exits) by `+24` exits (and `+77` on retired v2 holdout `20000..20127`) because `Aether` and `HOLO` injected stale pre-switch bias during disputed regime switches, and Stage 5 (`Chronocyte`) showed `-2` causal delta (`58` vs `60`).
   - **Fix & Holdout Discipline:** Retired seeds `20000..20127` permanently; gated `Aether`/`HOLO`/`Chronocyte` recall & decay on calm vs disputed state (`sigma_dispute_score < 2`); evaluated v3 on fresh untouched holdout seeds `30000..30127`.

## 2. Honest Remaining Negative & Economic Findings in Final v3 (`30000..30127`)

- **Metabolic / Translation Overhead vs Simple Baseline:** While `novelty_full` beats `delay_4counter` by `+4,154` holdout exits (`27,602` vs `23,448`, `+32.45 ± 0.90` exits/seed, `128/0/0` W/T/L) and achieves `2,048/2,048` (`100%`) uninformative-twin abstention vs `0/2,048`, its full 22-socket billed DAG costs `806,392` Vitalis units vs `32,768` (`24.6x` higher metabolic spend!).
- **Marginal Cost of `Aether + HOLO` in Orchard:** Although v3 cured interference (`novelty_full` beats `ablate_aether_holo` by `+155` holdout exits: `+1.21 ± 0.25` exits/seed, `81/36/11` W/T/L), keeping `Aether + HOLO` live costs `98,220` additional Vitalis translation units (`~634` units per extra exit). In resource-scarce worlds, sleeping `Aether + HOLO` until multi-regime long-horizon memory is required is economically superior.
- **Stage 2 Frame-Change Abstention:** In `wake_progression`, Stage 2 (`Glasswing+CREDIT+Chronospindle` without `Phase_Warper`) abstained on all `64/64` ticks (`causal_delta = -28` vs Stage 1 raw-cue replay) because `warp_gen` shifted `0 -> 1` at `t=64` and the frame-change guard refused to consume stale-frame memory without certified transport; waking `Phase_Warper` in Stage 3 recovered `+54` exits immediately.
- **No Canonical Birth / Qualification HOLD:** All runs use disposable fixture identities (`is_canonical_birth = false`), `AUTH_STRUCTURAL` remains disabled, and `PROTEUS`/`ONEIROS` remain unpromoted proposed rules in an isolated bank.
