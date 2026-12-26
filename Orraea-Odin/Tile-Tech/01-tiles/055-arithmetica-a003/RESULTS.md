# ARITHMETICA-a003 — The Instrument Integrity Commission: RESULTS

Authority `proposed` · scientific qualification `HOLD` · review kind `ai_only_self_audit` (the same AI wrote the Odin, the Python oracle and the mutation harness; none of this is human or independently verified review) · retention `metadata_only`.

Campaign `ginger-kitsune-odin-lab-v01` · repo HEAD `c5755164`, branch `codex/labs-rollup-20261217`, files uncommitted · Odin `dev-2026-12-nightly:709b1cf`.
Frozen ancestors `arithmetica-a001` and `arithmetica-a002`: untouched (hash check recorded in the hand-off).
Source identity of the hot files (compiled into the exe and into every witness): `e7a8bbd03e1fabd9f664a3c993e614f354d1883790e241e19848c9d812d6ffe0`.

Build, hygiene, determinism, custody and oracle all pass on the final source (`build-a003.ps1`, stages 1-7):

| stage | result |
| --- | --- |
| native hygiene (no floats, no `do`, no `/` or `%` in the five hot files `a3_p_ a3_s_ a3_l_ a3_d_ a3_m_`) | 0 hits |
| `odin test` | 4 tests pass (small suite: sizes, Mother SHA, division-free helpers, gcd-LCM vs prime-power LCM, gate trap fixtures) |
| 1 thread == 16 threads, all five chambers | identical |
| RUN1 == RUN2 byte-identical on 13 outputs (records, instance/sample dumps, fits, witnesses, summary) | identical (wall 1.33 s and 1.32 s for 217,248 records) |
| Cold-H H = 0, 1, 32; tamper refusal; byte-flip | all verify; tamper refused 3/3; byte-flip exit 4 |
| Mother SHA-256 | `e1adacbf…d905d8f8`, carried on all 217,248 records |
| Python oracle (`py_oracle/verify_ar3.py`) | 24 / 24 checks pass |
| memory | 0 leaks, 0 bad frees |

Rung-I vessels (three 16 KiB capsules) and a001 pack: pinned by the same quad-boot as a002; unchanged. No Rung-II expansion, no QUASAR, nothing promoted.

## Choices made where the charter was ambiguous

1. **POLYPHASE advantage is sample efficiency at short training length, not state dimension.** The annihilator of the interleaved sequence is `P(x^m)` of degree `m·deg(lcm)`. That is the same degree a raw BM would need, so no reduction of intrinsic state dimension is claimed anywhere.
2. **Alignment is a relabelling.** For a contiguous training window the fibers of alignment `a` are the same residue classes with permuted labels. Known and unknown alignment are therefore expected to give identical records; the oracle confirms the identity (see "Record-identical arms").
3. **Lag1 is coordinate-invariant** by construction: it returns the last observed value whatever the grid. LIN, LOG and LOG_REP Lag1 records are identical task for task. This is reported, not hidden.
4. **IntervalEye accepts only binary words** and refuses otherwise.
5. **Matched-domain design for B5** was fixed before any run: physical object `g(x)=ψ(x)-x` (Q16, external float-derived fixture, re-derived independently by the oracle, max deviation 0); two folds (train ≤ 800 → evaluate 801-1200; train ≤ 1200 → 1201-1600); 326 identical evaluation tasks (origin, target) taken from the LOG node set with node steps {1,2,4,8}; every arm predicts the same physical `g(x_t)` in the same Q16 unit. Coordinates: LIN (unit nodes), LOG (distinct geometric nodes), LOG_REP (geometric nodes with repeated integer observations, training only), LIN2 (stride 2, even horizons only, 245 of the 326 tasks). Normalization NONE / INVSQRT. Full 4 × 2 factorial. Models ZERO, LAG1, DAMPED (×7/8 per step), AR4 (ridge, exact Cramer in i128, Q24), GEMINI K2 gated, GEMINI K2 ungated.
6. **B6 D2 inference** = the minimal faculty subset that *verifiably* resolves a regenerated question (16 subsets of {BM, CLOCK, SIEVE, LOCATE}, verification against trial division and the ground-truth continuation), mapped to dependency tags by a mapping fixed in advance (BM→operator, CLOCK→clock, SIEVE→operator, LOCATE→obs). The `distinction` and `aperture` tags cannot be tested by any a003 faculty, so D2 cannot recover them. Questions of a5 and a6 (5,760 seeds) cannot be regenerated and are reported as not attempted / unresolved, not as failures.
7. Resolutions are executed once per (capability set, question) and cached; the witness ledger counts executions of the faculty, not per-episode lookups. The D2 *policy* selects by observed authorization (it executes the faculty and looks at its own refusal behaviour), never by labels; its probing cost is charged in `billed_evals`.

