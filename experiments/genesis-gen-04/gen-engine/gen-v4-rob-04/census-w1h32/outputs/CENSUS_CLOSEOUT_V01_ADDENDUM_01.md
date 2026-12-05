# RG01 Census Closeout · Addendum 01 (documentary)

Applies to: `outputs/CENSUS_CLOSEOUT_V01.md`. The original closeout is preserved unchanged. This addendum corrects the statements listed below and records what the residual forensics established. It does not alter any frozen output, receipt or packet.

## Corrections

**C1. Stage mean sizes (closeout §4).** The original closeout said touched, scored, admitted inventory and structural selection "all have the same mean size". That is wrong. The measured means over the 96 answered queries are:

| Stage | Mean size |
|---|---:|
| Touched | 35.4 |
| Inventory (eligible E) | 15.9 |
| Scored = selected = menu (structural selection) | 13.8 |
| Delivered | 5.1 |

Only scored, selected and menu are equal, and they are equal to each other in every query.

**C2. Stage labels for the ten pre-delivery evidence losses (closeout §4 and §5).** The original closeout called all ten "lost at the scored stage". The native nesting separates them: nine are eligibility losses (not in the eligible inventory), and one is a structural depth-cap loss (eligible, not selected). Detail is in `analysis/RESIDUAL_FORENSICS_V01.md` §4.

**C3. Multi-window evidence (closeout §4).** The original closeout said "two of six cross-window spans were not fully delivered". The six are multi-window quote evaluations, not spans. Of these, one was lost in both windows and one was partly delivered (one of two windows). Four were fully delivered.

**C4. Delivery-stage losses (closeout §5).** The original closeout said the eighteen losses were "lost at delivery". The residual analysis confirms they are budget exclusions: 19 full 256-token windows, each excluded at the end state because only 220 or 70 tokens remained. Five full windows (1,280 tokens) leave 220 tokens, which cannot hold a sixth full window. The closeout's statement that the budget "binds" is confirmed, and its cause is the frozen window size, not the evidence.

## Preserved (not corrected)

- **Counting correction, 68 to 50.** An earlier atlas recorded 68 "fully delivered" evaluations. It folded delivery-stage failures into the success count. The corrected figure is 50 fully delivered, with 28 losses (10 before delivery, 18 at delivery). The earlier value of 68 is retained here as a recorded error, and `analysis/evidence_journey_atlas.json` carries a note about it.
- **Frozen execution.** The passes, packets, parity records and receipts are unchanged. No pass was rerun.
- **Stage 7 deferred.** No semantic assessment was made. The 50 delivered evaluations are mechanical results only.

## Denominator note

Quote-level (39), quote × formulation (78), need-level (48 total, 36 with located evidence) and window-level (32 covering windows, 8 shared) counts are kept separate throughout. The closeout's "28" refers to quote × formulation evaluations, not to windows or quotes.

## Scope

This addendum is documentary. It does not authorise any new GENESIS execution, window-size change, budget change or intervention. Any follow-up requires separate authorisation, as listed in `analysis/RESIDUAL_FORENSICS_V01.md` §10.
