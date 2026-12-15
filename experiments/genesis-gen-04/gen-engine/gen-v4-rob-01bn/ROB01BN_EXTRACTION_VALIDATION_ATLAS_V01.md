# ROB-01B-N Extraction and Validation Atlas v01

Stage anatomy for the natural panel of 28 decisions. The stages are acquisition (A), localization (L), binding (B) and validation (V), as defined in the owner's plan. Each stage is reported with the evidence that places it.

| Stage | Result on the panel | Evidence |
|---|---|---|
| **A: acquisition** | Not the binding constraint | The full-packet diagnostic reads all candidate passages (231 passages in total). At high budget, 14 decisions are truncated by the 4-region limit, but full access adds no commitments. |
| **L: localization** | Operands found in all 28 candidates | `operand_not_located` = 0 in every arm and budget. Each candidate carries both identifiers verbatim. The candidate lines were chosen by identifier shape (a precondition, disclosed), not by the verifier. |
| **B: binding (relation extraction)** | **First failing stage for the two resolvable cases** | 0 of 28 candidate lines contain a frozen relation template. 0 of 231 passages contain one. The two resolvable statements (D16 "merged into", D19 merge vs. live separate document) use phrasing outside the vocabulary. |
| **V: validation (authority)** | **Blocks every commitment at the grammar level** | Grammar authorization needs the exact frozen specification sentences. None appears in natural text, so DISJ is unauthorized on all 28 decisions at every budget. A NOT_SAME judgment would be blocked even with a perfect extractor. |

## Reading the stages

1. Access and localization do not explain the zero. Both succeed for every candidate.
2. Binding explains the failure for the resolvable cases. The natural phrasing of merge, split and dependency is not in the frozen vocabulary, and the frozen vocabulary cannot be extended in this flight.
3. Validation is blocked for a different reason. Even a statement of distinctness could not be committed, because the grammar's authority sentences do not occur in natural text. This is a property of the frozen contract, not of the natural sources.
4. The validator works on controlled evidence (see the supplementary controls). It is not the failing stage when the frozen vocabulary and authority are present.

## Responsibility, per decision

| Decision | Reference | Stage that blocks commitment |
|---|---|---|
| D16 | SAME | B: "merged into" is outside the vocabulary. Also budget-truncated at high (4 regions). |
| D19 | CONFLICT | B: the merge and the live separate document use phrasing outside the vocabulary. Also budget-truncated at high. |
| D02 | UNRESOLVED | B: "split into" maps to fork, which carries no polarity. V: DISJ unauthorized. |
| D01, D03 to D15, D17, D18, D20 to D28 | UNRESOLVED | V (DISJ unauthorized) and B (no frozen relation). Correct abstention for an unstated identity, but the reason is the frozen contract, not the evidence. |

## Limitation of the abstentions

Correct abstention on 26 decisions is weak evidence. These decisions are unresolved because the contract cannot authorize them, not because the verifier weighed contrary evidence. The atlas records this so that the 26 are not read as validated abstentions.
