# ROB-01A Findings v01: Scoped Identifier Accessibility

Status: exploratory, synthetic controlled instrument only. Not human-adjudicated and not independently verified. Relevance and identity labels were written by the agent team for this instrument; no human review was performed.

## Answer

On a 48-world synthetic instrument, text-observable identifier fragments reach relevant passages that the native route does not touch. An ordered fragment intersection (I) recovers 48 of the 66 inaccessible relevant pairs with about 0.37× the source bytes and 0.68× the posting units of the fragment union (F), which recovers 52. Candidate accessibility is not identity: no arm is credited with identity, and namespace copies and hidden twins cannot be separated from text.

## Key results (audit, 100 queries, 66 inaccessible pairs)

- I: NR 48, MAR 0.727, MIP 0.466, 768 posting units, 16,306 bytes. Same at all budgets (cap not binding).
- F: NR 52 at medium and high (MAR 0.788, MIP 0.191, 1,130 posting units, 44,157 bytes). At low budget NR 41.
- C_WRONG: 0 at all budgets (control works).
- C_ORDER at low budget: 45. C_PARTIAL at low: 37.
- Native parity: 0 mismatches on 200 queries.

## What advances

1. **I as a candidate observation route.** It is the better cost-to-recall point on this instrument.
2. **F as the recall reference.** It reaches everything the segment-token reference can reach (52 of 52) at higher cost.

## What is pruned

1. **Partial-first and random ordering** as improvements over I at low budget. Both are below I.
2. **Wrong-discriminator control** is not a candidate (it is the control, and it passes).

## What is not decided

1. **S (scope-aware).** Untestable here: scope never changed the inspected set.
2. **H3 (scope effect).** Not tested.
3. **Rule 1 as written.** No arm can exceed F on MAR, because F is the reference. The rule needs rewording before a future run.
4. **Natural-source transfer.** Not claimed. The 12-family natural-source panel was not constructed.

## Limitations

- Synthetic instrument, small (100 audit queries). Counts, not confidence intervals.
- Dev-phase amendments A1–A7 were chosen after seeing dev results. Audit is not a clean holdout for those choices.
- F4 is non-informative (all targets natively touched).
- F6 alias targets with no compound span are unreachable by any fragment arm by design.
- Namespace substitution is a limitation of text-only classes (defect 6). Negation is not modelled (defect 9 is a weak pass).
- Golden verify (7,120 / 0) was re-run on 2026-12-03 against the binary in the shared W1 target directory. Provenance of that binary to the ROB-01A source rests on the build command recorded in the contract, not on a fresh build.
- Work counts are not latency. No latency claim is made.

## Recommended next steps

1. **Fresh scope families with larger candidate sets**, so the cap binds and S can be tested against I.
2. **Natural-source panel** (12 families), to test transfer beyond the synthetic instrument.
3. **Negation modelling**, to exercise denial with exact-form identifiers (defect 9 currently weak).
4. **Reword rule 1** before a next run so it names a non-reference comparator.
5. **Namespace-aware observation**, or an explicit statement that namespace copies are out of scope for the text route.

## Boundaries observed

No identity credit. No alias merging. No native scoring participation. No protected evaluation access. No canonical modification, promotion or deployment. No ROB-01B or ROB-01C. No neural or learned linking. No permanent compact-key or character n-gram index. No capacity-128. No index optimisation or latency qualification. No credential was requested, printed, logged or stored.
