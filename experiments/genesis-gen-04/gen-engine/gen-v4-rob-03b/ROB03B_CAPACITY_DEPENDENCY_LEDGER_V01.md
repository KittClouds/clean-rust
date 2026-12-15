# ROB-03B Stage B0: capacity dependency ledger (V01)

Source audited: parent crate `experiments/genesis-gen-04/gen-engine-scale-w1` (W1-H parent built with `--features w1_active`; `direct_runtime.rs`, `v3_math.rs`, `pipeline.rs`, `engine.rs`, `pos_store.rs`). Line numbers refer to the parent source as hashed in the B0 receipt. The width-dependent constant is `MAX_GROUPS = 32` (`direct_runtime.rs:46`); there are 98 references to it in `direct_runtime.rs` and none in `pipeline.rs` or `pos_store.rs`. The legacy `engine.rs` path carries its own `MAX_QUERY_GROUPS = 32` (`engine.rs:12`).

Classes: **W** width-independent already; **R** representation change required; **B** boundary/constant change only; **O** observation-contract change; **U** unsupported and explicitly isolated.

| # | Responsibility | Sites (parent) | Assumes | Class | Disposition in candidate |
|---|---|---|---|---|---|
| 1 | Raw-token refusal | `direct_runtime.rs:2343` (`raw_toks.len() > MAX_GROUPS`, `QueryTooLarge`) | 32 raw tokens | B | Replaced by a process-global configured input limit (default 128, must be ≤ `MAX_GROUPS`). Refusal string unchanged. |
| 2 | Legacy refusal and path | `engine.rs:12, 694` (`MAX_QUERY_GROUPS`), u64 masks at `engine.rs:896–1296` | 32 groups, u64 | U | Not on the GenEngine path (`pipeline.rs` drives `DenseIndex`). Left unchanged at 32; the candidate's refusal and observations never reach it. |
| 3 | Query preparation spans and components | `direct_runtime.rs:1441, 1455` (`n_spans < MAX_GROUPS`, `n_comp >= MAX_GROUPS`) | group-count bound | B | Bound follows `MAX_GROUPS` (128). Cannot bind below 128 raw tokens. |
| 4 | Group identity bits (posting masks) | `1888` (`gmask = 1_u64 << g`), `1911` (`fmask`), `1928, 1940` (proximity), `2052` (segment mask), `by_field`/`fpg` tuples at `444–445` | 64 bits | **R** | `u128` masks. Group 64 under u64 aliases group 0 in release builds (shift counts ≥ width are masked), silently. |
| 5 | Matching-group helpers | `ordered_frac_slice` (`5281–5296`), `exact_phrase_slice` (`5311`) | u64 | **R** | `u128`. |
| 6 | Selection witness masks | `v3_group_mask` (`3515–3522`), `sel_masks` (`3596, 3729`), `v3_final_masks` (`479, 3842`) | u64 | **R** | `u128`. |
| 7 | Weighted Jaccard | `v3_math.rs:341–346` (`a, b: u64`, `take(64)`) | 64 groups | **R** | `u128`, `take(128)`. Only caller is `direct_runtime.rs`. |
| 8 | Fixed winner arrays | `565–569, 577, 583–585` (`n_docs × MAX_GROUPS`), `w1_fit` (`4985–4995`) | stride 32 | W (addressing) / resource | Under `w1_active` compact queries address by prepared width (`w1_begin`, `4966–4971`). Fallback (additive) queries and fixed builds use stride `MAX_GROUPS`, so the fallback allocation grows with `MAX_GROUPS`. Resource consequence measured in B2. |
| 9 | Compact descriptor ordinal | `winners_ord: Vec<u8>`, `write_winner` (`~3600–5000`), `MAX_EXPANSIONS = 10` (`49–51`) | u8 | **W** | The ordinal stores an expansion position (k+1), not a group index. It is width-independent. The compile-time assertion covers it. |
| 10 | Group coordinate in compact decode | `dec_row(slot, g)` (`5123–5140`), `kind_at/qual_at(slot, g)` (`4683–4712`) | explicit g | **W** in production | Production decode uses the explicit group coordinate. The `slot % MAX_GROUPS` form appears only in shadow/defect code and tests. Defect controls `w1_defect_rem` and `w1_defect_off` are retained. |
| 11 | Group counters | `cnt = [0_u16; MAX_GROUPS]` (`1922`) | u16 counts | **W** | Per-document per-group occurrence counts; u16 is wider than any document can produce at these postings. |
| 12 | Span and coherence traversal | `for g in 0..group_count` loops (`1922–1950`, `2052`) | cost O(g · fpg) | **R** (through row 4) | Correct after mask widening; cost grows with width (measured in B2). |
| 13 | Per-query arrays | `g_items`, `g_rarities`, `g_rnorm`, `g_rvis`, `ent_*`, `pack_*`, `menu_*`, `v3_wg`, `v3_final_cur` (all `[_; MAX_GROUPS]`) | 32 slots | **W** | Stack/array sizes only. Behaviour bounded by `group_count`. |
| 14 | Entropy arms | `ent_rpci`, `ent_e`, `ent_rep` (`487–489, 630–632`) | 32 | **U** (not exercised) | Entropy arms are not in the ROB-03B primary profile. Arrays widen with the constant. No entropy-at-width claim is made. |
| 15 | Public observation accessors | `doc_winners_scores` (`4606–4620`), `doc_winner_positions` (`4635`), `winner_positions_into` (`pipeline.rs:485`) | clamp `min(g, 32, stride)` | **O** | Clamp becomes `min(g, 128, stride)`. The out-of-contract request returns `stride` entries (W1-H accepted behaviour), not stale tails. |
| 16 | Menu and packing | `pack_menu_max_g`, `pack_cur_g`, `menu_cur_g`, `menu_pool_max_g` (`596–603`) | 32 | **W** | Sized by constant; no width-dependent logic. |
| 17 | Workspace reuse and stale rows | `w1_begin`, `w1_size`, `winners_score` high-water (`4966–5000`) | stride history | **W** (verified in W1 closure) | High-water ratchet (H) retained. Width transitions are tested in B1. |
| 18 | Serialization and index identity | `pos_store.rs`, `pipeline.rs` contain no `MAX_GROUPS` references | none | **W** | Index layout is independent of query width. Verified by absence of the constant outside `direct_runtime.rs`. |
| 19 | Telemetry width fields | `s1c.trav_active_width`, `W1Counters` | u64 | **W** | Counts only. |
| 20 | Existing tests | `pipeline.rs:1018–1076` (fixed-width contract expects 32-row), `direct_runtime.rs` tests with `MAX_GROUPS` | 32 | **B** | Expectations for the fixed-width contract change to 128. Documented in the candidate test log. |

