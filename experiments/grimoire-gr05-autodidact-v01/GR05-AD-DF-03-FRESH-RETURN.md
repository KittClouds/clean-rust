# AD-DF-03 · fresh stage return, for scientific review

Proposed local development evidence. AI-only review. Not promoted, not pushed; Environment C not accessed. **Stopped for review.**

## 1. Execution
- Owner GO 2026-12-16: one frozen run of `RUNBOOK-AD3-FRESH.ps1 -Fresh` from `fc9d3092` (a002). Before launch: the four quoted hashes
  matched, the a002 manifest verified 74 of 74 on disk, the code equalled `fc9d3092`, and no AD-DF-03 fresh output existed. The working
  tree stood at `8ea732e9`, which adds only registrations and byte-exact storage of one rehearsal log.
- One process, once: 2026-12-16 03:08:26 to 03:55:12 (46.8 min), exit 0. No rerun, no edit. Manifest still 74 of 74 afterwards.
- Seeds: 5100 (screen), 5400 (renaming), 5800 (contrast), 5900 (resume), 5000 (calibration).
- Limits: longest history 31.9 s (cap 300). Peak RSS 1,260 MB (cap 2,048). The projection was 354 MB: the screen runs all three
  vocabularies in one process and its peak grew with each (293, 794, 1,260 MB).
- Kept: 120 screen and 60 contrast partial rows (equal to the final rows), 1,500 learner snapshot files (local, about 50 MB, hashes in
  `receipts3/snapshots-fresh-a002.sha256`), and `receipts3/fresh-run-a002.log`.

## 2. Frozen verdict: 14 of 16 (checker unchanged)
**Primary decision: no experience advantage is claimed in any group.** The rule requires the 95 % lower bound to exceed 0.05 nodes on
the main denominator against the census, the inference-time improver and equal-budget offline discovery together (F16 passes).

Paired mean reduction by experience, main denominator, nodes, 20 histories per group, [95 % t interval]; positive favours experience.

| ambient / history | vs census | vs inference-time improver | vs equal-budget offline |
|---|---|---|---|
| 4 natural | +0.026 [0.019, 0.034] | -0.038 [-0.045, -0.030] | +0.006 [-0.003, 0.015] |
| 4 gap-rich | +0.063 [0.061, 0.064] | -0.001 [-0.003, -0.000] | +0.001 [-0.003, 0.004] |
| 10 natural | +0.025 [0.019, 0.031] | -0.105 [-0.112, -0.099] | -0.005 [-0.014, 0.005] |
| 10 gap-rich | +0.099 [0.097, 0.101] | -0.032 [-0.034, -0.029] | -0.000 [-0.005, 0.004] |
| 12 natural | +0.058 [0.049, 0.066] | -0.087 [-0.095, -0.079] | +0.001 [-0.011, 0.014] |
| 12 gap-rich | +0.153 [0.151, 0.155] | +0.009 [0.007, 0.011] | +0.002 [-0.001, 0.005] |

Only the three gap-rich groups clear the margin against the census alone. Most targets tie: at least 97.8 % of 7,200 per group against
offline discovery.

Census-resistant set (secondary, mean nodes): against census +0.81 to +3.56; against inference -0.34 to -2.98; against offline -0.02 to
+0.18.

All 1,560 arm runs are sound (F1). Resume equals uninterrupted replay in 15 of 15 (F3). No second-generation acquisition (F8).

## 3. The two failed predictions
- **F2 (renaming invariance): failed on its end-to-end half.** Calibration agrees on every hit (2,737 and 2,647) and the term-level
  renaming control has 0 differences over 800 pairs in each of four variants. In the end-to-end control, 2 of 10 seeds (5414, 5416)
  each have **one** target of 310 whose output size differs between 4-name and 12-name copies, in the experience arm only; the census arm
  has none, and law and gap counts match. The receipt does not say which target, so **the cause is not established**. A hypothesis is
  that the order of applying learned laws depends on the sort order of atom names. The exposed controls (3 seeds) showed no difference.
- **F4 (headroom): the natural bound of 0.05 was exceeded at 12 atoms** (0.0575). The other natural groups are 0.025 to 0.026 and all
  gap-rich groups meet their floor.

## 4. Other frozen results
- **History exchange (F11 passes):** D = 2.30 [1.99, 2.61] at 4 atoms, 1.95 [1.71, 2.19] at 10, 2.44 [2.12, 2.76] at 12. Against a
  generic offline learner at the same budget: 0.08 [-0.13, 0.29], -0.12 [-0.27, 0.03], -0.13 [-0.40, 0.14]. Capability follows the
  history, and a generic stream at equal budget does as well.
- **Acquisition dependency (F9):** building later gaps without learned rewrites costs gap-rich histories 0.019 to 0.060 nodes (main) and
  1.34 to 1.89 (resistant).
- **Lifecycle (F12):** on natural histories, acquisition pays back against inference-time search after 2,800 to 4,200 targets (wall
  clock). On gap-rich histories it never does, because experience is slower per target there.

## 5. Observed after the fact (not a frozen claim)
On census-resistant targets the difference against offline discovery is small but its interval excludes zero in three of six groups
(4 natural 0.15 [0.02, 0.29]; 10 gap-rich 0.14 [0.03, 0.26]; 12 gap-rich 0.14 [0.01, 0.26]). All are below the 0.25 secondary margin,
uncorrected for six comparisons, and cannot rescue the primary result. F6 passed because it only bounds these from above.

## 6. Caveats
AI-only review. Generators, gap-rich curriculum and census-resistant set are the author's. The main denominator is near ceiling. Timing is
single-process wall clock. The 10-atom contrast had a 2-seed exposure before this freeze. The 300 s and 2 GB caps are scored, not
enforced. The record errata in `PREDICTIONS-FROZEN-AD3-A002.md` section 6 still stand.
