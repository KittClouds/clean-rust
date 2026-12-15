# GR-04R2 knowledge economics, rung IV: preference and acceptance

Status: development. AI-only work on one machine, not independently reviewed. Proposed evidence.
Rung III is accepted as characterised. No policy is promoted.

## Result

A library finds an answer sooner. **Proving that answer is the library-free preference costs about what the
library-free search costs**, so exact confirmation leaves no speed-up on B, composed B or familiar tasks.
A search-free competitor check is the useful middle: it proves some answers ambiguous for about 6% more time.
Neither makes an answer justified: many single answers, with or without a library, are not identified by the
evidence.

Fresh tasks, rung III's policy `R1` (arm `R`), five histories. Time against the library-free search (paired
geometric mean, lower is better); per 192: correct answers / single wrong answers.

| Contract | What it may say | B (192) | Composed B (192) | A compositions (64) | Familiar (158) |
|---|---|---|---|---|---|
| library-free search | preferred under primitive cost | 1; 164.0 / 5.0 | 1; 154.0 / 7.0 | 1; 189.0 / 0.0 | 1; 179.8 / 0.0 |
| `first` | preferred under a library cost | 0.590; 164.0 / 5.6 | 0.298; 164.2 / 5.2 | 0.258; 192.0 / 0.0 | 0.292; 179.8 / 0.0 |
| `witness` | ambiguous (proved) or unrefuted | 0.627; 162.8 / 4.8 | 0.318; 156.2 / 3.8 | 0.351; 189.0 / 0.0 | 0.360; 179.8 / 0.0 |
| `least` | a smallest consistent program | 0.759; 167.4 / 6.6 | 0.498; 162.0 / 7.6 | 0.462; 192.0 / 0.0 | 0.693; 179.8 / 0.0 |
| `exact` | the library-free preference | 1.031; 164.0 / 5.0 | 1.123; 154.0 / 7.0 | 0.690; 189.0 / 0.0 | 1.100; 179.8 / 0.0 |
| `certify` | identified within the bound, or not | 3.815; 121.0 / 0.0 | 2.208; 130.0 / 0.0 | 6.458; 108.0 / 0.0 | 2.106; 178.6 / 0.0 |

Total time against library-free: `first` 0.435 (B), 0.540 (composed); `witness` 0.436, 0.541; `exact` 0.987,
1.007; `certify` 1.56, 1.77.

## 1. Mathematical contract

| Term | Meaning here |
|---|---|
| Candidate space | the universe's programs up to size bound N (5 to 7). A library changes the order of discovery, never which programs exist |
| Consistent | reproduces the observations |
| Size / library cost | expanded primitive size / construction cost under a library |
| Canonical identity / meaning | program text / minimal literal sets, equal exactly when programs are equivalent |
| Search completeness | every level up to a stated size was exhausted |
| Identified within N | every consistent program of size at most N has one meaning |

A unique minimum-cost program is a preference. It is the only admissible meaning **within N** only when the
reference says so; it is never evidence about meanings larger than N.

Facts, checked against brute force and the independent reference (`tests/accept.rs`):

1. A consistent program of size `s` bounds the least size by `s`, so searching bounded at `s` returns what
   the full search returns.
2. Exhausting the levels below `s` certifies that `s` is least. It says nothing about other programs of size `s`.
3. Two consistent programs with different meaning prove non-identification. Finding none proves nothing.
4. **When order does not matter:** a verdict that is a function of all consistent programs, or of all of
   least size, is independent of discovery order. A function of the programs one order reached is not.
5. When the evidence identifies the meaning, every contract returns it. Contracts differ only on tasks that
   are not identified (the same 121 of 192 B tasks are single and identified under all of them).

## 2. Instruments

**A. First success (`first`, inherited).** Fastest. Its answer depends on order (section 3).

**B. Rank discovered candidates by primitive size (`rank`).** Costs nothing. It resolves ties that the
library-free search reports as ambiguous, because it has not seen every tied program: single wrong answers
rise to 6.8 on B against 5.0. Running all three bodies and ranking their union still differs from the
library-free answer on 11% of B and 12% of composed runs. Ranking discovered candidates is not completeness.

**C. Frequency-calibrated preference (`freq`).** Weights from symbol frequencies of answers on earlier tasks.
Applied to the library-free least-size set it decides ties badly: new wrong answers against gains 8.2 / 5.8
(B), 16.6 / 3.2 (composed). Rejected. It is a prior, not evidence.

**D. Incumbent bounds (`least`, `exact`, `settle`).** The discovered answer's size bounds the confirmation
search, which gets sound extra pruning from it. See section 4.

**E. Bounded ambiguity discovery (`witness`).** No search: the discovered answers themselves, every one-edit
variant of up to four of them, and the least and greatest monotone functions over their literals. Every
competitor is verified. Coverage:

Counted over all three discovery arms:

| | B | Composed B | A compositions |
|---|---|---|---|
| body hits with an ambiguous library-free answer that it shows | 54 of 96 | 86 of 105 | 15 of 15 |
| unidentified single library-free answers that it shows | 20 of 48 | 16 of 31 | 3 of 27 |

It competes at sizes up to the incumbent's, which can exceed the least size: on 18 composed hits it reports
ambiguity where the library-free search reports one answer. That is true (the meaning is not identified) and
differs from the size preference. **"Unrefuted" is not "identified"**: of the composed single answers left
standing, 81% are identified, the same as for the library-free search.

**F. Independent identification (`certify`).** A witness at bound N, otherwise exhaustive enumeration of every
consistent program within N, stopping at two meanings. It agrees with the reference crate's enumeration where
that is affordable. It is complete and exact within N, and costs 2.1 to 3.8 times the library-free search
(typical task; 1.6 and 1.8 in total on B and composed for `R`). The timed run and the separate reference agree
on all 606 tasks.

**Lower-bound certificate.** Literal covers alone certify the least size on 44% of B and 15% of composed tasks.
It was measured, not used to skip search.

## 3. Recruitment-order controls

`R1`'s three bodies in all six orders, size-7 tasks where the step runs:

| | B | Composed B | Compositions | Familiar |
|---|---|---|---|---|
| first answer's meaning differs by order | 10.0% | 1.1% | 0 | 0 |
| its correctness differs by order | 3.6% | 0.4% | 0 | 0 |
| ranking within it still differs | 2.4% | 0.2% | 0 | 0 |
| some order's first is the library-free answer | 81% | 86% | 98% | 100% |

- `exact` is order independent by facts 1 and 4, and asserted equal to the library-free answer on every run.
  `certify` is a function of all consistent programs.
- `witness` is sound in any order (an "ambiguous" is a proof), but which tasks it refutes depends on what was
  discovered.
- `first` and `rank` are order dependent.

## 4. Economic confirmation

A library-discovered candidate is a valid upper bound, and confirmation with it is sound. It does not pay:

| | B | Composed B |
|---|---|---|
| library-free search told the least size in advance (the most any incumbent can save) | 0.766 | 0.740 |
| `R first` (discovery alone) | 0.590 | 0.298 |
| `R exact` (discovery then confirmation) | 1.031 | 1.123 |
| `R exact` / `R first`, paired | 1.75 [1.37, 2.35] | 3.77 [2.36, 6.35] |

Even free discovery could save only about a quarter. Discovery costs more than that. `settle` (skip the last
level once two meanings are witnessed) returns the same verdict class and is only slightly cheaper.

Exact confirmation does pay on A compositions (0.690 [0.451, 0.975]).

A related finding about the baseline: deepening the library-free search size by size is faster on the typical
composed or B task (0.88 to 0.90) and 19-20% slower in total. It is not adopted; `N0` stays the reference.

## 5. Correctness transitions and runtime

Per 192, `R` arm, against the library-free search:

| Set, contract | new wrong | correct lost | correct gained | preferred to ambiguous | ambiguous to preferred |
|---|---|---|---|---|---|
| B `first` | 1.8 | 3.2 | 3.2 | 4.4 | 5.0 |
| B `witness` | 1.0 | 3.2 | 2.0 | 4.4 | 3.0 |
| B `exact` | 0 | 0 | 0 | 0 | 0 |
| Composed `first` | 1.4 | 1.4 | 11.6 | 1.4 | 9.8 |
| Composed `witness` | 0.0 | 1.4 | 3.6 | 3.2 | 2.2 |
| Composed `exact` | 0 | 0 | 0 | 0 | 0 |

- "Correct lost" under `witness` includes answers that were right and are not identified.
- Runtime on tasks whose answer is unchanged: `first` 0.637 (B), 0.356 (composed); `witness` 0.649, 0.354.
- The competitor check costs `R` 6% on B and composed (paired 1.062, 1.068), 36% and 24% on the much
  faster compositions and familiar tasks.
- Other discovery arms, `preq` body then `util` body: `first` 0.858, 0.673 (B), 0.380, 0.484 (composed);
  `witness` 0.925, 0.742, 0.408, 0.511; `exact` 1.278, 1.287, 1.050, 1.038.

## 6. Identification

Single library-free answers that are **not** identified within the bound:

| B | Composed B | A compositions | Familiar |
|---|---|---|---|
| 48 of 169 (28%) | 31 of 161 (19%) | 27 of 63 (43%) | 1 of 148 |