## Step 0 — erratum registered; Step 1 — B2-R POLYPHASE

See `E01-RECONCILIATION.md` for step 0.

**Design.** 7 worlds × 9 arms × 512 seeds = 32,256 episodes. Worlds: PH2_DIFF (T=10, m=2, fiber degrees 2,1), PH3_DIFF (T=18, m=3, degrees 2,1,2), PH3_SHARED (T=18, m=3, one shared degree-2 polynomial), PH4_MIXED (T=32, m=4, degrees 1,1,2,2), STURM (characteristic word, T=24), RANDOM (T=24), COUNTERFEIT (PH2 with the rule switched after T+4). Held-out horizon 48. Cells are *claimed correct / claimed wrong / refused* out of 512.

| world \ arm | RAW_BM | INTERVAL_EYE | POLY_KNOWN | POLY_UNK | WRONG_M | RAND_PART | BM_OFF | LCM_OFF | FIBERREC |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| PH2_DIFF | 6/0/506 | 0/0/512 | 512/0/0 | 512/0/0 | 0/0/512 | 30/0/482 | 4/0/508 | 2/0/510 | 512/0/0 |
| PH3_DIFF | 0/0/512 | 0/0/512 | 512/0/0 | 512/0/0 | 0/0/512 | 0/0/512 | 0/0/512 | 0/0/512 | 512/0/0 |
| PH3_SHARED | 512/0/0 | 0/0/512 | 512/0/0 | 512/0/0 | 0/0/512 | 2/0/510 | 0/0/512 | 512/0/0 | 512/0/0 |
| PH4_MIXED | 0/0/512 | 0/0/512 | 512/0/0 | 512/0/0 | 0/0/512 | 0/0/512 | 0/0/512 | 0/0/512 | 512/0/0 |
| STURM | 48/208/256 | 16/496/0 | 0/0/512 | 48/224/240 | 0/160/352 | 8/153/351 | 0/144/368 | 16/176/320 | 16/192/304 |
| RANDOM | 0/0/512 | 0/0/512 | 0/0/512 | 0/0/512 | 0/0/512 | 0/0/512 | 0/0/512 | 0/0/512 | 0/0/512 |
| COUNTERFEIT | 0/4/508 | 0/0/512 | 0/512/0 | 0/512/0 | 0/0/512 | 0/30/482 | 0/3/509 | 0/1/511 | 0/512/0 |

**What it shows.**
- Genuine BM-per-fiber + polynomial LCM + interleaved annihilator resolves all 2,048 seeds of the three distinct-fiber / mixed worlds at training lengths (10, 18, 32) at which raw BM refuses or claims nothing (raw BM: 6 of 512 on PH2_DIFF, 0 on PH3_DIFF and PH4_MIXED). The reason is the per-fiber certificate `2L+1 ≤ fiber length`, i.e. sample efficiency. Raw BM would need a sequence long enough for `2·m·deg(lcm)+1` terms.
- **No state-dimension advantage.** On PH3_SHARED (one polynomial in every fiber) raw BM succeeds 512/512 and POLY_UNK picks `m = 1`, i.e. it *is* raw BM (record-identical to RAW_BM there). The interleaved annihilator degree equals the raw BM linear complexity.
- Ablations discriminate: wrong multiplicity refuses 100 %; BM disabled refuses almost everywhere (a fixed order-1 guess is almost never an annihilator); randomised partition refuses almost everywhere; LCM disabled is correct only when the fibers already share the polynomial (PH3_SHARED 512, elsewhere ≤ 2 of 512).
- **Counterfeit continuation is NOT caught.** All 512 COUNTERFEIT episodes pass every training-position check and are claimed (POLY_KNOWN, POLY_UNK, FIBERREC); all 512 are wrong because the rule switches after the training window. A pure training-data annihilator test cannot see a post-training rule change. Recorded as a negative result, not repaired.
- **IntervalEye on Sturmian words**: 16 of 512 correct, 496 wrong, 0 refusals at T=24 and horizon 48. The eye returns the simplest fraction in its interval, which is not the true quadratic slope with 24 observed bits. This does not show the eye is bad at Sturmian continuation in general (a longer window would help); it shows it makes confident wrong claims at this window, and that the a002 "polyphase" label was wrong.
- Raw BM on STURM claims 256 and is right 48 times (208 wrong): the annihilator checks can pass on a window that is not an annihilator of the future. Same caveat as the counterfeit world.
- RANDOM refuses everywhere (all 9 arms). Nonperiodic control passes.

