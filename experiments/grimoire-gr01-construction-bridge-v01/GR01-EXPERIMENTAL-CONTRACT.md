# GR-01 · Experimental contract (A0, V01)

Status: prospective. **Acceptance criteria in section 5 are proposals until the terminal freeze**; after it they cannot change.

## 1. Hypotheses and what would count against them

| H | Claim | Measured on | Counter-evidence |
|---|---|---|---|
| H1 | Equivalent structures emit one canonical program | Active/passive and equivalent-form pairs | A pair with different programs |
| H2 | Role changes change the program | Role-reversal pairs | A reversed pair with the same program |
| H3 | Unseen combinations compose | Novel-composition stratum | Wrong or missing program without a new template |
| H4 | Scope is preserved | Scope pairs with distinguishing worlds | Same program for a scope pair, or wrong order |
| H5 | Abstention classes stay distinct | Ambiguous, unknown, unsupported, unresolved, incomplete | Confusion between classes, or an invented program |
| H6 | Recognition and transduction errors are separable | R1 perturbations with their R0 twins | An outcome change not attributable to the declared operation |

## 2. Terminal population

| Primary stratum | Cases |
|---|---|
| Known construction forms | 200 |
| Unseen entity combinations | 200 |
| Role reversal | 150 |
| Novel combinations of known constructions | 200 |
| Ambiguous or incomplete bindings | 150 |
| Unknown constructions | 100 |
| **Total** | **1000** |

- A **combination** is the unlabelled-leaf derivation tree of construction ids. A novel-composition case's tree must be absent from every development case; the generator checks this mechanically. Entity substitution does not make a case novel.
- Unsupported-target cases (at least 40) and search-limit cases (at least 20) sit inside the last two strata and are counted separately.
- R1 cases are twins of R0 cases and are counted separately from the 1000.
- The manifest reports unique sources, envelopes, expected programs, construction trees, ambiguity sets and worlds.
- Gold programs are written by the generator from its own semantic specification of each sentence shape, without calling the transducer.

**Limitation, declared in advance:** one author writes the constructions, the generator and the gold. Agreement shows that the mechanism implements its specification and composes beyond the tested trees. It does not show coverage of English.

## 3. Development bank

At least one passing and one failing fixture for each item in directive section 12.2. Development may be iterated; failed attempts are kept with their own run identities.

## 4. Baselines

Both receive the same envelope and environment.

- **B0, whole-expression lookup:** dictionary from token-lemma sequence to program, filled from every development case and nothing else. Miss → `UNKNOWN_CONSTRUCTION`.
- **B1, positional roles:** finds one predicate anchor; assigns the entity occurrences in left-to-right order to (first, second); applies `NOT` if a `not` anchor exists and `ASK` if the sentence ends in `?`. No other structure.

Each baseline's knowledge inventory (entries or rules, with counts) goes in the terminal receipt next to the construction count.

## 5. Acceptance criteria (proposed)

All on R0 terminal cases. "Exact" means equal (act, canonical form), or equal program set for ambiguity.

| H | `SUPPORTED` if | `NOT_SUPPORTED` if | otherwise |
|---|---|---|---|
| H1 | every equivalence pair emits equal and correct programs | any pair differs | `INCONCLUSIVE` (equal but wrong) |
| H2 | every reversal pair is correct and distinct | any pair collapses | `INCONCLUSIVE` |
| H3 | exact ≥ 0.95 on novel combinations and above both baselines | exact < 0.80 | `INCONCLUSIVE` |
| H4 | every scope pair exact, and the worlds separate them | any pair collapses or reverses | `INCONCLUSIVE` |
| H5 | no invented program on unknown or unsupported cases, no `INCOMPLETE` case reported as anything else, and class accuracy ≥ 0.95 | any invented program or relabelled incompletion | `INCONCLUSIVE` |
| H6 | every R1 outcome matches the change predicted for its operation | fewer than 0.90 match | `INCONCLUSIVE` |

`GR01_CONSTRUCTION_BRIDGE_QUALIFIED` needs Gates A, B, C and E and all six `SUPPORTED`. A valid run that misses any of these is `CHARACTERIZED`. An integrity or correctness problem is `HOLD`.

## 6. Mechanism controls

| ID | Injected defect | Detecting check |
|---|---|---|
| D01 | Swap participant roles | Active-form gold program |
| D02 | Ignore role types | Entity in a literal-typed role must be rejected |
| D03 | Drop negation | Negated fixture |
| D04 | Reverse quantifier order | Scope pair and its distinguishing world |
| D05 | Lose binder scope | Nested-quantifier fixture using both variables |
| D06 | Keep only the first interpretation | Two-reading fixture |
| D07 | Fall back to a known predicate | Unknown-construction fixture |
| D08 | Report incomplete as resolved or unknown | Limit fixture |
| D09 | Admit from a proposal | Store evidence generation unchanged check, plus the source check |
| D10 | Misassociate occurrence provenance | Two occurrences of one entity with distinct spans |

Defects are applied to scratch copies; the source tree has no defect switch. A compile failure does not count as detection. The unmodified control must pass.

**Ablations:** no role-binding maps; no composition (depth 1); no ambiguity preservation; no guards. Each is reported with all measurements, whether or not it makes anything worse.

## 7. Measurements

Program exactness; per-role and whole-binding accuracy; scope accuracy; accuracy split into seen expression / unseen entities / unseen combination / unknown primitive; ambiguity recovered, unexpected, omitted, wrongly resolved; a confusion matrix over outcome classes; execution agreement (secondary); per-stage times, end-to-end time, candidate counts, search work, peak memory and registry size. K0 evaluation time is reported apart. P50 and P95 are reported; P99 only for stages with at least 1000 timed samples.

## 8. Custody

Freeze, in one manifest: GR-01 source, the qualified GR-00 identity, construction registry, generator, scorer, population and gold. Then run the terminal set once. A correction after exposure needs a new population for any unseen-case claim. Runs are registered through the local Library route, failures included.
