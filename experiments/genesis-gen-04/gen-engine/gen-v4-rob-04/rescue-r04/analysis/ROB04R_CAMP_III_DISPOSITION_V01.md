# ROB-04R · Camp III Developmental Mainline · Final Disposition V01

Owner disposition (recorded): `ACCEPT_GEOMETRY_RESCUE__CLOSE_CAMP_III_DEVELOPMENTAL_MAINLINE__PRESERVE_RESIDUALS__NO_PROMOTION`

Status: **Camp III developmental experimental mainline closed.** Developmental and mechanical only. No independent semantic or confirmatory qualification is claimed. Stage 7 remains deferred and outstanding.

## 1. Accepted findings

- Four-arm developmental experiment completed within the 384-invocation envelope (G00, G01, G10, G11; 96 invocations each; no retries).
- RG01 reference reproduction passed (G00 reproduces RG01 Pass A, B and C delivery identities on 96/96 queries and Pass C stage fields on 96/96).
- Geometry produced positive mechanical delivery results with documented regressions (G10 and G11: 62 and 63 fully delivered against G00 at 50; 4 and 3 historical successes lost respectively).
- Capacity adjustment produced a smaller positive result (G01: 53 fully delivered, no historical successes lost).
- Eligibility, structural selection and delivery residuals are preserved as observed.

## 2. Documentary corrections

- `../../census-w1h32/outputs/CENSUS_CLOSEOUT_V01_CORRECTION_02.md`: delivery-stage counts (18 evaluations, 19 covering-window instances, 18 missing instances, 17 unique missing pairs) and shared-window roots (7).
- `ROB04R_CLOSEOUT_ADDENDUM_01.md`: (1) three historical eligibility losses leave the eligibility boundary under 128 tokens, but only `pep0582-N2` f1 becomes fully delivered; (2) `arxiv-2310.11511-N3` f2 was already a delivery loss under G00, so its structural exclusion under G10 and G11 is residual migration and not a new historical success lost; (3) depth-cap pressure existed under both geometries (19 of 96 queries at 256 tokens, 41 of 96 at 128 tokens); (4) the synthetic smoke test was not run and is recorded as a procedural deviation, not a pass; (5) whether the budget change also changes the packer's normalised objective remains uncertain.

## 3. Procedural deviation

The synthetic smoke validation named in the contract (§5) was not run. It is recorded as a deviation. It is not described as passed. The G00 reference-integrity checks are a separate check and do not substitute for it.

## 4. Research inheritance (research questions, not approved implementation changes)

1. **Geometry-dependent information accessibility.** Whether window geometry changes which evidence is reachable at all, through document frequency, term coverage and eligibility (observed here as eligibility swaps).
2. **Separation of indexing and delivery granularity.** Whether the granularity used for retrieval and the granularity used for delivery can be chosen independently.
3. **Hierarchical source representations.** Whether multi-scale representations recover evidence that neither single geometry delivers.
4. **Eligibility sensitivity.** The tier-1 threshold behaviour (min-df ratio and visible coverage), which these experiments could not observe directly.
5. **Structural allocation pressure.** The depth-cap binding (19 to 41 of 96 queries) and its effect on which eligible candidates are selected.
6. **Cross-window evidence completeness.** The partial and missing delivery of multi-window spans under both geometries.
7. **Physical representation economics.** The index size, build time and delivered-token trade-offs measured here as single unisolated runs.
8. **Menu-constrained evidence opportunity.** The gap between native delivery and the offline oracle bound (18 quote-forms at 256 tokens; 3 to 4 at 128 tokens), which is an upper bound and not a policy.

## 5. Preserved residuals

- Eligibility: nine losses per arm, with set changes under 128 tokens (three leave, three enter, one fully recovered).
- Structural selection: one loss under 256 tokens; three under 128 tokens (`arxiv-2310.11511-N1` f1 and `arxiv-2310.11511-N3` f2, plus the one already present).
- Delivery: 18 (G00), 15 (G01), 4 (G10), 3 (G11), with partially delivered multi-window spans under 128 tokens.
- Normalised-objective uncertainty under the budget change.
- Unavailable observations: min-df ratio, visible coverage, packing objective terms, structural rank, per-window packing order.

## 6. Authority boundaries (preserved)

- RG01 frozen. The scientific parent `gen-engine-scale-w1` is unmodified.
- `genesis-core` frozen. No promotion of any candidate.
- No B1 audit, no V04, no NAMR revival, no protected evaluation, no new optimisation flight, no production modification.
- G1, G2 and G3 remain unpassed.
- Stage 7 semantic assessment and the independent audit responsibilities remain outstanding and explicitly preserved.
- Camp IV is not launched under this directive.

## 7. Closure

The Camp III developmental experimental mainline is closed. The experiment is not rerun. No further owner clarification or intermediate approval is required for this disposition. This record is registered under proposed authority.
