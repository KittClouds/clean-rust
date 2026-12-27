# CHRONO-DELTA-A001

Standalone Layer 0.5 temporal research kernels. Proposed / HOLD. Synthetic fixtures, native Odin on Windows x64, independent Python integer oracle. This experiment does not establish equivalence to a trained model.

## Reproduction

Use PowerShell 7, Python 3 and Odin dev-2026-12 on PATH. From this directory run

    pwsh -NoProfile -File ./build-chrono-delta.ps1
    Set-Location C:\orraea-odin-target\chrono_delta\run1
    ..\law.exe
    ..\law.exe --byte-flip
    ..\law.exe --tamper-sweep
    ..\law.exe --timing

The script generates deterministic little-endian fixture copies, compiles with speed, native CPU, bounds checks, vet and warnings as errors, compares both default runs, and checks all 213 records against Python. Run in a directory containing the generated inputs.bin. Default mode writes the snapshot. Other modes recompute a trusted root from the same fixture and compare the saved snapshot. Byte flip exits 4 on successful rejection. JSON rows are [organ, status, result, auxiliary, metric A, metric B]. Signed values in the first two payload fields use unsigned two's-complement representations. The CLI replaces each operation's local root with a sequential chain over all receipt fields. The checker also validates the SHA-256 trailer, epochs, truth tags and serialized fields.

## Library contracts

Import src as a local package. Receipt-returning operations use the status tags in types.odin. Check the status before consuming an output. Q10 decay is a supplied selective coefficient. The library implements the stated conserved recurrence and does not estimate an exponential from a continuous generator. Each remainder is nonnegative and below its denominator. Numeric narrowing uses widened intermediates and refuses overflow. Interval trajectories assume initial zero remainders and previous input zero. The first step uses these values. Later steps admit the entire residual range. For d between 0 and 512 the function h minus floor((h*d+r)/1024) is nondecreasing in h and nonincreasing in r. Trapezoidal weights are nonnegative. The resulting enclosure is conservative and can overstate uncertainty. A cliff at any tick marks the trajectory contested.

Token transforms apply a quarter turn, optional three-shear lift and translation. Inverse order reverses each operation. The CHRONOCYTE order-six convention uses a = 2^-p and the central coefficient 2a - 2a^3 + 2a^5, with symmetric nearest rounding of each shift. Exact rewind follows from reversing the rounded shears. It does not imply exact Euclidean norm conservation.

scan_parallel_blelloch accepts 1 through 1024 affine quarter-turn and translation elements. It pads to a power of two and combines disjoint nodes on a caller lane and one helper thread. The tree has nine levels at 512 leaves, nine up and nine down, then an inclusive conversion. Parallel dependency depth is logarithmic. Two-worker elapsed work includes linear traversal, synchronization and thread startup. The result is published after joining only if every intermediate fits. Floating rotations, nonlinear votes, rounded lifting and conserved state residuals are excluded from this monoid.

Complex_Mimo_State uses dv in 1..8 and shift_k in 0..5. A key has exactly 2^shift_k bipolar entries and zero padding. Unused value lanes must also be zero. Write batches have at most 32 submitted entries. The engine validates duplicates, identifier collisions and orthogonality before committing. The simultaneous real update uses the pre-write normalized readouts. The matrix operation transforms real and imaginary components, then writes the real projection. Rewind requires the same token and write request, one signed delta per unique key and live value lane, plus before, after and request fingerprints and the rank. For the 128-step experiment this is 16 signed 64-bit deltas per step, excluding metadata. The overwrite alone cannot be undone without evidence.

Cryostasis uses canonical Walsh IDs. Initial insertion freezes a slot. Matching observations clear suspicion. An identical challenger increments its outstanding votes and an opposing observation decrements them. At four votes the challenger replaces the slot. Raw batch writes and matrix rotation refuse states with frozen slots. This prevents those entry points from bypassing frozen-key policy. The stability governor uses the three real second-order Schur inequalities on the complex gain's conjugate pair with margin 65536 in Q20. It halves both coefficients toward zero until admitted and truncates simulation products symmetrically.

## Verified results

- CD-G0 and G1 passed static checks, repeatability, the 64-byte layout, 10,000 allocator-tracked calls per required path and malformed-input controls. No tracked leaks, bad frees or warm allocations.
- CD-G2 measured zero drift in both conservation identities across 1,024 ticks. Small-state decay reached zero while independent per-step truncation stayed at five. All 200 primary and 300 seeded paths stayed inside their 16-step enclosures.
- CD-G3 verified 1,024 parity steps, 512 modulo-four steps, 1,000 lift-enabled token sequence steps with optional bypass, and 512 parity prefixes. All 1,280 randomized affine prefixes matched. A 317-element native padding regression also passed.
- CD-G4 recovered 16 of 16 values after replacement against 8 of 16 for the additive control. All 128 active real and imaginary entries returned exactly to their initial values. A corrupted rewind log was refused atomically.
- CD-G5 measured zero false melts in 80 trials of 100 ticks each. Raw updates corrupted 40 of 200 storm ticks. The guarded edit reached the intended value without changing the other 15 keys. Seven families welded by four clean follow-up ticks and eight by six.
- CD-G6 ended all 64 oscillators at zero after 200 ticks. Seeds 2026122631 through 2026122636 each contributed 128 affine prefixes and 50 trajectory paths.
- CD-G7 matched all 213 Python-checked receipts. No tamper miss across 13,664 byte positions, including truncations and payload changes with recomputed digest.

## Quiet-host timing

The first attempt was blocked. The second passed at 1347 and 1493 basis points busy. Each row uses 41 samples. Values are nanoseconds for the named unit.

| Unit | p50 | p95 |
|---|---:|---:|
| 1,024 trapezoid steps with conservation accounting | 11,800 | 18,600 |
| 1,000 forward lifting steps | 36,700 | 38,300 |
| 512-element parallel scan including worker lifetime and output digest | 211,300 | 317,900 |
| One Rank-4 write, batched in groups of 32 | 1,412 | 2,075 |
| 128 forward matrix steps including logging | 427,400 | 606,000 |
| 200 Cryostasis steps | 26,400 | 29,600 |

The four-key write rate describes batch width. There is no measured fourfold latency claim. See NEGATIVE-RESULTS.md for the limitations and stopped runs.
