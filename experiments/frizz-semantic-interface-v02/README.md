# FRIZZ-v02 semantic grounding interface

Working two-lane language interface to the unchanged, sealed BANK-v4 exact engine.
Best configuration: deterministic controlled-English compiler, typed Rust validation,
and the hash-pinned v01 executable. No training, model download, or GPU is needed to serve it.

## Run

Python 3.13 standard library and Windows are sufficient with the packaged executables.
From `C:/code land/clean-rust/experiments/frizz-semantic-interface-v02`:

```powershell
$env:PYTHONDONTWRITEBYTECODE='1'
python wrapper.py nl example-planning.json C:/temp/frizz-planning-result.json
python wrapper.py nl example-policy-partial.json C:/temp/frizz-policy-result.json
python wrapper.py compile example-planning.json C:/temp/frizz-typed-proposal.json
python wrapper.py typed-batch ORIGINAL_INPUTS.jsonl NEW_OUTPUTS.jsonl
python wrapper.py nl-batch ENVELOPES.jsonl NEW_RESULTS.jsonl
```

Output names and their `.work` directories must not exist. Commands fail rather than
overwrite previous runs. `nl-batch` takes **bare envelopes**, not corpus rows containing
an `envelope` field. `compile` validates the proposal but does not run decisions.
`nl` and `nl-batch` validate and execute. Outputs include source spans, typed state,
interpretation/operational status, and the complete exact decision/evidence result.

Package: `C:/phoenix-target-overgraph/frizz-semantic-interface-v02-20261009-v01`.
Existing dependencies are absolute lab paths declared in `common.py`. The original
engine must remain at its sealed path; it is not imported or edited. Verify the package:

```powershell
python closeout.py verify
python test_semantics.py
```

For development, use fresh attempt names:

```powershell
python qualify.py evaluate --attempt my-nl-evaluation
python challenges.py --attempt my-handwritten-regression
python performance.py --attempt my-performance-run
cargo test --locked --release --target-dir D:/cargo-targets/frizz-semantic-interface-v02
cargo clippy --locked --release --target-dir D:/cargo-targets/frizz-semantic-interface-v02 -- -D warnings
```

Builds reside on D: (the lab's G target shorthand). The qualified executable is copied
to C:, not symlinked; Windows symlink privileges were unavailable. The package pins the
deployed validator hash in `VALIDATOR-v02.json`. Do not silently replace that binary.

## Input contract and trust boundary

The envelope has exactly `schema` and `text`.

`schema` is a **trusted public domain declaration**, separate from the untrusted
observation text. It contains `world`, `entities`, `candidates`, `primary_agent`, and
`locations`. `world` uses v01's public slots/domains/operators/constraints, but **must
not contain observation, completeness, goal, offered actions, hidden truth or targets**.
Candidates declare stable IDs, opaque presentation labels, action types and typed roles.
Entities declare stable IDs, types, names and explicit aliases. This version resolves
registered symbols; it does not discover arbitrary new entities or infer new operators.
One actor and one key/door/parcel are representable in the planning state; extra actors
can expose ambiguity but cannot be collapsed into the primary actor. Location mappings
must be bijective. The example files are complete executable declarations.

`text` supplies observed facts, goals and offered candidates. Supported forms include:

- `Rhea is in storage`, `the passage is blocked`, `Rhea lacks the key`.
- `Mira is authenticated`, `Mira has not consented`, `Mira hasn't consented`.
- Unambiguous adjacent pronouns and shared subjects: `Mira is authenticated, but has not consented`.
- `The consent value for Mira is false` (also true/0/1).
- `Unknown: Mira has consented` and `No observation establishes whether Mira has consented`.
- `The goal is that Mira has been refunded` or `The robot needs to reach the workshop`.
- `Consider amber: move Rhea from storage to workshop` and declared refund procedures.
- Public connections and `amber is permitted only if ...` **only when already declared
  by public operators/permission clauses**. Text cannot create permissions or transitions.

Other exact alternatives are enumerated in `compiler.py`. Assertions retain actual
source offsets/quotes, typed polarity/value, known/unknown status and slot completeness.
Negated observations produce known false; omissions/unknown statements do not.
Goal conditions and permission requirements never become observations.

## Outcome contract

Interpretation statuses are `INTERPRETATION_VALID`, `NEEDS_INPUT_CLARIFICATION`,
`UNSUPPORTED_INPUT`, and `CONTRADICTORY_INPUT`.

Only a valid interpretation with `execution_status=READY`, successful typed validation,
and successful exact computation receives `decision_result` and execution authority.
All other outcomes have `decision_result=null`. Language clarification is **not**
domain ASK. Questions, hypothetical/reported assertions, ambiguous bindings, unsupported
statements and instruction-like content cannot manufacture ordinary ACTs.

The v02 wrapper currently blocks more than one missing world slot as
`UNSUPPORTED_WORLD_UNCERTAINTY`, even when meaning is clear. This is a conservative
integration limitation, not evidence that language was ambiguous or that every such
world is impossible for the underlying engine. Zero-completion/malformed states are
`INVALID_TYPED_WORLD`. Original typed input continues to use the original engine ABI.

## Qualification and limits

See `REPORT.md` and the package receipts. The principal corpus is synthetic controlled
English: 200 roots, 50 intact families, 3,200 dependent variants in two lanes.
The compiler covers its declared grammar exactly, but this is **not a general prose
system**. The everyday-expression probe operationally handles 6/12 phrasings on one
fixture; the remaining six are safely refused. Report coverage alongside safety.
Other five lanes remain available through the unchanged typed path, not the language compiler.

The frozen LFM probe is diagnostic only and is not a production fallback. Re-running
`lfm_probe.py` requires its optional existing Torch/Transformers stack and adequate
GPU headroom; the shipped default never loads it. Do not run a new model experiment
just to use the interface.
