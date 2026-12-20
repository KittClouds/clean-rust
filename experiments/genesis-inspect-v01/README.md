# GENESIS standalone workspace · 0.1.0

This workspace extracts the frozen GEN-04 retrieval kernel behind a small integration boundary.
It is independent of the `gen-engine` experiment package and has no ONNX, SQLite, or WGPU runtime
dependency.

## Crates

- `genesis-types`: zero-dependency, `no_std`-capable units, source coordinates, hashes, bindings,
  substrate-namespaced node identities, paired topology/authority snapshot bindings, and typed
  graph identifiers/relations.
- `genesis-core`: copied W1 active-width and IDX positional kernel plus `Index::open()`
  and `Index::query()`.
- `genesis-binding`: source revision, content hash, UTF-8 coordinate and retrieval-score checks;
  a successful binding check proves span existence, not entailment.
- `genesis-verify`: frozen ROB-02A local compatibility assessment and a separate, explicit
  bundle reducer. It does not discover entities, validate extraction, establish entailment,
  completeness, truth, or authority.
- `genesis-selection`: experimental binding-aware reservation, intentionally outside the default
  verifier and not yet qualified against native retrieval utility.
- `genesis-graph`: bounded deterministic traversal over immutable in-process providers, with
  compact CSR and borrowed flat-CSR export surfaces.
- `genesis-coordinates`: allocation-light replay of the frozen QPS scanner over surviving
  candidates to recover exact UTF-8 byte anchors.
- `genesis-phoenix-adapter`: validated mapping into existing Phoenix structural spans and an
  isolated `.pgg2` structural graph adapter with global-scan, transient-CSR and mmap-sidecar forms.
- `genesis-compose`: bounded retrieval-to-source inspection, pinned graph trace assembly, supplied
  ROB-02A compatibility assessment, and an in-memory retraction simulation. It keeps graph context
  separate unless a governed cross-substrate mapping is explicitly supplied.
- `living-tms`: a small cycle-rejecting DAG justification/retraction engine with separate direct
  input and cited-claim dependencies.

The exact copied kernel sources are listed in `FREEZE_MANIFEST_V01.json`. The extraction keeps the
original `gen-engine-scale-w1` source tree untouched.

The extraction gate is strict: all saved golden digests must match exactly, with no tolerance or
fixture edits. Artifact serialization has a fixed magic, format version, stable field order, and
both SHA-256 and BLAKE3 checks. Production integration is shadow-first and must keep a reversible
QPS cutover; this workspace does not switch either production reader.

## Current API behavior and limits

`Index::write_artifact()` writes a versioned, immutable source bundle. `Index::open()` checks its
magic, version, SHA-256, BLAKE3, document hashes, order, and UTF-8 source lengths, then builds the
frozen W1/IDX-P1 query kernel. `Index::open_verified()` is the explicit-name equivalent. Query hits
carry full-document source bindings and the exact score bits returned by the kernel.

This is the first extraction boundary, **not yet the final low-memory index format**. The input is
mapped read-only during validation, then decoded and the serving arrays are materialized in owned
memory. The current crate
therefore does not claim zero-copy mmap serving, the proposed 150 MB ceiling, or compatibility with
the `VerifiedGraphGenerationV2` artifact lifecycle. A later format revision must persist and map
the frozen index pages themselves before making those claims.

The query binding currently identifies the complete source document (`0..text.len()`); precise
matched-span binding is not yet exported by the frozen GEN kernel. Search scores, ranking math,
winner rules, and P1 positional encoding remain those of the copied frozen code.

## Frozen choices retained

- Default feature set: `o1_compact + w1_active + idx_p1`, corresponding to W1-H and IDX-P1.
- `w1_e` remains a separate compile-time alternative and reclaims winner storage on width changes.
- IDX-P0 and IDX-P2 remain named profile values in the API contract, but this first artifact format
  only accepts P1. P2 remains outside the default because the frozen findings recorded a resolved
  LONGPROSE latency regression; P1's LONGPROSE latency result remains unresolved.
- No profile is promoted by this extraction.

## Verification

Run `ci/verify-goldens.ps1` from this repository. It first checks all 13 copied kernel modules
against their frozen SHA-256 manifest, then compiles and verifies the frozen 7,120-query
golden set once under W1-H/P1 and once under W1-E/P1. The gate requires the historical GEN-04
golden bundle and its corpus fixtures to be present in the checkout. The extracted API also has
synthetic artifact, integrity, and source-binding tests under `cargo test --workspace`.

`genesis-binding` checks source revision, content digest, UTF-8 byte coordinates and finite scores.
`genesis-verify` then assesses supplied typed observations locally and explicitly reduces compatible
observations at bundle level. Its conformance test passes all 2,442 frozen development and audit
witness decisions. This is decision parity on the pinned instrument, not independent semantic
qualification or authority promotion. See
`ROB02A_PORT_CONTRACT_V01.md` for exact reference hashes and boundaries.

`genesis-graph` defines canonical neighbor order, product-state visitation, explicit provider
truncation, bounded incomplete results and canonical BFS. A policy seam exists, but policies that
do not preserve shallowest-first expansion are rejected while the current visited key is `(node,
automaton_state)`. Results can carry the topology and authority snapshots pinned together.
`genesis-phoenix-adapter` now opens one owner-selected, hash-pinned r05 `.pgg2` fixture, validates
its structural topology, and compares a global edge scan, transient CSR and a versioned mmap CSR
sidecar. This fixture comparison does not qualify semantic relationship traversal or production
publication. `PhoenixSourceMap` maps replayed token anchors to existing validated sentence and
paragraph spans. `genesis-compose` accepts a ranked `SearchResponse` plus caller-resolved source and
structural records, verifies ranked source bindings, maps bounded exact anchors, then accepts only
explicitly supplied typed observations whose provenance IDs point back to those anchors. Graph
traversal is pinned into the same inspection record, but no document-to-graph identity is inferred.
ROB-02A compatibility remains distinct from entailment, and TMS retraction is simulated in memory
against compatibility-level evidence only. `living-tms` is an independent DAG-only evidence state
kernel, not an authority service. See `GENESIS_GRAPH_CONTRACT_V01.md`,
`GENESIS_ENGINEERING_TRACKS_V01.md`, and `GENESIS_GE03_COMPOSITION_V01.md` for exact boundaries and
commands.

GE-03 currently demonstrates a synthetic end-to-end composition path and a separate traversal of
the pinned R05 `.pgg2`. It does not yet join actual Phoenix retrieved text to graph nodes, qualify
semantic extraction, build the inspector UI, or measure production resource economics.

## Build

The local target directory is `D:\phoenix-target-overgraph\genesis-standalone-v01` because this
machine does not expose a `G:` drive. No Enoch/story/library corpus or parsed document data was
copied into this workspace; graph and API fixtures are synthetic. The ROB conformance test reads
the frozen instrument at its original path and compares output in memory.
