# GR-04 Abstraction Forge: terminal contract

**Status: prepared for freeze. Not authorized. No terminal seed exists and no terminal task has been built.**

Campaign `grimoire-gr04-abstraction-forge-v01`. Basis: the owner-relayed Scientist 1 development disposition `ACCEPT_DEVELOPMENT_CHARACTERIZATION__PREPARE_TERMINAL_FREEZE`. Section 6 of the development report was the proposal; where the two differ, this file governs.

## 1. What is frozen

`freeze/SOURCE-FREEZE.json` lists every source file, script and document with its SHA-256, and the binary that will run. The driver refuses to start if any of them differs.

| Parameter | Value |
|---|---|
| Definitions per library (K) | 4 |
| Universe | inline component cost at most 5, at most 4 operands |
| Worlds per task | 48 |
| Transfer tasks per seed | 128 (32 beneficial, 32 irrelevant, 32 harmful, 32 ambiguous) |
| History per seed | 4 template families, 6 instances each |
| Candidate search budget per task | 3,000,000 |
| B3 node budget | 400,000 |
| Exhaustive certification node budget | 50,000,000 |

## 2. Arms

| Arm | Role |
|---|---|
| B2 greedy description | **Primary** |
| B3 bounded optimal | Bounded-optimum reference; an exhaustive run per seed certifies the optimum |
| B4 search-aware | Secondary research mechanism; not gated |
| B0 none, B1 exact reuse, B4-declared | Controls and comparisons; not gated |
| P placebo | Content control for T4. Same arities and body costs as the **B4** library, as in development |
| O oracle | Privileged diagnostic; not gated and not deployable |

B4-lifted is not acquired (in development it chose the B4 library). The lifting, sharing, quantified, near-identical and library-size diagnostics are not rerun: their results stay development evidence, including the null lifting result and the unmeasured harm on the quantified slice. No recruitment is learned.

## 3. Seeds and order of operations

The population has three valid seeds. For attempt `i` = 1, 2, 3, … and role `history`, `tasks`, `placebo`:

    seed = first 8 bytes, big-endian, of SHA-256("GR04-TERMINAL|<manifest sha256>|<nonce>|<i>|<role>")

The nonce is a string in the Owner GO message. Nobody can compute a seed before it exists. One nonce is used; a second terminal population needs a new GO and is reported beside the first.

For each attempt, in this order:

1. **Certify.** The reference certifies the 128 tasks. No library is built and no arm runs.
2. **Decide validity** from the certificates and write `validity.json`.
3. If valid: acquire, check reconstruction, run transfer, run the exhaustive optimum, then run B0, B2, B3, B4, P and O alone for peak memory.

A memory-run row that differs from the transfer row on any counted field halts the campaign.

## 4. Identification and seed validity

A task is **identified** when the certificate shows every consistent program in the universe equivalent to the target, by exact equivalence. A certificate that needed sampled equivalence counts as not identified.

| Stratum | Tasks | Identification | Required for validity |
|---|---:|---|---:|
| Beneficial | 32 | Eligible | 29 |
| Irrelevant | 32 | Eligible | 29 |
| Harmful, near-miss | 11 | Eligible | 10 |
| Harmful, cost-level competitor | 11 | Eligible | 10 |
| Harmful, observational mimic | 10 | Unidentified by construction | none |
| Ambiguous, sharing pattern | 32 | Unidentified by construction | none |

- **Invalid seed:** any eligible stratum below its requirement. It is retained with its certificates and reason, never run, and replaced by the next attempt.
- **Attempt limit:** 6. Fewer than three valid seeds among them gives `INCONCLUSIVE`.
- **Harness defect** (wrong class sizes, a certificate with no consistent program, or an unidentifiable task certified identified): the campaign halts. No seed is replaced.
- **Infrastructure failure** (crash, power, operating system): the unfinished directory is kept as `*.aborted-N` and the same seed runs again. After two such aborts of one step the campaign halts.
- A seed is never replaced because of an arm result.

## 5. Populations and metrics

For one seed. `C_X(t)` is the number of distinct canonical candidates arm X evaluated to the end of the first consistent cost level. Arm X **resolves** task t when it reports `MINIMAL_CONSISTENT` with a program equivalent to the target.

| Quantity | Definition | Population |
|---|---|---|
| Geometric ratio of X | `exp(mean ln(C_X / C_0))` | Identified tasks of the stratum that B0 **and every arm in the comparison** resolve |
| Total ratio of X | `Σ C_X / Σ C_0` | **All** tasks of the stratum, every outcome |
| Beneficial stratum | | 32 tasks |
| Mixed stratum | | all 128 tasks |

