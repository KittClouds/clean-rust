# ROB-02B Native Trace Contract v01 (Stage B0)

Status: read-only audit of the native W1-H / IDX-R0 implementation, performed under the ROB-02B directive (OWNER:GO). No native source file was modified. No native score, state, eligibility, admission or depth setting was changed. Classification of every observation follows the directive: measured, derived, reconstructed, unavailable, uncomputed. Unavailable information is recorded as unavailable, never as zero.

Native parent: W1-H (`gen-engine-scale-w1`), the adopted experimental parent (memory: `w1-h-experimental-parent`). Historical ROB-00A and ROB-00B flights used the same engine build path.

## 1. Applicable configuration (verified in code, not assumed)

| Parameter | Value | Source |
|---|---|---|
| Engine build | `GenEngine::build_v3(&passages, multi_field = true, V3Config::v3_ab())` | `gen-engine-scale-w1/src/bin/rob00a_census.rs:104`; `gen-engine-rob-00b/src/bin/rob00b_flight.rs:115` |
| Arm | V3-AB | `gen-engine-scale-w1/src/v3_math.rs:128-134` |
| Admission law | `Continuous { gamma: 0.25 }` (GAMMA) | `v3_math.rs:22`, `v3_math.rs:131` |
| Structural depth K_R | 24 | `v3_math.rs:132`, applied at `direct_runtime.rs:3399` (`pool_cands.truncate(v3.structural_depth)`) |
| Delivery | `V3Delivery::Original` (exactly `pack_direct_into`) | `v3_math.rs:133`; `direct_runtime.rs:3530` |
| Acquisition config | `AcqV01Config::gen_acq_v02()` (base `Gen`, Tier-2 `TIER2_V02`) | `v3_math.rs:107`; `acq_v01.rs:218-228` |
| Tier-2 backfill | `theta_df 0.25`, `k_target_min 24`, `min_visible_coverage 0.08`, `slot_cap 10` | `acq_v01.rs:123-135` |
| Pool policy (acquisition capacity K_A) | `CandidatePoolPolicy::ExactLimit(150)` | `rob00a_census.rs:14-22` (`CANDIDATE_LIMIT`) |
| Menu depth | 24 | `rob00a_census.rs:19` |
| Delivery budget | items 24, bytes 32,768, tokens 1,500 | `rob00a_census.rs:20` |
| Query group limit | `MAX_QUERY_GROUPS = 32` | `engine.rs:12` |

Result: the applicable configuration matches the historical ROB-00B settings (acquisition 150, depth 24, items 24, bytes 32,768, tokens 1,500). Tokens are charged as `normalized_cost` against `token_budget.unwrap_or(1500)` (`direct_runtime.rs:3092`).

Open item for the runtime trace: whether `ExactLimit(150)` binds on a given query is a per-query fact. The ROB-00B findings record that K_A bound on no query in the S01 population. That result is not yet established for the fresh ROB-02B population and must be measured.

## 2. Stage boundary map

| # | Stage | Native location | Observable through |
|---|---|---|---|
| 1 | Query preparation | `engine.rs:646` (intent parse); `direct_runtime.rs:1727`; refusals `direct_runtime.rs:2341-2344`, `engine.rs:692-695` | `QueryWorkspace` after `acquire_score`; `group_count()` (`pipeline.rs:504`) |
| 2 | Lexical touch | `direct_runtime.rs:2575` (`scratch.touched.push`); `engine.rs:794` (legacy path) | `touched_coverage_into` (`pipeline.rs:497`, `direct_runtime.rs:4497`) |
| 3 | Tier eligibility | `v3_build_pool` loop over touched, tier counters `direct_runtime.rs:3232`, `3322-3374`; `doc_tier` (`direct_runtime.rs:4487`) | `candidate_tiers_into` (`pipeline.rs:449`); `acq_counters` (`pipeline.rs:463`) |
| 4 | Acquisition admission (K_A) | `osel::select_exact_prefix` over eligible candidates, `direct_runtime.rs:3370-3390`; the admitted set is the first `min(E, K_A)` elements of the eligible set under the total order (`osel.rs:26-37`, `osel.rs:48-61`) | `v3_inventory_into` (`direct_runtime.rs:4397-4411`) returns the full eligible set E in the same total order (see correction in section 8); eligibility and admission counts in `S1cWorkCounters` (`direct_runtime.rs:272-300`) |
| 5 | Structural-depth admission (K_R) | `direct_runtime.rs:3399` | `pool_scored_slice` (`direct_runtime.rs:4454`); `candidate_snapshot_into` (`pipeline.rs:438`) |
| 6 | Structural scoring | `structural_score_one`, `direct_runtime.rs:1841`; finish at `direct_runtime.rs:3426` | `candidate_snapshot_into` returns (ext, score f64); score bits available via `to_bits()` |
| 7 | Menu construction | `select_menu_from_scored`, `direct_runtime.rs:2886`; pipeline `select_menu`, `pipeline.rs:508` | `selected_menu()` (`pipeline.rs:158`) |
| 8 | Packing | `pack_direct_into`, `direct_runtime.rs:3040`; pipeline `pack`, `pipeline.rs:580-624`; byte and token accounting `direct_runtime.rs:3047-3093` | `DirectPackSummary` (`direct_runtime.rs:103`); `used_bytes` (`direct_runtime.rs:3218`) |
| 9 | Actual delivery | `packed_ids` (`pipeline.rs:162`, `688`) | ext identities of delivered passages |

