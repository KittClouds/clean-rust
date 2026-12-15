# TR01-R02-MUTATION-INTEGRITY-V01 · Transactions, refusals, rollback and repeated mutation

Campaign: thist-tr01-gf-03-moving-forest-v01 (Greenfield III, The Moving Forest). Scientific base: f307b8d4e780568a1b9c48a97723da12ff8633cf.

Status: measured on the real tree; unit controls pass. Lifecycle: proposed. Qualification: HOLD. Review: AI-only exploratory evidence, not human-adjudicated, not independently verified.


## Transaction contract
Validate, then commit; roll back on any failure. Refused before commit: cycles, root moves, stale revisions, non-finite or time-reversing transforms, dimension mismatch, out-of-range nodes.

## Repeated mutation (one evolving forest, real tree)
- Accepted moves: 500.
- Adversarial attempts: 3,000; refusals by kind: cycle 500, dimension 500, invalid_transform 500, node_out_of_range 500, root 500, stale_revision 500.
- Violations (an attempt accepted, a wrong error kind, or changed state after refusal): 0.
- Max Lorentz residual of stored edges after all moves: 7.61e-16.

## Injected partial failure
Error `InjectedFailure { after_ops: 1 }`; rolled back exactly: True.

## Drift
A forest rebuilt from the final structure reproduces 400 sentinel pair distances with maximum difference 0.00e+00.

## Single moves (uniform sample, A1)
200 moves × 1000 pairs. Dependent pairs observed: 212; changed: 212; dependent but unchanged: 0; changed but not dependent (violations): 0; mean predicted dependent pairs per move: 1.017.

## Unit adversarial controls
`tests/adversarial.rs`: 11 tests, all passing (topology refusal; NaN and time-reversing transforms refused with state unchanged; stale revision; rollback at every failure point; cycle and root moves refused; repeated refused attempts leave state unchanged).

## Corrections recorded
1. The first injected-failure test did not check that its operations were valid on the mutated forest; the first operation hit a cycle, so no failure was injected. The test now checks both operations on the current forest and the error is `InjectedFailure`.
2. The first lazy timing included scene reconstruction and dependency checks. Timing now covers observer queries only.
3. The tree constructor panicked on an out-of-range parent (test a01 exposed it). Fixed with shape and range validation returning errors.