Per-fiber training lengths, recurrence degrees, polynomial coefficients, LCM gcd/lcm intermediates, candidate list of the unknown-alignment search, predictions and refusal codes are dumped for seeds 0-2 of every world and four arms in `a3_p_detail.jsonl`; every record also carries a state digest over the full fiber/LCM state, and the oracle recomputed all 32,256 records, all 3,584 instances and all 7,168 fiber BM runs (including an independent Gaussian-elimination minimality test of each linear complexity).

**Record-identical arms** (reported as one computation, not two):
PH2/PH3_DIFF/PH4_MIXED/COUNTERFEIT: POLY_KNOWN == POLY_UNK == FIBERREC (record for record, including claim/refusal and correct counts; they differ only in the internal workflow and in billed cost); PH3_SHARED: RAW_BM == POLY_UNK and POLY_KNOWN == LCM_OFF == FIBERREC; RANDOM: LCM_OFF == FIBERREC. Known vs unknown alignment differ in the records of exactly one phase world (STURM), and for contiguous windows alignment is a pure relabelling (confirmed on 64 seeds each of PH3_DIFF and PH4_MIXED: same `D`, same `P`, same verdict for every alignment).

**Verdict B2-R: PASS as an engineering and discrimination result; PARTIAL as a scientific claim** (advantage = sample efficiency only; counterfeit continuation and Sturmian over-confidence unresolved).

## Step 2 — B3-R sampling integrity

131 cells (5 moduli N ∈ {21,15,85,51,291} × 3 contracts U/R/L × with/without replacement where the support allows × k ∈ {2,4,8,16,64}) × 1,024 seeds = 134,144 episodes. Contracts: **U** uniform over the full unit group, **R** restricted to nontrivial units (excludes 1 and N-1), **L** the a002 biased sampler as a labelled control. The exhaustive theorem oracle is kept: for each N the failing bases (order odd, or `a^(r/2) ≡ -1`) and `Λ_fail`, `λ(N)` were recomputed by brute force; every non-failing base was also checked to give a non-trivial factor of N.

| N | failing bases | Λ_fail |
| --- | --- | --- |
| 21 | 1,4,5,16,17,20 | 6 |
| 15 | 1,14 | 2 |
| 85 | 1,13,38,47,72,84 | 4 |
| 51 | 1,50 | 2 |
| 291 | 1,61,62,229,230,290 | 6 |

Findings:
- **Recovery rates equal the exact inclusion-exclusion probabilities** in all 113 cells with a closed form (max |z| = 2.37, none beyond 4.5 σ). The 18 L-without-replacement cells have no closed form here and are reported empirically only.
- **Outcome classes are distinct.** Across all 134,144 episodes: *recovered* 41,599; *never observed enough informative bases* (NOT_OBSERVED) 92,545; **reconstruction operator failed: 0**. The LCM operator never failed on a sample that contained sufficient information (also confirmed against an independent prime-power LCM). The deliberately wrong MAX sham (running maximum instead of LCM) fails on 661 sufficient samples.
- **N = 15 and N = 51 under R and L: no informative base is reachable** (the only failing bases are 1 and N-1). 0 recovered, 0 informative bases observed, in 32 cells × 1,024 seeds, for every k. This is the a002 sampler defect, reproduced as the labelled control and now shown for the restricted contract as well: restricting to nontrivial bases is exactly what removes the only informative ones for these moduli. Under U (which includes 1 and N-1) the same moduli recover (N=15: 0.236 at k=2 → 1.0 at k=64; N=51: 0.063 → 0.86).
- **Naive saturation claims are unreliable.** "The LCM has not changed for half the sample" was claimed in 116,129 episodes; in 88,577 of them (76 %) the sample did not yet contain enough information to determine `Λ_fail` (N=21 U k=2: 0.69 claimed, 0.50 claimed-and-wrong).
- **The guard never authorised wrongly.** Saturation is authorised only when the sample covers every unit of the group (a certificate, not a stability heuristic): 4,376 authorisations, 0 of them wrong. It authorises rarely and late (N=291 never within k=64).
- With/without replacement: WOR reaches the same endpoints sooner for small supports (N=21 U k=8: 0.86 WR vs 0.98 WOR; N=15 U k=8 WOR = 1.0 vs WR 0.67), exactly as the exact formula predicts.

