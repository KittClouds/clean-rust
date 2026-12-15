# Typed annotation schema (annotator copy, sections 1-3 only)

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
