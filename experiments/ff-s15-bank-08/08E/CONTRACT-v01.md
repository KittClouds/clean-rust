# BANK-08 Stage 08E Contract v01 — Architecture-Neutral Participant ABI

**Status:** API and in-process conformance fixture only. No external architecture or learned participant is enrolled.

## Objective

Define the minimal contract by which an independently implemented mechanism can receive public experience and query inputs, return per-query predictions or explicit unknowns, and produce a caller-attributed run receipt. The contract does not prescribe how a participant updates or represents its internal state.

## Information boundary

- `TaskPacket` contains only declared public support examples and unlabeled queries.
- `EvaluatorTruth` is a separate host-side type and is never passed to `Participant::run`.
- A participant response must echo the task ID and have exactly one output per query.
- `Unknown` is a valid output and is never silently converted to a guess.
- Trait-level separation is a software boundary, not a sandbox or proof against a malicious in-process participant.

## Measurement boundary

The host measures elapsed call time. Allocation count and peak memory remain explicitly `NotMeasured`; participant-reported numbers are not promoted to host measurements. Independent processes, architecture diversity, isolation, reproducibility and resource qualification are future work.

## Acceptance checks

The fixture participant receives a public task only, preserves unknowns, returns task-bound predictions, and is rejected for wrong task identity or response length. The reference fixture is a plumbing check, not a cross-architecture result.
