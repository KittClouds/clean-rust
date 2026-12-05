# SSA-CB-01 preparation package

This folder contains design-only preparation for the proposed SSA plasticity
circuit breaker. It does **not** authorize SSA-D09, model training, or
evaluation access.

## Findings

- `TRAINING-SUPPORT-AUDIT-v02.json` verifies that the prior D07 high-diversity
  training arm and D08-B training reuse comprise 16 exact active/passive
  template-pair IDs, one world per ID, and 64 rows total. That is only 16 of
  the proposed 192 family-world combinations. The D07 family label was not
  independently established as a substantive grammatical-family taxonomy.
- `PRECISION-SIM-RESULTS-v01.json` contains the fixed-seed hypothetical
  whole-family bootstrap design simulation. It reads no predictions or
  evaluation population.
- `RESOURCE-BENCHMARK-v03.json` records two warm-up plus eight timed transient
  LoRA updates on old D08-B TRAIN material padded to 64 tokens. No checkpoint
  was written. `RESOURCE-BUDGET-FINAL-v01.json` is the corrected proposed
  four-fit resource cap. The earlier failed v01 and arithmetic-defective v02
  attempts remain preserved alongside their receipts and reconciliations.
- `SSA-CB-01-PROPOSAL-v03.md` is the current prospective proposal. Approval,
  Chief/Library registration, and a new training corpus remain pending.
- `PREPARATION-RECEIPT-v01.json` binds the proposal, design simulation,
  source-support audit, resource benchmark, gated trainer, and final checksums.
- `OWNER-REFINEMENTS-v01.md` records the two requested pre-freeze additions:
  individual-name disjointness across evaluation families and exact 64-token
  audits on both TRAIN and evaluation renderings.
- `score_d09.py` implements the registered-shape validation, fixed-denominator
  row/square metrics, paired whole-family bootstrap, family-breadth gate,
  retention check, and malformed-output nonincrease. It reads no files; its
  tests use synthetic in-memory fixtures only.
- `train_matched_d09.py` is the implemented, gated four-fit runner. It accepts
  only a frozen TRAIN bundle, has no evaluation input path, and refuses `--fit`
  without owner approval, Chief registration, and the evaluation-freeze hash.
  The current preparation build also has a hard `FIT_RELEASED = False` lock:
  it refuses before reading the bundle or receipt. Removing that lock requires
  a separately reviewed release after the policy, corpus and independent
  evaluation freeze are approved and registered. It was not invoked in this
  preparation.

## Reproduction and checks

From the repository root:

```powershell
py experiments/ssa-02/ssa-cb-01/design_precision_sim.py
py experiments/ssa-02/ssa-cb-01/audit_training_support.py
py -m unittest discover -s experiments/ssa-02/ssa-cb-01 -p 'test_*.py' -v
```

The scorer cannot itself establish custody or authorization. Its caller must
verify that all four prediction files are committed and hash-verified before
loading the Chief-owned reference targets and group assignments. No such
evaluation bundle exists in this preparation.

The resource benchmark is deliberately single-use and versioned. Its source
and outputs bind only the existing D08-B TRAIN inputs, spans and targets plus
the local frozen encoder. It must not be rerun on another source or hardware
configuration without a new versioned receipt.

## Current gate

The program-owner message recommends approval and authorizes preparation; it is
not recorded here as final owner signoff. Chief/Library registration and the
experiment-specific training release remain pending.

The preparation review stopped before emitting a new TRAIN corpus. The
available D07/D08-B frames do not substantiate the required 24 independent
grammatical construction families, and no new, independently reviewed family
catalogue is available. The bounded candidate-class review in
`CONSTRUCTION-FAMILY-CATALOGUE-REVIEW-v01.md` found several real candidate
operations but did not establish 24 clean four-cell TRUSTS families. It is not
an independent linguistic adjudication. See also `TRAIN-FAMILY-GATE-v01.md`.
Do not meet the count by relabeling surface/template variants. A new corpus may
proceed only after the family catalogue is prospectively approved and
independently reviewed. `CONSTRUCTION-FAMILY-CATALOGUE-REVIEW-RECEIPT-v01.json`
binds this design-only finding without changing the earlier preparation
receipt.

`PATH-B-ESTIMAND-DESIGN-REVIEW-v01.md` proposes a finite-suite Track A
estimand, exact commuting-square unit, operation-breadth boundary, and
candidate success rule. Its design-only sensitivity is recorded in
`PATH-B-DESIGN-SENSITIVITY-RESULTS-v01.json`; the adjacent review receipt binds
the source, tests, result, and review hashes. This is not owner approval or
Chief registration, and it does not release training.

No Chief-owned evaluation population, targets, or references were created,
copied, or opened. `score_d09.py` is fixed analysis code with synthetic-only
unit fixtures; its file-based entry point verifies all four prediction
commitments before opening hash-bound reference files. Independent evaluation
and protected evaluation remain unopened.

The preparation fit lock remains hard-disabled. The full local suite passes 21
tests, including the fit-lock, 64-token/no-truncation, family-cluster scoring,
name-disjointness, prediction-before-reference, and finite-suite sensitivity
checks. This is partial readiness, not a registered freeze, D09 result, or
authorization to train.
