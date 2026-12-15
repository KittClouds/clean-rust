# GENESIS Camp IV · IG-01 Scientific Closeout V01

**Disposition:** IV-G0 `PASS_BOUNDED`; IV-G1 `OPEN_UNRESOLVED`.

**Authority boundary:** Owner GO authorized IV-G0/IV-G1 investigation and one-pass developmental diagnostics. This closeout does not launch IV-G2 or any subsequent Camp IV gate, authorize a codec, promote a reference, or change production.

## Findings

### 1. What GENESIS currently retains

At source level, `DenseIndex` retains per-document source identity and size/state metadata; per-channel term dictionaries, DF and term-major postings; positional records in one selected layout; alias, morphology/stem and compound structures; helper and temporal records; revision/stale state; profile/configuration state; and query-local scratch at execution. Historical P2 accounting reports 124,934,786 modeled bytes, 124,934,874 measured live bytes and 22,572,520 bytes aggregate capacity slack for the historical 100K mixed reference. These are not current-checkout measurements; the 88-byte residual is unexplained.

### 2. What operations consume

The dependency atlas shows acquisition requires exact channel identity, dictionary resolution, postings, impact values, profile weights and DF/statistics. Structural scoring consumes ordered positional occurrences with field, segment, position and multiplicity. Menu selection can additionally consume helper, stale, temporal, revision and document metadata. Packing consumes ordered menu identity, source mapping and item/byte/token costs. Typed refusal/completion behavior is part of the computational output, not an incidental wrapper detail.

### 3. What appears logically necessary

For the declared profile, term identity/incidence and exact score contributions, sufficient statistics, positional order/multiplicity, field/segment boundaries, source identity, profile state and budget semantics are logically required either directly or through an exact equivalent. The current physical layout (nested vectors, flat CSR, span codec or stream) is not itself logically required. No complete alternative encoding or reconstruction has been demonstrated in this flight.

### 4. What may be reconstructed

The tested P0–P2 decoders reproduce declared logical positional records on bounded round-trip populations. The synthetic test passed five spans/15 occurrences and detected seven specific injected corruptions. This establishes bounded decode/detector behavior, not all-query parity. Term dictionaries, DF, channels, source identity and region statistics might be rebuilt from fully bound source records and a frozen analyzer, but that route was not qualified. No field is declared globally reconstructible or redundant.

### 5. Which costs are demonstrably avoidable

Historical slack is measurable: 21,124,560 bytes within P2 posting capacity and 22,572,520 bytes aggregate slack. The former is included in the latter. This identifies a credible exact-capacity experiment; it does not demonstrate a current build can safely reclaim those bytes without changing allocation/lifecycle tradeoffs. Historical compressed layouts reduce retained allocation, but construction peaks remain large. No successor savings were executed here.

### 6. What remains unresolved

No current distribution census or durable query observations were obtained. The R0 × LONGPROSE process completed the planned 36-query loop but failed to persist its result due to Windows path error 123; its counters, per-query outputs and timings are unavailable. Since the frozen contract permits one pass and dependent comparison requires a persisted R0 baseline, the other seven arms were not started. This leaves P2 LONGPROSE access causality unresolved. Historical mixed-workload counters do not establish the LONGPROSE cause. Also unresolved: impact-bit patterns, posting gaps/density, exact access/allocation costs, current allocation anatomy, source reconstruction sufficiency and non-additive geometry statistics.

### 7. What the evidence justifies next

The next bounded scientific question is IV-G2: measure P2 navigation directly on the historical LONGPROSE workload, validate final output persistence before execution, and distinguish header traversal, repeated lookup, decode and allocation work with exact parity checks. The proposed contract is a handoff, not authority to execute. A separate, later exact-capacity build experiment is also justified by historical slack, but it belongs to IV-G3.

### 8. Gate status

- **IV-G0 Foundation — `PASS_BOUNDED`:** bounded references, exact observed source selection, supported-domain distinctions and E0–E5 obligations documented. Historical binary identities remain unresolved.
- **IV-G1 Anatomy — `OPEN_UNRESOLVED`:** source-level forward/reverse dependency maps and historical physical anatomy are complete within available evidence. Dynamic current distribution/access measurements were not obtained; no positive qualification is awarded for those unobserved responsibilities.
- **IV-G2 through IV-G8:** not executed. IV-G2 contract proposed only.

## Preservation and registration

GEN-04 parent source, the observed 42-file RG01 selection and the 13 frozen standalone kernel modules were not modified. All new artifacts are proposed research evidence with metadata-only retention and AI-only review. Registration does not promote or independently verify them. The output-path failure remains its own failed attempt.

## Bottom line

IG-01 maps the information and operations that any future representation must preserve, and identifies credible but conditional savings hypotheses. It does **not** establish a minimum representation, a successful P2 rescue, or a current-checkout compression advantage. That is the correct boundary for this expedition.
