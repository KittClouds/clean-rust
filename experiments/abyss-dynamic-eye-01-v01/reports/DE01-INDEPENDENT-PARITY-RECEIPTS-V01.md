# DE-01 Independent Parity Receipts

The independent Python implementation is `scripts/independent_de01_reference.py` (SHA-256 `dacc0ea2e9a070c3a727b4a0d05b4be9b64331ebea115d884a1481dfaee230e9`). It was written separately from the Rust candidate and reads frozen fixtures and the emitted native result.

| Check | Count | Result |
|---|---:|---|
| Exact numeric tasks | 672 | 0 mismatches |
| Numeric fixtures | 28 | PASS |
| Planner controls | 6 | PASS |
| Exact decision-cell controls | 3 | PASS |
| Constructive controls | 4 | PASS |
| Executable refinement scales | 4 | PASS |
| Weighted cut vs exhaustive cases | 24 | PASS |
| Total mismatch count | 0 | **PASS** |

Native unit suite: 15 passed, 0 failed. `cargo check -p eye-lab`, release build, Python syntax check and `cargo test --workspace` completed successfully. Independent reference receipt status is `PASS`. This is native synthetic parity, not scientific qualification or production admission.
