# PANTHEON FRONTIER ASCENSION (`pantheon-frontier-ascension-a001`) · NEGATIVE RESULTS & RED-MARKER BOUNDARIES

Every failed gate, regression, negative control, and scope boundary encountered across `F1..F8` is logged first-class below.

---

## 1. Wave I Failed Gates & Negative Findings (`ORACLE-WAVE1.json`, `w1_results.json`)

1. **`F1 M3_CLOCK_VS_BLIND = FAIL` (`m3_blind=1000 pm`, `m3_clock=1000 pm`):**
   - On `A6_GLOBAL_OPZO`'s learned 7-node matrix, a phase-blind readout already matched static separation `1000 pm` across ticks `6..24`, so clocked-phase tracking did not show a causal improvement gap on that metric.
2. **`F1 A7_LOCAL_3FACTOR` Underperforms Control (`2/160` pass `M1`, `a7_vs_ctrl_pm = -172`):**
   - Genuine single-trial local three-factor updates reached only `453 pm` at `t=12` and `312 pm` at `t=24` (`cyc_pm = 25`), losing to row-scrambled control `A10_SCRAMBLED_ROW` (`g24 = 484 pm`).
3. **`F1 A11_RANDOM_SEARCH` Ties `A6_GLOBAL_OPZO` (`160/160`, `cyc_pm = 806 vs 493`):**
   - Under `230,560` batched scalar episodic evaluations over the compact 7-node graph, uniform random sampling discovered cycling matrices at higher cycle frequency than OPZO, showing the scalar reward benchmark does not isolate gradient-free structured guidance from stochastic search at this small search dimension.
4. **`F1 FANO_CYCLIC_21_MIXER` Extinction (`g8=156, g12=0, sep12=0, ext=60`):**
   - Adding cyclic Fano-21 mixing edges destroyed spatial separation past `t=8`.