**Verdict B3-R: PASS** (sampler repaired; defect kept as control; operator never failed; every cell reconciled to an exact probability). A defect of mine was found and fixed *during* development by the MARTYRIA verifier (see `NEGATIVE-RESULTS.md`, item 1).

## Step 3 — B5-R matched-domain LOGOSPECTRA

15,648 records (326 tasks × 4 coordinates × 2 normalizations × 6 models). Mean absolute error in units of ψ(x)−x; signed bias = mean(pred − target); "energy" = Σpred² / Σtarget² (1 = amplitude preserved, 0 = prediction collapsed to zero). Fits and all records were recomputed by the oracle (exact rational ridge solutions; all 16 fit coefficient sets equal Q24-truncated exact solutions).

| coord / norm NONE | ZERO | LAG1 | DAMPED | AR4 | GEMINI gated | GEMINI ungated |
| --- | --- | --- | --- | --- | --- | --- |
| LIN MAE | 6.27 | 6.63 | 5.89 | 5.61 | 8.82 | 8.82 |
| LIN bias | +2.44 | −0.40 | +2.13 | +1.72 | +3.15 | +3.15 |
| LIN energy | 0 | 1.05 | 0.03 | 0.11 | 0.81 | 0.81 |
| LOG MAE | 6.27 | 6.63 | 5.64 | 5.51 | 8.08 | 8.08 |
| LOG bias | +2.44 | −0.40 | +0.59 | +1.05 | +2.97 | +2.97 |
| LOG energy | 0 | 1.05 | 0.48 | 0.28 | 1.11 | 1.11 |

(INVSQRT, LOG_REP and LIN2 tables, per-horizon MAE and bias, and every paired comparison are in `attempts/a003/A3-ORACLE-REPORT.json` → `findings.L_table`, `L_paired_vs_lag1_and_zero`, `L_paired_factorial_vs_LIN_NONE`.)

- **AR4 beats Lag1 and zero on the common targets, modestly**: paired mean |err| difference vs Lag1 −1.02 ± 0.29 (LIN), −1.12 ± 0.23 (LOG); vs zero −0.66 ± 0.13 (LIN), −0.76 ± 0.20 (LOG). Energy retention 0.11-0.33 means the rollouts largely shrink toward zero; the gain over zero is small.
- **GEMINI (gated or not) is worse than doing nothing**: +2.19 ± 0.48 vs Lag1 and +2.55 ± 0.32 vs zero (LIN), same sign in every arm.
- **Coordinate and normalization effects are not supported.** Paired against LIN/NONE on the same tasks: AR4 on LOG −0.10 ± 0.11 (z −1.0), LOG_REP −0.05 ± 0.14, LIN2 −0.00 ± 0.01; INVSQRT on LIN is slightly *worse* (+0.074 ± 0.026). No arm shows a coordinate/normalization benefit. This agrees with erratum E01: the a002 "log wins" gap was a grid artefact.
- **Spectral jurisdiction gate on the fitted coefficients, all 16 fits:** every fitted GEMINI K2 polynomial passed the four-inequality gate, and `numpy.roots` on those exact fitted polynomials confirmed all four roots on |z| = 1 (to 1e-6). The gate therefore **never fired** in this campaign; gated and ungated GEMINI are record-for-record identical in every arm (reported as one computation). The hard-coded trap fixtures exist only as unit tests; the gate's ability to reject was demonstrated by the unit test and by the mutation L1 (inequality flipped → caught), not by a rejection on fitted data. No unsupported spectral lock was authorised.
- **Record-identical:** Lag1 LIN == LOG == LOG_REP on every task (coordinate-invariant); DAMPED LOG == LOG_REP (parameter-free).
- DAMPED differs between LIN and LOG because "one step" is a different decay count per coordinate (h steps vs node steps); this is a definition effect, flagged.

