# Negative data ledger (AE-04)
Every failure is kept. Implementation defects are not presented as scientific falsifications.

## A. Implementation defects (typed; fixed; original runs retained where a file exists)
| # | Stage | Defect | Effect caught by | Disposition |
|---|---|---|---|---|
| I1 | Witnesses | greedy path recorded then popped, so always empty | check "A3 greedy first action is A" failed on first run | Fixed. Greedy now returns first-step scores. Rerun 47/47. Not a scientific result. |
| I2 | Atlas | malformed identification condition (`all(True…)`) | caught on review before the run | Rewritten as `all(target(w)==w)`. The atlas was run once, after the fix. |
| I3 | Compilation DP | memo keyed on normalised belief, value not rescaled by total mass | 3 P2 mismatches of 72 | Fixed (value per unit mass, rescaled on lookup). Main engine keys on raw weights and is unaffected by construction. Not separately tested. |
| I4 | Compilation metric | "compression" compared policy-walked histories against the full DP memo | summary ratio 0.125 was meaningless | Replaced by exhaustive tree node count vs DP belief entries (4.11). Replaced in the reported run. |
| I5 | Negative control N1 | first version keyed by recommended action, which equals the stored action, so it could not lose value | design review | Redesigned as posterior-blind (available actions, budget). The redesign is the reported control (52/72 losing). |
| I6 | Approximate planning | receding-horizon lookahead ignored remaining budget | non-monotone result: depth-2 worse than depth-1 on 94 of 240 | Fixed (lookahead depth = min(depth−1, budget−1)). Superseded run kept at `manifests/superseded/APPROXIMATE-PLANNING-REGRET.r0-budget-unbounded-lookahead.json`. Corrected run: depth-2 worse in 1 of 240. |

## B. Scientific negatives (preserved)
- **Greedy whole-hypothesis information gain is strictly suboptimal (A3).** Entropy-greedy takes the individually largest-information experiment and reaches MAP accuracy 3/8, against 1/2 for the best fixed pair.
- **Greedy target-risk reduction is strictly suboptimal (A2).** Two individually worthless experiments are jointly perfect.
- **One-step stopping loses value** when the valuable pair has zero individual value. Losses reach 1/5 at c = 1/20 (A2 fixture).
- **Posterior-blind compression is unsafe.** Keying the policy on (available actions, budget) alone loses value in 52 of 72 compiled instances, mean loss 0.107, max 0.5.
- **Content-only deduplication undercounts** genuinely independent identical captures (S2: posterior 9/10 instead of 6561/6562). **Identity-only counting overcounts** shared latent error and derived consequences (S3, S4).
- **Zero adaptive value is narrow.** It holds on complete noiseless position-code fixtures and does not hold on random noisy or partial worlds (positive feedback gaps in 0–25 of 40 instances per cell, depending on cell and budget).
- **Depth-2 receding horizon is not uniformly better in principle**, but on these fixtures it was better than depth-1 on 99 of 240 instances once the budget defect was fixed. This is an empirical statement about these worlds only.

## C. Inherited from AE-03 (not re-tested here)
- Learned experiment selection did not earn its cost (AE-03 G5 falsified).
- Learned developmental specimens failed the developmental-twin gate (AE-03 G7 falsified). A schedule shortcut in v1 was withdrawn.
- Likelihood division is not exact under regime switching.

## D. Not executed (not failures; absent work)
Metareasoning certificates (G5), novel-target compilation and economics (G7), approximate planners from the literature (ECE2, DRD, BINOCULARS), recipient elicitation economics (G10 economic half), acquisition debt (Section 12), adaptive continuity re-run (E5), Markov-switching retraction (E4). See the stage reports.
