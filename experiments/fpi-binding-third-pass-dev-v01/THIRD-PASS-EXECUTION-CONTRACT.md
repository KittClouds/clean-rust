# FPI Binding Third Pass — Execution Contract

**Identity:** `FPI_BINDING_THIRD_PASS_DEV_V01`  
**Scope:** Opened development material only  
**Qualification:** HOLD  
**Operational authority:** None

## Question

Why does joint relational processing improve complete four-variant family correctness while losing individual ordered-address accuracy, and can a factorized reader preserve independent operand evidence while representing pair compatibility explicitly?

## Frozen evidence and execution order

1. Verify the V03 run, manifest, raw corpus pins, feature shards, checkpoints, and exact reader replay. Stop before fitting if any protected identity or prediction mismatches.
2. Diagnose the existing readers on the same 556 role-scorable CONFIRM rows: all 556 row outcomes, 120 complete four-variant families, and 15 incomplete families remain separate denominators.
3. Decompose candidate operands, unordered-pair inclusion, pair selection, orientation, complete record, reader agreement, and unresolved behavior.
4. Fit E0–E3 on the existing cached V03 features and fixed five-pair menus only. Use the two V03 seeds, same 552-row TRAIN split, family-held-out TRAIN menus, fold-specific normalization, 512 updates, and shared deterministic batch schedule. No R4 fitting, backbone feature extraction, menu regeneration, or protected evaluation.
5. Evaluate the fixed final checkpoint on opened TUNE and CONFIRM. Report exact ordered-row accuracy and complete four-variant family correctness as separate primary outcomes.

## Reader definitions

- **E0:** Separate symmetric unordered-pair scoring from conditional orientation. Pair and role evidence use independent operand pathways; there is no learned joint pair term.
- **E1:** Add a symmetric learned pair-interaction term and a free two-class orientation head.
- **E2:** Keep E1 pair selection and replace the orientation head with `A(a,b,x)=g(a,b,x)-g(b,a,x)`. Swapping candidate operands must negate `A` exactly.
- **E3:** Keep E2 and add one fixed TRAIN-only family-consistency term. It compares conditional orientation distributions only for sibling candidate pairs with an explicit construction mapping and present candidates. Absent pairs are skipped. The same batches and supervised examples are used by every arm.

All readers use the same cached feature surface, source identities, candidate menus, labels, two seeds, batch schedule, optimizer, and update count. Parameter counts must be within 5%; report any deviation. E3 uses a fixed consistency coefficient of 0.10, chosen prospectively without TUNE or CONFIRM outcomes. Training unresolved labels remain the actual V03 set: 48 `NO_OBSERVATION` and 24 `REPEATED_ID`; role deletion remains evaluation-only.

## Resource ceiling and stop conditions

- Serialized CPU execution; two intra-op threads and one inter-op thread.
- No GPU; no new backbone extraction.
- At most 3,600 process CPU seconds.
- At most 2,048 MiB incremental working set for the process tree.
- At least 2,048 MiB available RAM before fitting.
- Run a short TRAIN-only timing and memory benchmark first. Stop before full fitting if projected resources exceed a limit.
- Preserve partial files and a failure receipt if a limit is reached. No automatic retry or silent budget increase.

## Interpretation boundary

V03 CONFIRM is opened development evidence. Bootstrap intervals describe family variation in this population; two model seeds do not establish training-run variability. No fresh-source qualification, Kestrel transfer, operational promotion, or fourth pass is authorized. Native R4 remains the development reference unless separate authorization changes that status.

## As-run closeout (attempt 03)

The V03 replay reproduced all registered hashes and prediction summaries: 44/44 integrity checks passed. The corrected rescore remained unchanged. The actual TRAIN population was 552 rows across 192 families; role-deletion examples were absent from TRAIN and retained only in CONFIRM.

The 128-update resource preflight used 6.484375 process CPU seconds, projected 207.5 seconds for the full roster, and measured 219,664,384 bytes incremental peak working set with 5,852,672,000 bytes available RAM at start; CUDA was not initialized. Full fitting completed 8 fits / 4,096 updates in 175.234375 process CPU seconds and 287,178,752 bytes incremental peak working set. The intervention pass used 20.203125 CPU seconds and 214,564,864 bytes peak. All remained below the registered ceilings.

Two fitting attempts and two analysis attempts failed or were superseded before attempt 03. Their receipts remain preserved in the run directory and are listed in `NEGATIVE-DATA-LEDGER.md`. The completed candidate used fixed 512-update runs, no tuning on CONFIRM, and the registered two seeds.

The result is bounded opened-development evidence only. No new feature extraction, protected access, fresh qualification, or promotion occurred. See `THIRD-PASS-DISPOSITION.json` and `SCIENTIST-HANDOFF.md`.
