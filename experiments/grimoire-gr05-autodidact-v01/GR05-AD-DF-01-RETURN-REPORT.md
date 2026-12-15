# GR05 AD-DF-01 · Return report (Deep Forge, sidecar build)

**Campaign:** `grimoire-gr05-autodidact-v01` · **Package:** AD-DF-01 · **Date:** 2026-12-15
**Authority:** local development only. Commits are local. Nothing pushed, merged or tagged. Environment C not accessed.
No frozen K0 or GR-00..GR-04R2 crate was modified. No production or terminal claim. AI-only review; no independent verification.

## 1. What was done

- Packet verified (`packet-original/SHA256SUMS.txt`) and copied; the three controls reproduced in a disposable copy
  (Stage 0). Deterministic fields match the reference with 0 differences (`tools/compare_reference.py`).
- A sidecar implementation of the core (terms, census, rule learner with an independent scalar checker, ROBDD,
  guards, transitions, discovery arms, developmental driver), in `sidecar/`.
- Stage 1 exposed screens for WP-A, WP-B, WP-C (static) and WP-D.
- Predictions frozen (`PREDICTIONS-FROZEN-STAGE2-3.md`, commit `f87a1a00`) before any Stage 2 or Stage 3 population
  was generated. Then Stage 2 development (3 histories) and Stage 3 fresh evaluation (5 histories, 4 populations each).
- Predictions F1–F11 checked by `analysis/check_predictions.py`: **11 of 11 passed**. Figures in section 3.

**Not done** (section 9): fresh WP-A, WP-B and WP-D tests; anti-unification (C0 / C5-AU); sham and restore arms;
independent Stage 2 cohort; native GR04R2 comparator; joint relational guards (G3).

## 2. Source identity

| item | value |
|---|---|
| packet run plan sha256 | `2dcefde62cfb81ebeb9527b2eb429bceca004d0435c0d62fafdd5982ff576170` |
| sidecar code (pre-freeze) | commit `bd51a98f` |
| frozen predictions and seeds | commit `f87a1a00` |
| receipts | `receipts/screens/` (Stage 1 exposed screens), `receipts/development/` (Stage 2 and Stage 3, overlap, firing, ledger, superseded note) |
| experience ledger | `receipts/development/experience-ledger-stage3-a001.json` (272 rules, all re-checked) |

## 3. Frozen predictions: outcomes

Pooled over five Stage 3 histories (960 targets per population, all 3840 answers per arm).

| id | prediction | figure | result |
|---|---|---|---|
| F1 | wrong = 0; C2, C5 minimal = 1.000 | wrong total 0; C2 and C5 minimal 960/960 in every population | PASS |
| F2 | C4 ≥ 0.90; C3 ≤ 0.65; C4−C3 ≥ 0.25 (familiar) | C4 0.9875; C3 0.5958; gap 0.392 | PASS |
| F3 | C4 ≥ 0.80 on composed A and B | 0.9833 and 0.9760 | PASS |
| F4 | C4 ≥ 0.75 on adverse | 0.9854 | PASS |
| F5 | reset ≤ 0.35; full − reset ≥ 0.50 | reset 0.3448; drop 0.643 | PASS |
| F6 | (census-only − reset)/(full − reset) ≥ 0.80 | 0.998 | PASS |
| F7 | full − acquisition-at-24-only ∈ [0.00, 0.05] | 0.0000 | PASS |
| F8 | C5/C2 constructions ∈ [1.0, 4.0] per history | 2.0, 3.0, 3.0, 3.0, 3.0 | PASS |
| F9 | (C4 matches + acquisition constructions)/C2 ∈ [0.80, 1.50] | 1.23, 1.18, 1.30, 1.17, 1.29 | PASS |
| F10 | per history, C4 windows ≥ 0.90 (25–96) and ≥ 0.95 (97–192) | all five pass (table below) | PASS |
| F11 | useful gain = F2 gap ≥ 0.25 and F9 ≤ 1.50 | gap 0.392; max F9 1.295 | PASS |

**How to read the passes.** The predictions were written after the exposed screens (which I had seen), so they are
calibrated, not blind. F6 and F7 pass because the census-family rules already carry the result, not because the
developmental mechanism works (section 5). F8 and F9 are cost bounds that the implementation sits inside by design.
A passing prediction here means the predicted number matched. It does not mean the developmental hypothesis holds.

