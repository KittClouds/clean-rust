# Extraction scope · v0.1.0

## Frozen source

Reusable W1/IDX library modules were copied from:

`experiments/genesis-gen-04/gen-engine-scale-w1/src/`

The extraction includes the engine, active-width workspace, IDX-P1 codec, frozen profiles,
acquisition, packing, and score-selection modules. It excludes research binaries, SQLite-backed
benchmark loaders, raw experiment outputs, and corpus fixtures. Source hashes are in the freeze
manifest.

## Compatibility contract

The core keeps the existing `GenEngine` equations and tie behavior. The golden verifier is compiled
against the extracted modules and checks the same saved digests. W1-H and W1-E are built separately
because the Cargo features control allocation behavior at compile time.

## Additions since the retrieval extraction

- `genesis-binding` source revision, digest and UTF-8 span checks; existence is kept distinct from
  semantic entailment.
- Frozen ROB-02A `genesis-verify` local assessment and separate bundle reduction, with authority
  contract data and in-place conformance against all saved dev/audit decisions.
- Separate `genesis-selection` experimental reservation crate; not imported by the verifier and
  not qualified for native retrieval utility.
- Separate deterministic `genesis-graph` traversal crate and generic flat-CSR byte view, with
  canonical BFS, incomplete-provider reporting and paired topology/authority snapshot identity.
- Shared unit-safe source coordinates, substrate-namespaced node identities and relation types in
  dependency-free `genesis-types`.

## Still not included

- Persisted mmap index pages or zero-copy serving.
- Precise matched-span reporting.
- Direct Kammi Link or Phoenix Native provider adapters.
- Direct `.pgg2` mmap parser or verified graph generation reader.
- `living-tms`, authority-event persistence, or operational graph publication.
- Native retrieval utility for binding-aware reservation.
- Deployment, promotion, or an under-150-MiB qualification.

These boundaries keep the extraction from overstating what the first standalone crate proves.
