# SSA-D04: Representation and Role Accessibility

Bounded, synthetic development diagnostic for frozen two-role TRUSTS binding.
It is not a qualification, an independent language audit, or operational authority.

## Frozen question and design

The primary endpoint is exact prediction of all four cells of each active/passive
by original/reversed-role square (32 squares). Secondary paired endpoints are
both-direction role-reversal exactness (64 pairs) and active/passive equivalence
(64 pairs). The eight fixed templates and eight disjoint name pairs are in
`PROTOCOL-v03.json`. The v01 preflight panel had exact-template collisions and
was never used for inference. The v02 run committed predictions but stopped
before score commit on a metadata-sidecar reporting bug; its prediction and
input hashes are carried as a predecessor failure receipt in v03, and no v02
metrics were inspected or used to change the procedure.

The conditions are: the original R1/R2 heads with gold assertion spans, their
input-only full decoders, D02-TRAIN_FIT-only role probes on raw token, local, and
pooled/node features, matched joint ordered-pair probes on raw/local/node and
pair-only features, a D02-TRAIN_FIT candidate-pair-marked surface ridge control,
and first-/last-mention controls. Predicate is fixed to TRUSTS by this diagnostic;
it does not measure predicate recognition. Gold-span outputs are diagnostic
controls, never the input-only result.

The probes use the existing D02 family-disjoint TRAIN_FIT source and its
predeclared per-predicate template holdout, fixed alpha=1, dimensions 64/128,
and deterministic projections. No D04 example is used for fitting, model
selection, or threshold selection. The panel is created by explicit rules and
its equivalence is synthetic, not independently adjudicated. Results cannot
establish general language transfer, absence of information in the backbone,
or causal use by the frozen SSA heads.

## Run and replay

Use the project Python environment (no network access is required):

```powershell
$py = 'C:/Users/shuga/AppData/Local/Programs/Python/Python313/python.exe'
& $py -B -m unittest discover -s 'C:/code land/clean-rust/experiments/ssa-02/ssa-d04' -p 'test_*.py' -v
& $py -B 'C:/code land/clean-rust/experiments/ssa-02/ssa-d04/run_d04.py'
& $py -B 'C:/code land/clean-rust/experiments/ssa-02/ssa-d04/run_d04.py' --replay
```

The run checks D02/D03 development seals, name/template separation, frozen model
hashes, input-only records, and source accounting before committing predictions.
Output is a new immutable identity at
`C:/phoenix-target-overgraph/ssa-d04-role-accessibility-20261018-v02`. Replay
must run in a separate process and match committed synthetic predictions exactly.
No SSA-02 qualification or protected evaluation material is read.
