# RG01 Census Closeout · Correction 02 (documentary, append-only)

Applies to: `outputs/CENSUS_CLOSEOUT_V01.md` and `outputs/CENSUS_CLOSEOUT_V01_ADDENDUM_01.md`. Both are preserved unchanged. This correction records verified counts from the delivery-stage residual ledger (`analysis/delivery_stage_residuals.json`) and the shared-window statistics (`analysis/residual_stats.json`). It does not alter any frozen output, receipt, packet or registered artefact, and it does not repeat the census.

Verification: counts below were recomputed directly from `analysis/delivery_stage_residuals.json` (18 evaluations) and `analysis/residual_stats.json` (8 shared windows) on 2026-12-03.

## 1. Delivery-stage counts (verified)

| Quantity | Verified value | Note |
|---|---:|---|
| Quote × formulation evaluations lost at delivery | **18** | Eligible and structurally selected, but not packed. |
| Covering-window instances across those 18 evaluations | **19** | One evaluation (SQLite N2, formulation 2) has two covering windows; the other 17 have one each. |
| Window instances actually missing | **18** | The SQLite N2 f2 evaluation has one of its two windows delivered; that delivered window is not missing. |
| Unique missing query-window pairs | **17** | RFC4648 N2 formulation 2, window 2 is missing for two quotes ("In some circumstances, the use…" and "padding is required to…"). Those two quotes share one missing pair. |

Partly delivered evaluation: `sqlite-atomiccommit N2`, formulation 2. Of its two covering windows, one is delivered and one is missing. It is counted in the 18, not as a full delivery.

## 2. Shared-window roots (corrected)

The residual report (`analysis/RESIDUAL_FORENSICS_V01.md` §7) stated that the eight shared windows were drawn from six roots. The verified figure is **seven roots**, and the root list in that report is wrong.

Verified shared-window roots (7): `arxiv-2309.00267`, `arxiv-2401.04088`, `go-memory-model`, `pep0582`, `pep0665`, `rfc4648`, `rfc7519`.

The earlier list included `sqlite-atomiccommit`, which has no shared window. It omitted `rfc4648` and `rfc7519`, both of which do. The count of eight shared windows is unchanged.

## 3. Results retained without change

- Mechanical delivery: 50 of 78 evaluations fully delivered (unchanged).
- Losses: 9 eligibility, 1 structural selection, 18 delivery-stage (unchanged).

## 4. Causal qualification (binding wording for all later citations)

Terminal budget exclusion establishes why a window cannot be added to the final packed set. It does not establish why another window was selected earlier, nor prove that changing window size will recover the evidence.

Accordingly, the 19 delivery-stage window instances are established as terminal budget exclusions under the frozen 256-token window size and 1,500-token budget. They are not established as evidence that the source lacks the obligation, and they are not established as recoverable by a different window size. Any such recovery must be tested in a separately authorised run.

## 5. Preserved

- All census outputs, packets, parity records, receipts and registrations.
- The original closeout and Addendum 01, which remain as written. Where Addendum 01 or the residual report disagrees with this correction on the root list or the unique-pair count, this correction governs.
- Stage 7 remains deferred. Mechanical delivery is not semantic sufficiency.
