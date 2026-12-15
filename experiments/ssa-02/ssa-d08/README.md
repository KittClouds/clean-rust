# SSA-D08 · Role-equivariance preflight

This is a bounded preflight, not a fitted D08 experiment. It checks whether the
proposed antisymmetric candidate-pair readout is a genuinely new treatment
relative to SSA-D07's existing ordered-pair scorer.

Run from the repository root:

```powershell
py -3 -m unittest discover -s experiments\ssa-02\ssa-d08 -p "test_*.py" -v
py -3 experiments\ssa-02\ssa-d08\preflight.py
```

The preflight verifies the sealed D07 receipt, every output hash, the cached
feature ABI and the two high-diversity endpoint checkpoints. It then compares
the D07 two-logit scorer with its exactly centered antisymmetric form on the
512 already-open D07 rows. It does not fit, extract features, create a panel,
or access qualification/protected material. Its generated receipt is written
to `C:\phoenix-target-overgraph\ssa-d08-role-equivariance-preflight-20261018-v01`.

The interpretation is intentionally narrow: candidate-order exchange
consistency is already imposed by D07's shared scalar scorer. This does not
establish active/passive semantic invariance or role correctness. A future
experiment must change a substantive operation (for example, how contextual
syntax is coupled to candidate mentions) and include a matched control; merely
writing the existing decision margin as `s(a,b)-s(b,a)` is not that change.
