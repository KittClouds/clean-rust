# A1 Treatment Selection Addendum 01

Recorded before candidate native timing. This is an append-only correction to `A1-TREATMENT-SELECTION-V01.md`; it does not change the selected codec family.

## Descriptor-boundary correction

The first implementation review found that a 12-byte term descriptor did not bind the declared posting count. A mismatched list length could therefore read padding or bits belonging to an adjacent term without necessarily detecting the mismatch. The representation contract requires malformed-length rejection, so the term descriptor now includes an explicit `u32` posting count. Exact channel-level bit lengths are also retained to distinguish actual code bits from final-byte padding.

This is a representation-safety requirement, not a treatment-selection response to runtime results. No candidate timing or native candidate memory result had been inspected when this correction was recorded.

## Updated offline cost

The selected A1-P model increases from 12 to 16 metadata bytes per term:

- Per-term descriptors: `83,280 × 16 = 1,332,480 B`.
- Exact global palette and code streams: `1,985,979 B`.
- Updated A1-P modeled total: `3,318,459 B`, plus small fixed channel-level exact-bit-length fields.
- A1-G packed comparator: `9,342,931 B`.

A1-P remains approximately 64.5% smaller than the A1-G packed model after the corrected per-term charge, exceeding the frozen 20% selection margin. A1-P remains the sole selected native treatment; A1-G is still an offline comparator. These are modeled byte costs, not measured allocation results.

## Frozen disposition

Continue with the same selected family: channel-global exact bit-pattern dictionaries, per-term palettes into those dictionaries, packed local posting identifiers, and raw exact `u32` dictionary values. The explicit posting count and exact bit lengths are now part of the implementation contract. No other encoder family is admitted based on this amendment.
