# ROB-04 · B0 Computational Composition Workbench (D06) v01

Status: development fixture. Exploratory. Synthetic. AI-authored by the operator of this flight, single author, not human-reviewed. No canonical promotion. No production mutation. Not a protected or independent evaluation population. Not used for any tuning claim.

## 1. What it is

`workbench/cwb_v01.json` is a shared, openly exposed diagnostic and regression instrument for the ROB-04 composition questions (SQ3 to SQ5). It holds 47 cases: 36 base diagnostic cases (12 families × positive, null and adversarial) and 11 control cases (one per required control).

Each case carries:
- a need (the query), a set of small synthetic passages with namespace, document, revision and runtime visibility,
- an `expected` block (outcome, witness set, evidence obligation written as a boolean expression),
- a `basis` sentence stating the design rule the expected outcome follows from.

The `expected` block is evaluator-only. Feasible arms must not read it. This is the G1 requirement that oracle information stays inaccessible to feasible arms. No harness that reads the workbench has been built in this flight.

## 2. Expected outcomes and how they were set

Expected outcomes were written from the design rule in each case's `basis`, before any operator was built or run against the workbench. They are not derived from any GENESIS output. Where a case looks like a near-duplicate of another, it differs in exactly the factor the family tests (for example `CW04-A` uses the same wording as `CW04-P` but puts the two passages in different documents; `CW12-A` is `CW12-P` with acquisition cost 40 against a budget of 24).

Outcome vocabulary: SUPPORTED, ALREADY_SUFFICIENT, PARTIAL, UNRESOLVED, UNSUPPORTED, CONTRADICTORY, INSUFFICIENT, ABSENT, RESOURCE_LIMITED. The directive's separation of unresolved, unsupported, contradictory and insufficient is preserved.

## 3. Families (CW-01 to CW-12)

| ID | Territory | Positive | Null | Adversarial |
|---|---|---|---|---|
| CW-01 | Registered alias mismatch | CW01-P SUPPORTED | CW01-N UNRESOLVED | CW01-A INSUFFICIENT (alias scope excludes release) |
| CW-02 | Unknown entity mention | CW02-P SUPPORTED | CW02-N UNRESOLVED | CW02-A UNRESOLVED (two registry identities) |
| CW-03 | Existing but unexposed observation | CW03-P SUPPORTED (internal-only witness) | CW03-N UNRESOLVED | CW03-A SUPPORTED (newer exposed revision supersedes) |
| CW-04 | Qualification outside native passage boundary | CW04-P SUPPORTED | CW04-N UNRESOLVED | CW04-A UNSUPPORTED (two documents) |
| CW-05 | Lexically unreachable related source | CW05-P SUPPORTED | CW05-N UNRESOLVED | CW05-A UNSUPPORTED (cross-namespace conflict) |
| CW-06 | Indistinguishable relational witnesses | CW06-P SUPPORTED (scope distinguishes) | CW06-N UNRESOLVED | CW06-A SUPPORTED (duplicate not credited) |
| CW-07 | Jointly necessary evidence | CW07-P SUPPORTED | CW07-N PARTIAL | CW07-A INSUFFICIENT (scope mismatch) |
| CW-08 | Unsupported typed relationship | CW08-P SUPPORTED | CW08-N UNSUPPORTED | CW08-A UNSUPPORTED (withdrawn proposal) |
| CW-09 | Conflicting or obsolete revisions | CW09-P SUPPORTED | CW09-N CONTRADICTORY | CW09-A SUPPORTED (draft not admissible) |
| CW-10 | Already sufficient native evidence | CW10-P ALREADY_SUFFICIENT | CW10-N ALREADY_SUFFICIENT (mirror not credited) | CW10-A UNRESOLVED (unit missing) |
| CW-11 | Missing underlying information | CW11-P SUPPORTED | CW11-N UNRESOLVED | CW11-A UNRESOLVED (placeholder) |
| CW-12 | Useful but computationally expensive acquisition | CW12-P SUPPORTED (rank 31, cost 9) | CW12-N ALREADY_SUFFICIENT | CW12-A RESOURCE_LIMITED (cost 40 vs budget 24) |

## 4. Controls

| Control | Case | Expected |
|---|---|---|
| Missing information | CTL-01 | UNRESOLVED |
| Incorrect observation | CTL-02 | CONTRADICTORY |
| Permuted observation | CTL-03 | UNRESOLVED |
| Namespace mismatch | CTL-04 | INSUFFICIENT |
| Stale source revision | CTL-05 | SUPPORTED (current revision) |
| Incompatible authority | CTL-06 | UNSUPPORTED |
| Graph truncation and budget exhaustion | CTL-07 | INSUFFICIENT |
| Duplicate and overlapping evidence | CTL-08 | SUPPORTED (credited once) |
| Unsupported composition rule | CTL-09 | UNSUPPORTED |
| Already sufficient native evidence | CTL-10 | ALREADY_SUFFICIENT |
| Genuine source absence | CTL-11 | ABSENT |

Two controls named in the directive, "Incorrect observation" and "Permuted observation", are present as separate cases. The directive's list is covered in full.

## 5. Validation

`workbench/validate_cwb_v01.py` runs deterministic contract checks. Result: **PASS** (receipt `receipts/CWB_VALIDATION_V01.json`).

Checks performed:
- 47 cases; 36 base; 11 controls; 12 families with exactly positive, null and adversarial each; each control name present once.
- Outcome and kind vocabularies match the declared lists.
- Witnesses are a subset of the case's passages. Supporting outcomes carry at least one witness.
- Internal-only (runtime-invisible) passages appear only in CW-03.
- CW-12 cases carry native budget and rank and cost.
- No forbidden label-like keys (gold, grade, relevance, label, relevant, oracle) in cases or passages.
- No two cases share need, document, revision, text, rank, cost and native budget.

The validator does not run any GENESIS engine. It does not evaluate any operator.

## 6. Limits

- Synthetic, short passages. Language coverage is not measured. Passing these cases says nothing about natural text.
- Single author, AI-authored. No independent reviewer. Expected outcomes are the author's design rules.
- Diagnostic and regression use only. Results on this workbench cannot be read as transfer or as an evaluation.
- CW-03 includes internal-only witnesses. Their existence is a fixture assumption, not a measured runtime state.
- The workbench does not test native depth or budgets on natural roots. CW-12 uses declared rank and cost, not measured ones.

## 7. Not done

- No feasible operator has been run against the workbench. G1 (diagnostic integrity) is not yet evaluated: it requires the harness, which is not built.
- No prospective population (B1) has been constructed. Nothing from this workbench is to be reused as B1 audit material.
- No Library registration yet (D22).
