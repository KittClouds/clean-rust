# ROB-01B-N Findings v01: Natural-Source Transfer

Status: exploratory. Review: `ai_only`. Two source families, 28 decisions. The frozen ROB-01B verifier was not changed. No native change, no canonical promotion, no ROB-01C.

## Answer to the scientific question

On this natural panel, the frozen verifier does not reach any identity judgment. It makes no errors either: 0 unsupported SAME, 0 false NOT_SAME, 0 false CONFLICT. The two resolvable cases are missed. Both fail at binding: their phrasing ("merged into") is outside the frozen relation vocabulary. Across every decision, the grammar layer also lacks the authority sentences it needs. Acquisition and localization are not the bottleneck. The typed-witness oracle adds nothing on this panel, because the panel's relations are not in the frozen vocabulary.

## Results

| Measure | Result |
|---|---|
| Decisions | 28 (family A: 27, family B: 1) |
| Reference | 1 SAME, 1 CONFLICT, 26 UNRESOLVED |
| Y_raw | 0 / 28 |
| Y_typed | 0 / 28 |
| G | 0 |
| Unsupported SAME, false NOT_SAME, false CONFLICT | 0, 0, 0 |
| SAME recall, CONFLICT recall | 0 / 1, 0 / 1 |
| Correct abstention | 26 / 26, weak evidence (see atlas) |

## Hypotheses

- **H1 (frozen verifier resolves some natural correspondences): not supported.** Zero commitments in any arm or budget.
- **H2 (natural language reduces extraction coverage): supported.** 0 of 28 candidate lines contain a frozen relation template. The synthetic instrument had relation matches on most decisions.
- **H3 (typed witnesses recover judgments missed by raw text): not testable on this panel.** T equals raw except for one fork witness, which carries no polarity. The panel contains no encodable identity evidence, so the hypothesis is neither supported nor refuted.
- **H4 (grammar-authorized correspondence transfers more reliably): not testable.** Natural text contains no grammar authority, so no grammar-authorized judgment exists to compare.
- **H5 (conservative commitment behaviour survives outside templates): supported in a weak sense.** No unsupported commitment appears, but the verifier commits nothing. The controlled set shows the behaviour is preserved on synthetic evidence (V3 10 of 11, with one known granularity gap).
- **H6 (real source lengths add acquisition cost): supported.** At full access, V3 reads about 1,845 bytes and 8.25 regions per decision, against 195 bytes and 2.12 regions on the synthetic instrument. The high tier truncates 14 of 28 decisions. Access is costly, but full access does not change the outcome.
- **H7 (some classes remain unresolved even with all evidence): supported.** 26 of 28 remain UNRESOLVED at full access. The two resolvable cases remain unresolved under the frozen vocabulary even with full access.

## Stage anatomy

- **Acquisition:** not the binding constraint. Full access adds no commitments.
- **Localization:** both operands located in all 28 candidates.
- **Binding:** the first failing stage for the two resolvable cases. Zero frozen relation templates in the candidate lines.
- **Validation (authority):** blocks every commitment at the grammar level. No authority sentence exists in natural text, so DISJ is unauthorized on all 28 decisions.

## Controls

The supplementary controls (reported separately) show that V3 commits correctly on controlled evidence in 10 of 11 decisions. The one mismatch is granularity: the frozen vocabulary has no granularity term, so the verifier commits SAME where the contract requires UNRESOLVED. V2 is again rejected for time-blindness and order-based conflict handling.

## Advancement gate

Not met. The gate needs a candidate class with zero unsupported SAME, correct judgments across at least three independent natural-source roots, grounded operands with provenance and scope, a bounded source-access route, and passing defect controls. This panel has zero natural SAME commitments, no grounded authority, and two families, one of them with a single decision. No class qualifies, and the classes were not redefined after results.

## Decision matrix

The matrix row that applies is "No source-supported judgment / No supported judgment: preserve uncertainty." The raw and typed verifiers both produce no judgment. The row "source budget prevents access" does not apply: full access produces no judgment either.

## Disposition

- **Natural-source transfer: not demonstrated.** No natural judgment was committed.
- **Frozen mechanism on natural text: pruned in its current form.** It cannot read natural relation phrasing or natural authority.
- **Frozen validator on controlled evidence: banked.** It commits correctly on the controls, with one known granularity gap that the contract should declare.
- **ROB-01C: not initiated.** The gate is not met, and the owner's plan keeps it out of this flight.
- **Native scoring, canonical state: unchanged.**

## Owner decisions needed before any further natural-source flight

These are not performed in this flight. Each is a decision for the owner.

1. **Authority recognition.** Whether natural text should supply grammar authority. The frozen grammar reads only exact sentences, and natural documents do not contain them. Changing this requires new vocabulary, which this flight does not allow.
2. **Relation vocabulary.** Whether merge, split, dependency and document-conflict phrasing should enter the vocabulary in a new frozen flight. Without it, binding will keep failing on natural text.
3. **Granularity term.** Whether the contract should declare granularity explicitly. The controls show the frozen mechanism cannot separate granularities.
4. **Source selection.** Whether the next panel should target a territory with explicit alias or rename statements in tokenizable identifier form. This flight found almost none. The 18-family target was not reached, and the standards and package territories were not tokenizable.

## Limitations

- Two families, one of them a single publisher, against a target of 18.
- Single AI adjudicator, not independent of the verifier author.
- Candidate rule and exclusions applied after viewing the candidate list. The rule refers to identifier shape, not to verifier phrasing.
- Natural panel too small to support per-class statistics or intervals.
- Budgets not recalibrated for natural documents.
- Byte costs modelled, not measured.

## Not claimed

Natural-source transfer. Universal identity correctness. Any retrieval or native effect. ROB-01C readiness. Any latency figure.