Development windows (C4 minimal rate, tasks 25–96 / 97–192): history 1 1.00 / 1.00; 2 0.972 / 0.990;
3 0.986 / 1.00; 4 0.986 / 0.990; 5 0.972 / 1.00. The first 24 tasks have no rules and sit between 0.08 and 0.42.

## 4. Correctness and epistemic transitions

- Zero wrong answers in any arm, in development or evaluation (3840 frozen answers per arm, plus development).
- Every rule (272 across five histories) was re-checked over all 256 worlds by the independent scalar evaluator.
  No proposal was rejected, which is expected: rules are drawn from equal-signature groups, so the check cannot fail.
- Exact-answer arms (C2, C5) are exact by construction (signature classes, verified by the scalar check).
- No inferred fact was admitted; every rule carries its family (`census` or `experience`) and provenance.

## 5. Acquired capabilities and causal developmental contributions

- **Census-family rules: 41 per history, all acquired at checkpoint 24** from the learner's own unpruned census to
  depth 7 (participant-generated expressions, not solved problems). These carry the whole gain.
- **Experience-family rules: 25 to 42 per history**, from gap pairs (target, exact answer), where the normaliser was
  non-minimal. They are sound (re-checked) but almost never fire.
- Rule-firing audit (`receipts/development/rule-firing-audit-stage3-a001.json`): experience-family rules rewrote
  **1, 0, 2, 0** times across the four 960-target populations, i.e. **3 of 3840 targets**. Census-family rules
  rewrote 839 to 874 times per population.

Causal reading:
- Reset of all rules at evaluation: C4 falls from 0.9875 to 0.3448 (gain 0.643 from the rules).
- Census-only ablation of experience rules: 0.9865, one target below full on familiar.
- Acquisition at 24 only: 0.9875, identical to full acquisition.

So on this implementation the developmental history has little causal role. What it learns is the same fixed
enumeration, and the experience channel adds nothing measurable. This is the main negative result of the run.

## 6. Surviving mechanisms and comparators

- **Normaliser with self-acquired census laws (C4):** minimal 0.976 to 0.988 on fresh populations, sound by
  construction. Its cost is rule-match attempts only, about 65 to 72 per target on evaluation.
- **Exact semantic table (C2):** exact on every target. One-time construction of 14,024 constructions to size 9, then
  each later answer is a lookup with zero constructions.
- **Law-pruned semantic table (C5):** exact, but no construction saving at 4 atoms (14,024 with or without the 41
  rules). Its development cost (42,072 in four histories, 28,048 in one) is one table build per rule change, each charged.
- **Textbook supplied laws (C3, seven laws):** minimal 0.57 to 0.71. This is a confounded comparison: 7 rules against
  41. The clean possession control (the same 41 laws supplied) gives the same answers as C4 by construction; only the
  acquisition expense would separate them, and that is what the receipt records.
- **Flat search (C1, Stage 1 only):** stopped at the per-task cap on 45 of 80 exposed targets; about 1.07 million
  constructions for the 80. Not carried into development.

## 7. Economics (lifecycle, operation counts; no timings)

| arm | learner cost, per development history | per evaluation population (960 targets) |
|---|---|---|
| C2 exact memo | 14,024 constructions (one-time) | 0 constructions after table is built |
| C3 supplied | 2,364 to 2,565 rule matches | 11,032 to 12,878 rule matches |
| C4 self laws | 11,025 to 12,802 matches + 5,360 acquisition constructions | 63,180 to 72,491 rule matches |
| C5 self laws + table | 28,048 (history 1) or 42,072 constructions, rebuilt at each rule change | 0 constructions after table is built |

Verification checks (256 per answer per arm, the same for every arm) and acquisition checks (16,896 to 21,248 per
history) are reported separately, not added to learner cost.

At this scale the exact table wins on lifecycle cost: a lookup after one 14k build beats 60k+ normalisation matches
per population. Laws would pay only where the table cannot be built, which is a larger atom count not tested here.

## 8. Stage 1 exposed screens (development data; not held-out)

