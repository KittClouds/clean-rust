# SSA-D06 supervision-support diagnostic

This bounded development experiment compares matched active-only and active/passive joint-pair curricula at 8, 32, and 64 nested TRUSTS source examples. The exact number of presentations is four per source example per arm. Support count and construction-family diversity increase together, so the run tests a support package rather than identifying a pure quantity effect.

The frozen LFM2.5 encoder is read-only. Each readout is the same 641-parameter D05 linear ordered-pair head, trained for at most 64 full-batch CPU updates with seeds 101 and 211. Checkpoint selection uses only the existing 18-row, three-family D02 TRAIN_VAL cache. The final 16 squares are split into eight construction-held-out and eight lexical-family-held-out squares; they never select checkpoints.

Run from the repository root:

```powershell
py -3 -m unittest discover -s experiments\ssa-02\ssa-d06 -p "test_*.py" -v
py -3 experiments\ssa-02\ssa-d06\run_d06.py
```

The runner refuses an existing output directory and writes to `C:\phoenix-target-overgraph\ssa-d06-supervision-support-20261018-v01`. It freezes inputs, targets, support construction, source hashes, and split checks before feature extraction or fitting. A fresh Python process then replays all 12 fitted checkpoint predictions, scorer results, and the checkpoint-selection rule from saved features. All frame equivalences are local synthetic stipulations; no qualification or protected evaluation material is accessed.
