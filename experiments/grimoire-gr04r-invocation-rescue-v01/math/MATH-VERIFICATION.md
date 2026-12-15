# Verification of GR-04R Mathematical Pass I

Checker: [verify_math_pass1.py](verify_math_pass1.py), pure Python, shares no code with the native engine. Receipt: `receipts/math-a001/verify.json`. Review: AI only.

**Result: no discrepancy found in the restricted results.** The checker tests the claims; it does not reproduce the pass's own case counts, which came from scripts that were not supplied.

| Claim | How checked | Cases |
|---|---|---:|
| Two-plane representation `(P, Q = not N)` of the four-valued connectives | exhaustive against the K0 tables | 36 |
| Conjunctive and disjunctive demand equations | exhaustive over 6-bit triples | 262,144 each |
| Monotone context `F(x) = (x and u) or v`, `v <= u` | sampled contexts of depth 1 to 5 | 6,400 |
| Demand interval for a contextual hole | every input and target of those contexts | 102,400 |
| Single negated occurrence handled by dual contexts | sampled | 51,200 |
| Promotion Debt identity `C_S - C_0 = D_S - A_S` | exhaustive restricted conjunction models | 19,147 |
| No level reduction implies no saving | same | 19,147 |
| Interaction counterexample 14 / 12 / 12 / 13 | recomputed | 1 |
| Feature-partition optimum ordering | fixed-seed samples | 2,002 |
| Two-lane bound `B + floor(B/k)` | exhaustive small values | 19,200 |
| Quoted arithmetic (293,440; 592,840; 299,400; 0.47419; 75,156; 17,296; 59,640) | recomputed | 7 |

Pairwise interaction signs in those models: 3,495 positive, 5,241 negative, 7,428 zero. No sign can be assumed.

## Checks against the real mechanism

- The Promotion Debt identity was reconciled on all 14,336 task and portfolio rows of `census-a003`, with `N_S(k)` taken from the frozen GR-04 enumerator. No mismatch.
- The census reproduces the 768 candidate counts that overlap GR-04's recorded B0 and B2 rows.

## Scope notes on the pass (not errors)

1. **Candidates evaluated stops being the cost once search is demand-directed.** The identity is about complete enumeration. A goal-directed search builds far fewer programs, so its cost has to be read from construction, signature operations and time.
2. **The scheduling bound is in unit work.** Setting up the abstraction lane sits outside it.
3. **Signature equality is not enough for representative pruning.** The factored mode therefore keeps every member and only shares the combination step.
4. **Demand conditions filter operands for the parent connective only.** Exactness on deeper targets also needs the level below to be filtered only when nothing later composes from it, and unusable calls to be expanded before any level that can read them. Both rules are tested against eager search.
5. **Quantified and open-context demand is not implemented.** The universe used here has no quantifiers.
