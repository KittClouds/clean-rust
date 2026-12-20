# Applicability candidate: desk feasibility review v01

**Disposition:** `CONSTRUCTION_NOT_READY`; retain the confirmatory gates. This review inventories mechanisms only. It does not create task rows or validate construction independence, parser coverage, staffing, resource use, or model performance. Parent: [clarification v01](<C:/code land/clean-rust/docs/frozen-fabrique-applicability-design-clarification-v01-20261112.md>).

## Mechanism inventory

The unit sought is a distinct construction mechanism with its entire semantic family and renderings, not a topic, seed, entity name, synonym, paraphrase, role permutation, label, or three-state counterfactual. The following are **12 proposed mechanism clusters**, not 12 verified independent families. Each would require a separately specified construction grammar and an independent semantic audit before it could support a split.

| ID | Proposed mechanism | Distinctive dependency | Duplicate/correlation concern |
|---|---|---|---|
| M1 | Unary properties on the action's actor | Actor identity shared across conditions | Renaming properties/entities or moving the missing fact is the same mechanism. |
| M2 | Unary properties on action object | Object identity shared across conditions | Can collapse into M1 under a typed role renaming; keep paired clusters together unless grammar requires a different binding operation. |
| M3 | Actor and object properties | Two role-indexed unary conditions | M1/M2 conjunction is compositional but may be generated from the same production rules; audit leakage. |
| M4 | Actor-to-object binary relationship plus actor property | One typed relation and one unary requirement | Passive/active renderings and reversed actors are controls, not independent mechanisms. |
| M5 | Actor-to-object relationship plus object property | Relation plus different unary binding | M4/M5 may be role-renaming equivalents; require distinct dependency syntax to separate. |
| M6 | Two differently typed relations sharing an actor | Common relation argument must bind | Predicate substitution alone does not distinguish it from M4 or another M6 instance. |
| M7 | Two relations sharing an object | Object is common argument | Often isomorphic to M6; group if only roles are renamed. |
| M8 | One relation whose two arguments each satisfy a property | Conjunction binds both relation endpoints | May reduce to M3+M4; grammar and independently held-out operation must be predeclared. |
| M9 | Two relations joined through an intermediate participant | Intermediate identity binds across conditions | Resembles graph joins in the relational archive; does not by itself demonstrate a distinct useful operator. |
| M10 | Two relations with different intermediate participants | Avoid merging two similar bindings | Naming and distracting participants do not create distinct families; confusable with M9. |
| M11 | Actor requirement plus an explicitly scoped resource condition | Bind evidence to action-specific resource | Surface scope marker may let lexical rules solve it; if grammar reduces to typed unary facts, merge with M3. |
| M12 | Two participant-indexed conditions expressed with shared linguistic scope | Recover which argument each condition applies to | Is a structural-language challenge only if scope varies beyond rewording; could collapse into M3. |

After isomorphism and shared-production grouping, M1/M2, M4/M5, M6/M7, M9/M10 and M11/M3 can each collapse. M8 and M12 may also collapse into combinations already present. Thus even **12** is an optimistic design inventory; it provides no defensible evidence for 210 construction families or 60 independent held-out mechanisms. The parent allocation's three broad categories are not demonstrably disjoint independent sampling strata. Holding out semantic roots within one mechanism could estimate fresh-instance transfer, but cannot be reported as held-out construction-family transfer. Matched siblings, syntax variants, role reversals, distractors and additional BLOCKED variants remain clustered within their mechanism/root.

## Verdict on the proposed 120 / 30 / 60 split

**Not justified.** The proposed mechanisms, independent reviewer and adjudicator have not been bound, and the taxonomy does not substantiate 210 independent families. The 16-hour author and 16-hour reviewer caps would require each to cover 210 families, four semantic states and two representations: about 13.1 families/hour, or 4.6 minutes per family, before accounting for the planned taxonomy, independent oracle validation, blind annotations, cross-split leakage audit, conflict resolution and documentation. After the parent's allocated overhead, the ten authoring hours imply 21 families/hour (2.86 minutes/family); the ten blinded-review hours impose the same rate. A distinct 4-hour adjudicator is unappointed. These are arithmetic workload rates, not observed throughput; feasibility is unverified.

