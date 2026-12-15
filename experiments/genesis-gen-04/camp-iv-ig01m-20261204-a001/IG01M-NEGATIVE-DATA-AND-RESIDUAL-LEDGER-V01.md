# IG-01M negative-data and residual ledger

## Preserved negative result

The M-Q synthetic integration target failed to compile on both bounded attempts. Attempt 1 exposed an escaping borrow in the P2 trace wrapper. One isolated repair removed that compiler error. Attempt 2 then exposed two test-target compile errors: the test imported private `DensePos` through `pos_store`, and the persistence control expected `AccessEvent: Serialize`. The control body did not execute.

## Data not observed

- No exact posting lists, document frequencies, ordered document IDs, posting gaps, or impact-bit distributions were collected.
- No ordered occurrence census, P2 stream geometry census, or restart-state measurements were collected.
- No LONGPROSE query operations or query-level counter traces were collected.
- No component allocator census, allocation lifecycle profile, restart/reuse replay, or treatment-trigger comparison was collected.
- No golden suite was launched in this attempt.

The previous IG-01R aggregate measurements remain separate historical evidence. They are not filled into this attempt's missing fields and do not satisfy M-Q.

## Consequences

All M1–M5 claims are unevaluable here. No Tier or treatment is recommended. The only supported handoff is that the diagnostic contract needs a new, independently qualified M-Q attempt before any dependent workload can run.
