# Greenfield II · Chimera

Campaign: `ff-ub-greenfield-ii-chimera-v01`  
Principal engineer: Fabbi  
Status: developmental construction under OWNER GO, 2026-12-13  
Qualification: **HOLD**

## Working first-light slice

The local CPU path connects the pinned GLiNER2.5 JointIE extractor, Qwen3 text embeddings, and the direct G-reasoner graph-model forward call. The Rust workspace contains a typed provenance/evidence model, a deterministic graph projection, mapped JSONL ingestion, and a compiled native GLiNER runner. The native runner's query mention now drives the graph model's start-node evidence on the synthetic First Light fixture. Relation features follow the upstream `name: <predicate>` and `name: inverse_<predicate>` text format.

The first-light JSON receipt retains raw JointIE outputs and all relation claims, records the explicit graph-admission cutoff, and returns G-reasoner node scores with source-backed graph paths. It labels these scores uncalibrated, the graph incomplete, and paths as provenance rather than proof. The example is synthetic and establishes only that the model pipeline executes.

Run the adapter fixture:

```powershell
$env:PYTHONPATH = (Resolve-Path '.\python').Path
& 'D:\phoenix-models\chimera\.venv\Scripts\python.exe' -m chimera_neural.first_light --self-test
```

Run the CPU smoke with locally acquired snapshots:

```powershell
$env:PYTHONPATH = (Resolve-Path '.\python').Path
& 'D:\phoenix-models\chimera\.venv\Scripts\python.exe' -m chimera_neural.first_light `
  --input '.\examples\first-light-synthetic-v02.json' `
  --output '.\runs\first-light-smoke-v08\result.json' `
  --native-extraction '.\runs\native-gliner-v01\native-output.json'
```

The v08 execution identity binds model configs, weights, tokenizer, native extraction output and its attempt receipt, comparison output, relevant source hashes, and the GFM-RAG source commit. The native-to-Python comparison matched five document spans/types and one query span/type on one synthetic fixture; this is an implementation comparison, not an accuracy result. The run did not enable CUDA.

The v09 synthetic ambiguity diagnostic preserves the union-start baseline and scores each of two same-surface `Acme` graph candidates under its own single-node start mask. It binds both the request and graph snapshot, emits raw score vectors and stable rankings, and intentionally leaves identity unresolved. The independent output audit passed 18 structural checks. See `runs/first-light-smoke-v09/RESULT-SUMMARY.md`; this is not identity accuracy or a capability claim.

The Second Light v10 development added a deterministic identity organ over that preserved baseline. It combined public sentence-local matching, typed graph claims and candidate-conditioned raw G-reasoner target ranking. The historical resolver selected one Acme occurrence and fed it back into G-reasoning with exact direct-reference parity; its one-location answer pool made the rank check nondiscriminating. The 15-case authored suite passed, but this is not accuracy or generalization evidence. Subsequent semantic review found the model-backed sentence “Alice works for Acme in Paris” did not uniquely bind Paris to Acme. That old selection remains in the immutable v02 artifact but is superseded by current resolver v03, which replays the same artifact as deferred and retains both candidates. See `runs/identity-resolution-v02/RESULT-SUMMARY.md` and `runs/identity-resolution-v05/RESULT-SUMMARY.md`.

The v11 context-swap with a London distractor safely deferred: the text-only matcher overread the phrase `Acme in Paris`, no `located_in` graph claim was admitted, and raw GFM ranked London above Paris. Review found the test's positive expected identity unsupported by its ambiguous wording, so the 10/16 declared-oracle audit failure is preserved as an invalid expectation rather than a resolver failure. See `runs/identity-resolution-v03/RESULT-SUMMARY.md`.

Resolver v02 rejected bare `in` as a sufficient `located_in` or `lives_in` cue. Its 15-case synthetic suite and four targeted cue/fusion regressions pass; the first helper attempt is preserved. See `runs/identity-resolution-v04/RESULT-SUMMARY.md`.

Resolver v03 now requires exact source/revision/byte-span evidence for both graph-claim endpoints. Same-sentence graph-only proposals defer unless public wording explicitly supports the same predicate-target pair; exact-endpoint cross-sentence graph bridges remain available. Eight focused checks, the preserved 15-case suite, and an independent seven-check audit pass. A read-only replay of the stored v02 model output now defers instead of selecting on the ambiguous sentence “Alice works for Acme in Paris,” retaining both candidates. This is a conservative disposition change on one saved synthetic output, not an accuracy result. The First Light resource monitor now falls back to Windows-native process/host APIs when psutil is absent; no dependency was installed. No new model call was made because observed host availability remained below the 8 GiB gate. See `runs/identity-resolution-v05/RESULT-SUMMARY.md`.

## Boundaries and known limits

- Greenfield I remains paused; no prior Greenfield I cache or protected/terminal population is used.
- The GLiNER, Qwen and G-reasoner checkpoints are local snapshots at pinned public revisions. No optimizer or parameter update is used.
- The Transformers Qwen implementation has not yet been shown byte-equivalent to upstream vLLM embeddings.
- The portable PyG message/aggregate implementation has not yet been compared numerically with upstream fused RSPMM.
- The Rust workspace compiles and its 15 `chimera-core` tests pass using the isolated `D:\phoenix-targets\ff-ub-greenfield-ii-chimera-v01` target because G: was full; no existing target trees were removed. The native Rust GLiNER runner was executed on the synthetic fixture. The Rust graph projection is covered by unit tests, while the command-line projector has not yet been exercised in the full model pipeline.
- No GPU was used. CUDA remains shared and no Chimera GPU allocation is bound.
- The one-document synthetic smoke is not an accuracy, relational-understanding, completeness, or qualification result.

## Layout

- `contracts/` — frozen local ABI and input contracts.
- `crates/chimera-core/` — typed source/evidence state, deterministic graph projection, mapped JSONL ingestion.
- `crates/chimera-perception/` — adapter to the inherited native GLiNER runner and extraction binary.
- `python/chimera_neural/` — Qwen, G-reasoner, and first-light adapters.
- `python/chimera_neural/identity_resolver.py` — deterministic public-text/graph/GFM identity selection and deferral.
- `python/chimera_neural/resource_metrics.py` — psutil-optional resource snapshots with Windows-native fallback.
- `examples/` — synthetic, non-evaluation inputs.
- `runs/` — smoke outputs and execution receipts.
- `vendor/gfm-rag/` — read-only source checkout pinned to `b441d578f4853f7c149225eb9aeccc82fe69eb8d`.

## Rust build target

G: was full during the current development pass, so Rust compilation and tests used the isolated D: target at `D:\\phoenix-targets\\ff-ub-greenfield-ii-chimera-v01`. No existing target trees were removed. The native runner and Rust workspace tests have completed; generated artifacts remain under the isolated target and campaign run directory.
