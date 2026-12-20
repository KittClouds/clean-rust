# GENESIS native machinery · Memory Ascent II-01 inheritance

This handoff packages the existing deterministic GENESIS machinery for use by Memory Ascent II-01. It is an engineering inheritance note, not a new campaign authorization or a production release.

## Available components

- `genesis-core`: frozen native lexical retrieval and IDX-P1 search APIs.
- `genesis-coordinates`: bounded deterministic replay from retrieval positions to exact UTF-8 source-byte spans.
- `genesis-compose`: revision-bound source/graph correspondence, pinned provider traversal orchestration and independent topology checking.
- `genesis-graph`: deterministic bounded structural traversal over the qualified provider contract.
- `genesis-phoenix-adapter`: Phoenix `.pgg2` and parent-bound sidecar adapter.
- `genesis-verify`: supplied typed-observation compatibility assessment; it does not establish source entailment or truth.
- `living-tms`: in-memory DAG support/retraction simulation; it persists no operational knowledge state.
- `genesis-inspect`: local orchestration CLI for the connected synthetic R04 demonstration.

## Reuse contract

Pin the A002 reference manifest and the 13-module freeze manifest before consuming these crates. Preserve namespaces, document/revision/digest bindings, typed region kind and producer region identity, graph generation and topology revision, and explicit authority availability. Keep provider budgets and incomplete statuses visible. Recheck source-read permission immediately before returning bytes.

The released CLI is intentionally narrower than the library APIs: one `inspect` command, local requests, and the paired synthetic fixture. It proves the wiring and receipt shape, not a general Memory Ascent source adapter. Memory Ascent should call the existing crate APIs through a narrow adapter over its own authorized local inputs; it should not point at live data until that adapter's permission contract is independently established.

## Do not infer

The synthetic result does not qualify semantic extraction, NER/NLI, factual entailment, authority, live-corpus behavior, concurrency, crash recovery, scale, or production lifecycle. Structural connectivity is not semantic evidence. Successful execution is not evidence approval. The incomplete A002 registration and resource-accounting history remain part of provenance.

## Handoff pointers

- Workspace: `experiments/genesis-inspect-v01-a002`
- Release entrypoint: `release/ge03i-a002/Run-GenesisInspect.ps1`
- Binary: `D:\phoenix-target-overgraph\genesis-inspect-ge03i-a002\target\release\genesis-inspect.exe`
- Interface contract: `GE03I-INTERFACE-CONTRACT-V01.md`
- Frozen source manifest: `FREEZE-MANIFEST-V01.json`
- Final closure: `GE03I-ENGINEERING-CLOSEOUT-V02.md`

GE-05 lifecycle work remains a separate proposal and was not executed.