The hidden program is always among the consistent ones. This is a property of the observations, not of any
library: acquisition and recruitment cannot repair it. Only more or better evidence, or an explicitly stated
preference, can.

## 7. Limits

- Times are medians of two repeats. `certify` is charged discovery, the check and a separate enumeration that
  reuses nothing, so it is an upper figure for a tuned implementation.
- Confirmation resumes discovery's primitive levels with the added bound. A confirmation designed to reuse the
  body's own calls was not built.
- Same generators as before. No whole task repeats a scoring task, but 71 of 158 familiar and 41 of 64
  composition tasks share a hidden program with one. Environment C is not built.
- "Identified" is relative to the bounded language (at most 7, negation over atoms, no quantifiers).
- The witness's edit set was chosen once, in screening, and not tuned further.

## 8. What survives

| Organ | State |
|---|---|
| Acceptance stated as a named contract, apart from recruitment | survives |
| Competitor witness | survives: sound, cheap, incomplete |
| Exhaustive identification within N | survives as reference; too costly as the default |
| Incumbent-bounded exact confirmation | sound; rejected for acceleration |
| Certified-least-size contract | weak: faster, but uniqueness unchecked adds wrong answers |
| Ranking discovered candidates | rejected as a justification |
| Frequency prior | rejected |
| Deepened library-free search | not adopted |

## 9. Recommendation for hierarchical acquisition

Open rung V as development, under these conditions:

1. Nested definitions must expand into the same bounded primitive universe. Then facts 1 to 5 and every
   contract here carry over unchanged, and nothing in rung IV needs rebuilding. If they can express programs
   outside it, the candidate space changes and the facts must be restated first.
2. Judge it under `witness`, with `first` shown beside it, and report how many single answers are identified.
   Do not count speed under `first` as speed to a justified answer.
3. Do not expect rung V to move identification. It can change which preference is found sooner.
4. Keep `exact` as the check that a new mechanism has not changed the library-free verdict.

The decision this rung leaves open is the owner's: whether a fast answer labelled "preferred, unrefuted" is
useful. If only the library-free preference or a certified meaning is acceptable, this campaign's libraries
do not provide acceleration on B or composed tasks, and confirmation, not hierarchy, is the next problem.

## Predictions

Committed at `38363925` before the fresh tasks were generated. 9 of 14 met, 5 missed in whole or part.

| # | Prediction | Outcome |
|---|---|---|
| 1 | Exact confirmation returns the library-free survivors everywhere | Met |
| 2 | `R exact` saves nothing on B or composed (0.90-1.15, total 0.95-1.05) | Met: 1.031, 1.123; 0.987, 1.007 |
| 3 | `R exact` below 1.0 on compositions | Met: 0.690 |
| 4 | `witness` at most 1.10 times `first` on B and composed | Met: 1.062, 1.068 |
| 5 | `witness` no more single wrong than library-free; at most 1 new wrong | Met: new 1.0, 0.0 |
| 6 | Witness shows at least 80% of ambiguous hits on B and composed | **Missed on B**: 56%; composed 82% |
| 7 | `witness` correct within 2 of library-free | **Missed on composed**: 2.2 above; B 1.2 below |
| 8 | `least` 0.85-1.05 on B, 0.45-0.65 on composed, more wrong than `witness` | **Missed on B**: 0.759; rest met |
| 9 | Frequency prior makes more new wrong than gains | Met |
| 10 | Unidentified single answers at least 12%, 8%, 25% | Met: 28%, 19%, 43% |
| 11 | Certification at least twice the library-free search | Met: 3.8, 2.2 |
| 12 | First answer differs by order at most 3% of B and 10% of composed; union differs on 3% or more | **Missed on B**: 10.0%; rest met |
| 13 | Deepened search below 0.90 with total above 1.0 | **Missed on composed**: 0.902; rest met |
| 14 | Nothing incomplete | Met |

## Attempts

- `pa-replay-a001`: rung III receipts replayed. Candidate texts and primitive sizes were not recorded there, so
  only equality and correctness could be read.
- `pa-command-a001`: the first screening command failed before any task (the new command was not dispatched).
- `pa-screen-a001`: screening. `pa-screen-a002`: with certification and the deepened search added.
- `pa-identify-screen-a001`: identification reference on the screening tasks.
- `pa-fresh-a001`: the timed fresh run. `pa-identify-a001`: its reference.

## Reproducing

```
cargo test --release -p grimoire-forge            # in workspace/
bash receipts/pa-fresh.sh
python -B -X utf8 analysis/accept.py receipts/pa-fresh-a001 receipts/pa-identify-a001
python -B -X utf8 analysis/accept_extra.py receipts/pa-fresh-a001
```

Figures: `receipts/pa-figures.txt`. Code: `workspace/crates/grimoire-forge/src/accept.rs`.
