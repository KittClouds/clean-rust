# GR-04 · Amendment A1 (prospective, written before implementation)

Date: 2026-12-12. Campaign `grimoire-gr04-abstraction-forge-v01`. Authority: `OWNER_GO__GRIMOIRE__GR04__DEVELOPMENT_A001` with the Scientist 1 A0 design review. Development only; no terminal population, seed or promotion.

A0 (`GR04-DESIGN-A0.md`) and its checks stay unchanged at commit `83082a48`. This file governs where the two differ.

## 1. Decisions

| Id | Disposition |
|---|---|
| D1 | Primary outcome: geometric mean of the paired ratio `r_i = C_L,i / C_0,i` of distinct canonical candidates evaluated, over held-out tasks that are independently identifiable and correctly resolved by both arms. Every incorrect, ambiguous and incomplete outcome, generation overhead, wall time, acquisition and recruitment cost is reported beside it. Terminal thresholds are proposed after development. |
| D2 | Minimal abstraction is primary. Lifted constants are a separate declared-prior condition. A bounded sharing-refinement diagnostic compares shared with independent parameters. |
| D3 | Reject an application whose own instance loses an operand to deduplication. Overlap between separate applications in one program is permitted. |
| D4 | Bounded exact operand-subset cover under flattened `AND`/`OR` (at most 16 operands), tracking component count for the header. |
| D5 | Acquire flat definitions only. Represent and resource-account hierarchy; validate acyclicity explicitly (a content hash alone does not establish it). |
| D6 | Hidden closed propositions with four-valued world statuses. Minimum-cost consistency is not identification. |
| D7 | Search order is minimum component cost over legal encodings of the canonical expanded program. Bit-length order is a secondary ablation. B4 optimizes distinct-program expenditure. |
| D8 | Inherited mathematics is rechecked against an independent reference. |

## 2. Search order and universe

`c(atom)=c(call)=1`, `c(not p)=c(Q p)=1+c(p)`, `c(and|or)=1+Σc(p_i)`. Term arguments are not counted. `ℓ_L(P)` is the least `c` over legal encodings of `P` under library `L`.

**Universe.** All arms search the same set: canonical programs whose *inline* component cost is at most `S_max`, built from the task's atoms under declared rules (which connectives, where negation may occur, quantifier depth, no vacuous quantifier). Membership is a property of the expanded program, so a definition cannot reach beyond the inline bound. The set is closed under subterms, so composing distinct programs of lower levels is complete. `ℓ_L(P) ≤ c_inline(P) ≤ S_max`, so enumerating levels `1..S_max` is exhaustive. A candidate budget ends a search as `INCOMPLETE`, never as `EXHAUSTED`.

Counts kept apart: compositions generated, distinct canonical programs admitted, distinct closed candidates evaluated.

## 3. Stopping and the two controls

The learner finishes the cost level holding the first consistent program. The expected rank of the first consistent candidate under uniform order within a level is also reported, so both contracts stay visible.

| Restricted model (16 atoms, 4-atom targets, one pair definition) | Baseline | Reusable | Nonreusable | Reuse threshold |
|---|---:|---:|---:|---:|
| First-target expected rank | 1606.5 | 469 | 1834 | 1/6 |
| Complete-level expenditure | 2516 | 787 | 2880 | 4/23 |

Uniform targets give reuse 1/20, a first-target harm of 9.91% and a complete-level harm of 10.3080%. These are conjunction-model identities, not predictions.

A0 §5.6's "target shorter than a definition application" is impossible under unit call cost. It is replaced by cost-level competitors, near-miss abstractions and constructed observational mimics. A0 §5.6 credited 9.91% to pass I; it is from pass II.

## 4. Outcomes

Search outcome per arm: `MINIMAL_CONSISTENT`, `MINIMAL_AMBIGUOUS` (more than one semantic class at the minimum level), `INCOMPLETE`, `EXHAUSTED`. Reference certificate per task, independent of any library: `IDENTIFIED` (every consistent program in the whole universe is equivalent) or `OBSERVATIONALLY_INSUFFICIENT`.

Equivalence is exact over all four-valued assignments when at most 10 ground atoms are relevant, and otherwise **sampled**; a sampled result is reported as sampled and is never a proof. Canonical identity, equivalence, observed agreement and hidden-target correctness are four different fields.

## 5. Acquisition

**Candidate grammar.** Templates of inline cost at least 2 (a one-atom body cannot lower a component cost). Sites are subtrees and operand sub-multisets of size ≥ 2. The minimal condition admits generalizations that are least general for the set of sites they match; this retains constants that never varied. Completeness is claimed only against the independent brute-force reference on its bounded population, not for ACI anti-unification in general.

**B4.** `J_search(L) = Σ_p N_L(ℓ_L(p))`, `N_L(c)` the number of distinct universe programs with `ℓ_L ≤ c`. Leave-one-program-out: a definition helps program `p` only if it is also a candidate of the history without `p`. Task and target information never enters acquisition or recruitment.

## 6. Description code

Elias gamma for counts `n+1` (library size, arity, program count) and `n−1` (operand count). Node tag 4 bits. Table indices are `⌈log₂ n⌉` bits, 0 when `n ≤ 1`: predicates, concepts, domains, entities, literals, definitions (library size; a body sees only earlier definitions), parameters (arity of the enclosing definition), variables (binder depth). Term kind 2 bits. Parameter types 3 bits. Symbol tables are common to all methods and excluded. A decoder must round-trip every encoding. Cost statements hold for this code only; maximal sharing and lifting results are not general.

## 7. Expansion limits

Dependencies must already exist and be acyclic. Before building, saturating bounds are computed for K0 syntax nodes (≤ 4096, counting every list and word as the frozen reader does), list depth (≤ 128), binder depth (≤ 32), canonical bytes (≤ 65,536) and steps (≤ 1,000,000). These are **pre-normalization** policy bounds: refusal is `RESOURCE_REFUSED`, not invalidity, because deduplication could shrink a refused instance. The kernel's own validator then decides the built expression. The kernel is not modified. A0's "level 11" figure used a toy node measure and is rechecked under the kernel's.

## 8. Tasks

Every varying argument of a target is an identity absent from the history. A constant that never varied in a generating template ("anchor") is also declared in the task registry; otherwise a retained-constant definition would be inapplicable by construction and test nothing. This narrows A0 §5.1 and is a declared departure.

## 9. Gematria separation

Definition = acquired template; body = the existing K0 program; certificate = canonical reconstruction and type/scope validation; applicability = signature, registry generation, parameter types and resource limits. No new numerical representation and no sibling code.

## 10. Exit conditions

As A0 §7, with: the reference shares no code with the learner beyond the frozen kernel; kernel behavior probes are fixtures; the twelve defect controls are applied as source patches to scratch copies and each must be detected.
