# RP02 Chief-controlled metadata projection: design proposal v1

Status: DESIGN PROPOSAL ONLY. Implementation, deployment, restricted-source collection, and RP02 comparison have no grant under this proposal.

## Purpose and existing evidence

The owner accepts the frozen six-record metadata matrix, artifact `sha256:fd653ccdbb60b0c1743f718314b3b6134281b22510e9609bc42268e070a70b5c`, evidence seal `sha256:4c522dc75b8cd68772fe48af3c2cbae17085460fec1fa7db543cc0a473ee9668`. Its governance findings are preserved. S05, S11, the five term inventories, their crosswalks, and historical completeness remain unresolved and in the required coverage universe.

This proposal uses the owner's direction and already available governance identities. Preparing it required no historical-document read. It contains no semantic mappings, capacity estimates, or source-selection conclusions.

## Proposed interface

One Chief-controlled collection operation would consume one frozen source-binding manifest and return one signed projection. Consumers receive its registered payload, signature, and bounded receipt. There is no arbitrary-document, raw-CAS, path, search, excerpt, per-row, or semantic-membership endpoint.

`PROPOSED-OUTPUT-SCHEMA-v1.json` specifies the complete payload, envelope, and bounded receipt shapes. All objects reject additional fields. The only variable content is approved identities, Chief-assigned registry keys, fixed status codes, explicit custody relationships, and missing-obligation codes. There are no free-text, path, term, row, label, semantic fingerprint, overlap, count, or capacity fields.

The payload can report registered source identity and declared custody lineage. It cannot establish semantic equivalence from artifact hashes, infer freshness from source names, or treat an absent/unread source as empty. `VERIFIED_METADATA_ONLY` refers solely to the specific bound metadata evidence. It cannot close historical semantic coverage.

Source keys and custodian keys refer to a prospectively frozen Chief registry. Keys are assigned identifiers, never hashes or encodings of terms, rows, or semantic families. Each listed artifact/event/seal identity must be individually approved for release. Existing byte identities do not grant permission to disclose newly computed semantic digests.

## Proposed trust boundary

```text
restricted sources / private CAS
        |
        v
isolated collector principal -- approved field extraction --> closed schema validator
        |                                                       |
   private audit log                                   independent verifier
                                                                |
                                                        Chief-controlled signer
                                                                |
                                                        registered projection
                                                                |
                                                     Fabrique / reviewer
```

Research-agent principals must have no direct source filesystem, private CAS, collector process-memory, private-log, credential, or arbitrary-command access across this boundary. A shared unrestricted shell with raw-source or admin access fails this requirement. A workspace instruction or ordinary file allowlist is insufficient enforcement.

The final deployment must bind an actual isolation mechanism and demonstrate that consumers cannot bypass it. Candidate mechanisms may be evaluated in a later authorized implementation, but no OS identities, ACLs, services, or Library policy are changed by this proposal.

Chief controls operation approval and signing through a separate control identity. The collector has only the exact source-read capabilities granted to that operation and no Library admin, model, network, population-write, or scientific-execution capability. Consumers cannot choose input paths or send adaptive source-membership queries. Keys and signing secrets stay outside research-agent environments.

## Source and field closure required before collection

The exact source-binding manifest must bind every required historical source or preserve a named unresolved obligation. No source is silently omitted because inaccessible. S05 and S11 cannot be removed to manufacture closure.

For each source, bind:

1. Chief registry key, custodian, classification, and releaseable identity metadata.
2. The exact approved artifact/source identity and custody snapshot. If obtaining an identity itself needs restricted access, that is a separate authorized internal operation.
3. Exact allowed JSON pointers or a source-specific typed metadata adapter; allowed value types and closed output codes; explicit rejection of unknown layouts. No arbitrary text extraction, regular-expression excerpting, or heuristic document summarization.
4. The source adapter's complete transitive code/runtime closure and read scope, including parser behavior, Unicode handling, duplicate-key rejection, and resource ceilings.
5. The evidence references permitted in each projected field and the explicit handling of unavailable, conflicting, or missing metadata.
6. The exact operation grant, snapshot, read-attempt accounting, failure receipt, create-only output destination, and allowed output inventory.

