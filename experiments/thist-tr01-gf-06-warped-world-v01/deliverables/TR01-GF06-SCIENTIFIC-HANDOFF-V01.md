# TR01 · Greenfield VI · R05 The Warped World · terminal handoff

Disposition: exploratory campaign complete. **Qualification HOLD.** Proposed evidence, AI-only, not independently
verified, nothing promoted or deployed. R06 not started.

## Results

1. Editing a warped forest is cheap and exact when immunity, a lower-bound cache and a one-pass build are combined.
2. Immunity alone, with no cache, gives 4 to 7 times over stateless recomputation; caches add 9 to 50 times more
   (n=100k, central and mixed edits, under background load).
3. The new witness-floor repair is exact but not faster than Pass III's lower-bound transport (median 1.33x slower,
   2.5x the memory).
4. Pass III's additive log transport is not a lower bound.
5. Engine bug found and fixed: immunity was tested only for the latest edit, so a lagging reader could go stale.
6. Certificates: 0 failures on 3000 routes at 0.6 us against 1.1 ms for exact rationals.
7. Deterministic TQ4 angle bound: never violated, too loose to use.
8. No retrieval benefit from the geometry on any tested task.

Full account: `docs/REPORT.md` (organ inventory in section 7, limitations in section 8). Claims:
`docs/CLAIMS.md`. Derivations: `docs/DERIVATIONS.md`. Failures: `docs/ATTEMPTS.md`.

## Custody

- Branch `thist-tr01-gf06-snapshot-2026-12-13` (local only, not pushed or merged); base `5c83f92993ee480052860ca4d797fca5eb83352a`.
- Scientific commit `28251d61069f8b2c39726ee7206e845612fb2647`, tree `f00efc680111360f3cbe76980d029a9f9e7cb6cc`, 65 files.
- Preservation manifest SHA-256 `373b134bcb3455801fe042fe4fc5c5878ae73211fad6d30abd25b43c7ec16030`.
- Commit 2 adds this file, the registration and preservation receipts, and the registration scripts (including an
  extended allowlist in `scripts/preserve_gf06.py`, which therefore differs from its commit 1 version).
- External data stays local on D: (`manifests/EXTERNAL-DATA-CUSTODY.json`). Library records are metadata only and
  do not give binary custody.

## Library records (all verified; receipts in `receipts/REGISTRATION-GF06.json`)

| attempt | notebook local_id | digest | library key |
|---|---|---|---|
| a001 | research-run-thist-tr01-gf-06-warped-world-v01-development-a001 | `d574b5672e4b8217…` | `research:run:thist-tr01-gf-06-warped-world-v01:a001:0a9ffbbe3306df2668f2` |
| a002 | research-run-thist-tr01-gf-06-warped-world-v01-lagging-immunity-a002 | `fda6070100885f1a…` | `research:run:thist-tr01-gf-06-warped-world-v01:a002:e81ec1db41a5e96eb7b4` |
| a003 | research-run-thist-tr01-gf-06-warped-world-v01-zero-anchors-a003 | `0a1a9fe861b1aded…` | `research:run:thist-tr01-gf-06-warped-world-v01:a003:397b4bc74f3baf12e0b7` |
| a004 | research-run-thist-tr01-gf-06-warped-world-v01-lifecycle-weak-baseline-a004 | `7692d66e15134721…` | `research:run:thist-tr01-gf-06-warped-world-v01:a004:b25f9cf9227701025f6f` |
| a005 | research-run-thist-tr01-gf-06-warped-world-v01-confirmation-a005 | `a6fd7e310cb68981…` | `research:run:thist-tr01-gf-06-warped-world-v01:a005:242152fcc4a2cfdbf8cf` |
| a006 | research-run-thist-tr01-gf-06-warped-world-v01-reproduction-a006 | `e2885b60494a293e…` | `research:run:thist-tr01-gf-06-warped-world-v01:a006:05c2cc2db390eea2012f` |
| a007 | research-run-thist-tr01-gf-06-warped-world-v01-closeout-a007 | `7c96c07cb7acc526…` | `research:run:thist-tr01-gf-06-warped-world-v01:a007:93aa8d4bf25166c7facb` |

## Unresolved obligations

- The scientist's three R05 archives were never seen: a replay against them is still owed.
- Independent review.
- Habitat-permeability and bridge-mediated tasks need independently labelled data.
- Region indexing, anisotropy and heterogeneous portal elimination were not built.
- Exactness is tested only with dyadic edge lengths.
- Lifecycle timings are single runs under another session's load.
