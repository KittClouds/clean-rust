# O-DFG-1 next-flight proposal (V01)

**Status:** proposal only. Not authorized, not executed. No promotion. Stop for Scientist 1 and Scientist 2 independent review.

## Decision for review

Adopt neither DFG-1A nor DFG-1B as the authoritative parent. Their qualification is complete: both pass shadow, fixtures, feature tests, golden and digest parity. Their performance is mixed by regime. The next experimental parent will be chosen from the measured evidence in `O_DFG_1_FINDINGS_V01.md`.

## Candidate directions (not authorized)

1. **Attribution metrology for the classified gate on 10K mixed.** Separate the two-pass class iteration from memory traffic and from the winner-slot reads, using a measurement-only build. Required before any design change that depends on why DFG-1B is slower on mixed. Needs an OWNER:GO.
2. **Regime-dispatched gate.** Use the classified gate only for queries where NoneRare groups dominate (the ubiquitous pattern), and the bare gate elsewhere. Exactness is unchanged, because both gates are shadow-verified. Its benefit depends on a query-level predictor that is not yet measured. Needs its own lock.
3. **Replicate the 100K mixed comparison with more repeats** before any claim about the slowdown. The current three-repeat sample is inside the contemporaneous spread.

## Explicitly not proposed

- No automatic adoption of either candidate.
- No further rarity optimization without review (hard stop).
- No ordinal representation experiment.
- No per-winner document-frequency cache.
- No Phase II, canonical integration, or promotion.
