# ROB-02A Preregistration v01: Typed Relationship Compatibility (Relation Ridge)

Status: preregistered before instrument generation, operator freeze and any outcome. Offline. Owner authority: "owner go" with the Relation Ridge plan. Review kind: `ai_only` throughout. Classification: exploratory, controlled and developmental.

## 1. Question

If correct, typed relationship observations were available, how much useful retrieval discrimination would they provide, beyond shared-entity observations? Are the responsibilities (predicate, ordered binding, scope, evidence polarity) separately useful, and does evidence reservation improve matched-budget selection without displacing strong evidence?

Natural extraction is excluded. Witnesses are authored or manually annotated and the mechanism is tested on them.

## 2. Hypotheses (from the plan)

- H1 Typed predicates improve discrimination beyond shared entities (arm P vs arm B).
- H2 Ordered binding improves discrimination beyond predicate recognition (O vs P).
- H3 Scope, granularity and time resolve further collisions (S vs O).
- H4 Polarity and modality preserve distinctions that co-occurrence hides (F vs S).
- H5 Compatible typed witnesses improve evidence selection under a fixed budget (selection probe).
- H6 Responsibilities are complementary rather than additive (interaction term, reported as an observation).
- H7 Authority-bound canonical equivalence participates as a restricted relation (canonical witnesses only, via the frozen ROB-01B-R validator).
- H8 Offline isolation (mandatory correctness; verified by Section 9).

## 3. Arms

Every arm sees the same typed witnesses and reveals progressively more fields. Each arm defines a bearing decision: whether the witness bears on the query's binding.

| Arm | Fields visible | Bearing rule |
|---|---|---|
| B bag of entities | operand set | every constant entity of the query is among the witness operands |
| P predicate | + predicate | B and the witness predicate equals the query predicate |
| O ordered | + ordered roles | P and operands match slot positions (or swapped for symmetric predicates); repeated variable consistent |
| S scoped | + sigma, granularity, time | O and sigma, granularity and time are compatible with the query |
| F full | + polarity, modality, provenance, authority | S and applicable under the full contract; the state from the operator |

Arm F outputs states. Arms B to S output only the bearing decision.

Ablations reported: Delta_roles = V(O) - V(P); Delta_scope = V(S) - V(O); Delta_evidence = V(F) - V(S), where V is the F1 of bearing against the strong-evidence label. These are incremental under this observation contract. They are not minimal information requirements.

## 4. Instrument

Controlled roots: 48 across six strata, eight per stratum. Development: 24 (four per stratum). Fresh audit: 24 (four per stratum). Development and audit use disjoint name pools and different seeds.

Per root: two queries.
- Q-basic: menu of 10 to 14 witnesses. Used for compatibility (Experiment A).
- Q-crowded: menu of 32 to 40 witnesses. Used for Experiment A and selection (Experiment B). Every root has one.

Strata and construction types (labels are fixed by construction, before outputs):

| Stratum | Constructed witness types | Reference state |
|---|---|---|
| R1 direction and inverses | exact support; reversed direction; licensed inverse (canonical symmetric swap); reversed-direction witness with the same operands | SUPPORT; BINDING_MISMATCH(reversed); SUPPORT; BINDING_MISMATCH(reversed) |
| R2 predicate substitution | predicate substitution (same operands); unsupported predicate phrasing | PREDICATE_MISMATCH; UNRESOLVED(unsupported) |
| R3 operands and binding | wrong third operand; repeated-variable inconsistency; repeated-variable consistent | BINDING_MISMATCH(entity_absent); BINDING_MISMATCH(repeated_variable); SUPPORT |
| R4 polarity and modality | explicit denial; hypothetical statement | OPPOSE; UNRESOLVED(hypothetical) |
| R5 namespace, granularity, time, revision | namespace substitution; granularity substitution on same_entity; stale revision; cross-kind valid implements; different-revision disagreement | UNRESOLVED(scope_mismatch); UNRESOLVED(granularity_mismatch); UNRESOLVED(time_mismatch); SUPPORT; UNRESOLVED(revision_ambiguous) |
| R6 conflict, provenance, underdetermination | genuine compatible conflict pair; missing provenance; hidden-premise twin (scope unstated); unrelated witness; correspondence destruction (operand order unknown on a directional predicate); provenance substitution (ungrounded span) | CONFLICT; UNRESOLVED(provenance_missing); UNRESOLVED(scope_unknown); BINDING_MISMATCH(entity_absent); UNRESOLVED(order_unknown); UNRESOLVED(provenance_invalid) |

