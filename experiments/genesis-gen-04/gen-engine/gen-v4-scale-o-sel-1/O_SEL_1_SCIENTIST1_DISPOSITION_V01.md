# O-SEL-1 Scientist 1 disposition (V01)

**Status:** decision record only. No promotion. Stop for Scientist 2 concurrence and a new OWNER:GO.
**Reviewed artifacts:** `O_SEL_1_FINDINGS_V01.md`, `O_SEL_1_SELECTION_PROOF_V01.md`, `O_SEL_1_TIMING_RESULTS_V01.json`, `O_SEL_1_PREFIX_PARITY_V01.json`, `O_SEL_1_OBSERVATION_PARITY_V01.json`, `O_SEL_1_CERTIFICATE_PARITY_V01.json`, `O_SEL_1_ALLOCATION_RESULTS_V01.json`, `O_SEL_1_RECEIPT_V01.json`.

## Disposition

1. **Scope.** O-SEL-1 accepted within its measured exact-selection and performance scope.
2. **Observation policy: keep lazy.** Preserve the immutable observation API (`v3_inventory_into(&self, &DenseScratch, &mut Vec<u64>)`) and complete ranked inventory semantics. Full-inventory materialization is an explicitly requested diagnostic cost. No per-query caching without a separate measured workload justification.
3. **Performance.**
   - Accept the resolved improvements on 10K moderate (21.2%) and 10K ubiquitous (20.0%).
   - Preserve 10K mixed as **marginal** (5.3% median; one repeat negative).
   - Preserve 10K rare as **inconclusive**, with possible regression (-26.8% median; candidate spread 49%).
   - Preserve 100K mixed as **no resolvable improvement**.
4. **Outstanding accounting boundaries (recorded, not closed):**
   - *Retained-workspace accounting.* The candidate retains all eligible tuples in `elig_cands` (12 bytes per document reserved) in place of the removed `v3_inventory` (4 bytes per document). The logical net change is +8 bytes per document reserved: about 80 KB at 10K documents and about 800 KB at 100K. Measured as logical reserved capacity only; not measured as resident memory.
   - *Full menu and delivery verification.* Parity covers the retrieval snapshot, packed identifiers and menu length. Full menu and delivery verification beyond those digests is not performed and remains a boundary.
5. **Next mechanism (recommendation).** MinimumDF-fold as the next isolated experimental mechanism. It must consume final group winners, not transient winners, and require shadow equivalence against `min_df_ratio` before any authoritative use.

## Not authorized

- Per-query caching implementation.
- MinimumDF-fold implementation (pending Scientist 2 concurrence and a new OWNER:GO).
- Any subsequent optimization, automatic promotion, or canonical integration.

## Pending

- Scientist 2 concurrence on O-SEL-1 and this disposition.
- New OWNER:GO before any next flight.