A post-scoring selector cannot recover evidence that was not scored. The boundary census therefore uses stages 2 to 9 as its ladder.

## 3. Observation inventory

Classes: **M** measured (read from native state through an existing accessor); **D** derived (computed by a read-only function of measured values); **R** reconstructed (recomputed outside the engine from the same inputs); **U** unavailable (no accessor exposes it); **N** uncomputed (available in principle but not computed by the current code path).

| Required observation | Class | Accessor or basis | Notes |
|---|---|---|---|
| Prepared query groups (group count) | M | `group_count()` `pipeline.rs:504` | Capped at 32 (`engine.rs:12`). |
| Prepared query tokens | R | Recomputed from the query text with the engine tokenizer | No accessor exports the token list. Per-token identities are not exposed. |
| Touched document identities | M | `touched_coverage_into` `pipeline.rs:497` | Returns `(ext, coverage f32)`. |
| Touched coverage value | M | Same | Coverage is `cov_weight.min(1.0)` at `direct_runtime.rs:3240`. |
| Tier eligibility per candidate | M | `candidate_tiers_into` `pipeline.rs:449` | Tier 1 or 2 for scored candidates. Tier of ineligible touched candidates: `doc_tier` `direct_runtime.rs:4487`. |
| Pre-cap eligible candidate identities (E) | M | `v3_inventory_into` (`direct_runtime.rs:4397`) returns all E eligible identities in the total order; `elig_cands` keeps every eligible tuple (`direct_runtime.rs:3364-3366`) | Verified on the S01 and P2 census rows (section 8). Read-only observation path, with an O(E log E) sort. |
| Acquisition-admitted set I_admitted | D | First `min(E, K_A)` entries of the inventory (total order) | Derived, not separately exported. Matches the admitted prefix that feeds structural scoring. |
| Acquisition-cap exclusions (D_KA) | D | Inventory entries at rank `≥ K_A` | Empty on S01 and P2 (no K_A binding; max E = 61 < 150). |
| Structural-depth exclusions D_KR = I_admitted minus C_scored | D | Derived from the inventory and the scored set `pipeline.rs:438` | Exact on all 232 census queries (section 8): scored set equals the first `min(E, K_A, K_R)` inventory ranks. Structural depth binds on 25 of 40 S01 queries and on no P2 query. |
| Eligibility exclusions (touched but not eligible) | D | Touched set (`touched_coverage_into`, `pipeline.rs:497`) minus inventory identities | Derived. S01: 1655 pairs. P2: 180 pairs. |
| Scored identities and score bits (C_scored) | M | `candidate_snapshot_into` `pipeline.rs:438` | Exact. |
| Structurally scored identities and ordered score bits | M | `candidate_snapshot_into` `pipeline.rs:438` (f64 score, `to_bits`) | Score bits are the exact representation used by the engine. |
| Winner strengths per group | M | `pool_features_into` `pipeline.rs:469` | Per-group f32 strength, bounded by `min(group_count, 32, stride)` (W1-H clamp, see W1 closure). |
| Native menus | M | `selected_menu()` `pipeline.rs:158` | Ext identities in menu order. |
| Delivered payload | M | `packed_ids()` `pipeline.rs:162` | Ext identities in delivery order. |
| Delivered bytes and token usage | M | `DirectPackSummary` `direct_runtime.rs:103`; `used_bytes` `direct_runtime.rs:3218` | Token usage is the normalized cost over `token_budget`. Per-item token counts are not exported. |
| Source passage identity | M | External id `ext_id` `direct_runtime.rs:4462`; `PassageRecord.id` `pack_eval.rs:27` | Passage-level only. |
| Passage metadata | M (metadata only) | `doc_meta_for_external` `direct_runtime.rs:1718` returns a 4-tuple `(usize, usize, usize, bool)`; the component meanings are not yet confirmed and must be read from the function body before use | Passage text is held by the caller, not the engine. |
| Attachment identity | U | `PassageRecord.attachment_bytes` `pack_eval.rs:31` | A size only. No attachment identity or content address exists in the engine. Size is never substituted for identity. |
| Field information | M | Occurrence field bit in winner positions (`pos_store.rs:14`, `winner_positions_into` `pipeline.rs:485`) | Fields are checked to be in {0, 1} at encode time (`pos_store.rs:16`). |
| Segment information | M | Occurrence segment in winner positions (`pos_store.rs:14`) | Per occurrence. |
| Existing positional observations (group, namespace, term id, occurrences) | M | `winner_positions_into` `pipeline.rs:485`; `doc_winner_positions` `direct_runtime.rs:4624` | V2 export. Term ids are internal; they are not source tokens. |
| Actual source occurrence addresses (token position within passage) | M | Occurrence `position` in winner positions | Passage-relative token positions. |
| Source byte offsets of occurrences | U | Span byte offsets (`pos_store.rs:9`) are internal index encoding, not source text offsets | No accessor maps an occurrence to a byte or character span in the source passage text. |
| Typed refusals | M | `EmptyQuery`, `QueryTooLarge` (`direct_runtime.rs:2341-2344`, `engine.rs:692-695`); `EntropyArmUnsupported`, `NonContinuousAdmissionUnsupported`, `NegativeOrNonFiniteCoherenceWeight`, `ProximityDecayUnsupported`, `StaleFactorOutsideUnitInterval`, `PassiveBonusUnsupported` (`direct_runtime.rs:2147-2168`) | Refusals are configuration or query rejections, not relevance judgments. |
| Truncation conditions | D | Menu shorter than items, or byte or token budget reached in `pack_direct_into` | Truncation is derived from `DirectPackSummary`; the reason (bytes or tokens or items) must be read from the summary and is not otherwise typed. |
| Validity window | M | `validity_from_ms`, `validity_to_ms` `pack_eval.rs:33-35` | Metadata. Applied only under the metadata profiles (`profile.rs`, mechanism `M06_1Validity`, enabled by the GEN+META, QPS+META and POOLED+META profiles). |
| Revision group | M | `revision_group` `pack_eval.rs:37` | Metadata. Used as a stale or revision cue under the profiles that enable `M06_2StaleText`. |
| Predicate or relationship observations | U | The native engine has no relationship predicate observation | ROB-02B typed observations are external, grounded, and not part of native state. |
| Native stage counters (eligibility, admission, depth, scored) | M | `S1cWorkCounters` `direct_runtime.rs:272-300` (behind feature flag `s1c_counters`); `acq_counters` `pipeline.rs:463` | Feature-gated counters are measurement instruments, not decisions. |
| Operation counts (resource) | M | `s1w_counters`, `s1c_counters`, `osel_counters`, `w1_counters` (`pipeline.rs:99-150`, `942`) | Operation counts, not latency. |