The two ratios have different populations on purpose. The geometric ratio compares like with like; the total counts everything the workload costs, including tasks no arm can identify. Both are reported with their pair and task counts.

The comparison is {B0, B2} for T2 and T5, and {B0, B2, P} for T4, so B2 and P are compared on the same tasks.

## 6. Claims

Each is adjudicated separately, on every valid seed, without pooling. A claim passes only if it passes on all three.

| Claim | Gate | Development value (a002) |
|---|---|---|
| T1 representation | B2 history description bits / B0 bits ≤ 0.80 | 0.66 |
| T2 beneficial synthesis | B2 on beneficial: geometric ≤ 0.25 **and** total ≤ 0.50 | 0.048, 0.13 |
| T3 no lost resolution | No identified task, among all 128, that B0 resolves and B2 does not | 0 |
| T4 content, not call availability | B2 strictly below P on mixed geometric **and** mixed total | 0.45 vs 2.68; 1.26 vs 2.40 |
| T5 mixed net utility | B2 on mixed: geometric ≤ 0.75 **and** total ≤ 1.00 | 0.45, **1.26 (fails)** |

If B2 ends `INCOMPLETE` or `EXHAUSTED` on any task of a claim's stratum, that claim is `NOT_ESTABLISHED`, which does not pass: a truncated count would understate B2's cost. The same outcomes on B0 or P only make the gates harder and are reported.

These thresholds were set after the development values were known.

## 7. Correctness requirements

Both must hold on every seed that ran arms. A violation gives `CORRECTNESS_FAILED` and no claim is qualified.

- **C1, zero incorrect certified identifications:** on an identified task, no arm (controls included) reports a unique program that is not equivalent to the target, reports ambiguity, or reports exhaustion.
- **C2, definition validity:** every history program, rewritten under each arm's library (component and bit cost) and expanded again, is accepted by the kernel as the same canonical program.

## 8. Harm on unidentified tasks

Reported for every arm, per seed, by task kind; not gated, and never counted as a C1 violation:

- **Incorrect unique selections:** unidentified tasks where the arm reports `MINIMAL_CONSISTENT` with a program not equivalent to the target.
- How many of those B0 reported as ambiguous.
- Correct unique selections on unidentified tasks, which are not identifications.

Development: B2 and B3 had 10 (all mimics), B0 had 0. A library's unique minimum-cost answer is a preference, not a certificate.

## 9. Expenditure and lifecycle

Each line is charged the procedure that produced its library, plus candidate discovery:

| Line | Charged | Execution measured on |
|---|---|---|
| B1, B2 | discovery + greedy selection | own rows |
| B3 | discovery + the 400,000-node search | B3 rows |
| B3 exhaustive certification | discovery + the exhaustive run | B3 rows |
| B4 | discovery + search-aware selection | B4 rows |

The exhaustive run is never charged to B2 or B3, and is always shown. Break-even is `ceil(acquisition seconds / mean seconds saved per task)` over the beneficial and the mixed stratum, or "never". Candidates saved per task are reported beside it. Reference certification is measurement and is not charged. Wall time, peak memory, recruitment time, generated encodings, expansions and K0 steps are reported and not gated. B1 does the same work as B0, so its break-even is timing noise.

## 10. Disposition

| Label | When |
|---|---|
| `HALTED_HARNESS_DEFECT` | A defect in section 4 |
| `CORRECTNESS_FAILED` | C1 or C2 violated |
| `INCONCLUSIVE` | Fewer than three valid seeds |
| `QUALIFIED` | T1 to T5 pass |
| `QUALIFIED_SCOPED_WITHOUT_MIXED_NET_UTILITY` | T1 to T4 pass, T5 does not |
| `CHARACTERIZED` | Anything else; each claim is still reported |

Unless T5 passes, the learner is not described as more economical in general. Acquired definitions are computational instruments, not independent semantic evidence. No promotion or release follows from any label.

## 11. What the terminal run cannot show

- The three seeds vary instances, entities and worlds. The **template families, task generator and task classes are the development ones**, so nothing here tests transfer to new structure.
- One small domain; observations are random four-valued draws.
- The same agent wrote the learner, the generator and the adjudicator. The reference is independent code, not an independent author. Review is AI only.

## 12. Running it

    python -I scripts/run_terminal.py --nonce "<nonce>" --out receipts/terminal-q001

Add `--resume` after an infrastructure failure. The driver writes every attempt, `adjudication.json` and `outputs.sha256`. On the development machine the one-seed rehearsal took 3.7 hours, about 2.3 of them B4 acquisition, so three valid seeds need about 11 hours of an otherwise idle machine; wall times are reported and not gated.

The binary is kept at `workspace/target/freeze/`, outside git. If it is lost, rebuilding needs a new freeze.
