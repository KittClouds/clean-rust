# SSA-D08-B: Predicate-Anchored Binding

This is a bounded, synthetic **development diagnostic**. It compares the two
sealed D07 high-diversity readouts with two matched, frozen-encoder readouts:

* `role_neutral`: predicate context is present, but only in candidate-symmetric
  terms which cancel from the shared scorer's role margin.
* `predicate_anchored`: the predicate vector is multiplied by the ordered
  candidate difference, so the candidate-dependent predicate interaction
  changes sign when candidate order is exchanged.

Both learned arms use 641-parameter affine readouts, the same D07 high-diversity
64 TRAIN rows, seeds 101/211, Adam settings, and exactly 64 full-batch updates.
The two original D07 checkpoints are evaluated unchanged as the baseline.
Oracle predicate/entity character spans are supplied equally to all conditions.
The model-side span ABI contains only `e0`/`e1` and character intervals; role
labels and semantic targets remain in separate scorer-side files.

The panel contains the two D07 familiar template controls and eight locally
authored active/passive template pairs, crossed with D07 TRAIN names and 32
new names filtered against predecessor development names. The primary cell is
new names × new constructions. Zero-predicate and fixed row-permuted-predicate
ablations are diagnostic interventions, not natural-language counterfactuals.

Run:

```powershell
py -3 -m unittest discover -s experiments\ssa-02\ssa-d08b -p "test_*.py" -v
py -3 experiments\ssa-02\ssa-d08b\prepare_d08b.py
py -3 experiments\ssa-02\ssa-d08b\run_d08b.py
```

Preparation verifies the D07 output seal, builds the panel, and writes an
immutable `PRE-FIT-FREEZE.json` before feature extraction or fitting. The runner
checks that freeze before work, commits predictions before target scoring, and
spawns a fresh process for exact prediction replay. Do not overwrite a partial
or completed output; version any future diagnostic separately.

No result from this diagnostic grants operational authority, constitutes
independent qualification, or establishes general language competence. The
construction meanings are local stipulations, and the family count is not an
independent sample size.
