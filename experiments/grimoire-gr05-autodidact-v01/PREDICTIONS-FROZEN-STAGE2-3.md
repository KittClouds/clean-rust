# GR05 AD-DF-01 · Frozen predictions for WP-C developmental and fresh evaluation

**Status:** frozen before any Stage 2 or Stage 3 population is generated. Written after the exposed Stage 1 screens
(`receipts/screens/`), which are development data and are not evidence for the predictions below.

**Code state frozen against:** sidecar commit `bd51a98f` (sidecar only; frozen K0 and GR-00..GR-04R2 crates untouched).
Any change to `sidecar/ad/` or `sidecar/screens/development.py` after this file is committed invalidates the freeze
and must be recorded as a new attempt, not a silent edit.

## Declared parameters (before generation)

| name | value | meaning |
|---|---|---|
| V | 4 | atoms; the pattern variables and the target atoms are the same index set |
| target sizes | 6..9 | the exact oracle covers sizes up to 9 (signature classes) |
| CHECKPOINTS | 24, 96, 192 | experience counts at which acquisition runs; no acquisition before 24 |
| K_LEARN | 7 | depth of the learner's unpruned census used for census-family acquisition |
| ORACLE_DEPTH | 9 | exact minimal-size instrument; never read by any learner arm |
| arms | C2, C3, C4, C5 | C1 (flat, capped at 20000 constructions) was incomplete on 45 of 80 exposed targets in Stage 1 and is not carried forward; its gap is reported |
| minimal | answer equivalent (scalar check) and size equal to oracle size | |
| wrong | answer not equivalent by the scalar check | must be 0 |
| learner cost | constructions + rule-match attempts, per arm | scalar verification checks are reported separately, the same for every arm |
| acquisition cost | census constructions + acquisition checks, cumulative | reported separately |

## Seeds (declared now, generated only after this commit)

- Stage 2 development histories (ordinary, 192 each): **2101, 2102, 2103**.
- Stage 3 development histories (ordinary, 192 each, then frozen): **3001, 3002, 3003, 3004, 3005**.
- Stage 3 frozen-evaluation populations for history h (base = 4000 + 10h), 192 each:
  familiar = base+1 (ordinary); composed A = base+2; composed B = base+3 (composed, independent seeds); adverse = base+4.
  So: familiar 4011/4021/4031/4041/4051; composed A 4012/…/4052; composed B 4013/…/4053; adverse 4014/…/4054.
- Seeds 1001, 1002, 4998, 4999 were used only for the exposed screen and smoke test. Results on them are not evidence.
- Stage 2 histories are developmental evidence only: they are reported with their operation counters and carry no pooled prediction. Stage 3 development histories carry F8 to F10.

## Predictions (numerical; pooled over the five Stage 3 histories unless stated)

Each row says the prediction, the hypothesis it tests (run plan H-numbers), and the outcome rule that refutes it.

- **F1 (H1, correctness).** wrong = 0 for C2, C3, C4, C5 in every fresh population. C2 and C5 minimal rate = 1.000 in every population.
  *Refuted by* any wrong answer, or any C2/C5 minimal rate below 1.000.

- **F2 (H3, self-acquired vs supplied, familiar).** C4 minimal rate ≥ 0.90; C3 minimal rate ≤ 0.65; C4 − C3 ≥ 0.25.
  *Refuted by* C4 < 0.90, or C3 > 0.65, or the gap < 0.25.

- **F3 (H3, composed transfer).** C4 minimal rate ≥ 0.80 on composed A and on composed B separately.
  *Refuted by* either below 0.80.

- **F4 (H3, adverse transfer).** C4 minimal rate ≥ 0.75 on the adverse population.
  *Refuted by* < 0.75.

- **F5 (H5, acquisition-boundary reset).** On familiar, the reset arm (C4 with all rules removed) has minimal rate ≤ 0.35, and full C4 minus reset ≥ 0.50.
  *Refuted by* reset > 0.35 or a drop below 0.50.

- **F6 (H5, family ablation at inference).** On familiar, let g_full = C4(full) − C4(reset) and g_census = C4(census-family only) − C4(reset). Then g_census / g_full ≥ 0.80. The experience family is thus expected to add at most 20% of the gain.
  *Refuted by* g_census / g_full < 0.80.

- **F7 (H5, acquisition timing).** On familiar, C4(full) − C4(acquisition at 24 only) ∈ [0.00, 0.05]. Later acquisitions add a little, not a lot.
  *Refuted by* a difference outside [0.00, 0.05].

- **F8 (H7, table construction).** Per Stage 3 development history: C5 constructions ÷ C2 constructions ∈ [1.0, 4.0]. The pruned table is rebuilt at every rule change and that rebuild is charged; the expected ratio is set by the number of rule changes.
  *Refuted by* a ratio outside [1.0, 4.0] in any history.

- **F9 (H7, learner cost).** Per Stage 3 development history: (C4 rule-match attempts + acquisition constructions) ÷ C2 constructions ∈ [0.80, 1.50].
  *Refuted by* a ratio outside [0.80, 1.50] in any history.

- **F10 (developmental curve).** In each Stage 3 development history, C4 minimal rate over the window 25–96 is ≥ 0.90 and over 97–192 is ≥ 0.95.
  *Refuted by* any history below either bound.

- **F11 (useful gain, predeclared threshold).** A self-acquired gain counts as useful only if F2's C4 − C3 ≥ 0.25 on familiar and F9's ratio ≤ 1.50 in the same histories. No other threshold is used to call a result useful.

## Not predicted and not run in this freeze (stated so no one reads them as tested)

- WP-A, WP-B and WP-D fresh tests: the exposed Stage 1 screens are reported as exposure only. No fresh predictions are made for them here; their fresh tests are pending.
- Sham and restore arms: not run. The independent checker rejects any non-equivalent proposal, so a sham would be discarded before it could act; it is not a separate experiment here.
- Historical GR04R2 comparator on native ABI: not run (no native bridge exists for GR05).
- Environment C: not accessed.

## Interpretation rules fixed now

- Negative results are reported as results. A failed prediction is reported with the figure, not re-declared.
- No prediction is rescued by changing the population, the threshold or the arm after the run. Any post-run change is a new attempt, recorded in the ledger.
- Timings are not part of any comparison. Operation counters are.