**Verdict B5-R: PASS on repair (matched domain, paired errors, fitted-coefficient gate); the scientific outcome for LOGOSPECTRA is NEGATIVE** — no coordinate, normalization, sampling-density or repeated-observation benefit is supported, AR4 is a small improvement, GEMINI K2 fails.

## Step 4 — B6-R genuine dependency acquisition

D1 genuinely ingests `AR2-DEPENDENCY-INDEX.json` (19 groups, total count 19,072, SHA-256 `132c3cbb…ab58310`; recomputed by the oracle). The 19,072 historical question seeds (a001 run1 records with flag bit 3) are unchanged.

Regeneration: 13,312 of 19,072 questions (a1 Tribonacci/PIS, a3 prime indicator/prime gaps/Möbius) are regenerated and **all 13,312 reproduce the recorded a001 evidence checksum (CRC32 + witness)**. a5 (2,688) and a6 (3,072) are not regenerable here and are reported as *not attempted / unresolved* — never as failures or successes.

Faculties executed on the regenerated question: BM (certified prediction), CLOCK (watchdog + refit after a rule change), SIEVE+LOCATE (anchor the observed window in exact tables and continue). A question counts as **verified** only if the faculty ran and its answer equals the independent trial-division / ground-truth continuation; a mask intersection never resolves anything.

Mean per episode (256 seeds each, 32-question pool, budget 8), DIRECT arm (all four faculties available):

| policy | selected | reopened | attempted | verified | incorrect authorisation | unresolved |
| --- | --- | --- | --- | --- | --- | --- |
| NONE (no reopening) | 0 | 0 | 0 | 0 | 0 | 0 |
| RANDOM | 8 | 8 | 5.64 | 4.51 | 0.22 | 3.49 |
| PERIODIC | 8 | 8 | 5.64 | 4.44 | 0.23 | 3.56 |
| SHAM (digest parity) | 8 | 8 | 5.51 | 4.32 | 0.20 | 3.68 |
| D0 supplied 16-slot labels | 8 | 8 | 5.56 | 4.34 | 0.21 | 3.66 |
| D1 ingested index | 8 | 8 | 6.72 | 5.23 | 0.28 | 2.77 |
| D2 autonomous inference | 8 | 8 | 8.00 | 7.61 | 0.39 | 0.39 |
| ORACLE (peeks at verified outcome) | 8 | 8 | 8.00 | 8.00 | 0 | 0 |

Controls: VIRGIN and ANSWER_ONLY (no new faculty) verify 0 under every policy even when 8 questions are reopened; LOSSY (capability not delivered) selects 8 questions but reopens 0, so verifies 0; SHAM faculty (claims success, executes nothing) authorises 5.6 per episode and verifies ≈0.01 → ~100 % incorrect authorisation, all caught by the independent verifier; PARTIAL (BM+CLOCK only) and INDEPENDENT (SIEVE+LOCATE only) show the resolvable pool is smaller (6.8 and 10.8 of 32).

- **D0 (supplied labels) is indistinguishable from the label-blind controls** (4.34 verified vs random 4.51, periodic 4.44, sham-selection 4.32). The a002 "DepWoken" advantage is not reproduced when verification replaces bitmask intersection.
- **D1 beats the blind controls** (5.23 vs 4.5) but the index is coarse (per (block, world, policy)) and is wrong for many questions: for 9,006 of 13,312 regenerable questions D1's tags differ from the tags D2 verifiably infers.
- **D2 inference without labels is the strongest non-oracle policy** (7.61 verified of a possible 8.0), at the cost of probing (counted) and an incorrect-authorisation rate of 0.39 per episode, which is **not zero**: with all four faculties, 534 of the 13,312 regenerable questions (4.0 %) are authorised by a faculty and then fail independent verification (519 prime-indicator questions, 15 PIS questions); the mechanism was not investigated. The ORACLE row has 0 only because it peeks at the verification outcome.
- D2's recovered *tags* (operator for Tribonacci; operator+clock for PIS; operator+obs for the prime-indexed families) reproduce D1's tags only for 4,306 of 13,312 regenerable questions. Where they differ, D2 is reporting what the available faculties can verifiably do; the tags `distinction` and `aperture` of the index cannot be tested by a003 faculties at all. The hand-assigned index tags are therefore *not validated* by D2 (nor refuted for distinction/aperture).