The N-parser region requires parsing all three core states for at least 59/60 held-out families before its 5% false-APPLICABLE bound can be applied. No actual parser, grammar, coverage or CPU timing has been inspected or tested for this new task; the requirement is unverified. Equal public rule/evidence information is conceptually specified, but S serialization, N tokenization, parser failures and entity detection require executable audits before equal information or end-to-end cost can be claimed. The proposed 100k head / 5m reference caps, 1,000 updates, 2 GPU-hours, 30 GPU-minutes, 8 GiB GPU and 16 GiB RAM ceilings are unbenchmarked; backbone and tokenizer are unbound. No acquisition/latency claim follows. Exact symbolic rules will necessarily win the S diagnostic if the public tuples are well formed, and success there cannot establish end-to-end natural-language value.

## Superiority sensitivity

For illustration only, assume 60 iid held-out families sampled from a defined frame, one frozen arm versus one comparator, `p_w` the probability the frozen arm alone succeeds, `p_l` that only the comparator succeeds, and other families tied. Enumerate the multinomial distribution exactly. A comparison passes only when `w−l ≥ 6` and the one-sided exact sign-test p-value is at most 0.025. The 0.025 cutoff is the more stringent first Holm threshold for two references, so the numbers below are a conservative single-comparison sensitivity, **not** the probability both comparisons pass, and omit the separate reliability and cheaper-method stop gates.

| `p_w` | `p_l` | True family-success difference | Probability one comparison passes the above criteria |
|---:|---:|---:|---:|
| 0.15 | 0.05 | +10 pp | 30.8% |
| 0.20 | 0.10 | +10 pp | 22.1% |
| 0.25 | 0.15 | +10 pp | 16.9% |
| 0.20 | 0.05 | +15 pp | 58.1% |
| 0.30 | 0.05 | +25 pp | 91.9% |

These assumptions are hypothetical and not pilot estimates. Correlated construction mechanisms, nonrandom author selection or dependence between comparator outcomes can reduce or alter the operating characteristics; the probability of passing both references cannot exceed the smaller marginal probability. Conditional on iid families, 0/60 false-APPLICABLE families gives a one-sided 95% upper bound of 4.87%; a fixed convenience inventory does not support that population interpretation. The reliability criterion, zero observed false-APPLICABLE families, cheaper-method stop, +10 pp gate and paired Holm test remain unchanged. The 60-family test is demanding and has weak probability of detecting a true +10 pp difference under the illustrated assumptions.

## A smaller estimand, without lowering qualification standards

If a separately approved feasibility design is requested, propose a **non-confirmatory mechanism audit** using at most the 12 clusters listed above: group isomorphic constructions first, then reserve disjoint clusters for illustrative FIT/DEV/held-out roles only after an independent reviewer accepts the mapping. A concrete upper-bound allocation is 4/2/6 clusters; if duplicates collapse, the number decreases and the result is NOT EVALUABLE for held-out structural transfer rather than being padded with synonyms. Its estimand is qualitative behavior on the specifically authored, disjoint mechanism clusters and matched perturbations, not population-level reliability or superiority. With zero errors in six independent sampled clusters the one-sided 95% upper bound is 39.3%, not 5%; if fixed convenience clusters are used, even that sampling bound is inapplicable. It cannot pass or replace any confirmatory gate, qualify a callable machine, or trigger a new run automatically. Such an audit would still require its own approved scope and construction/exposure grants; no examples are supplied here.

The confirmatory path needs at least 59 **independently sampled** held-out families to achieve the unchanged one-sided 5% bound with zero false-APPLICABLE families; the planned 60 allows three equal strata, but requires a defensible sampling frame and independent construction taxonomy. Those families are in addition to disjoint FIT and DEV mechanisms. There is no evidence this inventory can supply them. A larger instance-level test can answer a different question, but would require an explicitly new estimand and cannot silently substitute instances for independent structures.

## Decision and minimal next authorization

**Stop before construction.** No scientific execution is ready under the stated sample, staffing and budget. Chief and the program owner may either close this candidate as infeasible under the current contract, or authorize a separate bounded **taxonomy-and-staffing feasibility assessment only**: identify an independent methodologist, author, blinded reviewer and independent adjudicator; define a legitimate construction sampling frame and duplicate/isomorphism rules; independently estimate throughput and full end-to-end comparator costs using existing public specifications; then return a binding feasibility report and a prospective amendment if needed. That authority must expressly exclude task/example generation, source-panel or restricted-history access, model loading, fitting, GPU work and terminal exposure. If even these paper roles cannot be staffed, stop with that blocker. No new protocol or amendment is sealed by this review.

Gate A remains unresolved, E4-01 closed, RP02 restricted material excluded, generated-answer comparison separate, and all established numerical qualification gates unchanged.
