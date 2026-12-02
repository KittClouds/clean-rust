# RP02 Failure-Diagnostics Access-Scope Incident 01

Date: 2026-10-22

Status: DISCLOSED; NOT REGISTERED IN THE LIBRARY; NOT ADJUDICATED

## Event

During review of how the preserved v11 worker receipt was committed, a broad `rg` search was run across `program-infrastructure/kammi-ledger` and `program-infrastructure/governance/rp02_projection_engineering_v1` for receipt-registration implementation terms. The search returned material from historical custody and acceptance records outside the narrow v11 receipt scope. The output was truncated by the tool. This note does not reproduce its contents or infer whether any specifically restricted S05, S11, or term-inventory material was included.

## Containment

- The broad search was stopped and will not be repeated.
- No scientific or historical-coverage conclusion is derived from its output.
- No additional restricted files will be opened for this diagnostic task.
- The original v11 operation, receipts, grants, and outputs were not modified.
- The new v1 diagnostic operation and pin were prepared before this event; they have not been registered, granted, or executed.
- The independent reviewer was told to stop further review.

## Separate technical review note

Before this incident, the independent reviewer identified a diagnostic-binding gap: the proposed reader did not validate `RESULT.json` against `FINISH.json`'s `receipt_artifact_id` or cross-check the recorded run/stage/authorization/lease tuple against the already bound request and grant records. The proposed diagnostic therefore remains unfit for execution even apart from this incident. This note records that finding without changing the operation.

## Disposition required

Chief/program owner should determine incident handling and any renewed access scope before work resumes. No v11 retry, historical collection, or diagnostic execution is authorized by this incident note.
