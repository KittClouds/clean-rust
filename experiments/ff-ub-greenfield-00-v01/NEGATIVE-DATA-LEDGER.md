# GF0-A Negative Data and Attempt Ledger

**Campaign:** ff-ub-greenfield-00-v01  
**Stage:** GF0-A  
**Status:** closed with preserved development failure  
**Date:** 2026-12-03

## Data exclusion

No historical task rows, public population rows, truth labels, model predictions, evaluation cases, or oracle assignments were used as test inputs.

The FF-UB-53 LOCAL-DECISION-LEDGER and every other oracle payload remained unopened. The R1 grant was consumed and not reused. The source identity pass hashed source/checkpoint/scaler bytes and read release metadata; it did not load checkpoint/scaler payloads or execute historical policy code.

All test inputs were hand-constructed values of the GF0-A enums: candidate IDs 1, 2, and deliberately invalid 99; STOP; UNAVAILABLE; and four terminal-evidence enum states.

## Preserved failed attempt

Attempt test-01 is preserved under:

- gf0-a/test-execution/test-stdout.log
- gf0-a/test-execution/test-stderr.log
- gf0-a/test-execution/exhaustive_composition.exe

It produced 8 passing tests and one failing Q-first equivalence test. The test supplied an invalid out-of-menu N candidate while Q returned STOP. Full composition validates both well-formed observer outputs and reported the input error; Q-first correctly skipped N and returned its binary STOP result. This showed that the initial test exceeded the proposed equivalence preconditions.

Repair: limit the equivalence assertion to well-formed in-menu observer outputs, document that N must be well-formed, and retain explicit invalid-Q and out-of-menu validation tests. No historical data or policy behavior was involved, and the production GF-C0 conjunction did not change. The corrected final test binary passed all 10 tests.

## Other development diagnostics

The initial formatter check found formatting differences. rustfmt was applied, and the final formatter check passed. A subsequent formatter invocation referenced the wrong manifest path and made no source change. Neither event contacted data or model assets.

## Negative scientific result

None. GF0-A is a software composition stage, not a task-performance experiment. There is no task accuracy, relational capability, generalization, or qualification result to report.
