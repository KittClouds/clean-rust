# Failure ledger

## Attempt `run-001` — harness lifecycle defect

- **Observed:** `WorkspaceInUse` while restarting the newly initialized scratch workspace.
- **Cause:** The harness called `shutdown()` but retained its first `Arc<PhoenixKernel>`, keeping the writer guard alive until scope exit.
- **Inference / pipeline execution:** None. No model inference or graph publication occurred.
- **Classification:** Instrumentation defect, not a Phoenix app or scientific failure.
- **Repair:** Explicitly drop the first kernel handle after shutdown.
- **Preservation:** The original `run-001` workspace, log, and v01 probe executable remain intact. The corrected v02 executable produced three fresh successful runs (`run-002` through `run-004`).

## Library manifest v01 — schema rejection

- **Observed:** `library register --manifest` rejected the manifest before creating a Library record because `summary_details` is not an accepted top-level field.
- **Write result:** No record was created; a follow-up receipt lookup returned `NOT_FOUND` for the intended run key.
- **Classification:** Registration-manifest instrumentation defect, not a test or Library write failure.
- **Repair:** Preserved the rejected file as `library-registration-manifest-v01-rejected.json`; produced v02 without the unsupported field and included the summary metrics in the accepted `summary` field.

## Library manifest v02 — status enum rejection

- **Observed:** The V3 CLI rejected status `proposed`; accepted run statuses are `planned`, `running`, `succeeded`, `failed`, `null`, and `aborted`.
- **Write result:** No record was created. The intended key remained absent.
- **Classification:** Registration-manifest contract mismatch, not a research-run failure.
- **Repair:** Preserved v02 and created v03 with status `succeeded`. The registered result remains proposed research evidence; this run status grants no promotion or production authority.
