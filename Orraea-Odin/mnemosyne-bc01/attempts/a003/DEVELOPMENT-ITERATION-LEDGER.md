# a003 development iteration ledger

This ledger preserves the substantive failed checks from implementation before the final gate. It is not an execution receipt. The immutable a001/a002/a007/a009 inputs were read-only throughout.

## Iteration 1 · Odin parser and type-check

Initial compile rejected three Odin syntax patterns (`var` declarations, `do ... else`, and `matrix` as an identifier), partial nested-array literals, reused short-declaration names, indexing a constant array with a runtime index, and one mistaken state-index helper name. These were source-level engineering defects; no frozen source was edited. The code was corrected to Odin's declaration/control-flow forms, full array literals, local indexable copies, and explicit type conversions.

## Iteration 2 · First direct a003 gates

The first run had the 13 inherited tests passing and two new gates failing. Q40 stopped with `Probability_Overflow`; the quotient encoded only 144 states and reported 1,288 comparisons. The cause was outward interval division rejecting a probability upper bound above one and a triangular histogram radix computed with integer division in the wrong order.

## Iteration 3 · Interval and histogram correction

After clamping probability intervals to their probability domain and correcting the triangular radix, Q40 exposed `Invalid_Interval` after 72 observations because interval numerator/denominator dependency widened the Bayes denominator lower bound to zero. Bayes updates were rewritten as monotone endpoint evaluations of the scalar posterior map using `u128` intermediates. The quotient then reported 324 states and 1,554 transition checks, but still failed lumpability because mixed-radix key multipliers had retained the old radix.

## Iteration 4 · Exact checks and witness targeting

Correcting every histogram radix produced 1,674 transition checks, Z-conditioned lumpability, the Z-blind witness, and both viability parities. The first arbitrary asymmetric mismatch did not equal the registered a009 witness values, so the gate was changed to inspect the explicit frozen witness source/target classes. It then reproduced 5 versus 14 at tick 0 and 6 versus unreachable at tick 2; singleton refinements passed at both ticks.

## Final development binaries retained on G:

- `G:/mnemosyne-bc01-target/mnemosyne_bc01_a003_test_dev_001.exe` — SHA-256 `73351c54922d250ce0043df8794933a910e9390342395d0fa67712a1d13db2a9`.
- `G:/mnemosyne-bc01-target/mnemosyne_bc01_a003_bench_dev_001.exe` — SHA-256 `b4f804db92bb5c5aec4998ffa7e68d7edc47f28042dde9545927644b1321c22f`; corrected key-value functional runner retained from development.
- `G:/mnemosyne-bc01-target/mnemosyne_bc01_a003_test_dev_candidate.exe` and `..._bench_dev_candidate.exe` preserve the contemporaneous candidate binaries; their hashes are included in the final artifact manifest.

The first JSON-style Odin formatter attempt emitted `%!(MISSING CLOSE BRACE)` markers. That output was rejected and the formatter was replaced with a stable `key=value` functional stream before final-run packaging; the malformed-output executable was not retained, so this ledger preserves the observed defect rather than claiming an archived binary.

The final source suite subsequently passed all 17 tests. The retained `dev_001`/candidate bench binaries emit the corrected stable `key=value` functional stream. The final package runner is separately rebuilt and run twice by `build-a003.ps1`; its output must be byte-identical.
