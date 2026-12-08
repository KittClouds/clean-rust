# GR-02 · Successor closeout

**Disposition: `GR02_CORRESPONDENCE_LEARNER_QUALIFIED`**

Authorization: `OWNER_GO__GRIMOIRE__GR02__H5_CLOSURE`.

This successor closeout follows the historical terminal result. The terminal run A001 keeps its disposition `CHARACTERIZED` (`RESULTS.md`, unchanged). The successor is based on A001 plus the supplementary H5 experiment (`RESULTS-H5-SUPPLEMENT.md`).

## Criteria

| ID | Criterion | Evidence | Verdict |
|---|---|---|---|
| H1 | 100% on identifiable trials | A001: 96 / 96 | pass |
| H2 | zero incorrect eliminations | A001: 0 | pass |
| H3 | zero singletons in never-separable trials | A001: 0 / 24 | pass |
| H4 | every publication passes registry and integrity checks | A001: 136 attempts, 0 errors | pass |
| H5 (transfer) | ≥95% exact programs on supported unseen transfer | A001: 600 / 600 cases | pass |
| H5 (status) | status prediction above B1 on unseen keys | supplement: learner 978 / 1,008 (97.0%), B1 0 / 1,008 | pass under the declared rule |
| H6 | zero unauthorized changes | A001: 256 / 256 digests unchanged; supplement: 39 frozen files verified unchanged | pass |
| H7 | exact classification on deterministic failure fixtures | 16 / 16 fixture tests; 12 / 12 injected defects detected; control passes | pass |

## Custody

- Frozen terminal source manifest: `manifests/terminal/GR02-SOURCE-MANIFEST.sha256`.
- Frozen supplementary manifest: `manifests/supplement/GR02-H5-SUPPLEMENT-MANIFEST.sha256`.
- Seeds: terminal `7973802794254361261` (spent); evaluation `3457591936805109432` (spent). Both were drawn after their manifests were written.
- Receipts: `receipts/terminal-a001/`, `receipts/controls/`, `receipts/h5-supplement/`, `receipts/development/`.
- Library: run records are registered with the local CLI. Each supplementary and successor record is linked to terminal A001 by its run key in the summary and tags.
- Commit: see git history. No push, merge or tag was made.

## Caveats carried forward

- The H5 status pass is against a baseline with zero unseen-key coverage by construction. It does not demonstrate superiority over any other learning mechanism.
- Out-of-space results remain exploratory: 16 mimic trials in A001, 6 / 16 published (exact 95% CI 0.15–0.65); 18 / 48 correct among false publications in the supplement.
- The peak working set (3.69 GiB) is for the whole process, including the oracle. It is an upper bound for the learner alone.
- The 32 acquisition / 32 qualification world split is a documented experimental design decision, accepted by the owner.

## Freeze

GR-02 is frozen at the state recorded in the two manifests above. The learner, checker, oracle and baselines of the terminal freeze are unchanged. No GR-02 learning semantics change.