5. **`F1` Preflight Trajectory Discrepancy (`t=91` vs Prompt's Toy `t=84`):**
   - Exact integer `round_div_nearest_even` discretization on `a001_k` yields `[8192, 5851, 4125, 1973, 262]` (extinct `t=91`) rather than the charter's approximate floating-point estimate `[8192, 5881, 4140, 1990, 218]` (`t=84`). Preserved verbatim; do not alter integer arithmetic to force match.
6. **`F2 XNOR` Acquisition Failure (`0/9` competitors on both `3x3` and `4x4`):**
   - No competitor — including `C4_OPZO_JOINT_UPPER` — acquired `XNOR` under fixed positive-bias firing rules.
7. **`F2 acq4 = FAIL` (`4x4` Lattice `3-PARITY = 6/8`):**
   - Increasing lattice size from `3x3` to `4x4` dropped `C4_OPZO_JOINT_UPPER` from `13/16` (`3-PARITY=8/8`, PASS) to `12/16` (`3-PARITY=6/8`, FAIL).
8. **`F2` Sequential Continual Gates (`seq_fwd=FAIL`, `seq_rev=FAIL`, `seq_chain=FAIL`):**
   - Across `128` sealed seeds, `C8_SEQ_PROTECTED` achieved only `85 pm` (`SEQ_FORWARD`), `7 pm` (`SEQ_REVERSE`), and `23 pm` (`SEQ_CHAIN`, worse than naive `C7` `31 pm`). Even offline joint `C4_OPZO_JOINT_UPPER` achieved only `398 pm`, `328 pm`, and `7 pm` under sequential interference protocols.
9. **`F2 interf = FAIL` (`base = 62 pm`, `q8/q32/q128/s16 = 0 pm`):**
   - Because `f2_run_interference_suite` takes `dev` witnesses saved from `C8_SEQ_PROTECTED` in `SEQ_FORWARD` (`2/32 = 62 pm`), only two seeds entered baseline duality and `0/32` survived `8`/`32`/`128` living-query erosion or `16x` scale shifts (`blind_best = 0`, below the `>= 800 pm` baseline gate).
10. **`F3` Semi-Decohering + Low Threshold Degradation & Negative Physics Bounds:**
    - `(SEMI_DECOHERING, THETA_LO_12)` degrades `E5_ZENO_N` to `F1=892 pm`, `fp=93 pm`, `acc90_pm=484`, `dK=1056`.
    - Under high jitter (`jit=3`), optimal probe count collapses (`star_n` falls from `128` to `8` at clean high-threshold).
    - `E2_CLASSICAL_LOW_HAIR_FAIL` hits `F1=455..487`, demonstrating classical hairline/amplitude blindness.
    - **`quantum_advantage_claimed = false`** (classical integer lattice emulation; no hardware quantum claim).

---

## 2. Wave II Negative Results & Red-Marker Boundaries (`w2_results.json`)

1. **`F4` Braid Memory & Negative Insensitivity Cost (`C8_ANYONICA_FIB2`, `C9_ANYONICA_ISING`):**
   - Despite `942 pm` and `932 pm` noisy-shake performance, braid arms cost `128 B` and `72 B` (vs `3 B` for `C5_Q8_ANCHORED_REF`), exhibit gauge drift (`656`/`726 pm` vs `1000 pm` for `C5`), and fire falsely on negative-control insensitivity checks (`508`/`516 pm` vs invariant `1000 pm` in `C7`).
   - **`fib2_ft_claimed = false`**; `Q8_CONJ` unanchored loses `3/8` states (`505` binary collisions).
2. **`F5` Non-Reversible / Truncated Negative Controls (`M4`, `M5`, `M6`):**
   - Truncated trace (`M4`, `800 B`) collapses monotonically from `500 pm` (`T=16`) to `1 pm` (`T=4096`); forward eligibility (`M5`) and irreversible overwrite (`M6`) score **`0 pm` exact across all horizons** (`mm = 1837..1999`).
3. **`F6` Metamorphosis Red-Marker Limits:**
   - **Reverse-order degradation:** Swapping rule vs data adaptation order drops `T5_CHECKED_ROLLBACK` from `1000 pm` to `750 pm` (`rev_drop = 250 pm`).
   - **Adversary mimic limit:** All `6` arms (`T0..T5`) score `0 pm` against an active structural mimic (`mimic_lim = true`).
   - All unverified/non-commuting transports (`INVALID_CLIP_TRUNCATE`, `CORRUPT_RULE_CHECKSUM`, `UNCHECKED_COUPLED_DRIFT`) fail `h32` (`0/64`) and are rejected.
4. **`F7` Diacrisis Boundaries:**
   - **`D4 T4..T7` Partial Scatter Collision (`500 pm`):** Even the full `P4_FULL_Z4_RM2_REJECT` chiral decoder reaches only `500 pm` across local scatter permutations `T4..T7` under `±8192` port jitter.
   - **`R2 BLIND_ENDO_ONLY` Spurious Lock (`1000 pm`):** Blind endomorphism detection triggers false causal lock (`spurious = 1000 pm` raw vs `1000 pm` covariate mitigation), and `P12_PHASE_JUMP` breaks `MASK_AS_MISSING` (`0 pm`).
   - **`D5` Admissible Overfitting Trap:** Reusing a fixed admissible slice (`FIXED_REUSED_ADM`) inflates validation accuracy by **`249 pm`** (`957 -> 707`).

---

## 3. Wave III Negative Results & Traps (`w3_results.json`)

1. **`F8` Observational Freeloader Trap (`FORKED_FREELOADER`):**
   - Observational leave-one-out scores the freeloading node at `+950 pm` (`loo0 = 1000`) while true Shapley (`-604,800`) and causal intervention (`-120 pm`) prove net harm.
2. **`F8` Exact Shapley Budget Exhaustion:**
   - Computing full `2^7` probes consumes `512` probe cost per decision, lowering `EXACT_ORACLE` net utility to `348` (below `FIXED_FULL` `510`, `SHAPLEY_ADAPT` `804`, and `LOO_PRUNE` `828`).
3. **`F8` Finite-Agreement Trap & Dyadic Non-Commutativity:**
   - `SAT_INT8_FINITE_AGREE_TRAP` scores `1000 pm` on finite test checks yet breaks global injectivity (`full_ok = false`, rejected).
   - `PI_OR_XOR_RAW_REFUSE` fails `500 pm`; `DYADIC_ROUNDING_NONCOMMUTE` fails `750 pm`.
4. **`F8 W2_NOISY_AMBIG` Selector Refusal (`fit = 0 pm`):**
   - Under irreducible ambiguous noise (`W2`), `ADAPTIVE_SEL` fails fit (`0 pm`, `err = 68`) just like single (`0/68`) and Feistel (`0/96`), because no exact algebraic representation fits without heavy pursuit (`FULL_PURSUIT`: only `93 pm`, `err = 40`, at `p50 = 2416` ticks).
5. **`F8 holdout_reused_bias = 192`:**
   - Confirmed synthetic holdout-reuse inflation bias of `192 pm` inside the Wave III governance probe.