Funnel is recorded as separate counters per episode: selected, reopened, attempted, verified, incorrect authorisation, unresolved (`a3_d.bin`: metric_a..e). The oracle recomputed all 14,336 episodes and all 19,072 D2 records (selection, reopening, attempts, verification, cost, digests).

**Verdict B6-R: PASS on repair (index ingested, independent verification, controls). Scientific outcome PARTIAL**: D2 autonomous inference works on the regenerable families; a5/a6 and two tags are untested; the hand-written index is not validated.

## Step 5 — MARTYRIA, operator execution integrity

Every instrument emits an `A3_Witness` (implementation id derived from the hot-source SHA, input digest, output digest, intermediate digest, algorithm-specific counters: BM steps / LCM operations / annihilator checks for polyphase, order LCM calls / failing orders / order sum for sampling, series length / scale shift for the fits, BM steps / probes / candidates for D). Aggregates are in `OPERATOR-EXECUTION-WITNESSES.json` (21 operator ids). The oracle recomputed all 32,256 polyphase witnesses (digests and counters).

Intervention matrix: 4 families (POLY, S_LCM, L_AR, D_RESOLVE) × 7 modes (REAL, DISABLED, CANNED sham with a stored correct answer, CORRUPT with stale digest, CORRUPT re-digested, INCOMPATIBLE input, RELABELLED mechanism) × 64 instances, each verified on the original and on a perturbed input. Semantic verifiers test mathematics, not stored tags: BM annihilation + Hankel-rank (Gaussian elimination mod 257) minimality per fiber, fiber-polynomial divisibility into the claimed `P`, `P` on training and claimed continuation, recomputed BM step count, brute-force order/LCM/failing-base recomputation for the sampler, ridge normal-equation residual and gate re-derivation for AR/GEMINI, trial-division truth for D.

Detection, instances flagged out of 64 (orig/perturbed): 

| family | REAL | DISABLED | CANNED | CORRUPT stale | CORRUPT re-digested | INCOMPATIBLE | RELABELLED |
| --- | --- | --- | --- | --- | --- | --- | --- |
| POLY | 0/0 | 64/64 | 0/64 | 64/0 | 64/0 | 0/0 | 64/0 |
| S_LCM | 0/0 | 64/64 | 0/64 | 64/64 | 64/64 | 0/0 | 64/64 |
| L_AR | 0/0 | 64/64 | 0/64 | 64/64 | **0/0 — not caught** | 0/0 | 64/64 |
| D_RESOLVE | 1/1 | 64/64 | 58/58 | 58/58 | 46/19 | 0/0 | 58/58 |

(INCOMPATIBLE rows read "0 flagged" because the correct behaviour is refusal; a nonzero value would mean the operator ran on invalid input. POLY "64/0" means the verifier flagged the original input but the perturbed input produced no claim to corrupt. D rows are lower than 64 where the question is not regenerable or the claim was refused/unauthorised, so there was no authorised answer to corrupt.)

Honest limits:
- **L_AR CORRUPT_REDIGESTED is not caught.** A one-LSB (Q24) change of one AR4 coefficient is smaller than the verifier's tolerance (truncation slack of the normal equations). The Python oracle's exact-rational recomputation *would* catch it, but the Odin-side verifier cannot. Recorded as a negative.
- D REAL shows 1 flag: this is a genuine *incorrect authorisation* by the PIS clock refit (the verifier correctly flagged a wrong authorised answer), not a false alarm.
- D CANNED_SHAM uses the sham stub (claims success, repeats last value), flagged on both inputs, so the "original clean" expectation of the matrix is not met by design of that sham; it is caught.
- L witness counters are fit-level (`n_series`, `scale shift`, steps) and identical across the six L models; only digests differ. They are not model-specific executions counters. Weak witness.
- **MARTYRIA verifies claims, not refusals.** An operator broken so that it refuses (BM sign flip, LCM→last fiber, wrong partition) produces no claim and the semantic verifiers have nothing to check; see the mutation table below. The verifier's tolerance and the `L_AR` gate recheck call `l_gate`, the same function as the operator (shared code).

## Step 6 — Mutation campaign: can the controls fail?