## 4. What the native observability does not support

1. Byte-level source addresses of occurrences. Only passage-relative token positions are measured.
2. Attachment identity. Only an attachment size scalar exists.
3. Per-token identities of the prepared query.
4. Relationship predicates of any kind.

(Item formerly listed here, pre-cap eligible identities, is available through the inventory accessor; see section 8.)

Each of these must be either supplied by an external, grounded observation or recorded as unavailable in the acquisition experiments. None may be filled with zero.

## 5. Isolation of the measurement path

- All accessors listed above are read-only. They read workspace state after each stage and do not write to it. The existing ROB-00A parity subcommand (`rob00a_census parity`) compares observation-off against observation-on and must return identical results. It is the first gate for any new accessor.
- Any new diagnostic accessor is out of scope for B0. If one becomes necessary (for example, pre-cap eligible identities), it goes in an isolated build with fresh build provenance and is subject to the observation-off/on parity gate before use.
- The historical golden set (7,120 digests) matched on an isolated build in ROB-00B (`ROB00B_FINDINGS_V01.md`, section 0, item 1). B0 did not rerun it; this is a verification step for B3.

## 6. Source hashes at audit time (SHA-256)

| File | SHA-256 |
|---|---|
| `gen-engine-scale-w1/src/direct_runtime.rs` | `05f0eeac99c012dd3359d56bf7d27d79d4aacd681080454972951faf541b2d1d` |
| `gen-engine-scale-w1/src/pipeline.rs` | `c64c26c3aab9c035c1882b842cd877e9f5cb61557bc9ea41e9d5ce481f6e9f72` |
| `gen-engine-scale-w1/src/engine.rs` | `6a20713208505962682120a418804324ba641fb00571f745c52409a34319381a` |
| `gen-engine-scale-w1/src/v3_math.rs` | `1fbf4e002c125eaf8807e4a70ffb0c68c903642c6a33ec67f8ff62cc9051fd6f` |
| `gen-engine-scale-w1/src/acq_v01.rs` | `1d5430caf9d4d01ea3dcdf165aed41a7f5b326c15c8bd35e144532e3f12074ad` |
| `gen-engine-scale-w1/src/profile.rs` | `79b980ff165396d0c3beef02617f588b917ba200135fcb8b74bae7b78d39892a` |
| `gen-engine-scale-w1/src/pack_eval.rs` | `80a9e12c38d2e2b9c3b281ec2c4a51566333aaa4210cf89f754291c90330aff6` |
| `gen-engine-scale-w1/src/bin/rob00a_census.rs` | `dce9baa2e946bb9e5a7006091fccc205f05eed23c393c983aad6f4e17d98557c` |

