# ROB-03C Assessment of the Partial-Term Context Passages v01

Question (operator continuation): independently assess the additional context passages that the C1 controlled generator adds (30 per root).

## 1. What they are

Each controlled root gets 30 passages of the form `Partial note k about <term>. <background sentence>`. The term is one of the three query terms (A, B, qa), cycled so that each term appears in 10 passages. No passage contains two query terms, a distractor term (C, qb) or another key term (checked from the text).

## 2. Independent structural check (no engine run)

`analysis/rob03c_context_passage_check.py` re-derives the rules from the frozen worlds and ledger. Receipt: `receipts/ROB03C_CONTEXT_PASSAGE_CHECK_V01.json`.

| Rule | Result |
|---|---|
| Each partial passage contains exactly one query term | 0 violations |
| No partial passage contains another key term | 0 violations |
| Every strong passage of the `main` need contains all three terms | 0 violations |
| Partial passages are labelled context for `main`, `second`, `main_qual_sub` | 0 violations |
| Partial passages labelled context for `main_constraint` | not labelled; graded 0 (convention inherited from ROB-03A, where context for that family was the strong_qa set). 104 query rows affected across the 8 controlled roots. |

So the strong labels are unaffected. The additional passages are context or irrelevant, and that matches the construction.

## 3. What they do

- They raise the number of admitted candidates per query. This is what makes K_R = 24 bind (see `ROB03C_AUDIT_DRAW_HISTORY_V01.md`).
- They add competition for the structural-depth cut. Some of that competition is intentional: the cut must choose between strong and partially matching passages.
- They are not an independent judgement of relevance. They are a construction device. A partial passage is never strong by definition.

## 4. Risks and limits

- Partial passages may be easier to demote than real context, because they contain one term with background text. The effect on recovery of strong passages is not measured here. That would need a sensitivity run on development controlled roots with and without partial passages, which is not in the preregistered plan and is not run.
- The `main_constraint` convention means that family is judged on a different context set than the others. This is documented, not corrected, because changing it now would alter the frozen instrument.
- Only the four fresh-audit controlled roots and four development controlled roots use this generator. Natural roots do not.

## 5. Assessment

The partial passages do what they were added to do, and their labels follow the construction. The one labelling convention is the `main_constraint` family, which affects grades of context passages only, not strong ones. Results that depend on context passages should be read with that caveat.
