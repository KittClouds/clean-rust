# GR-04R frozen checkpoint v1

A self-contained copy of the GR-04R invocation-rescue experiment: source, the frozen dependencies it builds against, vendored third-party crates, the receipts behind every reported number, and a script that rebuilds and re-runs it.

## Status of the work

Development research. Evidence is **proposed**, reviewed by AI only, and **not independently verified** until a lab such as yours does so. Nothing here is a terminal qualification. The parent result (GR-04 terminal Q001) is `INCONCLUSIVE` and stays so.

Read the report first: [GR04R-RESCUE-REPORT.md](experiments/grimoire-gr04r-invocation-rescue-v01/GR04R-RESCUE-REPORT.md).

In short: goal-directed search, which needs no library, is the large gain. Against that comparator the acquired library pays only on depth-7 targets, and the development objective for a mixed workload is not met.

## Requirements

- Rust and Cargo. Built and tested with **1.96.0** on Windows 11. Other versions and platforms are untested.
- Python 3.10 or later, standard library only.
- No network: third-party crates are in `vendor/`.
- About 2 GB of free disk for the build, and about 1 GB of free memory.

## Use it

Run every command from this directory, so that Cargo picks up `.cargo/config.toml`.

```
python -I -B verify_checkpoint.py
python -I -B reproduce.py
python -I -B reproduce.py --full
```

- `verify_checkpoint.py` checks every file against `MANIFEST.sha256`.
- `reproduce.py` builds offline, runs the tests, re-runs both held-out confirmations and compares them with the shipped receipts. Allow about 10 minutes.
- `--full` also re-runs the 16-portfolio census, the exposed factorial arms and the stress workloads. Allow about 30 to 40 minutes.

Output goes to `reproduction/`, which you may delete.

## What must match and what will not

**Must match exactly:** every field of every row except those ending in `_us`. That includes levels, survivors, correctness, programs constructed, signature operations and K0 steps. A mismatch is a finding: please record it.

**Will not match:** timings. On the machine that produced the receipts, ratios within about 15% of 1 were indistinguishable from noise. Judge speed claims by search work as well as by wall time.

## Layout

| Path | Content |
|---|---|
| `experiments/grimoire-gr00-sisa-kernel-v01/workspace` | the frozen K0 kernel (identical to commit `2106f34e`) |
| `experiments/grimoire-gr04-abstraction-forge-v01` | frozen GR-04 source (identical to commit `818cd610`), its contract and reports, and the receipts this experiment reads |
| `experiments/grimoire-gr04r-invocation-rescue-v01` | the rescue engine, runner, tests, analysis scripts, mathematics check, predictions and all receipts, including aborted and failed attempts |
| `vendor/` | third-party crates, under their own licences |
| `CHECKPOINT.json` | source commit, toolchain and frozen identities |

The `experiments/` layout is required: the crates refer to each other by relative path.

## Independent replication

Every seed in this checkpoint is **exposed**, including the `held-*` and `fresh-*` confirmations. Re-running them checks that the numbers reproduce; it does not test whether the findings generalise. For that:

1. Choose your own seeds. The stress seeds and histories are constants in `workspace/crates/grimoire-gr04r/src/main.rs` (`stress_population`). Change them in a copy, not in this checkpoint.
2. Better, write your own task generator. The one here was written by the mechanism's author.
3. Compare against the goal-directed no-library arm (`G0`), never only against eager search (`E0`).
4. State your mixture of target depths in advance. The effect depends on it.
5. Write predictions before running, as in `HELD-OUT-PREDICTIONS.md`.

## Limits to keep in mind

- No quantifiers: the universe is propositional over ground atoms, with inline size at most 7.
- At most 64 worlds, because signatures are two 64-bit words.
- Depth-7 populations have no identification certificate.
- `analysis/peak_memory.py` works on Windows only.
- Library acquisition is GR-04's, unchanged.

## Not included

Compiled binaries, GR-04 logs and manifests that record local file paths, and the originating lab's Library registration tool. Registration identifiers are kept in `manifests/library/REGISTRATIONS.json` for provenance only; you cannot resolve them.
