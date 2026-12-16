# GR05 AD-DF-04 engineering return (exposed stage only)

Scope: the owner's three carry-forward items, on exposed seeds only. No fresh seed was used. No predictions were frozen. The
M1–M16 kill tests in the brief are not calibrated or frozen. `fc9d3092`, `receipts3/` and the AD-DF-03 records are unchanged.
Nothing is pushed, merged or tagged.

## 1. F2 diagnosis and fix

**Reproduced.** The AD-DF-03 code (frozen `sidecar/ad3`, run unchanged) on 200 exposed renaming seeds (base 9400, seeds
9410–9609; `receipts4/ad3-code-rename-sweep-exposed-200.json`): one seed differs, 9547, in the experience arm by one target
(resistant index 302, 10 nodes under the 4-name history, 8 under the renamed one). Census: 0. Unsound: 0.

**Mechanism** (`receipts4/f2-diagnosis-exposed-9547.json`, `sidecar/ad4/diagnose_f2.py`).
- The two learners agree on the first step and diverge at step 2, where the canonical law sets differ.
- At that step the improver returns the same function with different operand structure:
  `(b&(c&(d&!c)))` under the 4-name history and `(b&(g&(j&!b)))` under the renamed one. Under the renaming these are the
  same term up to operand order, so the improver's output shape depends on atom names.
- The cause is `LocalSupport.lookup` (`sidecar/ad3/support.py`). It assigns the table's canonical atoms to the essential
  atoms in sorted-name order and rebuilds the term, so the representative lands on different atoms when names change.
- The learned laws then share a left side and differ in the right side. Law 67 fires in both targets, but the renamed
  library's law 27 then fires on a subterm that the 4-name output does not contain, giving final sizes 8 and 10.
- So the name dependence is not only in rule order. The learner's own improvement changes what it learns.

**Fix in AD-DF-04** (`sidecar/ad4/canon4.py`, `learner4.py`). Every task enters on its renaming-class canonical form.
`Learner4.step` learns from `canon(t)`. `Answerer.answer` normalises `canon(t)` and maps the answer back with the inverse
map. Canonical labels come from an exact minimum over renamings, with atoms first split into cells by occurrence counts
(a renaming-invariant split). For any renaming π, `canon(πt) = canon(t)`, so the learner's state and the sizes are
identical by construction.

**Verification.**
- AD-DF-04 code, same 200 exposed seeds (`receipts4/rename-control-exposed-a001.json`): 0 size differences in either
  arm, 0 unsound, 0 seeds with a mismatch. Seed 9547, where the AD-DF-03 code differed, gives 0.
- Local tests (`sidecar/tests/ad4_tests.py`) pass: canonical invariance (400 terms), rule invariance (300 rules), answerer
  renaming (200), learner-stream invariance (60 streams), and trace output equal to `normalize2` (200).
- Caveat: invariance holds by construction on every path through `Learner4` and `Answerer`. The sweep checks that no other
  path leaks names; it does not prove it for code outside those paths. AD-DF-04 changes learned behaviour, so its numbers
  are not comparable to the AD-DF-03 frozen claims as the same experiment.

## 2. Upgraded rename receipt

`sidecar/ad4/rename_control4.py` saves, for every target and every arm, the size under both names, and records the
renaming draw and the learner digests. For any mismatch it also saves the target and its renamed copy, the full
law-application trace of both learners (rule text, library index, term before and after, sizes), and the first learning
step at which the canonical law sets differ. The 200-seed AD-DF-04 receipt has no mismatch, so the trace path has not run on
live data. It ran through `diagnose_f2.py` on seed 9547, and `trace4.normalize_logged` is tested against `normalize2`.

## 3. Memory growth

`sidecar/ad4/screen4.py --all` runs one process per vocabulary (`receipts4/screen4-exposed-a001.json`, with per-process
peak working set in the parts). Same exposed cell (two histories per kind, horizon 480):

| V | one process for all V (MB) | one process per V (MB) |
|---|---|---|
| 4 | 174 | 169 |
| 10 | 265 | 172 |
| 12 | 355 | 180 |

(`receipts4/rss-process-control-exposed.json`.) The growth is accumulation across vocabularies in one process. The fresh
AD-DF-03 run's 293 → 794 → 1,260 MB used larger populations, so the magnitudes are not comparable. Isolation is the fix.

The exposed screen's numbers are engineering checks only. They are not results. All 12 histories had 0 unsound answers.
