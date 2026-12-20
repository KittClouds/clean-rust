# ROB-02B B1 typed annotation and evidence obligations, v01

Frozen on 2026-12-03 before any annotation run. Changes after this point need a dated amendment.

## 1. Purpose
Typed observations record what a passage says about relationships between entities. They carry no relevance grade. Relevance grades (receipts/B1_PILOT_GRADING_V01.json) and typed observations are separate judgments.

## 2. Observation record
Each observation has: passage_id, predicate (closed list, section 3), subject (short phrase), object (short phrase), polarity (asserted | negated | hypothetical), grounding (an exact substring of the passage, at most 40 words). A passage may have zero or more observations. An observation whose grounding is not an exact substring is invalid.

## 3. Closed predicate list
- DEFINES: the passage says what a term or construct is.
- REQUIRES: X needs Y in order to hold or work.
- PERMITS: X allows or enables Y to happen.
- FORBIDS: X is not allowed, or cannot be done.
- LIMITS: X restricts Y without prohibiting it.
- CAUSES: X leads to Y.
- PREVENTS: X stops or blocks Y.
- ENABLES: X makes Y possible.
- COMPARES: the passage contrasts X with Y.
- STATES_RISK: X is a hazard or source of uncertainty for Y.
- PROPOSES: the passage proposes X as a design or method.
- OTHER: no predicate above fits. Use sparingly and say why in note.

## 4. Evidence obligations (fixed before annotation)
For each information need, a set of alternative bundles. A bundle is a set of predicate-typed observation slots. A need's obligations are met when at least one alternative bundle has every slot filled by observations from the passages considered. Slots name a predicate and a topic.

- D1-N1 (why users cannot define constant-generic types; what that prevents):
  - Alt A: slot FORBIDS-or-LIMITS on user-defined types generic over constants AND slot CAUSES-or-PREVENTS on what the restriction stops.
  - Alt B: slot FORBIDS-or-LIMITS on user-defined types generic over constants AND slot REQUIRES on const generics being a first-class feature.
- D1-N2 (standard-library limit on array trait impls; why it is a problem):
  - Alt A: slot LIMITS-or-FORBIDS on trait impls for arrays in the standard library AND slot STATES_RISK-or-CAUSES on arrays being second-class.
  - Alt B: slot LIMITS-or-FORBIDS on trait impls for arrays AND slot CAUSES on users heap-allocating vectors instead.
- D2-N1 (how software environments are kept reproducible across runs):
  - Alt A: slot REQUIRES-or-PROPOSES on controlling the execution environment AND slot PROPOSES-or-REQUIRES on pinning or packaging components.
  - Alt B: slot ENABLES-or-PERMITS on replication of artifacts AND slot REQUIRES on controlling data, code and environment together.
- D2-N2 (why software dependencies are a risk to benchmark replicability):
  - Alt A: slot STATES_RISK-or-CAUSES on dependencies affecting replicability AND slot CAUSES on combinatorial archiving cost.
  - Alt B: slot FORBIDS-or-LIMITS on running benchmark code because of proprietary software AND slot STATES_RISK on dependencies.

## 5. Procedure
1. Annotators see only the information needs and the passages. They do not see grades, queries, the evidence obligations or other annotations.
2. Output one JSON object per pilot, to annotation/<pilot>_typed.json.
3. The coordinator checks that every grounding is an exact substring of its passage, and records failures in the receipt. Failed observations are kept with a flag and are not silently dropped.
4. Evidence bundle coverage is computed by the coordinator from the observations, using section 4 only.

## 6. Disclosures
- One annotator per pilot, same model family as the author. Single-reviewer labels, not human-adjudicated.
- The predicate list and obligations were written by the author who also wrote the needs. The obligations are authored, not derived from the annotations.