Relevance (Section 5 of the contract): strong = SUPPORT, OPPOSE or CONFLICT for an answering binding; contextual = BINDING_MISMATCH(reversed); none otherwise.

Answers: each find query has two declared answers. Each verify query has one answering binding.

Crowded menus: each crowded menu contains 3 to 5 strong witnesses, 2 contextual witnesses, and the remaining candidates are hard negatives (predicate substitution, reversal, hypothetical, scope, time, unsupported predicate) and unrelated or duplicate witnesses. Native lexical overlap is assigned to hard negatives more often than to strong witnesses, so the baseline ordering is not an oracle. Menu composition determines results; no realism claim is made.

Defect and integrity controls (Section 7 of the plan):
- ID substitution: each dev and audit root is re-run with renamed entity ids. States must be identical.
- Duplicate witness: duplicated text must not add a second bearing copy in selection (dedup).

## 5. Natural-source typed panel

Twelve roots drawn from the ROB-01B-N natural KEP and SPARK candidate lines already pinned in `gen-v4-rob-01bn/sources/`. Each root's menu is the natural lines that mention its query identifiers (4 to 8 candidates; not crowded). Each line is manually annotated with a typed witness (predicate, operands, polarity, modality, sigma, time, provenance) before the operator is run on it. Labels per candidate are written manually before the operator is run.

Annotations are AI-only. No independent reviewer is available in this flight; this is disclosed as a limitation. The panel evaluates conditional computation on annotated natural observations, not extraction.

## 6. Metrics

Experiment A (compatibility, per arm and per stratum):
- Bearing precision, recall and F1 against the strong label.
- Hard-negative false-bearing rate.
- Arm F: exact state accuracy over the six states, and the count of unsupported commitments (F outputs SUPPORT, OPPOSE or CONFLICT where the reference is not).

Experiment B (conditional selection, crowded menus only):
- Capacity k = 8. Reserved compatible slots k_r = floor(8/4) = 2.
- Baseline: native lexical top-8.
- Arm selector: reserved slots take the top-2 bearing candidates for that arm by native score (ties by index); remaining slots fill in native order, skipping duplicates and already selected items.
- Per arm: G = newly selected relevant items not in baseline; L = baseline relevant items displaced; Delta V = G - L, reported separately for strong and contextual.
- Complete answer bindings: a find query is complete if each declared answer has a strong witness selected; a verify query is complete if a strong witness is selected.

Integrity: every audit operator state is compared with the reference. Any mismatch is reported with its witness.

## 7. Advancement and disposition

Following the plan (Section 17):
- Compatibility advancement: useful correct relationship judgments across independent roots; meaningful positive, negative and conflict cases; zero observed unsupported evidential commitments in the declared tested class.
- Retrieval advancement (only if the first holds): a useful matched-budget selection frontier without unexplained displacement of strong evidence.

Dispositions are assigned from observed results using the plan's table. No minimum positive gain is required.

## 8. Freeze and order of work

1. Relation contract and predicate signatures (this flight, first files).
2. Operator implementation, frozen by hash, before any instrument generation.
3. Development instrument generation (hash frozen), then development diagnostic run (not used to change the operator).
4. Natural panel annotation (manual), frozen by hash, before natural operator run.
5. Fresh audit instrument generation (hash frozen), then one audit run for Experiments A and B and the controls.
6. Deliverables and Library registration.

Any change to the operator after step 2 is a protocol deviation and is reported as one.

## 9. Isolation (H8)

The ROB-02A code imports only the frozen ROB-01B-R validator (for canonical equivalence) and the Python standard library. It does not import or read any native GENESIS module, state, score or W1-H/IDX artifact. Verified by a grep of imports and file paths in the receipts.

## 10. Disclosures

- Single author for contract, operator, instrument, natural annotations and reference labels. AI-only review. No independent reviewer.
- Controlled instruments: their reference states are fixed by construction. They test whether the operator recovers the constructed states, not whether the constructions match real retrieval demand.
- Evaluator-supplied menus only. No native result is claimed.
- Natural panel: twelve roots, small menus, manual annotation. Conditional computation only.
- The operator draft named in the plan was not in the repository. Design resolutions follow the plan text.
- FRIZZ-v02 and FIREFLY figures are cited context only. Not verified here. Nothing depends on them.
- Costs: operation counts only. No latency claim.
