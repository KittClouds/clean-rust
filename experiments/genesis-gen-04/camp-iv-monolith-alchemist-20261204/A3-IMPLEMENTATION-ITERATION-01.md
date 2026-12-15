# A3 Implementation Iteration 01

Classification: append-only developmental continuation. The original selected A1-P encoding family is unchanged.

## Preserved first implementation evidence

The initial exact-palette implementation produced the SCALE100K full-stream comparison and one query timing diagnostic. Preserve:

- `D:\genesis-monolith-alchemist-20261204\output\ALCHEMIST-A3-P2-PALETTE-SCALE100K-V01.json` and its sidecars.
- `D:\genesis-monolith-alchemist-20261204\output\alchemist-query-bench-candidate.exe` (SHA-256 `C649A4422A585A283FC09FF02BA31ECF35076EAE49F56DB41A78B224BE1385EE`).
- `D:\genesis-monolith-alchemist-20261204\output\QUERY-P2-B0.json` and `QUERY-PALETTE-B0.json`.

The V01 diagnostic fingerprints matched for the first 32 ranked candidate lists and for all delivered menus and packed outputs. The one-block timing pilot showed a substantial access slowdown and was not qualified; the timing protocol records that limitation and its values. A complete source-file hash manifest for this V01 pilot was not captured before the implementation iteration, so the binary and run receipts are preserved as its available identities.

## Same-format decoder implementation

V02 keeps the A1-P representation bytes and 16-byte count-bound descriptor. It changes only decoder execution: validate term bounds once before traversing the posting list, then use a bounded term decoder for each ordinal; packed bit extraction uses a small little-endian word window rather than a bit-at-a-time loop. This adds no retained per-query cache, no alternate codec, and no numerical transformation. V01 remains an immutable historical attempt.

The frozen six-block latency protocol applies to V02. The V02 source, executable, exact stream comparison, and all timing blocks are separately identified.
