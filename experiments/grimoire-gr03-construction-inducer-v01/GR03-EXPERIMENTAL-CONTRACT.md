# GR-03 · Experimental contract (A0, V01)

Prospective. Fixed at the terminal freeze.

## 1. What can and cannot be discovered

With exhaustive enumeration, an expressible target is generated and, if the observations isolate it, survives. So on trials the oracle certifies as **expressible and identifiable**, anything below 100% is a defect, and the 90% and 95% targets cannot distinguish a good idea from a bad one. The principal empirical findings (owner decision, 2026-12-08) are:

1. expressible construction-family coverage;
2. observation efficiency;
3. structural underdetermination;
4. out-of-space false identification and publication;
5. applicability generalization;
6. compositional transfer;
7. registry interference;
8. acquisition and application cost.

Twelve families written by the same author as the grammar test the mechanism, not natural grammar.

## 2. Population: 256 trials

| Stratum | GR03-S | GR03-D | Total |
|---|---|---|---|
| Binding induction | 24 | 24 | 48 |
| Pattern induction | 32 | 16 | 48 |
| Joint induction | 32 | 32 | 64 |
| Spurious or correlated meanings | 0 | 32 | 32 |
| Underdetermined | 16 | 16 | 32 |
| Out-of-space | 0 | 16 | 16 |
| Resource-limited | 8 | 8 | 16 |
| **Total** | 112 | 144 | 256 |

About twelve hidden families, of which at least four are **absent from development** and are the only support for an unseen-family claim. Claims are reported separately for unseen expression, lexical manifestation, binding, construction instance and family. Out-of-space and per-family cells are small; report counts with exact binomial intervals as exploratory.

The oracle decides eligibility (expressible, identifiable) **before** the learner runs, with a checker that does not call the learner. Joint accuracy is also reported over all joint trials, including inexpressible ones.

### Conditions

The 256 trials run under **P0**. **P1** replays the 64 joint trials. **P2** replays a 16-trial subset of them, chosen by seed before execution; it adds no population. Direct-observation and composed-observation identifications are reported apart. Applicability observations are counted in their own column everywhere.

## 3. Baselines

B0 memorisation (programs in S; statuses only in D); B1 fixed pattern bank; B2 positional binding; B3 first compatible candidate in canonical order. The exhaustive enumerator is a reference, not a competitor. In GR03-D, B0 never sees a program, so program agreement against it is vacuous and is not used as evidence.

## 4. Criteria

| Capability | Criterion | Nature |
|---|---|---|
| Enumeration, typing, binding on identifiable controls | exact | conformance |
| No forced singleton; no publication after incompleteness; registry and authority checks; historical generations unchanged | zero violations | conformance |
| Structural induction (S, eligible) | at least 95% | implied by conformance |
| Joint identified and qualified (eligible, by regime) | at least 90% | implied by conformance where identifiable; informative where sequences are passive |
| Transfer conditional on publication | at least 95% exact programs | experimental; also report end to end |

Reported without threshold: false publication, overgeneralization, overlap, observation counts, candidate growth, cost.

Transfer is only required where the induced result category permits the composition; a closed clause is not scored on negation or quantified subjects.

## 5. Controls

| ID | Defect | Detected by |
|---|---|---|
| D01 | Target visible in D | gold permutation changes behaviour |
| D02 | Supplied target pattern | pattern differs per seeded family; a new-family fixture |
| D03 | Capture-role coupling broken | S fixture with two distinct captures |
| D04 | Binding swapped | asymmetric world |
| D05 | Repeated variable dropped | repeated-participant family |
| D06 | Unsound type pruning | candidate-set equality with a hand-listed set |
| D07 | Observational merge | symmetric-world fixture must keep two |
| D08 | Incomplete treated as complete | limit fixture |
| D09 | Publish unqualified | insufficient-qualification fixture |
| D10 | Qualification data used in induction | instrumented read check |
| D11 | Evidence admitted | world digest and source check |
| D12 | Existing construction replaced | historical replay |
| D13 | Transfer expressions memorised | unseen compositions |
| D14 | Near-miss accepted silently | applicability cases |
| D15 | Provenance misassigned | two demonstrations sharing an entity |

Ablations: no anti-unification (fixed bank), no binding search, no restriction, single survivor, no qualification, memorisation instead of publication. The interface comparison is the P1 and P2 conditions.

## 6. Measurements and custody

Directive sections 20 and 28. Synthesis time and K0 time reported apart; acquisition apart from application. A correction after exposure needs fresh trials. Failed runs are registered.
