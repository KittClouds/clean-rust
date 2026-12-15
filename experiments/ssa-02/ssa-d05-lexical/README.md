# SSA-D05 lexical-family challenge

Bounded CPU-only inference against the four sealed SSA-D05 checkpoints. The panel uses the locally stipulated active/passive `places confidence in` TRUSTS frame with eight new name pairs; it performs no fitting or checkpoint selection.

Run from the repository root:

```powershell
py -3 -m unittest discover -s experiments\ssa-02\ssa-d05-lexical -p "test_*.py" -v
py -3 experiments\ssa-02\ssa-d05-lexical\run_d05lex.py
```

The run refuses an existing output directory and writes to `C:\phoenix-target-overgraph\ssa-d05-lexical-20261018-v01`. The second process replays predictions from the saved pair-feature cache and frozen checkpoint bytes. This is a synthetic development diagnostic, not natural-language qualification; the confidence/TRUSTS equivalence is the SSA-D04 local stipulation.
