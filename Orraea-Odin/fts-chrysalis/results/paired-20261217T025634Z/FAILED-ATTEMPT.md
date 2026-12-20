# Paired smoke attempt · 2026-12-17T02:56:34Z

The 12 matched 50,000-key scenarios completed. The optional 200,000-key set/map capacity pair also completed in both engines, but the runner incorrectly treated the measured build durations as parity fields and stopped before writing the receipt.

Reported set build time: Rust 2,079,315,900 ns; Odin 1,992,842,900 ns. This is expected measurement variation, not a correctness mismatch. The runner was corrected to compare only count, checksum, final length, and rebuild count. No product defect was observed. Re-run the affected paired bakeoff with the corrected harness.
