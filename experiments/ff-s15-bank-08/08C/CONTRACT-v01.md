# BANK-08 Stage 08C Contract v01 — Causal Intervention Pairing

**Status:** instrument-contract and validator stage; no participant mechanism is enrolled or run.

## Objective

Define paired interventions that can distinguish learning from exposure, preserve prior functionality, and isolate transfer. The harness treats mechanism state as opaque; it does not assume that an adapter reveals weights or can support every intervention.

## Pair invariants

Every arm pair must match exactly on family identity, initial checkpoint digest, public-surface digest, target-probe digest, and protected-functionality probe digest. Exposure identities are matched for freeze/update, reset, restore, and exchange contrasts. The reversal contrast uses the exact reverse exposure sequence and no changed membership.

Supported comparisons:

- `FreezeVsLearn`: same observations and same starting checkpoint; control update mode frozen, treatment update mode enabled.
- `Reset`: same observations; one arm contains an explicit reset event.
- `Restore`: same observations; one arm restores the declared starting checkpoint.
- `Exchange`: same observations; treatment imports a donor state whose identity differs from the recipient.
- `ReverseExposure`: same exposure multiset in exact reverse order.

Unsupported adapter capabilities are recorded `UNSUPPORTED`, never converted to a failed learning outcome. A protocol validator establishes only that the requested contrast is well formed; it does not establish that the adapter actually performed the operation.

## Containment

- No internal state is read or serialized by this crate.
- Digests and opaque integer IDs bind inputs; they do not authenticate execution.
- No model update, freeze, reset, restore, exchange, or reversal is executed by this test harness.
- A later adapter must return its own operation receipt and resource counters.

## Acceptance checks

The validator accepts each well-formed contrast, rejects mismatched family/checkpoint/input/probe bindings, rejects non-reversed or changed-membership reversal schedules, rejects self-exchange, and keeps unavailable operations distinguishable from measured failures.
