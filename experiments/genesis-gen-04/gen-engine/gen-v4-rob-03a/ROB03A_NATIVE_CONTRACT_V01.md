# ROB-03A Native Contract v01 (Stage A0)

Status: read-only audit of the native W1-H / IDX-R0 parent (`gen-engine-scale-w1`), under the ROB-03A directive (OWNER:GO). No native source file was modified. Source hashes at audit time and after the run are identical (`receipts/native_sources_sha256_after_run.txt`, matching the ROB-02B B0 receipt). The only native-crate addition is a new diagnostic harness, `src/bin/rob03a_run.rs`, which reads the existing public accessors and changes no retrieval mathematics.

## 1. Configuration (verified in code)

| Parameter | Value | Source |
|---|---|---|
| Engine build | `GenEngine::build_v3(passages, multi_field = true, V3Config::v3_ab())` | `src/bin/rob03a_run.rs`; same as ROB-00A census |
| Arm | V3-AB | `v3_math.rs` |
| Admission | Continuous, gamma 0.25 | `v3_math.rs` |
| Acquisition capacity K_A | `CandidatePoolPolicy::ExactLimit(150)` | harness plan |
| Structural depth K_R | 24 | `v3_math.rs`; `direct_runtime.rs` truncate |
| Menu depth / items / bytes / tokens | 24 / 24 / 32,768 / 1,500 | harness plan |
| Acquisition configuration | `AcqV01Config::gen_acq_v02()`: VisibleOnly OOV coverage, Tier-2 backfill (`min_visible_coverage 0.08`, `slot_cap 10`), STEM_DEFAULT (quality 0.80, MaxImpact), COMPOUND_V02 | `acq_v01.rs` |
| Query-group capacity | `MAX_GROUPS = 32` (direct path); `MAX_QUERY_GROUPS = 32` (engine) | `direct_runtime.rs:46`, `engine.rs:12` |

The applicable configuration matches the historical ROB-00B settings. It was not assumed: it is the configuration exercised by the run, and the run records the group counts, eligibility, scores and deliveries that result.

## 2. Query preparation

Tokenization (`pack_eval.rs:153`, `tokenize_qps_exact`):
- A token is a maximal run of Unicode alphanumerics or `_`, lowercased.
- Every other character separates tokens and does not appear in the token. Commas, parentheses and `@` are separators only.
- Sentence segments increment at `.`, `!`, `?`, newline and carriage return. Segment index affects winner positions, not coverage.
- Whitespace has no effect on tokens or positions.

Refusal boundary (`direct_runtime.rs:2341-2344`, `engine.rs:692-695`):
- Applied to the raw token count from `tokenize_qps_exact`, before any preparation.
- Zero raw tokens: `EmptyQuery`. More than 32 raw tokens: `QueryTooLarge`.
- Refusals therefore depend on raw tokens, not on prepared groups. An OOV query over the limit is also refused (verified in the boundary world).

Prepared groups (`build_acq_groups`, `direct_runtime.rs:1427`):
- Raw tokens are grouped with `scan_compound_spans` (hyphen and dot-joined runs). A compound span can merge several raw tokens into one prepared group, so prepared group count can be less than raw token count (verified: three natural queries, see findings).
- Each group carries items: literal dictionary hit, alias, morph stem (quality 0.80), compound surface and identity keys (identity quality 0.95).
- OOV groups (no item) are retained as groups. Their coverage weight is zero under VisibleOnly.

Token protection (`scan_token_spans`, `acq_v01.rs:282`):
- A token is "protected" (whole-identifier transport) if it has an uppercase letter after its first character, a non-ASCII character, an underscore or a digit, or a hyphen-adjacent join.
- An all-caps word is therefore protected; an initial-capital word is not. Lowercasing and title-casing change nothing; uppercasing changes the protection of every content token.

## 3. Coverage contract

Group coverage weights (`direct_runtime.rs:2434-2454`, `acq_group_weights`):
- Under VisibleOnly, each visible group has raw weight `max over items of q * idf(N, df)`, with `idf(N, df) = ln(1 + (N - df + 0.5)/(df + 0.5))`.
- OOV groups have weight zero. Visible weights are normalized by their sum: `r_norm_j = raw_j / sum(raw)`.
- Coverage of a document is `min(1, sum over matched groups of q * r_norm_j)`.

Consequence for the dilution model in the directive: with this parent, adding an OOV group leaves every other group's coverage unchanged (exactly zero dilution). Adding a visible group of weight `w_add` rescales every existing coverage by `W/(W + w_add)` (the directive's law with `A = w_add` and `W` the visible weight sum). This is exact for literal groups (verified in the run). The directive's uniform-weight form `C' = C/(1 + A/W)` applies only to the uniform-weight configuration, which is not the parent.

## 4. Observation inventory

Measured (M), derived (D), reconstructed (R), unavailable (U), uncomputed (N). The ROB-02B B0 inventory (`ROB02B_NATIVE_TRACE_CONTRACT_V01.md`) applies unchanged, with these additions for ROB-03A:

| Quantity | Class | Accessor |
|---|---|---|
| Raw tokens | D | counted from `tokenize_qps_exact` |
| Prepared groups | M | `scored.group_count()` |
| Refusal reason | M | `acquire_score` error string (`EmptyQuery`, `QueryTooLarge`) |
| Touched set and coverage bits | M | `touched_coverage_into` |
| Full eligible population E (ordered) | M | `v3_inventory_into` |
| Admitted prefix I = first min(E, K_A) | D | prefix of inventory; verified against scored set (981/981) |
| Structurally scored set and score bits | M | `candidate_tiers_into` |
| Menu and delivered identities | M | `select_menu`, `pack` |
| Query-group weights | R | recomputed from the frozen corpus with the idf formula above |
| Posting visits, allocation calls and bytes | U | feature-gated counters not enabled in this run (`s1w_counters`, `s1c_counters`) |
| Latency | U | not measured; no timing claim is made |
| Per-token prepared identities | U | not exported |

## 5. Isolation and parity

- Every query is run twice: once with observation on (`observe = true`, workspace A) and once with observation off (`observe = false`, a separate workspace B). Refusal, menu and delivered identities must agree. Result: 0 mismatches in 984 queries.
- Each query is also run on a fresh workspace (isolation arm) and in shared order within its world (history arm). Result: 0 differences in menu, delivery, scored bits, touched coverage or group count.
- The historical golden verification (`gen-golden.exe verify`, 7,120 digests) reports 0 mismatches.
