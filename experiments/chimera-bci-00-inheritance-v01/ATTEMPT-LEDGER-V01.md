# BCI-00 Attempt Ledger

## Attempt 01 — Initial exact-reference test run

The first unittest run had 9 passing tests and 2 failed assertions:
- H followed by H returned integer amplitude 2 on |0>, while the test expected 1.
- The mixed-circuit inverse round trip returned a scaled basis vector, while the test expected a normalized basis vector.

Diagnosis: the inherited A reference deliberately uses the unnormalized butterfly (a,b) -> (a+b,a-b). Its squared norm doubles at every H and its probability denominator is 2^h. Therefore H·H = 2I in this integer representation, and a circuit with h Hadamards followed by its reverse returns amplitude 2^h on the initial basis state. The independent path witness agreed with A in these cases; this was an expectation error, not a candidate/reference mismatch.

Correction: changed those assertions to the exact unnormalized amplitudes. No implementation or scientific contract changed. The failed output is retained in the conversation execution log; the corrected rerun will be recorded separately in the final receipt.

## Attempt 02 — Corrected verification

Command: python -m unittest discover -s tests -v  
Python: 3.13.15  
Result: PASS, 11 tests, 0 failures, 0.391 seconds.

The corrected unnormalized-amplitude assertions now match the declared integer Hadamard representation. The independent path witness continues to match the full signed terminal vector, including the h=16 / 65,536-path boundary.

## Attempt 03 — Final recorded rerun

Command: python -m unittest discover -s tests -v  
Result: PASS, 11 tests, 0 failures, 0.185 seconds.  
The independent 12-fixture receipt also completed with zero full-vector mismatches and the declared maximum 65,536 path leaves.