Some documents mix metadata with restricted scientific content. Any necessary internal parsing must occur only inside the separately approved trusted collector. Consumer agents must never receive those document bytes, parser traces, excerpts, or exception payloads. Known-source relationships must come from explicit approved custody records; no relationship is inferred from term values, names, paths, or content similarity.

## Signature, integrity, and output protocol

Finalize the bounded collection receipt first. It names input/grant bindings and status; it contains no output identities. The unsigned payload then binds that receipt's artifact identity, the signature-scheme manifest, and the signing-principal registry key. Canonicalize it under the exact Library canonical-JSON implementation/version bound by the future manifest. Its SHA-256 is its payload artifact identity. The detached signature signs those exact payload bytes under the independently reviewed scheme. The envelope refers to the payload, signature, scheme, signer, and receipt, all of which must match the signed payload. Neither receipt nor payload contains its own hash or signature.

The future approved successful-output inventory must name exactly the projection payload, detached signature artifact, envelope, and bounded collection receipt, with create-only destinations. Signature artifact encoding and length must be fixed by its manifest. Private diagnostic logs have a separately restricted policy and never enter the consumer packet. Signature and schema verification must complete before the packet is released. Failure preserves a bounded private refusal receipt and releases no projection or source excerpt; Chief can communicate its approved status through existing custody procedures.

Fix record order, duplicate-key handling, uniqueness of registry keys, whole-batch behavior, and output byte ceilings prospectively. Every key and identity must belong to the approved registry/release set; every relationship endpoint must exist and have the correct kind. Seal-parent edges require two seals; artifact-membership edges require a seal and artifact. Refuse on overflow or incomplete required-source processing; never truncate a source list or substitute an empty source. Unknown remains unknown. Replay may recompute projection integrity from approved projection outputs; a raw-source replay needs its own exact grant.

## Required independent audit

An unexposed auditor reviews implementation and synthetic mixed-content fixtures under a separate scope. Before restricted-source collection, the audit must demonstrate:

- Complete source/dependency/runtime manifest membership and exact production entry point.
- Field-level confinement, closed-schema rejection, identity/registry validation, and deterministic output.
- Rejection of unapproved sources, fields, relationships, unknown versions, duplicate keys, malformed values, missing obligations, and incomplete batch processing.
- Canary fixtures containing forbidden text, rows, terms, paths, and exception strings do not leak through payloads, signatures, receipts, stdout/stderr, logs, or failure paths.
- OS/process/CAS controls deny raw-source access, traversal, symlink/junction escape, collector-memory/private-log access, and credential access to the consumer principal.
- Signing identity, canonical payload preimage, independent signature verification, output inventory, create-only semantics, and fresh-process replay.
- Fixed full-batch behavior prevents adaptive membership queries and preserves explicit unresolved sources.

Synthetic certification does not grant restricted-source access or certify scientific truth. Operational audit must include bypass tests using the actual proposed consumer identity and deployment boundary; source review alone cannot establish isolation.

## Outstanding bindings and next decisions

All of the following remain UNRESOLVED: exact source/field registry; collector and verifier implementations; transitive dependency/runtime manifests; isolation mechanism and principals; numeric CPU/RSS/time/I/O/output budgets; signing scheme and key identity; independent audit; collection grant. No population schedule changes.

The next owner decision is whether to authorize an isolated implementation and synthetic security audit of this proposal. That authorization would still exclude historical-source access. A later exact collection grant would require the accepted source/field and trust bindings above. RP02 additionally needs complete coverage or explicit source dispositions, an independently accepted private comparator, and its separate privacy-preserving full-batch execution grant.

The current gate remains `RP02_PAUSED`. E4-01 execution remains closed and E4-0 is preserved. No metadata projection can itself grant scientific access, establish usable capacity, or reopen the experiment.
