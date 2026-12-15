# ATLAS-00 Exactness Coverage Map V01

**Scope:** directive §4 and §3 exactness controls, mapped to executed tests in `source-convergence`.
**Build route:** every run under `scripts/atlas_supervisor.py` with the lockfile and manifest digests verified from bytes first (Cargo.toml `ff9f54e1…`, Cargo.lock `d5b9e16…`, rustc 1.96.0 `ac68faa20`, matching the lineage). Logs are in `receipts/cargo-logs/`.

## Invocation ledger (campaign ledger, six supervised invocations)

| # | Features / target | Result | Wall (s) | Note |
|---|---|---|---|---|
| 1 | default, all targets (`cargo test`) | exit 101, build failed | 75.0 | `ig01m-longprose` needs `ig01m_instrument`, `idx_counters` |
| 2 | default, `--lib --tests` | exit 101, build failed | 11.4 | test harness of bin `idx_anatomy` needs `ig01m_instrument` |
| 3 | default, `--lib` + 4 named integration targets | exit 101, build failed | 38.1 | cargo builds all bins before integration tests |
| 4 | `ig01m_instrument`, `--lib` + 4 named integration targets | **exit 0**, 67 tests passed (58 lib + 9 integration) | 79.5 | |
| 5 | `ct1_ef,idx_p2_alchemist,idx_p2_quicksilver,ig01m_instrument`, `--lib` | exit 101, 10 type errors | 5.0 | `direct_runtime.rs:1435, 1743–1774`: `idx_p2_quicksilver` path does not compile; not a CV-arm feature |
| 6 | `--no-default-features --features ct1_ef,idx_p2_alchemist,ig01m_instrument`, `--lib` (the CV3 build set) | **exit 0**, 66 tests passed | 11.4 | |

All six invocations are retained. Four failures are charged, not discarded.

## Control coverage

| Directive control | Executed evidence | Status |
|---|---|---|
| Empty and singleton populations | `doc_id_ef::roundtrips_empty_singleton_zero_max_and_cross_word_values`, `handles_zero_width_dense_and_empty_universe`; `entropy_math::singleton_uniform_empty_and_small_corpus_are_neutral`; `osel::empty_and_zero_cap`, `single_and_boundary_sizes`; `pos_store::empty_span_round_trips` (passed in runs 4 and 6) | Covered |
| Ties | `osel::equal_scores_and_ties_across_boundary`, `osel::randomized_oracle_both_branches`, `osel::tier_boundaries_dominate_score` (runs 4 and 6) | Covered |
| Refusal behaviour | `pos_store::malformed_streams_are_rejected`, `offsets_beyond_u32_are_refused`, `field_outside_domain_is_rejected_at_encode`; `ig01m_persistence` rejections (population writer, independent verifier, source mismatch) (runs 4 and 6) | Covered |
| Malformed reachable representation | `doc_id_ef::malformed_descriptor_and_upper_population_fail_closed`, `rejects_duplicate_nonmonotone_and_out_of_universe_inputs`; `impact_codec::rejects_invalid_local_palette_reference_and_truncated_codes`, `rejects_invalid_global_palette_reference`, `rejects_mismatched_declared_lengths_and_exact_bit_boundaries`; `pos_store::varint_round_trip_and_malformed` (run 6) | Covered |
| Channel boundaries | `direct_runtime::ig01m_census_controls::ig01m_posting_export_preserves_channels_ids_gaps_df_and_exact_impact_bits` and `ig01m_stream_geometry_matches_independent_boundaries_and_preserves_duplicate_keys` (run 4) | **Partial**: no test isolates the five-channel boundary under the CV3 build set |
| External identity mapping | `doc_meta_for_external` exists in `direct_runtime.rs`. No test exercises external-to-internal mapping. The persistence test checks source-digest binding, which is a different property. | **Gap** |
| Allocator controls | `ig01m_allocator_positive_reallocation_free_and_allocation_free_controls` (run 4): positive control 1 allocation of 2,056 bytes, allocation-free 0 | Covered |
| Golden contract (7,120 checks) | Not run in this pass. It belongs to the bridge stage (gen-golden), not instrument qualification. | Deferred to bridge |

## Defects surfaced
1. `idx_p2_quicksilver` does not compile in the frozen tree (run 5). The CV arms did not use it, so this does not change the Convergence results, but the defect is real and recorded.
2. The default feature set does not build all targets. The Convergence binaries were built per arm with `--no-default-features` and specific feature sets (see `CV-EXECUTION-BINDING-V01.json`).
3. The primary-tree identity (`5040e206…`) and the common-tree identity (`b7011582…`) cannot be reproduced from file bytes by any recipe tested (`scripts/atlas_tree_identity.py`).

## Conclusion
Exactness controls executed and passing cover empty, singleton, ties, refusal and malformed-representation for the CV3 build set. External identity mapping has no test. Channel boundaries are only partially covered under the CV3 set. The golden contract is deferred to the bridge. These gaps keep ATLAS-00 below pass.
