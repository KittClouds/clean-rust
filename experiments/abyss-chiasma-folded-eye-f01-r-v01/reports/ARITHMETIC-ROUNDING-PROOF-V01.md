# Arithmetic and rounding proof report

## Contract

Finite binary32 values decode exactly as signed integer mantissa times 2^-149. Their products lie on the 2^-298 grid. For dimension at most 768, a complete score has magnitude below 768 * 2^554 < 2^564 grid units. The 576-bit signed candidate therefore has over 11 bits of headroom over this bound; the 640-bit candidate is retained as a comparator. Sparse updates stage all arithmetic before committing, validate sorted unique finite edits, and check signed overflow.

The consumer starts from one exact acquired score and changes only touched coordinates. The candidate uses two exact products per changed union coordinate. It does not recompute the current full dot in the update routine. Exact replacement and signed-delta identities both matched independent rational arithmetic on all 144 frozen rows; see `results/SPARSE-IDENTITY-PARITY-V01.json`.

## Delivered binary32 guard

Let K be the integer score magnitude in units of 2^-298, and h=floor(log2 K). A conservative nearest-even error bound in grid units is E=2^max(148,h-24), where 2^148 is half a subnormal ULP. The exact overflow midpoint is 2^128-2^103, or 2^426-2^401 grid units. The native guard certifies strict delivered order only when the caller provides a positive real-score margin delta, a common magnitude envelope M below that overflow midpoint, and delta > 2E(M). Otherwise it refuses. This is a sufficient condition, not a necessary one.

Native tests cover subnormal, normal transition, binade representatives, finite overflow boundary, strict threshold behavior and negative signed comparison. The named common-translation tie at 1 and 1+2^-25 is refused. The independent Fraction checker verified 6,000 certified exact-grid pairs with zero ties or reversals. A persistent field summary, eligibility invalidation and identity-tie certificate path were not implemented.

## Verification

The frozen populations contain 144 rows across DEV, SELECT and STRESS, dimensions up to 768. Independent Python Fraction scores and an independent integer nearest-even rounder produced zero mismatches for both 576-bit and 640-bit outputs and delivered RN32 bits. The native suite also covers max finite operands, minimum subnormals, negative underflow, simultaneous query/item changes, 10,000 alternating maximum-product cancellations, and carry/borrow at every 32-bit limb boundary in both widths.

This evidence is finite and synthetic; it does not establish correctness for non-binary32 sources or dimensions above 768. Historical A001/A002 scripts and outputs were unavailable, so no historical replay is claimed.
