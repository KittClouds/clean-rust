# SPECTRAL-ASSUMPTIONS-LEDGER · FIREFLY X (`SBP-08 Stage E7`)

## Explicit Assumptions & 12 Non-Negligible Cautions

1. Do not conflate spectral value H(Delta_S(q)) with Shannon entropy, runtime packet traffic, memory state, or physical energy.
2. All Theorem 1.1 / Prop 5.2 identities require explicit base field (R or F2) and static Euclidean coordinates.
3. Disjoint-pair triangle Delta_AB x Delta_BC x Delta_CA (3*log2 q) is a DIFFERENT mathematical target from shared Delta_ABC (1.5*log2 q), not a fair baseline.
4. Collinear interior point addition gives 0 spectral increment while incurring nonzero actual copy hops, headers, and buffer bytes.
5. For general common-label tensors without proved point-equality, H(T') - H(T) <= increment*log2(q) is ONLY an upper bound.
6. Naive averaged flattening / cut-rank ignores Euclidean geometry (e.g., 1.5 bits vs 6.0 bits on 3-4-5 triangle).
7. Factor product Delta_AB(q) x Delta_BC(r) models distinct independent relations, NOT shared 3-way Delta_ABC(q).
8. Local-linear restriction certificates assume exact basis agreement without hidden correlations; dynamic/noisy settings have NO assigned H.
9. Label acquisition, initial placement, header bytes, cache memory, and schedule latencies must be billed explicitly in Ledger 2 (no free broadcast).
10. Conflicting versions, reassignments, and unseen invalidations return SPECTRAL_PRICE_NOT_ESTABLISHED.
11. Idealized spectral lower bounds never guarantee dynamic composition safety or authority correctness (Ledger 3).
12. OpenAI preprint (Nov 24, 2026) proofs were NOT independently audited; constructions here serve purely as exploratory formal bounds.

## Exact Field Basis Enumeration Verification (`R` and `F2`)

| Field | q | Shape | Nonzeros | Exact Match |
| --- | ---: | --- | ---: | --- |
| `R` | 2 | `[2, 2, 2]` | 2 | True |
| `R` | 4 | `[4, 4, 4]` | 4 | True |
| `R` | 8 | `[8, 8, 8]` | 8 | True |
| `F2` | 2 | `[2, 2, 2]` | 2 | True |
| `F2` | 4 | `[4, 4, 4]` | 4 | True |
| `F2` | 8 | `[8, 8, 8]` | 8 | True |
