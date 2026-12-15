# SSA-D03: The Binding Test

This is a bounded, synthetic development diagnostic for typed `agent` / `recipient`
binding. It is not an SSA-02 qualification and does not authorize operational use.

## Run

```powershell
$py = 'C:/Users/shuga/AppData/Local/Programs/Python/Python313/python.exe'
& $py -B -m unittest discover -s 'C:/code land/clean-rust/experiments/ssa-02/ssa-d03' -p 'test_*.py' -v
& $py -B 'C:/code land/clean-rust/experiments/ssa-02/ssa-d03/diagnostic_d03.py'
& $py -B 'C:/code land/clean-rust/experiments/ssa-02/ssa-d03/diagnostic_d03.py' --replay
```

The run reads only the opened D02 development corpus, its cached frozen features,
the two seed-211 SSA heads, and the local frozen encoder/tokenizer. The deterministic
ridge probes are reconstructed from D02 TRAIN_FIT using the D02 recipe; D03 is never
used for fitting or capacity selection. D03 inputs and rule-authored targets are
written to the separate output identity at
`C:/phoenix-target-overgraph/ssa-d03-binding-test-20261018-v04`. v01-v03 are
preserved as failed attempts; v04 records their hashes and failure stages.

The eight frames are synthetic and locally authored. Exact templates and entity names
are checked against D02 TRAIN_FIT/corpus; semantic equivalence of the chosen lexical
paraphrases is not independently adjudicated. The surface parser is a construction
control for this bounded panel, not evidence of broad language understanding.

The fresh-process replay reruns inference and D02-only probe reconstruction and
requires byte-canonical prediction equality with the committed prediction file.
It does not access SSA-02 qualification or protected evaluation material.
