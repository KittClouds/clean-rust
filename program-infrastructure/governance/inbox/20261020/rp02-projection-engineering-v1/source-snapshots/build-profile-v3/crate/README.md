# RP02 synthetic metadata projection source v1

This standalone workspace is source for a bounded synthetic engineering prototype. It has
no restricted-source collection authority, production signing trust, scientific authority,
or authority to resume RP02. Builds, fixture generation, tests, launch and publication each
need the Chief's separately registered exact stage grant. Source authoring did not execute
the implementation or generate fixture data.

## Primitive and dependency boundary

`kammi-jcs` is a path dependency on `../../crates/kammi-jcs`. It supplies the existing
Library strict JSON parser, RFC 8785 canonical bytes and raw SHA-256 artifact identities.
No parent workspace, lockfile, store or service is changed. `ed25519-dalek` uses the same
raw-payload Ed25519 primitive and verification rule as the existing reviewed
`kammi-core/src/rules.rs`. The fixed signature artifact is exactly 64 raw bytes.
`SIGNATURE_SCHEME` in `src/lib.rs` fixes the scheme preimage, encoding and canonicalizer.
Its raw SHA-256 must match the manifest's signature-scheme identity.

The default feature set excludes the signer binary and signing implementation.
`synthetic-signing` enables only the separate signer. Its supplied synthetic seed must
derive the private manifest's approved `signer_public_key` mapping. The trusted synthetic
Windows setup creates a fresh random nonproduction seed under signer-only ACLs and binds
that public key before final manifest identity binding. No fixed seed exists in reusable
core or generator source. The independent verifier has no signing-key input and needs no
signing feature. `synthetic-fixtures` enables a separate synthetic fixture generator that
writes no key file. AppContainer mechanisms live separately in `windows.rs`
and the boundary binaries, authored and reviewed under their own engineering scope.

Dense bounded vectors hold a maximum 64 sources, 128 obligations, 512 approved evidence
references and 256 relationships; reference lists have at most 32 entries. Hashbrown
sets perform registry membership checks. Memchr checks forbidden raw NUL bytes. Files are
bounded reads, never mmap of mutable untrusted content. Source bytes are capped at 64 KiB,
the canonical manifest at 128 KiB, each output artifact at 512 KiB, and source batches
at 4 MiB. No performance result is claimed before the granted measurements.

## Frozen synthetic input manifest

`model::Manifest` is the authoritative typed source format. Every object denies unknown
fields, enum values are closed, and missing required nullable fields are rejected by
typed reserialization equality. The complete manifest must already be canonical and its
raw SHA-256 must equal a trusted identity supplied independently by the Chief/broker.
Changing that trusted identity is a new authorization decision.

The manifest contains:

- `schema`: `RP02_SYNTHETIC_SOURCE_FIELD_MANIFEST_V1`; `synthetic_only`: `true`.
- `signer_public_key`: exactly 32 integer bytes, the private approved public-key mapping
  for `bindings.signer_key`. It must be a valid nonweak Ed25519 key. This mapping stays
  in the private manifest and is never copied into the public projection.
- `bindings`: the proposed payload's binding identities, except manifest and receipt
  identities, which are computed after their bytes are finalized. It includes `signer_key`.
- `required_source_keys` and `required_obligation_keys`: strictly increasing exact full
  inventories matching the source and obligation records; silent omission is refused.
- `custodian_keys`: a strictly increasing approved custodian registry.
- `approved_evidence`: strictly increasing unique typed `(kind, identity)` records; every
  reference and relationship endpoint must be present with the appropriate kind.
- `release_ids`: strictly increasing identities explicitly approved for disclosure;
  all static projected identities must be members. Input raw hashes do not become
  disclosed source identities automatically.
- `sources`: records in `source_key` order; each includes `input_id`,
  `approved_artifact_id`, `adapter`, `pointers`, and `expected_metadata`.
- `obligations`: the complete fixed typed records in `obligation_key` order.

Each `sources` record's `input_id` is a private raw-source identity. It may differ from
the separately approved artifact identity. Available sources use adapter
`SYNTHETIC_METADATA_V1`, have both identities, and require exactly these five pointers,
in this order:

```text
/metadata/custodian_key
/metadata/metadata_status
/metadata/coverage_status
/metadata/evidence_refs
/metadata/relationships
```

The available source slot is `synthetic-source-{source_key:08x}.json`. Its exact closed
object is `{"schema":"RP02_SYNTHETIC_MIXED_SOURCE_V1","synthetic_only":true,
"metadata":{...},"opaque_body":"..."}`. `metadata` has exactly the five fields named
by the pointer list. Metadata is extracted through a fixed typed adapter, and must equal
the manifest's prospectively frozen expected metadata. `opaque_body` is an explicitly
ignored synthetic canary string. Unknown layouts, keys, pointers and status values refuse.

