# Functional uncertainty atlas (AE-03A)
Covers the commissioned FUNCTIONAL-UNCERTAINTY-ATLAS and QUERY-SPECIFIC-DENOTATION-REPORT.
Evidence: `manifests/a_exact_summary.json`, `a_learned_summary.json`, `JOINT-HYPOTHESIS-VERIFICATION.json`; raw rows in `D:\Kinetic-Kammi\Research-Banks\AE-03\raw`.

## Exact reference (G2)
Joint posterior over whole functions, checked against a second implementation that enumerates programs and interprets them one value at a time.

| Family | Behaviours (n=2 / n=3) | Max probability difference |
|---|---|---|
| unrestricted SourceMap, permutations, grammar ≤ 2, content guard | up to 612 at n=3 | ≤ 1.8e-15 |
| factorised form vs joint (unrestricted, n=3) | — | 7.8e-16 |

**Exact factorisation.** With an unrestricted SourceMap, a product prior and independent per-slot noise, the posterior is a product over output slots. That reference is exact at any arity. Joint constraints matter only for restricted families.

## A query can be answered before the function is known
Noise-free, n=3, 1000 tasks per cell. "Answered" means every surviving function gives the same output for the query; all answered cases were correct and the hidden function was never eliminated.

| Family | after 1 obs: identified / answered | after 3 obs: identified / answered |
|---|---|---|
| unrestricted | 6 % / 25 % | 82 % / 88 % |
| permutations | 22 % / 46 % | 90 % / 93 % |
| grammar ≤ 2 | 7 % / 28 % | 82 % / 88 % |
| content guard | 0 % / 18 % | 11 % / 50 % |

## Outcomes the learner distinguishes
identified · ambiguous but agreed · ambiguous and divergent · contradictory (same input, different outputs) · out of grammar (nothing fits, no direct contradiction) · insufficient (no evidence) · exhausted (search budget).
Contradiction and an inadequate family cannot always be told apart: with different inputs, noise-free conflicting evidence shows up only as "nothing fits".

## Coherence: per-coordinate argmax (U0) against the joint posterior (U1)
| Family | incoherent U0 answers after 1 / 3 obs | query accuracy U0 → U1 after 1 obs |
|---|---|---|
| permutations n=3 | 60 % / 18 % | 0.18 → 0.43 |
| permutations n=4 | 80 % / 33 % | 0.10 → 0.24 |
| grammar ≤ 2 | 0–2 % | no consistent gain |

Joint inference matters when the constraint couples coordinates (permutation: no source used twice). For the small primitive grammar it makes almost no difference. Counterexamples: `manifests/lacey_coherence_packet.json`.

## Noisy evidence and selective risk
Act when the predictive mode is ≥ 0.95. n=3, eps=0.1, matched noise level:

| observations | coverage | error when acting | ECE |
|---|---|---|---|
| 2 | 0.17 | 0.020 | 0.047 |
| 4 | 0.70 | 0.005 | 0.019 |
| 8 | 0.98 | 0.002 | 0.004 |

Assuming too little noise (0.02) raises error-when-acting to 0.078 at 2 observations; assuming too much (0.3) only costs coverage. When the true noise is 0.25 and 0.1 is assumed, error-when-acting reaches 0.066. Posterior concentration is not logical certainty.

## Learned hypothesis scoring (U4), three seeds each
Arity-independent edge scorer trained at n ∈ {3,4} only. Dev-selected support threshold 0.01.

| Variant | state agreement with exact | ECE | counterfactual pairs both correct | note |
|---|---|---|---|---|
| equality features, sum pooling | 1.000 | 0.001–0.002 | 1.000 | mean TV to exact ≤ 0.017 in every cell |
| equality features, mean pooling | 1.000 | 0.007–0.008 | 1.000 | TV up to 0.108 with noise: mean pooling forgets how much evidence there was |
| raw one-hot values, sum pooling | 1.000 | 0.002 | 1.000 | learns equality by itself |

This task is easy for these architectures: noise-free it is elimination, and sum pooling of per-edge matches can express the exact posterior. The result shows the representation is adequate, not that it learned something deep. It costs more than the closed-form factorised update, which is exact.

## Sparse banks and verification (n=8, 3 observations)
- U3, 256 hypotheses drawn from the prior: no survivor in any task.
- U5, 256 proposed by the learned marginals then checked exactly: ≥ 99 % survive and cover the true answer in 99.7–100 % of tasks.

## Failure the learned scorer cannot report
On value-modifying evidence the exact reference rejects the family in 100 % of tasks. The scorer's softmax always sums to one: 1–54 % of coordinates still exceed 0.95 confidence, depending on variant and seed. A learned scorer needs an exact check, or a separate surprise statistic, beside it.
