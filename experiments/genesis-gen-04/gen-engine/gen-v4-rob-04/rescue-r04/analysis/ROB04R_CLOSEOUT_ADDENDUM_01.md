# ROB-04R · Scientific Closeout Addendum 01 (documentary, append-only)

Applies to: `analysis/ROB04R_CLOSEOUT_V01.md`. The original closeout is preserved unchanged. This addendum corrects the statements listed below. It does not alter any arm record, analysis output, receipt, packet or registered artefact. No part of the experiment was rerun.

Source of every state below: `outputs/evidence_journey_comparison.json` (per-arm outcome, first missing boundary, covering windows delivered), `outputs/diagnostics.json` and `outputs/paired_rescue_ledger.json`.

## 1. Historical eligibility losses under the 128-token geometry

The original closeout (§3, eligibility paragraph, and §8 finding 3) stated that G10 and G11 "recover three eligibility losses". That overstates the result. Three G00 eligibility losses leave the eligibility boundary under 128-token windows, but only one becomes fully delivered:

| Evaluation (need, formulation, quote) | G00 | G10 / G11 | Status under G10 / G11 |
|---|---|---|---|
| `pep0582-N2` f1 | entirely missing, first missing: inventory | fully delivered | **Recovered** |
| `arxiv-2401.04088-N2` f2 | entirely missing, first missing: inventory | partially delivered (1 of 2 covering windows), first missing: delivered | Not fully delivered; lost at the delivery boundary |
| `arxiv-2310.11511-N1` f1 | entirely missing, first missing: inventory | entirely missing, first missing: scored | Not fully delivered; lost at the structural boundary |

The eligibility count stays at nine in every arm, but the set changes. Three new eligibility losses appear under 128 tokens (`arxiv-2401.04088-N2` f1, `pep0582-N3` f2, `rfc4648-N3` f1). All three new losses were fully delivered under G00, so each is a historical success lost (the three eligibility-related regressions in the paired ledger). The corrected net effect on the eligibility boundary is therefore: three leave, three enter, one historical loss is fully recovered.

## 2. `arxiv-2310.11511-N3` formulation 2 (residual migration, not a new loss)

The original closeout (§3, structural paragraph) listed `arxiv-2310.11511-N3` f2 as a structural regression, i.e. a historical success that became a loss. That is incorrect. Under G00 this evaluation was already a **delivery-stage loss**: entirely missing, first missing boundary `delivered`, 0 of 1 covering window delivered. It is in the 18 delivery-stage losses of RG01.

Under G10 and G11 it is entirely missing with first missing boundary `scored`. The loss moves earlier in the native stage order. This is residual migration within the loss set. It does not add to the historical successes lost. The historical successes lost under G10 remain the four listed in the paired ledger (`arxiv-2401.04088-N2` f1, `nodejs-event-loop-N2` f2, `pep0582-N3` f2, `rfc4648-N3` f1). The G11 set is three of these.

The structural-loss count rising from one to three (G10, G11) therefore consists of: `arxiv-2310.11511-N1` f1 (an eligibility loss under G00 that now passes eligibility and is not selected), and `arxiv-2310.11511-N3` f2 (a delivery loss under G00 that now fails earlier at selection). Neither is a newly lost historical success in the sense used by the paired ledger.

## 3. Structural depth-cap pressure

Depth-cap pressure existed under both geometries and intensified under the smaller one. Queries whose structural selection reached the depth cap of 24:

- 256 tokens (G00 and G01): 19 of 96 queries (mean eligible inventory 15.9 per query).
- 128 tokens (G10 and G11): 41 of 96 queries (mean eligible inventory 28.5 per query).

The original closeout described the cap as a mechanism of the 128 geometry. It is a pressure present in both, which the smaller geometry raises. Under 256 tokens the pressure produced one structural loss (`arxiv-2310.11511-N1` f2). Under 128 tokens it produced three.

## 4. Synthetic smoke test: procedural deviation

The contract (§5) stated that synthetic smoke validation remains separate from the developmental workload. The synthetic smoke test was **not run** as a separate step. The execution receipt records this as "not run". The G00 reference-integrity check exercises the same runtime path on the real frozen population. It is not a substitute for a synthetic smoke test.

This is recorded as a **procedural deviation**. It is not described as passed, and no retrospective claim of a passed smoke test is made.

## 5. Normalised objective under the budget change (uncertainty preserved)

G01 and G11 change the delivery token budget from 1,500 to 1,536. The packer's normalised cost term (`tokens/1500 + 0.25 × bytes/32768`, per the RG01 analysis) uses a constant of 1,500, and the packing objective is not exported. Whether the budget change also changes the packer's normalised objective was not isolated.

Observed: the delivered sets change in 75 queries under 256 tokens (75 windows added, 1 removed) and in 80 queries under 128 tokens (81 added, 1 removed). These are consistent with the budget change admitting additional windows, but they do not establish that the objective is unchanged. The capacity result (+3 at 256 tokens, +1 at 128 tokens) is therefore described as a budget-and-cost effect, not as a pure capacity effect. This uncertainty is preserved and is an open research question (§6).

## 6. Effect on the original closeout

- §3 eligibility statement: replaced by §1 above.
- §3 structural statement and the note that N3 f2 was fully delivered under G00: replaced by §2 above.
- §8 finding 3 ("eligibility swaps (three recovered, three new)"): replaced by §1 above.
- §3 "Structural selection regressions" and "depth-cap mechanism": see §3 above.
- All other findings, counts, paired-ledger figures, factorial results, oracle figures and resource figures are unchanged.

## 7. Scope

Documentary only. No new GENESIS execution, window-size change, budget change or intervention. Stage 7 remains deferred. Mechanical delivery is not semantic sufficiency.