## 7. Stage B0 disposition

- Native configuration verified and matches the historical ROB-00B settings.
- Observation inventory complete for the directive's list. Unavailable items are named (byte-level occurrence addresses, attachment identity, query tokens, relationship predicates).
- The stage-boundary ladder is mapped to code, with the inventory correction in section 8.
- No native modification. The only executed work is the read-only check of existing census rows (section 8), which runs no new native query.

## 8. Correction: the inventory accessor and the pre-cap population (2026-12-03)

The first version of this contract stated that pre-cap eligible identities were unavailable. That was wrong, and the stage map had not made the accessor's exact scope clear. The corrected reading, checked in code and on existing data, is as follows.

**Code evidence.** `v3_inventory_into` (`direct_runtime.rs:4397-4411`) clones `scratch.elig_cands`, sorts it under the admission total order, and returns every external id. `elig_cands` is not truncated by admission: the comment at `direct_runtime.rs:3364-3366` states that it "keeps every eligible tuple" and that only the admitted prefix is ordered on the retrieval path. The inventory is therefore the full eligible set E, not the admitted set. This is the reverse of the characterization in the directive's correction, where the inventory was described as post-admission and pre-depth. The admitted set is recovered as the first `min(E, K_A)` inventory entries. This works because `continuous_cmp` and `tiered_cmp` are strict total orders (score, then internal document id; tier first for Tiered), so the full sort and the prefix sort agree (`osel.rs:26-37`, `osel.rs:39-61`).

**Data evidence.** The ROB-00A census rows (`gen-v4-rob-00a/raw/s01_census_rows_v2.json`, `p2_census_rows_v2.json`) export `inventory_rank` per (world, query, passage) pair, which is the output of `v3_inventory_into`, together with `scored` and `touched`. Over all 232 queries (S01: 40; P2: 192):

- Inventory ranks are exactly 0 to E−1 in every query, so the inventory is contiguous.
- The scored set equals the inventory ranks `0 … min(E, 150, 24) − 1` in every query. D_KR is therefore reconstructed exactly with no failures.
- Acquisition capacity (K_A = 150) never binds: maximum E is 61 on S01 and 4 on P2.
- Structural depth (K_R = 24) binds on 25 of 40 S01 queries and on no P2 query.
- Touched but not eligible: 1655 pairs on S01, 180 on P2.
- Parity between observation-on and observation-off runs: 0 mismatches on S01 (40 queries), P2 (192 queries) and P2B (192 queries), as recorded in `s01_parity_v2.json`, `p2_parity_v2.json`, `p2b_parity.json`.

**Consequences.**

1. Pre-cap eligible identities are available as M. Eligibility exclusions and acquisition-cap exclusions are separable: eligibility = touched minus E; acquisition cap = inventory ranks at or beyond K_A.
2. The combined "eligibility and acquisition unresolved" category is not needed for the current populations.
3. The reconstruction is validated on these populations only. Where K_A binds, the prefix rule rests on the total order and on the code comment, not yet on a measured binding case. ROB-02B must include a measured binding case before relying on it (for example, a world with E > 150 or a reduced K_A replay within the frozen engine, if the census permits it).
4. The inventory is a full O(E log E) sort. It is an observation-path cost and must be charged as such in resource accounting.
5. The inventory must be read before the next query runs on the same workspace, because it reads per-query scratch state.
