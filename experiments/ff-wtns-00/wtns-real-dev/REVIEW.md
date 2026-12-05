# Independent claim and evidence review

Review each folder's question and its two pinned records. The engine receives the named subject in `request.json`. The fuller question clarifies what the human answer should address. Source chronology describes the records and cannot establish effective dates by itself.

Record the following for each case before looking at engine output.

1. State the prior situation, what changed, and what the pair establishes as current. State unknowns where appropriate. For each claim, retain the actor, scope, commitment, polarity, and temporal qualification that could change the answer.
2. List the exact spans and the evidence obligations they satisfy. Identify spans by source version and UTF-8 byte offsets `[start, end)`. If working from display text, supply the exact quote plus a line or occurrence number. Record whether a span supports, defeats, or qualifies the conclusion.
3. Record material adverse evidence, including unchanged constraints, incomplete approvals, contrary statements, withdrawals, and scope qualifications. Mark unresolved language if it could change the result.
4. Name the basis for governance and effective time. Distinguish a source assertion, an explicitly given authority policy, and independent evidence about authority. List any necessary witnesses absent from the pinned records.
5. Choose the outcome supported by the pair. The engine's vocabulary is `SUPPORTED_CHANGE`, `NO_SUPPORTED_CHANGE`, `CONFLICT`, `INSUFFICIENT_EVIDENCE`, and `AUTHORITY_UNRESOLVED`. Flag any case where the change is clear but the scalar-subject output cannot express it.

Return one record per case with reviewer identity, review date, span citations, and any outstanding disagreements. Keep these judgments separate from the engineering replay. Resolve disputes before using the affected cases for comparative scoring.
