# ROB-02A port contract · v0.1.0

## Frozen reference

This crate ports the frozen ROB-02A staged witness operator. It does not revise its
epistemic contract or establish a new scientific result.

| Reference | SHA-256 |
|---|---|
| `gen-v4-rob-02a/analysis/rob02a_operator.py` | `c84d4521fdd5f392ee1c1e2b63687000e971ad4fb35766b66a9423092c11136f` |
| `gen-v4-rob-01br/analysis/rob01br_validator.py` | `1a149bad5e51eda36b2c8139350c72c81358cda29da19e77486345f976077cb3` |
| `gen-v4-rob-01br/inputs/rob01br_contracts_R1.json` | `9c822c99b7cef6918956e7f2f094502abac55cce57533c1957000ebdc1b68cdf` |
| Frozen ROB-02A instrument used by conformance test | `4cabf4490e5c28c4c52d044d9b0261eec518b908f56dd14e9c112066b1452773` |

The authority contract file is copied as contract metadata to
`crates/genesis-verify/data/authority-contracts-r1.json`; its hash matches the frozen
ROB-01B-R input above. The conformance test reads the original instrument in place and
does not copy its rows or witness payloads into this crate.

## API stages

1. `genesis-binding::verify_source_binding` resolves the exact source revision, digest and UTF-8
   byte coordinates. A pass establishes that the referenced span exists in that revision. It does
   not establish that the span entails an assertion.
2. `genesis-verify::evaluate_witness` locally assesses one supplied typed observation using the
   original ordered checks and first-failure reason precedence. `Support` and `Oppose` mean
   compatible with the query contract, not true, extracted correctly, complete, or authoritative.
3. `genesis-verify::reduce_witness_bundle` separately accumulates same-binding polarities and the
   frozen revision-disagreement condition. It returns local assessments plus binding-level
   verdicts, contributing witness IDs, and revision IDs.
4. `genesis-selection::experimental::select_binding_aware_bundle` is a separate experimental
   candidate allocator. Its reservation utility and native integration benefit are unqualified;
   it is not part of the default verifier.

`TypedObservation` preserves operand identity, source entity-kind labels, operand-specific
granularity, known versus unknown order, and one or more source bindings separately. The caller
must resolve each binding independently. Canonical registry IDs do not prove referent equivalence.
`authority_tier` is metadata and does not itself satisfy domain authority. The separate frozen
`DomainAuthority` contracts validate PyPI normalized names, Unicode
property aliases, and RFC UUID representations. `same_entity` cannot bear under this contract;
`canonical_key_equivalence` uses the restricted ROB-01B-R validator. Negated canonical equivalence
that the validator cannot establish remains unresolved. Integrity hashes, review state, domain
authority, and governing authority remain separate concepts.

## Frozen behavior and explicit boundary

- The supported predicate vocabulary is closed. Unknown predicates remain unresolved or
  mismatched; they are never mapped to a supported predicate.
- Ordered operands stay ordered for directional predicates. Reversal is not interpreted as
  negation. The two symmetric predicates retain their frozen symmetric behavior.
- Hypothetical evidence is not asserted evidence. The current port fails closed for quoted
  modality; quoted behavior was not added to the frozen reference.
- Revision ambiguity is represented as `UNRESOLVED` with reason `RevisionAmbiguous`, matching the
  frozen contract. The bundle reducer identifies the contributing witnesses and revisions; it is
  not a local single-witness result.
- That state is produced only by the frozen conjunction: same query-variable binding, usable
  evidence and scope, opposite polarity across revisions, and no exact revision selected by
  the query. A differing revision alone is insufficient.
- No source text, parsed document, extracted mention, or model output is embedded in this crate.

The H6 ablation was instrument-specific, not a general proof of independent responsibilities.
Individual false-bearing reductions summed to 348; the combined reduction was 340 (interaction
−8, indicating overlap). Exact state-and-reason interaction was +56: scope × evidence contributed
+48 as the structural revision-ambiguity conjunction, while remaining higher-order interactions
contributed +8, including combinations required for eight explicit-denial witnesses. Preserve the
frozen ordered checks and reason precedence; do not parallelize or reorder them based on aggregate
near-additivity.
See `experiments/genesis-gen-04/gen-engine/gen-v4-rob-02a/ROB02A_H6_ABLATION_RESULTS_V01.md`
for the bounded finding and its limitations.

## Conformance evidence

`cargo test -p genesis-verify --offline` compares the Rust state and reason with every frozen
reference row: 1,209 development plus 1,233 audit witnesses (2,442 total). The test passed
without modifying the source instrument, reference operator, or expected results. This is
decision parity on that frozen instrument, not independent semantic qualification, production
readiness, or a claim that the operator is ground truth.

