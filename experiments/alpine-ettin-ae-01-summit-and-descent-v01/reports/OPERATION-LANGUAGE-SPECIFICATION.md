# AE-01 Operation Language Specification (L0..L2 & S0 Exact Engine)

**Module:** `src/exact_s0.rs`

## 1. L0: 4! Bijection Version Space & Bayesian Noise Model
- **Exact Hypothesis Space (`L0VersionSpace`):** `u32` 24-bit mask (`0x00FF_FFFF`) over all `4! = 24` bijections (`PERM_24`) mapping 4 nonce verbs to `{COPY, MOVE, SWAP, CLEAR}`.
- **Support Regimes (`SupportStatus`):**
  - `NoSupport`: 0 informative observations (`mask == 0x00FF_FFFF`, uniform `1/24` prior).
  - `Identifiable`: `mask.count_ones() == 1`.
  - `PartialSupport`: `1 < mask.count_ones() < 24`.
  - `AmbiguousSupport`: `mask.count_ones() == 24` with non-discriminating observations.
  - `ConflictingSupport`: `mask == 0` (contradictory lawful observations).
- **Noisy Observation Likelihood (`eps_noise > 0.0`):** Per-slot symmetric flip model with likelihood `(1 - eps_noise)` on matching observed slots and `(eps_noise / 6)` on mismatched observed slots, normalized via log-sum-exp to a 24-way posterior.

## 2. L1 & L2 Composite Operation Language (`VerbProgram`)
- Formal arity: `1..=4` operand slots (`0..arity`).
- Program depth: `1..=4` in primary splits (`AE-TRAIN`, `AE-DEV`, `AE-SELECT`, `AE-CONFIRM`), `5..=8` in `AE-STRESS` (`stress_depth5_8`).
- **Denotational Equivalence Quotient (`ExactProgramEnumerator`):**
  - Breadth-first enumeration by length `1..=max_len` over canonical `FormalOp`s (`Swap(a, b)` normalized with `a < b`).
  - Each candidate program is evaluated across canonical multi-world probes (`[1,2,3,4]`, `[0,1,2,3]`, `[2,0,1,3]`, `[1,1,2,0]`) to produce an exact 64-bit `denotation_hash`.
  - Prefix equivalence classes collapse syntactically distinct programs with identical semantics (e.g., `SWAP(0,1); MOVE(1,2)` == `MOVE(0,2); MOVE(1,0)` = `64` distinct denotations at arity 3, `625` at arity 4).
  - Enforces `search_cap`, recording `candidates_examined`, `distinct_denotations`, `consistent_hypotheses`, `unresolved_budget_hit`, and `underidentified`.

## 3. Exact S0 Lifecycle & Abstention
`ExactS0Machine` implements:
`instantiate -> observe -> acquire -> execute -> inspect_state -> fork -> extract_capsule -> restore_capsule -> resume_acquisition -> reset_episode`
plus `deliver_feedback` for delayed credit (`feedback_delay` in `0, 1, 2, 4, 8`) and `HiddenTruthOracle` as a strictly separated evaluator ceiling helper.
