# GR-00 · Three-way reconciliation with the ChatGPT reference (R1, V01)

Status: **reconciliation recorded; one specification question open for the owner.** Historical HOLD records are preserved. Nothing here changes a verdict or lifts HOLD.

## Evaluators

- **A**: Rust K0 candidate (outputs saved in `artifacts/h10/`, hashes match the H10 receipt).
- **B**: v03 Python regression reference (saved outputs; identical to A).
- **C**: ChatGPT-authored reference, `gr00_reference.py` from the owner's package (SHA-256 `7e0352bc…`), run from an isolated copy. Disclosed prior exposure; accepted under the owner's decision of 2026-12-08.

Fixtures: `fixtures/h10-binders-v04.gr00` and `fixtures/multictx-v04-population.gr00`. The comparison uses `scripts/threeway_v04.py`.

## Results

| Population | Lines | A = B | A vs C | B vs C |
|---|---|---|---|---|
| H10 binders | 23 | 23 identical | 9 identical, 14 differ (`steps` only) | 9 identical, 14 differ (`steps` only) |
| Multi-context v04 | 35,041 | 35,041 identical | 22,753 identical, 12,288 differ (`steps` only) | 22,753 identical, 12,288 differ (`steps` only) |

Receipts: `receipts/GR00-THREEWAY-CHATGPT-C-BINDERS-R1-V01.json`, `receipts/GR00-THREEWAY-CHATGPT-C-MULTICTX-R1-V01.json`.

Every line that differs differs only in `steps=`. Statuses, classes, snapshots, source, semantic and instance identities all agree across A, B and C.

## The discrepancy: what is charged as a step

The `steps=` gap comes from whether **terms** cost a step.

- Example, binder fixture line 9, `f3`, `(find $y things OWNS(owner alice, property $y))` over four members: A reports `steps=8`, C reports `steps=16`. Each FIND candidate costs 1 step plus 1 for the `rel` node. C also charges the two term nodes, `(ref alice)` and `$y`: 4 per candidate, 16 in total.

The governing texts disagree:

1. **Contract V02, section 8 (line 188):** "one step per expression-node visit." It does not say whether terms are expression nodes.
2. **Ambiguity log, item 67 (reference/gr00_cleanroom_AMBIGUITIES.md):** decision not to charge terms, on the grounds that "terms are substituted rather than visited." A and B follow this decision.
3. **Frozen packet, section 10.2:** "One step for each node of the canonical form visited during evaluation, propositions and terms both." This is a drafter decision marked **OWNER TO CONFIRM**. C follows it.

So neither reading is clearly a candidate defect. The contract is ambiguous, item 67 chose one reading, and the frozen packet chose the other. A and B may also be wrong if the packet governs, but the packet's rule is itself unconfirmed.

## Classification

- Class: **specification ambiguity (step accounting for terms)**, not a candidate defect or reference defect, pending owner decision.
- Affected: A, B and C disagree on `steps=` only; no verdict or identity disagrees.
- Not changed: A, B and C outputs and the candidate code are unchanged. Nothing has been re-baselined.

## Decision needed

Choose one reading, then record it as an amendment:

- **Terms charged** (frozen packet 10.2, C's reading). A and B would have to change, and their saved outputs would have to be regenerated. The H10 receipts would be superseded under new attempt identities.
- **Terms not charged** (ambiguity item 67, A and B's reading). C's reading would have to change, and the packet's 10.2 would need a further amendment.

## What this record does not claim

- It does not say which reading is correct.
- It does not verify the A-side outputs by re-running the Rust binary. The Rust runner was not located in this session. A's outputs were checked against their recorded hashes only.
- It does not run terminal conformance or benchmarks, which the owner has deferred until the semantic requirements pass.
