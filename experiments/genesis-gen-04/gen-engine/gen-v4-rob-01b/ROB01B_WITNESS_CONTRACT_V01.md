# ROB-01B Witness Contract v01

Experimental observation contract. Not a native identity store. No output of this contract is read by native scoring.

## 1. Typed witness

A witness for a declared proposition is

w = (a, b, r, scope, time, polarity, modality/lifecycle, provenance)

| Field | Implementation in this flight | Lawful origin |
|---|---|---|
| a, b | operand strings; `b` is localised in the candidate sentence by exact string, then by key | query text (a); candidate occurrence (b) |
| r | declared relation from the §8 vocabulary of the preregistration: same, neg, family, succession, fork, implements, derived | sentence text, pattern match |
| scope | namespace tag set from `(ns=...)` metadata | source metadata |
| time | `From YYYY to YYYY,` / `Since YYYY,` validity; query `as of` time | source text; query |
| polarity | pos (assertion) or neg (explicit denial, or applicable disjointness) | sentence pattern; specification |
| modality/lifecycle | asserted, or excluded: hypothetical (If, Suppose, would, might), quoted or rejected, withdrawn | sentence text |
| provenance | sentence ids of the specification and relation sentences used | source address |

A witness is not a sufficient proof of identity without an applicable correspondence rule. Grammatical correspondence (UNIQ,
SEP, CASE) and explicit relations are the only positive rules. Disjointness (DISJ, ZERO, REV) and explicit denial are the only negative rules.

## 2. Stage A audit of observation fields

| Field | Lawful origin | Acquisition | Cost in this flight | Available to a verifier? |
|---|---|---|---|---|
| Native dictionary / postings (ROB-01A) | engine index | lookup | counted as lookup | yes, but ROB-01A packets had namespace always 0 and no revision |
| Positional namespace value (ROB-01A) | engine positional layer | lookup | not used | no: constant 0 in ROB-01A, so not observable |
| Native revision metadata (ROB-01A) | none | none | none | absent in ROB-01A |
| Raw occurrence text (sentence) | source passage | region read | bytes of the passage | yes, within budget |
| Namespace tags `(ns=...)` | source metadata | region read | bytes of the passage | yes, within budget; not generator-assigned |
| Identifier-specification passage | source passage (title visible) | region read | bytes of the passage | yes, within budget |
| Temporal cues | source text | region read | bytes of the passage | yes, within budget |
| Explicit identifier grammar | specification sentences | region read | bytes of the passage | yes, within budget |
| Evaluator reference judgments | construction | none | none | no. Never read by any verifier |
| Hidden generator namespace / entity assignment | construction | none | none | no. Not substituted for observable scope |

Unavailable information is reported as UNRESOLVED with a reason, never filled by a hidden field.

## 3. Evidence-state semantics

For each declared scoped identity proposition the verifier keeps E = (positive support, negative support):

| E | Output |
|---|---|
| (0,0) | UNRESOLVED, with the first applicable reason from the priority list |
| (1,0) | SAME |
| (0,1) | NOT_SAME |
| (1,1) | CONFLICT, when the conflict policy is preserve; in the ablation arm V2 'order', the earliest item in source order is selected (a known failure mode) |

Compatible evidence is merged by OR only for the same proposition, scope and applicable time. Relation-only items (family,
succession, fork, implements, derived) are recorded as relation tags and never as identity evidence. No transitive closure is
taken: identity of (A,B) is not inferred from (A,C) and (C,B) (control F12, d0 and d1).

## 4. Truncation

A commitment requires that every planned region was read within budget. If any planned region is unread, the output is
UNRESOLVED with reason `budget_exhausted`. This preserves the identity claim as "not supported" rather than "unsupported".

## 5. Observation ladder (arms, nested)

| Level | Arm | Adds | Nested in |
|---|---|---|---|
| B0 surface | P (diagnostic), U (baseline) | normalised surface equality | — |
| B1 bounded structure | V1 | grammar, scope tags, specification | includes B0 candidate read |
| B2 local source context | V2 | explicit relation vocabulary, modality exclusion, polarity | includes B1 reads |
| B3 scoped evidence bundles | V3 | temporal validity, evidence accumulation, conflict preservation | includes B2 reads |
| B4 evaluator-only sufficiency | oracle (O1–O4) | label-supplied span, binding, relation | evaluator only; not a runtime feature |

Observation sets are nested: every arm reads a superset of the regions of the arm below it.

## 6. Non-claims

Keep source assertions distinct from objective truth. The contract never states that a source is correct. It states what the
source supports under the declared rules. A world with a latent identity may have an UNRESOLVED supported judgment.