An unavailable source instead uses adapter `EXPLICIT_UNRESOLVED_V1`, `input_id: null`,
no source slot, an unresolved metadata/coverage status, no relationships, and a mandatory
source-linked `UNRESOLVED` obligation. It is preserved in the resulting full source list.
Seal-parent relationships require two distinct seals; seal membership requires a seal
and artifact. Custody relationships are declared approved metadata; none is inferred.

The two dynamically introduced input/output identities are deterministic: the supplied
frozen manifest identity, and the receipt identity derived before payload construction.
The Chief must approve the complete manifest and this identity construction protocol.

## Pure API

```text
bind_manifest(canonical_manifest_bytes, trusted_expected_identity) -> BoundManifest
collect(&BoundManifest, ordered_available_SourceInput_slice) -> Draft
output::verify_draft(&BoundManifest, &Draft) -> ()
output::sign_synthetic(&BoundManifest, Draft, separately_provisioned_synthetic_seed) -> Packet [feature gated]
output::verify(&BoundManifest, &Packet) -> ()
refusal_receipt(&BoundManifest, bounded_refusal) -> private_receipt_bytes
```

`BoundManifest` cannot be constructed unchecked. Collection requires every and only the
available fixed source slot, in registry order, with the exact approved raw identity.
The verifier independently parses the outputs, reconstructs every approved field and
complete inventory from the trusted manifest, and checks exact canonical bytes, receipt
identity, signature, envelope identities, scheme and signer registry key. It reads no
raw sources. Integrity verification cannot establish that collection actually occurred;
the trusted broker's frozen grant, receipt and role controls supply that execution fact.

The finalized receipt contains no output hash. The payload binds the finalized receipt;
its raw artifact identity and the detached signature identity are then put in the envelope.
Neither payload nor receipt contains its own hash or signature. All successful payloads
have `PAUSED`, `UNRESOLVED`, and both scientific claim flags `false`.

## Fixed CLI inventory and role split

These are command interfaces, not authorization to execute them. All path arguments must
be absolute, with no traversal or reparse point. The trusted boundary must bind each
specific path, principal and command, freeze ancestry/content against mutation, and deny
consumer access to all private inputs, stages, logs, keys and process handles.

```text
collector ABS/synthetic-input MANIFEST_SHA256 ABS/new-private-draft
signer ABS/synthetic-input MANIFEST_SHA256 ABS/private-draft ABS/synthetic-signing ABS/new-private-candidate
verifier ABS/synthetic-input MANIFEST_SHA256 ABS/private-candidate
synthetic-fixtures ABS/new-private-fixture-parent
```

The collector root contains exactly `manifest.json` and the available numeric source
slots. The collector writes only `payload.json` and `receipt.json` into a new private
draft directory. The signer reads the draft and only
`synthetic-signing/synthetic-ed25519-seed.bin`, exactly 32 separately provisioned synthetic bytes. It writes a
new private candidate containing exactly `payload.json`, `signature.bin`, `envelope.json`
and `receipt.json`, after internal output verification. The independent verifier reads
those same four immutable candidate files and the trusted manifest. The boundary broker
must independently verify, then atomically publish the complete directory create-only;
the core exposes no public write operation.

All private writes use new-directory and `create_new` file semantics, synchronize each
file, and retain private partial attempts on failure. A bound collection failure can
write only private `refusal.json`, never a partial projection. Pre-binding failures emit
only a closed refusal code because no trusted receipt bindings exist. Parser/IO errors
and panic payloads are discarded; stdout/stderr contain fixed bounded codes only.

The fixture generator consumes no document input. When separately granted, it creates
a fresh parent containing `synthetic-input` and `manifest-id.txt`. It does not create a
signing directory or private-key file. Its constructors are shared with the pure tests in
`tests/common/mod.rs`; the public placeholder key must be replaced by trusted Windows
setup before final binding. RFC seed bytes exist only in unit tests. It never overwrites
an existing parent. All fixture grants must identify those new destinations.

The Chief role-build harness separately builds/copies the four default role binaries,
then signer-only and fixture-only features. Each staged C executable records its exact
feature set and command. Functional tests may build all-feature artifacts on D, while the
six C role binaries remain hash-checked and the C staged generator is the one executed.

## Audit limits

The authored tests cover strict parsing, Unicode/numbers, exact required nullable fields,
closed fields/statuses/layouts, identity release membership, source/obligation completeness,
source order and hashing, pointer closure, endpoint kinds, canary confinement, canonical
output, receipt and signature tampering, and deterministic development signatures.
No test result is asserted merely from source review. Actual OS denials, raw-source and
credential isolation, process-memory denial, immutable staging, atomic public publication,
fresh-process replay and compile/runtime dependency closure require separately granted
operational tests using the real synthetic consumer principal and boundary implementation.
