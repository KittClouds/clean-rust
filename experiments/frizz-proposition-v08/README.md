# FRIZZ-v08: source-selected proposition acquisition

This is a runnable diagnostic bridge, **not a qualified raw-document interpreter**.
Supply selected assertions and their source status; the system recovers typed
propositions, accounts for conjunctions, validates complete worlds and invokes
the unchanged BANK-v4 exact engine. Missing constituents block complete frames.
No action/tool is actually executed. Schema validity does not certify language
fidelity; an engine decision is conditional on the interpreted world being correct.

## Runtime

Source: `C:/code land/clean-rust/experiments/frizz-proposition-v08`.
Receipts: `C:/phoenix-target-overgraph/frizz-proposition-v08-20261010-v01`.
Python: `D:/phoenix-upstream/gliner25-eval-20260825/py312/Scripts/python.exe`.
Keep sealed v01-v07 implementations and the existing frozen NLI runtime available.
Use `-B` to avoid writing bytecode in sealed ancestors. CPU only, no training.

Build the scanner with Cargo `--locked --release --manifest-path scanner/Cargo.toml`
and `CARGO_TARGET_DIR=D:/cargo-targets/frizz-proposition-v08`. The C-drive `bin`
directory junction points to the D-drive serving binary. The sealed package also
contains a hash-verified copy; no mutable junction is included in the seal.

## Input / output

`cli.py assertion INPUT.json OUTPUT.json --provider PROVIDER`

Input has exactly `schema`, `text`, `source_status`. `schema` is the existing
validated public BANK planning/policy_tools schema, including registered entities,
aliases, world domains and candidate definitions, **not reference facts/labels**.
Status is supplied by the fixture (`current`, `unknown`, `goal`, `reported`,
`quoted`, `historical`, etc.). Output retains typed predicate, subject/object IDs,
slot/value, polarity, epistemic status, scope, evidence and refusal reasons.
Do not infer learned source recognition from a supplied status.

`cli.py frame INPUT.json OUTPUT.json --provider PROVIDER`

Input has exactly `schema`, `blocks`. Every block has `text`, `source_status`,
`source_span` (`start`, `end`, `quote`), optionally `source_id`. Include all operative
facts, every goal conjunct and the complete `offered-actions` block. This caller
contract supplies source selection; it does not license dropping unknown content
from a real document. Local nonprimary-agent propositions cannot be lowered into
the BANK's primary-agent slots. Refusals are language-boundary outcomes, not ASK.

`cli.py typed-batch INPUTS.jsonl OUTPUTS.jsonl`

The lossless original path directly uses v01 and preserves its external bytes.
Outputs and diagnostic work directories are create-only. Use a new destination.

Providers: `legacy` (inherited safe-body), `leaf` (exact declarative control),
`nli-unique` (unique actor binder), `nli-joint` (joint typed role hypotheses),
`hybrid` (leaf then joint NLI), `stacked` (inherited then joint NLI on refusal,
empty output or adapter error). Default is `legacy`; the selection receipt records
the recommended frame configuration. Inspect REPORT.md before trusting admissions.

## Reproduction

`test_contract.py` / `cargo test --locked` exercise unit contracts.
`checks.py typed NEW_DEST` replays all 71,680 original typed views.
`run.py NEW_DEST --partitions audit` regenerates predictions with frozen settings.
`score.py NEW_DEST` scores committed predictions; reference worlds are used only
after inference. `release.py replay` is the retained fresh-process byte replay.
`closeout.py verify` validates package members and unchanged ancestors (create-only
verification receipt; use a new path for subsequent independent verifications).
The verification command refuses to overwrite an existing receipt; subsequent
independent checks should write their own verifier receipt outside the sealed package.

The `examples` directory contains runnable positive/negative assertion and complete
two-lane frame inputs. For example, in PowerShell:

```powershell
& 'D:/phoenix-upstream/gliner25-eval-20260825/py312/Scripts/python.exe' -B `
  'C:/code land/clean-rust/experiments/frizz-proposition-v08/cli.py' frame `
  'C:/code land/clean-rust/experiments/frizz-proposition-v08/examples/planning-frame.json' `
  'C:/code land/clean-rust/experiments/frizz-proposition-v08/planning-demo-output.json' --provider leaf
```

The corpus consists of opened v06/v07 source spans, family-disjoint engineering
partitions, two canonical smoke frames and 29 self-authored semantic controls.
Held-out families are not fresh language: normalized constructions overlap.
Original authored claim-subject discrepancies are explicitly disclosed in the
new fixture manifest/report; historical references and results are unchanged.
Earlier pilots and contrast revisions are retained. No protected evaluation was
opened and no TP weights, backbone extraction or broad search were used.