12 deliberate breakages + a no-op control, each applied to a scratch copy (`C:/orraea-odin-target/arithmetica-a003/mutants`), rebuilt, run, then examined by (a) the independent Python oracle on the mutated outputs, (b) the MARTYRIA verifiers (extra flags on REAL-mode records beyond the unmodified baseline, which has 1 genuine D flag), (c) the 4 unit tests, (d) the hygiene audit. All other checks (determinism, custody) are properties of the harness, not detectors of semantic breakage.

| mutant | what was broken | oracle | MARTYRIA verifiers | unit tests | hygiene | other |
| --- | --- | --- | --- | --- | --- | --- |
| M0 control | no-op patch | not caught | not caught | not caught | not caught | — |
| P1 | BM discrepancy sign flipped | CAUGHT (4 checks) | not caught | not caught | not caught | |
| P2 | LCM replaced by the last fiber's polynomial | CAUGHT (2) | not caught | not caught | not caught | |
| P3 | LCM replaced by the plain product | CAUGHT (2) | not caught | not caught | not caught | |
| P4 | annihilator training check no longer refuses | CAUGHT (2) | not caught | not caught | not caught | |
| P5 | fibers built from position pairs, not residues | CAUGHT (2) | not caught | not caught | not caught | |
| S1 | uniform sampler excludes base 1 (the a002 defect) | CAUGHT (2) | not caught | not caught | not caught | |
| S2 | order LCM replaced by running maximum | CAUGHT (1) | CAUGHT (S_LCM +2) | not caught | not caught | |
| S3 | failing-base test replaced by `a^(r/2) ≠ 1` | CAUGHT (crash, no records) | n/a | not caught | not caught | run exit 0xC000008C (array bound) |
| S4 | saturation authorised on stable LCM | CAUGHT (1) | not caught | not caught | not caught | |
| L1 | one unit-circle inequality flipped | CAUGHT (2) | not caught | CAUGHT | not caught | |
| L2 | AR4 coefficients reversed | CAUGHT (2) | CAUGHT (L_AR +64) | not caught | not caught | |
| L3 | de-normalization rounding removed | CAUGHT (1) | not caught | not caught | not caught | |
| D1 | "verified" := faculty authorisation (no independent check) | CAUGHT (2) | not caught | not caught | not caught | |

Reading the table honestly:
- The independent oracle caught **12 of 12** mutants (and nothing in the control). It is the only check that did; the oracle and the Odin were written by the same AI, so this proves the controls can fail, not that either side is correct for the right reasons.
- The Odin-side MARTYRIA verifiers caught **2 of 12** (S2, L2). They did not catch P1-P5, S1, S3, S4, L1, L3, D1. Reasons: (i) a broken operator that refuses rather than claims gives the verifier nothing to check; (ii) several mutations live in code the MARTYRIA harness does not execute (the sampler, the saturation authoriser, the D `verified` flag); (iii) P4 changes behaviour only on inputs where a guarded condition fails, and the MARTYRIA POLY inputs never trigger it; (iv) L1 is re-verified by the same (mutated) `l_gate`.
- The 4-test unit suite caught 1 of 12 (L1). It is too small to count as a defence; the oracle is.
- Hygiene caught 0 of 12; the mutations are syntactically hygienic. Hygiene protects style rules, not semantics.

## Step 7 — custody and registration

Custody: Mother SHA, quad-boot of the frozen Ophione/Tenaea/Zenia capsules and a001 pack, Cold-H H=0/1/32, 3/3 tamper variants refused, byte-flip exit 4, all as in a002. Manifests are separate: `attempts/a003/SOURCE-MANIFEST.json` (package sources) and `attempts/a003/ARTIFACT-MANIFEST.json` (build outputs, run1, run2, mutants outputs). R02 registration receipts are listed in the hand-off and in `attempts/a003/WORKBENCH-RECEIPTS-A003.json`.

## Not done / not claimed
- No claim of human or independent review. No promotion, no authority beyond `proposed`, no Rung-II, no QUASAR.
- a5/a6 dependency questions (5,760 seeds) are not regenerable here; `distinction` and `aperture` tags are untestable here.
- Counterfeit continuation (post-training rule switch) and Sturmian over-confidence of the interval eye at T=24 are unresolved negatives.
- L_AR last-bit corruption escapes the Odin verifier; L witness counters are weak; MARTYRIA does not audit refusals.
- The OS-level independent human replay of the oracle has not happened; none of the files is committed.
