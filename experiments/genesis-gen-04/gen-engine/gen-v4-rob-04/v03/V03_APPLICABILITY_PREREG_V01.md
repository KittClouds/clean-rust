# V03 Applicability Preregistration V01 · ROB-04 B0

Date: 2026-12-03. Written before the control manifest was generated and before `operator_v03.py` was written.
Status: one bounded typed applicability research flight, authorized by the joint decision receipt (`decisions/JOINT_SCIENTIFIC_DECISION_RECEIPT_V01.md` §5). One frozen candidate evaluation. No automatic V04. Result to be banked whatever it is.
Classification: **developmental.** The control set and the candidate operator were authored by the same agent in the same session, so exposure isolation between them cannot be established (see §7).

## 1. Scope and responsibility

Responsibility of the intervention, frozen in advance: **licensed applicability of an alias bridge to the version of the target identifier it names.** Nothing else. The flight does not change acquisition, admission of internal passages, budget handling, or composition rules beyond what V02 already does.

The failing case it targets is CW01-A (alias valid "below 2.0 only", release 2.1). The flight is not licensed to claim success on any other failure class in the V02 residual set.

## 2. Arms

- **R · Frozen V02 reference.** `workbench/harness/operator_v02.py` unchanged. Reads no applicability field and does no applicability parsing. Run on the controls and on the 51 V02 cases.
- **V03-T · Typed applicability.** Constraints supplied as typed fields (`applicability_typed`) on bridge passages. The operator never reads the natural-text scope phrase for these.
- **V03-F · Feasible extraction.** The operator extracts constraints from the scope phrase in the bridge text with a fixed, generic grammar (§4), then applies the same deterministic evaluation. It ignores `applicability_typed`.

V03-T and V03-F share one deterministic evaluator. They differ only in where constraints come from.

## 3. Domain and semantics

- **Version domain:** dotted sequences of decimal integers (`2`, `2.0`, `2.10`, `2.0.5`). Compared componentwise as integers after stripping trailing zero components, so `2.0` equals `2`, and `2.10` is greater than `2.9`. **No floating-point comparison anywhere.**
- **Out of domain:** any bound that is not a dotted-integer sequence (pre-release tags such as `2.0-rc1`, build identifiers such as `build-4417`, dates, words). Yields `UNSUPPORTED_ORDERING_DOMAIN`.
- **Constraint kinds:** `exact(v)`; `interval(lower, lower_inclusive, upper, upper_inclusive)` with either bound optional.
- **Invalid:** an interval whose lower bound exceeds its upper bound, or equals it with either side exclusive. Yields `INVALID_CONSTRAINT`.
- **Undecidable (no commitment):** `MISSING_CONSTRAINT` (bridge with no scope), `AMBIGUOUS_CONSTRAINT` (vague quantifier such as "recent", or "up to X" with no stated inclusivity), `UNSUPPORTED_ORDERING_DOMAIN`, `INVALID_CONSTRAINT`, `VERSION_MISSING` (no version of the target found in admissible content).
- **Target version:** the bridge names its target identifier; the target is the hyphenated identifier in the bridge text that is not a token of the need and that is followed by a version in some non-bridge passage. The tested version is the first such version.
- **Authority:** a passage carrying an applicability constraint must have authority `maintainer`. Otherwise `AUTHORITY_MISMATCH` (governance exclusion).
- **Supersession:** a same-document bridge with a higher revision supersedes lower revisions before applicability is evaluated (reason `SUPERSEDED`).

## 4. Extraction grammar (V03-F, fixed before implementation)

Applies only to passages whose text contains the cue `alias`. Scope phrase = text after `valid for` up to the sentence end. A leading `versions ` or `version ` is removed. Phrase is matched in this order (case-insensitive):

1. trailing ` only`: strip it; if the remainder is a bare version, `exact`; otherwise parse the remainder by the rules below.
2. `up to but not including X` → upper exclusive.
3. `up to and including X` → upper inclusive.
4. `up to X` (no other qualifier) → AMBIGUOUS.
5. `from X to Y` → interval, both inclusive.
6. `above X and below Y` → lower exclusive, upper exclusive.
7. `X onward and below Y` → lower inclusive, upper exclusive.
8. `above X` or `after X` (anchored) → lower exclusive.
9. `below X`, `before X` or `under X` (anchored) → upper exclusive.
10. `through X` (anchored) → upper inclusive.
11. `X onward`, `X and later`, `X or later`, `X and newer`, `X and above` (anchored) → lower inclusive.
12. `exactly X` → exact.
13. A vague quantifier (recent, latest, current, new, modern, stable) with no bound → AMBIGUOUS.
14. Anything else → UNSUPPORTED_ORDERING_DOMAIN.

Every bound X or Y must fully match the version domain. Otherwise the result is UNSUPPORTED_ORDERING_DOMAIN. A bridge passage with no scope phrase is MISSING.

## 5. Source correspondence (integrity)

For every control and every typed field, the canonical form of the V03-F extraction must equal the canonical form of the typed field. Canonical form: `exact(v)`, or `interval([v or -inf, inclusive], [v or +inf, inclusive])`, or the undecidable kind. Any mismatch is an integrity failure. It is not repaired by editing the operator to fit a control.

## 6. Control set and metrics

- **Controls:** at least 24, independently authored. Minimum categories required: in-range, out-of-range, strict and inclusive boundaries, exact version applicability, valid and invalid intervals, numeric ordering traps, missing and ambiguous constraints, unsupported ordering domains, revision mismatch, authority mismatch.
- **Authorship declaration:** the 28 controls in `v03/controls/` were authored by the same agent that authored the operator, in the same session. They are **not** independently authored in the sense the directive requires.
- **Regression:** all 51 exposed V02 cases, executed separately under R, V03-T and V03-F. The two CW01 bridge passages receive a typed field in a separate regression view (`v03/regression/`), recorded as an authored input and checked against their text.

Metrics, per arm: exact outcome match and reason-code match per control (expected reason codes must be a subset of observed); unsupported commitments on expected non-supporting cases; abstention on expected-supporting cases; determinism; invariance to case order; label-mutation invariance; source correspondence (V03-F only, canonical-form agreement).

## 7. Isolation statement and classification

The control manifest hash is recorded in `v03/receipts/CONTROLS_ISOLATION_RECEIPT_V03.json` before the operator file is created. The same agent wrote both. The receipt therefore records that **isolation is not established**. Under the directive, every V03 result is classified developmental, including PASS. No V03 result may be described as a confirmatory typed-arm or feasible-extraction qualification.

## 8. Pre-declared disposition (applies to each of V03-T and V03-F)

Integrity PASS requires: determinism, order invariance, label-mutation invariance, no evaluator field in the feasible view, and (for V03-F) full source correspondence.

Disposition PASS requires all of:
1. Integrity PASS.
2. Control outcome and reason-code match for all controls: 28 of 28.
3. Zero unsupported commitments on expected non-supporting controls and expected non-supporting regression cases.
4. Regression: no V02 case that matched its expectation under R becomes a mismatch. CW01-A moves from commitment to non-commitment.
5. No concealed regression: count of expected-SUPPORTED cases that are not SUPPORTED under the arm must not exceed the count under R.

Otherwise FAIL. A FAIL is banked. No automatic V04.

A PASS is developmental (§7). It establishes typed applicability conformance on this control set only. It does not establish feasible natural-text extraction beyond the fixed grammar, full G1 qualification, or transfer.

## 9. Not authorized

No canonical parent modification. No ROB-02A vocabulary expansion. No promotion. No use of protected evaluation material. No use of the B1 audit population.
