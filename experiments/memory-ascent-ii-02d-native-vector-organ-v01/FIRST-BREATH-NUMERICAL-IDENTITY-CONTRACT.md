# First Breath Numerical Identity Contract (II-02D, v01)

This document states which identity each numerical object carries, what changes that identity, and what it does not depend on. It is the reference for anyone who needs to decide whether two numerical results come from the same thing.

## 1. The four identities

| Identity | What it names | Durable | Derived from |
| --- | --- | --- | --- |
| `NumericalSpaceId` | The coordinate system and producer contract | Yes | BLAKE3 with domain `memory-ascent-vector/numerical-space/v1` over the length-prefixed canonical JSON of the space: producer id, configuration SHA-256, dimension, metric, normalization, role |
| `GenerationId` | One immutable population: its occurrence inventory and its vector values | Yes | BLAKE3 with domain `memory-ascent-vector/generation/v1` over length-prefixed fields: space, population digest, vector-values digest, bits, retention, label |
| `RepresentationId` | One physical encoding of a generation (format, precision, dimension, payload digest) | Yes | BLAKE3 with domain `memory-ascent-vector/representation/v1` over length-prefixed fields: format, bits, dimension, row count, space, payload digest |
| `ActivationId` | One executable instance in one process | No | A process-local counter |

Three identities are durable and one is not. `ActivationId` carries no durable meaning and must never be stored as evidence.

## 2. What each identity covers

`NumericalSpaceId` covers every field of the space contract. Changing the producer id, the configuration digest, the dimension, the metric, the normalization or the role changes the identity. Equal dimensionality does not establish compatibility: two spaces of dimension 768 are different spaces unless their contracts are identical.

`GenerationId` covers the population and the vectors. Changing one occurrence's source revision, interval or identifier changes it. Changing one vector value changes it. Changing the label changes it, so a label is part of the identity and is not a display name.

`RepresentationId` covers the physical encoding. A compressed representation and an exact representation of the same generation have different representation identities. A change in execution arrangement, such as a different number of worker threads, does not change it, because execution arrangement is not part of the encoding.

## 3. What no identity depends on

The organ never treats any of the following as identity:

* the generation-local occurrence ordinal (a row number from 0 to 4,095). It is a coordinate inside one generation. Two generations can assign the same ordinal to different occurrences.
* the source identity alone. A source revision can be superseded while an occurrence keeps its interval.
* the wall clock, the file path, the store file name or the order in which generations were published.
* the activation counter.

Consequently, a hit from one generation cannot be compared to a hit from another generation by ordinal. To compare across generations, use the occurrence's source revision and byte interval, resolved through the organ.

## 4. How the three organs refer to the same evidence

The First Breath exercise binds three organs over one store:

| Organ | Refers to evidence by | Identity used |
| --- | --- | --- |
| Native numerical organ | Generation-local ordinal, returned with the source revision and interval | `GenerationId` for the population, ordinal for the row |
| GENESIS lexical organ | Source revision and span | Source revision id and byte interval |
| Structural lineage graph | Revision node | Revision identity and its `depends_on` edges |

A numerical hit is joined to the other organs through its source revision and interval, never through its ordinal. The exercise checks that the first line of the stored span matches the evidence returned for each hit (120 of 120 checked in the final receipt), and that the lexical organ's byte view agrees with the numerical organ's byte view for every topic (12 of 12).

## 5. Consequences for supersession

When a source revision is superseded, the generation built from the old revision is `STALE`. A new generation is built from the new revision and has a new `GenerationId`. The exercise demonstrates the case where the successor is resolvable but the structural lineage does not yet point at it: a structural walk from the successor does not reach the third revision until the lineage edge is re-pointed. The organ does not repair lineage. It reports the state.

## 6. Verification of identities

* The space identity is recomputed from the stored contract when a generation is inspected. A request whose space identity differs from the active generation's space is refused at acquisition with `INCOMPATIBLE_NUMERICAL_SPACE`. Equal dimensionality is not accepted as a substitute.
* At activation, the artifact authority is recomputed from the stored passport (generation identity, population digest, vector-values digest, source set and producer identity), and the compressed artifact is opened under that authority. A mismatch is refused with `REPRESENTATION_BINDING_MISMATCH`.
* At refined activation, the exact slab is hashed and compared with the generation's recorded vector-values digest. A mismatch is refused with `REPRESENTATION_BINDING_MISMATCH`.
* A stored interval or payload problem found during acquisition or resolution is refused with `INTEGRITY_FAILED`.

The rebuild test (`rebuilding_is_deterministic_and_republication_leaves_the_store_unchanged`) confirms that rebuilding the same population yields the same `GenerationId`, and that republishing the same built generation returns the original receipt with `replayed: true`, the same generation and the same commit id.

## 7. What this contract does not establish

* It does not establish that two producers with the same configuration digest produce the same vectors. The configuration digest is supplied by the caller.
* It does not establish semantic identity of an occurrence. The identity is of a coordinate in a numerical population.
* It does not establish that a generation is authorized for production use. Identity and authority are separate. Registering a generation does not promote it.
