# GR-00 SISA-K0 | ChatGPT-authored reference candidate R3

Disposition: `CHATGPT_REFERENCE_DRAFT_NOT_H11_CLEANROOM_QUALIFIED`.

This is a fresh Python standard-library implementation derived from the consolidated specification packet supplied in the ChatGPT conversation on 2026-12-08. The author participated in the preceding architectural discussion and saw development summaries and contracts. It did not read the existing Rust or Python implementation source, existing development fixture populations or candidate outputs during this implementation. It is not an information-isolated H11 clean-room attempt. The uploaded packet was not certified as frozen; this package binds the exact received bytes and explicitly records interpretation decisions. No IDE agent was used.

## Execute

Python 3.10+ (tested on the version in the JSON receipt):

```sh
python gr00_reference.py example.gr00
python -m unittest -v
```

The runner reads one UTF-8 fixture file, validates statement shapes before execution, emits LF-terminated tab-separated bytes, and returns exit 2 with empty stdout for malformed fixture files. Semantic operation errors do not terminate the fixture run. `Registry.discard_pending()` is available as an administrative method, not a fixture instruction. No third-party dependencies.

## Scope

Implemented: typed literal and entity terms, lexical variables, role-labelled relational propositions, membership, equality, four-valued connectives, complete/incomplete finite quantification, assertion ledger, separate evidence admission and replay, context isolation, immutable-by-publication registry snapshots, canonical execution and SHA-256 identity fields, ASK/FIND, deterministic budgets, multiple fixture blocks, STATE and typed rejection paths. This is a fixture evaluator, not a production authority boundary; Python object access is not a security sandbox. Registry snapshots are not mutated by the runner after publication, but Python callers must respect the internal data structures.

## Interpretation decisions / remaining questions

The supplied packet marks ten decisions for owner confirmation. The implementation follows the proposed choices in the conversation: empty PUBLISH advances generation; nullary predicates allowed; typed domain value ordering (R3; supersedes provisional token ordering); unsupported declaration type tokens are format errors; count surface atoms and lists, list nesting, all active binders (including FIND), and canonical bytes; R2 uses item 67 accounting (one step per visited canonical proposition, one per quantifier member iteration, one per FIND candidate; term resolution and FIND wrapper consume no separate step); zero budget allowed; duplicate fixture IDs are format errors; ASCII whitespace within physical lines; STATE uses line:<n>. These are provisional until incorporated into an owner-approved frozen packet.

Other choices needing review against the finalized packet: malformed polarity, invalid fixture ID, missing statement fields and malformed declaration type tokens are file-format errors; leading-zero predicate versions are rejected as operation errors in declarations; out-of-range integers are BAD_LITERAL; domain member type and existence are checked at publication while domain cardinality is checked at declaration; canonical size is checked after normalization; parse-time size/depth checks can precede semantic errors. A malformed evidence source or receipt identifier is an admission error. Ground admission requires a syntactically atomic REL/TYPE, not a composite expression normalized into an atom. For multi-fault input, exact error precedence may need refinement. The packet does not fully define diagnostic stderr text, so the reference uses descriptive FORMAT_ERROR lines. The reference does not claim exact byte agreement with the existing implementation, resource exhaustion resistance beyond the exercised limits, or exhaustive conformance. STATE reports the packet's specified fields, not a complete internal-store digest.

## Verification

- TEST-ATTEMPT-01.txt preserves the failed initial test output (15 passed, 1 failed). The nested FIND expectation was incorrectly calculated as 16 steps; the specified rule requires 20: two candidates, each costing 1 candidate + 1 quantifier + two iterations of (1 iteration + 3 expression visits). The implementation was not changed to fix this discrepancy. The initial test source was not separately snapshotted before correction.
- TEST-ATTEMPT-02.txt records the expanded passing 22-test run, including all 64 triples of evidence states and direct expected digest calculations. The tests are authored in the same conversation as the runner; this is not independent oracle qualification.
- No candidate differential, mutation campaign, AppContainer execution, terminal generation, benchmark, or external transfer was performed by this implementation. No Lab Library record was written. GR-00 remains HOLD.

## R2 reconciliation (2026-12-08)

R2 changes only the logical evaluation-step charging rule in the implementation. It adopts the established item 67 convention recommended in the review of the reported R1 three-way comparison. The original packet is included unchanged; `STEP-ACCOUNTING-DECISION-R2.md` states the proposed governing clarification for owner adoption. The prior receipt is retained as `REFERENCE-RECEIPT-R1.json` and describes the original R1 package, not the modified R2 files. The original R1 package remains separate and unchanged.

The R1 test results above are historical. R2 updates three existing step/progress expectations and adds a direct accounting test. Nested FIND now costs 12 steps rather than 20 under the revised rule. `TEST-ATTEMPT-03.txt` records 23 passing tests. The example output was regenerated with R2. No Rust binary, v03 reference, or external development population was executed here. R2 was produced after exposure to the reported R1 discrepancies and is not an unexposed clean-room reference. The campaign remains HOLD pending actual reconciliation and terminal qualification.

## R3 reconciliation (2026-12-08)

R3 changes only domain ordering in the evaluator. The original packet and R2 step clarification are unchanged; see DOMAIN-ORDERING-DECISION-R3.md. R2 receipt is historical, retained under REFERENCE-RECEIPT-R2.json. The earlier example output is regenerated and checked. R3 is a reconciled development reference, not an unexposed oracle.
