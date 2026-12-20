# FPI Binding Second Pass — Development Result

**Date:** December 2, 2026  
**Run:** `FPI_BINDING_SECOND_PASS_DEV_V03`  
**Disposition:** Completed bounded development comparison; no qualification or operational use.

## What was run

Two R4 seeds (20261202 and 20261203) generated five-pair observation menus. TRAIN menus used five family-held-out R4 folds per seed, with normalization fit on each fold's training rows. Two capacity-matched readers were fitted for 512 updates per seed: C, independent operand scoring, and D, joint pair interaction. Native R4 and menu-top-one plus R4 orientation were retained as controls. The evaluation remained inside opened FPI-v04 development material.

The first attempt, `FPI_BINDING_SECOND_PASS_DEV_V02_ATTEMPT`, stopped before comparison on a `NameError` in the first OOF fold. Its receipt and partial files are preserved under `D:\codex-runs\fpi-binding-transfer-dev-v02\`; the corrected code and completed run have distinct V03 identities.

## Main results

CONFIRM is a previously opened diagnostic slice, not a fresh or independent qualification population. Its 744 rows include 556 role-scorable rows and 188 unresolved rows.

| Reader / control | Seed 20261202 | Seed 20261203 |
| --- | ---: | ---: |
| Native R4 ordered address | 328/556 (59.0%) | 337/556 (60.6%) |
| New-menu top-one + R4 orientation | 237/556 (42.6%) | 237/556 (42.6%) |
| C: independent operand reader | 294/556 (52.9%) | 307/556 (55.2%) |
| D: joint pair reader | 285/556 (51.3%) | 288/556 (51.8%) |

C and D materially improve on the degraded top-one menu control. Family-clustered paired bootstrap effects averaged across both seeds were +11.42 percentage points for C (95% interval 5.94 to 17.16) and +8.90 points for D (2.50 to 15.68). The readers remain below native R4 on the primary row-level endpoint: C averaged −5.76 points (−10.38 to −1.10), and D −8.27 points (−12.86 to −4.09).

The complete four-variant result adds a useful distinction. C completed 49/120 and 50/120 families; D completed 60/120 and 56/120; native R4 completed 51/120 in each seed; the menu top-one control completed 36/120 in each. Across seeds, D exceeded C by 7.08 points (family-clustered 95% interval 2.08 to 12.50), while D's +5.83-point difference from native R4 remained uncertain (−0.83 to 12.09). This is evidence that D improves whole-group consistency relative to C, alongside a loss in row accuracy versus the incumbent.

Full observation-query record exactness was 309/556 and 318/556 for native R4; 280/556 and 293/556 for C; 271/556 and 275/556 for D. Predicate/value outputs were correct on 604/604 observed rows, and query spans were exact on 710/744 and 711/744. The remaining practical weakness is the observation-side ordered address and its effect on complete records.

## Evidence and analysis audit

- The gold ordered pair was in the five-candidate menu for 540/556 role-scorable CONFIRM rows; 16/556 fell beyond the admitted top five. All 1,208 gold operand spans per seed mapped to valid source-token positions.
- Per seed, all 6,040 candidate byte spans reproduced their exact pinned UTF-8 bytes. Source and query hashes, source pins, menu ordering, candidate uniqueness, and non-overlap checks had zero errors.
- All 24 frozen feature-shard hashes, 16 model-weight hashes, three analysis-code hashes, source-index hash, and worker hash verified. The two five-fold OOF partitions assigned each of 192 training families exactly once; fold identity and row-count audits had zero mismatches.
- The original permutation null was degenerate because its grouping preserved the evaluated orientation. The corrected family- and construction-cluster-preserving groups had no orientation variation, so those tests are non-identifiable here. A coarser shuffle across clusters showed observed accuracy above its null for both readers, but it is a shortcut diagnostic, not an inferential claim: it uses only five broad strata and ignores construction-level dependence.
- The run configuration lists `ROLE_DELETION_CTRL` among training unresolved types. Actual fit receipts show 552 examples per seed with targets `{0: 320, 1: 160, 10: 72}`; the 72 unresolved training targets were 48 `NO_OBSERVATION` and 24 `REPEATED_ID`. `ROLE_DELETION_CTRL` appeared only in the CONFIRM accounting. The configuration label is an erratum; no training result was altered.

## Limits and next decision

This is useful progress, not an overall reader win or a failure of the research direction. The readers learned substantially more than the one-candidate control, and D's complete-group behavior is promising. They did not replace native R4 on exact row binding or complete records. The reported intervals resample source families; two fitted seeds are not enough to characterize model-training variability, and the coarse null cannot rule out construction shortcuts. The unresolved training examples also did not include role-deletion cases.

Keep native R4 as the development incumbent for row-level exactness. Retain D as a research candidate for four-variant consistency, without promotion. The next decision is which product objective should govern a successor comparison: exact address recovery per row, or reliable completion of the full transformation group. Any fresh generalization claim needs a new independently prepared population and a frozen candidate; these opened results cannot provide it.

## Receipts

- Completed run: `D:\codex-runs\fpi-binding-transfer-dev-v03\second-pass-v03.json`  
  SHA-256: `58d9ad9d9f49ea64c13b8515e3b6778da7e8a6e5ba91279ee83c3a55e07f2e96`
- Input manifest: `D:\codex-runs\fpi-binding-transfer-dev-v03\second-pass-v03-input-manifest.json`  
  SHA-256: `e62c99e917e22e776ae0e78dfdad76dae1f6b76c30ad2071a306e62032dd195b`
- Integrity and corrected rescore: `D:\codex-runs\fpi-binding-transfer-dev-v03\second-pass-v03-rescore-v03.json`  
  SHA-256: `3fa85f1b73e5feee7b607f15ab4858b421a57c97b2e1252c6f56a29d66b00c03`; `audit_pass: true`
- Failed V02 attempt receipt: `D:\codex-runs\fpi-binding-transfer-dev-v02\second-pass-v02-failure.json`  
  SHA-256: `e496cc0819dfd170af2b14d2b529581746ff3999c857e0daabff7f05097fae19`
- Experiment code: `second_pass_v03.py`, SHA-256 `170843cfdeebc40c0fe5d05b85a7d40d6e2cc003f1a302e03919addc1695dc6f`
- Rescore code: `second_pass_rescore_v01.py`, SHA-256 `adfe7e1c1968ac46ec5c158061c38506dd7950c64e9d5b60723834b30a8ccd51`
- Verification: 8 unit tests passed; Python compilation passed. Run time 1,166.7 seconds; peak RSS about 2,000 MiB.

All material is local opened-development evidence. No fresh population, Kestrel, or operational path was accessed.
