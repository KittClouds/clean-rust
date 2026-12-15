# SSA-D07 · The Two-Axis Binding Experiment

Bounded synthetic development diagnostic separating familiar-name, renamed-name,
familiar-frame, and held-out-frame performance at one fixed training dose.

## Frozen comparison

- Low diversity: 2 exact frame families, 8 matched world-pairs per family.
- High diversity: 16 exact frame families, 1 matched world-pair per family.
- Both treatments receive exactly 64 sentence rows: 16 name-pair worlds, each shown
  as active/passive × forward/reversed. The underlying name pairs, role targets,
  row order, 641-parameter D05 ordered-pair readout, seeds 101/211, optimizer and
  64 full-batch CPU updates are matched. Only the template-family allocation changes.
- Four test cells cross familiar/new names with familiar/held-out frame pairs. Each
  has 32 complete squares / 128 rows. Familiar names are recombined into pairs not
  seen in training; the four new name panels use 32 names disjoint from opened
  predecessor development inputs.
- The endpoint is always update 64. There is no audit/validation selection or
  follow-up threshold tuning. First- and last-mention controls are deterministic.

The frame mappings are local stipulations for a finite synthetic `TRUSTS` task.
“Family diversity” means diversity among the literal frame pairs in
`PROTOCOL-v01.json`; it does not imply broad or independently adjudicated language
coverage. Rows, paired worlds, family cells, and seeds are not independent samples.

## Run and replay

From the repository root:

```powershell
py -3 -m unittest discover -s experiments\ssa-02\ssa-d07 -p "test_*.py" -v
py -3 experiments\ssa-02\ssa-d07\run_d07.py
```

The output root is `C:\phoenix-target-overgraph\ssa-d07-two-axis-binding-20261018-v01`.
The runner refuses an existing root and freezes exact inputs, stipulated targets,
frame assignments, code hashes, predecessor receipts and model identity before
encoder extraction or fitting. It uses the offline local LFM2.5 encoder on CPU;
no GPU is initialized and no backbone weights are updated. Four short readout fits
are run (2 treatments × 2 seeds). Checkpoints are saved every four updates; the
predeclared endpoint is update 64.

A fresh Python subprocess replays predictions from the saved frozen feature cache
and endpoint checkpoints, then recomputes the scorer. Replay intentionally does
not re-extract encoder features. Prediction bytes and score digests must match
exactly before final receipts are written.

The runner reads only already-open D02/D03/D04/D05/D05-lexical/D06 development
inputs for name disjointness, and verifies predecessor seals. It does not read
SSA-02 qualification inputs, targets, grants, or evaluators, and does not contact
protected evaluation. D05/D06 evaluation frame pairs are excluded from the
held-out D07 templates. No result grants operational authority.
