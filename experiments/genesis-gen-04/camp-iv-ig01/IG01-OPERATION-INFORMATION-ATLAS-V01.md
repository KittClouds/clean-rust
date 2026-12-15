# IG-01 Operation-to-Information Atlas V01

## Scope and evidence labels

This atlas is derived from the current observed RG01 source selection and the current `gen-engine-scale-w1` checkout, not from a recovered historical executable. Source locations are pointers into that checkout. “Direct” means source code reads or uses the field. “Required” means an equivalent distinction is needed to preserve the declared behavior. “Reconstructible” is reserved for exact, verified recovery; none of the major index fields below qualifies merely because a reconstruction sounds plausible. Runtime query observations are unavailable because the sole R0 × LONGPROSE attempt failed to persist output and comparisons stopped.

The main native pipeline is `QueryPlan`/`QueryWorkspace` → `GenEngine::build_v3` → acquisition/scoring → candidate snapshot → menu selection → evidence packing. See `pipeline.rs` (QueryPlan around line 22, QueryWorkspace around 29, `build_v3` around 243, candidate snapshot around 438) and `direct_runtime.rs` (`DenseIndex` around 726, builder around 1328, acquire around 1798, select around 1825, structural scoring around 1841, pack around 3040).

## The key representation fact

The engine stores a term-major lexical incidence structure (`lit_dict`, `lit_df`, `lit_postings`) and a positional representation selected as R0/P0/P1/P2. The positional representation is not merely an alternate serialization of the lexical postings: structural scoring uses per-document/per-namespace positional spans to assess position, field, segment, order/proximity and derived channels. A shared incidence ordinal is therefore a hypothesis, not an established replacement. Reverse document/namespace access and exact structural scoring must still be supplied.

The current `PosLayout` abstraction exposes occurrence lookup, span iteration/count, anatomy and document count (`pos_store.rs` around lines 209–214); it does not expose a general rank/select or arbitrary-region interface. R0 uses nested structures, P0 flattened storage, P1 selective spans, and P2 document/namespace streams. `pos_store::round_trip` validates logical span/occurrence records on its declared domain, not the entire E0–E5 pipeline.

## Information families

1. **Identity and source binding.** Internal document ordinal and external ID, text byte count, token count, attachment byte count and stale status. These support external-facing results, budgeting, eligibility/penalties and source correspondence; the exact dependency varies by path.
2. **Lexical incidence.** Channel dictionaries and term IDs; document-frequency values; posting document IDs and exact impact `f32` bits. These support term resolution, acquisition, ranking and stable candidate aggregation.
3. **Occurrence structure.** Namespace/document/term span organization; ordered `DensePos { field, pos, seg }` records; multiplicity and boundaries. These support structural relevance, proximity, channel derivation/interpretation and tie-resolving menu scores.
4. **Auxiliary semantic/state data.** Alias, morphology/stem and compound dictionaries/postings; helper records; temporal records; revision-group count; stale marker; ACQ/V3 configuration and optional entropy state. These are profile- and feature-dependent and must not be presumed active in every frozen profile.
5. **Execution state.** Query text and grouped alternatives, configuration, candidate scratch, query workspace, selected IDs, budgets and source bindings. Some are query-time inputs/scratch rather than retained index data; their lifetimes and deterministic ordering still affect the computational contract.

## Dependency interpretation

The machine-readable forward and reverse maps reconcile by stable IDs. They deliberately distinguish:

- **Logical requirement** from the present physical choice (e.g. exact term incidence is required; a nested `Vec<Vec<...>>` is not).
- **Stored value** from an access accelerator (e.g. stream restart/directory offsets can accelerate access while remaining derivable from the encoded stream).
- **Available information** from information accessible at acceptable cost (P2 retains encoded positions but can pay more navigation work).
- **Implementation use** from minimum-information proof (a field read by current code is not thereby proven irreducible).

## Exceptional paths

Unsupported profile/configuration combinations are part of the operation contract and must remain typed refusals. P2 `span_count` currently masks a stream-walk error as a count of zero, while `for_each_span` can return an error; this mismatch deserves an engineering follow-up before any representation becomes a correctness authority. No query workload in this IG-01 attempt tests corruption or unsupported-build refusal paths; the synthetic fixture only tests the explicitly listed round-trip corruption controls.

## Observation status

Static source dependencies: inspected. Synthetic round-trip/corruption detector: passed for the listed cases. Historical retained allocation/anatomy and mixed-workload counters: reported as historical observations with identity/population limits. New corpus/query comparative measurements: none usable. No field has been verified redundant, removed, or reconstructed under full native equivalence.