- **WP-A representation** (`receipts/screens/representation-screen-a001.json`): on the pairs family the public
  first-appearance order equals the exhaustive optimum where computed (m = 2, 3; 6 instances). On m = 4 to 6 it stays
  linear (16, 20, 24 nodes) while index order reaches 36 to 156. On random terms every order is within 2× of the
  best. Compiled BDDs were checked against the scalar evaluator before any count was recorded.
- **WP-B guards** (`receipts/screens/guards-screen-a001.json`): 22 equality domains, 3 atoms. A single rectangle is
  exact on 0/22 (mean coverage 0.633, mean 11.5 counterexamples, max 19), matching the handoff reference. A
  counterexample-only disjunction is exact on 22/22 with zero false worlds, 3.5 rectangles and 28.3 verifier calls on
  average.
- **WP-D transitions** (`receipts/screens/transitions-screen-a001.json`, reproduced by `a002`): on 2 bits, 24 of 36
  ordered action pairs are certified by final state, 18 of them false (75%); on 3 bits, 63 of 81 certified, 54 false
  (86%). Full-trace commutation: 6 and 9. A final-state observer is unreliable on this family.
- **WP-C static** (`receipts/screens/discovery-static-exposed-a001.json`, replicated by `a002`): on 80 exposed targets,
  C2 and C5 80/80 minimal, C4 78/80, C3 45/80, C1 incomplete 45/80. No wrong answers.

## 9. Not run and gaps (none of these is tested here)

- **Anti-unification** (C0 current flat AU/MDL and C5's multi-representation AU) is not implemented. This is the main
  gap in the experience channel: a gap pair becomes a whole-term rule, which almost never recurs, so experience cannot
  generalise over shapes. Closing that gap is what would let experience matter.
- **Fresh WP-A, WP-B and WP-D tests** are not run. The Stage 1 results above are exposure only.
- **WP-D interventions** (defeaters, twins, provenance withdrawal, Boolean-support versus multiplicity) are not run.
- **Sham and restore arms** are not run. The independent checker rejects any non-equivalent proposal, so a sham
  would be discarded before it could act; a separate sham experiment is not claimed.
- **Joint relational guards (G3)** are not implemented; only G1 and G2 are.
- **Independent Stage 2 cohort:** the developmental histories come from the same ordinary generator, so the cohort is
  not independently authored. Composed and adverse populations are structurally different families over the same
  four atoms, which is weaker than the plan's mechanism-disjoint requirement.
- **Native GR04R2 comparator:** no native bridge exists for GR05; sidecar comparison only.
- **Environment C:** not accessed.

**Overlap audit** (`receipts/development/overlap-audit-a001.json`): exact-term overlap between evaluation and development
streams is 2 to 3% (14 to 27 of 960 per population). Same-class overlap is 27 to 38%, which is inherent to the small
four-atom class space and applies equally to every arm.

## 10. ANAMNESIS (must-revisit note)

- The note `notebook/grimoire-anamnesis-must-revisit-20261215` was reopened and read on 2026-12-15 (read-only; the
  payload digest matched its record).
- Its retention rules during Deep Forge are met as far as this run goes: original histories, laws and lineage are kept
  in the experience ledger (`receipts/development/experience-ledger-stage3-a001.json`), with rule provenance and an
  independent re-check. No folded attention, no retrospective replay and no factorial were added.
- Its central hypothesis, that later laws expose old structure, cannot be tested by this run. The experience channel
  is inert here, which bears on that hypothesis: delayed recognition needs experience that generalises first.
- The note asks to be revisited at the Deep Forge return before the next research camp is chosen. This report is that
  return; the choice is the owner's.

## 11. Recommendation for the next decision (not authorised; no further run was made)

1. The honest finding: at four atoms, exact memoisation dominates lifecycle cost. Self-acquired laws raise the
   normaliser's minimal rate above the textbook set, but they do not replace the table, and experience contributes
   nothing measurable.
2. If the owner wants the developmental question tested for real, the first step is anti-unification over gap pairs
   so that experience yields shape-general laws. Without it, the Stage 3 result says little about experience.
3. The law route can only pay where the table cannot be built, so the next informative regime is more atoms under an
   explicit cap, designed separately.
4. Fresh WP-B and WP-D tests and the sham and restore arms are still owed before any claim beyond this report.

Each of these needs a GO. None was run here.