## Integer-domain check (directive requirement: "do not widen integer types indiscriminately")

- Group index: `usize` everywhere (`0..group_count`). Widening required only for masks (rows 4–7).
- Expansion index: `k` into `MAX_EXPANSIONS = 10`; `additive: u16` covers it (`GroupItems.additive`). Unchanged.
- Ordinal: `u8`, holds `k+1 ≤ 10`. Unchanged.
- Counts `cnt: u16`. Unchanged.
- Document index: `u32` in `DensePos`/`by_field` tuples. Unchanged.

## Silent-aliasing hazard (directive section 7.2)

In release builds a shift by a count ≥ 64 on `u64` is masked to `count & 63`. Group 64 therefore sets bit 0 and aliases group 0. The current `MAX_GROUPS = 32` never reaches the hazard; any widening that changes only the constant would have produced silent corruption at group 64 and above. Rows 4–7 are the sites that carry the hazard.

## Responsibility matrix summary

- Already width-independent: rows 8 (under `w1_active` compact addressing), 9, 10, 11, 13, 16–19.
- Requires representation change: rows 4–7 (u128 masks).
- Requires boundary-check change: rows 1, 3, 20.
- Requires observation-contract change: row 15.
- Unsupported and explicitly isolated: rows 2 (legacy path), 14 (entropy arms).
