# DL-00 · Frozen implementation contract: Dragonfly III, `dragonfly-lev` v0.1.0

**Directive:** DRAGONFLY-III-DL-01-V01 · **Campaign:** dragonfly-lev-v01 · **Date:** 2026-12-06
**Branch:** `dragonfly-lev-v01` (from `77d07d79`)
**Status:** frozen before any implementation. Sections 1–12 may not change without an owner decision recorded in the qualification report. Performance thresholds (section 13) are frozen by a later amendment, A1, after a labelled calibration and before the authoritative screen.

## 0. Predecessors, verified at freeze

| Predecessor | Identity verified | Use in this campaign |
|---|---|---|
| Chrysalis `incremental-fst` 0.1.0 | Release `013140cc63aacc4624eff862ea3683a1fea31c8a`; tag `chrysalis-first-flight-v01-scoped` resolves to it; `rust/incremental-fst` has no change since the release | Public API only. Not modified. Qualification not reopened |
| Dragonfly I | `4906b5a5`; tag `dragonfly-i-v0.1.0` | Not modified |
| Dragonfly II | `9139f07e`; tag `dragonfly-ii-v0.1.0`; records `06e8f443`; closeout `77d07d79` | Not modified. Its verification method is inherited |
| Alex (legacy) | `rust-native/phoenix/crates/phoenix-alex/src/fuzzy.rs` (`dl_within`, `tok_match`, `find_matching_anchors`); `src/lib.rs` anchor construction (lines 136–186) and approximate selection (`fuzzy_anchor`, lines 331–387) | Recovered and verified as a compatibility profile. Not modified |

## 1. Architecture

Threshold-bounded edit distance. Lazy deterministic edit-state transitions. Compact clipped two-row dynamic-programming bands. Classical Levenshtein and OSA as separately named policies. Edit radius 0, 1 or 2. Unicode scalar alphabet. Incremental UTF-8 byte adapter. Dictionary acquisition by automaton product traversal of the persisted FST and its mutation buffer. Safe Rust (`#![forbid(unsafe_code)]`). The standalone kernel has zero dependencies. Recognition output is candidate evidence only.

The full-matrix reference functions are verification instruments. They are not a production treatment. No brute-force dictionary scanner exists in the production path.

## 2. Distance semantics

Each permitted operation costs one.

| Policy | Operations |
|---|---|
| `Levenshtein` | insertion, deletion, substitution |
| `Osa` | insertion, deletion, substitution, transposition of two adjacent scalars |

OSA is not unrestricted Damerau–Levenshtein. A substring may not be edited more than once. The two policies are never used interchangeably.

Discriminating examples, frozen as fixtures:

| Query | Candidate | Levenshtein | OSA |
|---|---|---:|---:|
| `dragonfly` | `dragonfly` | 0 | 0 |
| `dragonfly` | `dragonfy` | 1 | 1 |
| `dragonfly` | `drgaonfly` | 2 | 1 |
| `CA` | `AC` | 2 | 1 |
| `CA` | `ABC` | 3 | 3 |

## 3. Unicode and normalization

- The alphabet is Unicode scalar values (`char`). Distance is never computed directly over UTF-8 bytes.
- The kernel accepts already normalized queries and keys. It never lowercases, strips accents, applies Unicode normalization, removes punctuation or applies language transformations. Composed and decomposed forms remain distinct.
- Grapheme-cluster distance is outside V01.
- Empty query: matches a key exactly when the key is empty (distance 0), and otherwise matches keys of length `<= k` at distance equal to the key length.
- Empty key: treated the same way. It is accepted when the query length is `<= k`, at distance equal to the query length.
- A key is valid only when it is well-formed UTF-8. Malformed or truncated UTF-8 never becomes a character-level match (section 7).

## 4. Edit state

Let `q` be the query of length `n` (scalars, `n <= 32`), `k` the radius (`0..=2`), `K1 = k + 1` the saturation sentinel, and `W = 2k + 1 <= 5` the band width.

A state after consuming `i` scalars holds the clipped DP row `V_i` for the band of columns `j = i + t - k`, `t in 0..W`:

- `V_i[t] = min(D(i, j), K1)` when `0 <= j <= n`, and `K1` otherwise. `D` is the policy distance between the consumed prefix and `q[..j]`.
- For `Osa` it also holds `V_{i-1}`, the previous row band, and the last consumed scalar `s_i`.

Transition on scalar `c` producing row `i' = i + 1`, column `j = i' + t' - k`:

- `j < 0` or `j > n`: `K1`.
- `j == 0`: `min(i', K1)`.
- `1 <= j <= n`: `min(del, ins, sub, trn, K1)` where
  - `del = V_i[t' + 1] + 1` (out of band gives `K1 + 1`);
  - `ins = V_{i'}[t' - 1] + 1` (out of band gives `K1 + 1`);
  - `sub = V_i[t'] + (c != q[j - 1])`;
  - `trn = V_{i-1}[t'] + 1`, only for `Osa`, when `i' >= 2`, `j >= 2`, `c == q[j - 2]` and `s_i == q[j - 1]`.

Accept: when `V_i[t] <= k` for `t = n - i + k` (inside the band), with distance `V_i[t]`.

Every stored value is at most `K1 <= 3`. A cell outside the band always has distance greater than `k`. Clipping is therefore exact for every decision: any value at or below `k` is computed exactly, and any value above `k` is reported as "above radius".

## 5. Path pruning (conservative viability)

Lemma. For any state at row `i`, every later row `i'` with `i' >= i + 1` satisfies `min_j D(i', j) >= m`, where
- `m = min(M_i, M_{i-1})` for `Osa`, and
- `m = M_i` for `Levenshtein`,

and `M_r` is the row minimum of `D` at row `r`.

Proof sketch. For Levenshtein, every term of the recurrence for `D(r+1, j)` is at least `M_r`, except `D(r+1, j-1) + 1`, which is handled by induction on `j`. The base case is `D(r+1, 0) = r + 1 > M_r`, since `M_r <= D(r, 0) = r`. For OSA the recurrence adds `D(r-1, j-2) + 1`, which is at least `M_{r-1}`. The same induction on `j` holds, and the induction on `r` extends it to `i' >= i + 2`, because the transposition term reads row `i' - 2 >= i`. Any cell at or below `k` lies in the band, so the band minimum is at most `k` exactly when `m <= k`.

Viability predicate, used for pruning:

- Levenshtein: viable iff `i < n + k` and `min(V_i) <= k`.
- Osa: viable iff `i < n + k` and `min(min(V_i), min(V_{i-1})) <= k`. The previous row is retained because it feeds the transposition term. A Levenshtein-only rule is not used for OSA.

The bound `i < n + k` is a necessary length condition, because a future accept requires `|n - i'| <= k` with `i' > i`.

Pruning is conservative. It may keep a path that cannot accept, which is an economic cost. It must never discard a path that can accept. A false negative is a correctness defect and is not waivable.

Each state exposes three verdicts: accepting now (`accept: Some(distance)`), viable without accepting now, or nonviable. A state that is not accepting is not thereby nonviable.

## 6. Public verdict and state

- `Matcher` (prepared query, policy and radius; `Copy`).
- `EditState` (opaque, `Copy`; no heap).
- `Matcher::start`, `Matcher::step(&EditState, char)`, `Matcher::verdict(&EditState) -> Verdict { accept: Option<u8>, viable: bool }`.
- `ByteMatcher` and `ByteState` for the UTF-8 adapter (section 7), with the same verdict type.

Transitions do not allocate. Each query state is at most a few dozen bytes.

## 7. Incremental UTF-8 adapter

The FST consumes bytes. The adapter decodes complete scalars and advances the edit state only on a complete, valid scalar.

- Pending state: up to three bytes of an incomplete scalar.
- A lead byte or continuation byte outside the RFC 3629 table is refused, making the state broken. That covers overlong leads `C0` and `C1`, surrogate second bytes and values beyond `10FFFF`.
- An incomplete prefix that can still complete validly is kept viable. Pruning never fires on a valid incomplete prefix.
- A completed scalar is decoded with `core::str::from_utf8` on a stack slice. No heap allocation occurs.
- A key that ends inside a scalar has no accept verdict.
- Malformed bytes never reach replacement-character decoding.

## 8. Legacy Alex compatibility profile

The profile is a separate module (`alex_profile`). It is not a property of the general kernel. Its responsibilities, recovered from the legacy code:

1. Exact equality is accepted first, with no length restriction. Exact equality is a direct comparison, not a DP run.
2. Non-exact candidates require at least four UTF-8 bytes on both sides. This is a byte count, as in `tok_match`.
3. Their first Unicode scalars must agree.
4. Non-exact inputs are limited to 32 scalars on each side. A larger non-exact input returns an explicit `Unsupported` verdict. It is never silently rejected.
5. The permitted radius is 1 when both byte lengths are at most 5, and 2 otherwise. The byte lengths of both strings are used.
6. Distance is the Osa distance (the legacy `dl_within`).

Legacy anchor construction (`lib.rs` 145–162): each entry contributes at most three candidate tokens of at least three bytes, taken in ascending token document frequency, ties broken by lexicographic order. These belong to the consumer, not the kernel.

Legacy selection (`fuzzy_anchor`): (1) an exact unique token with eligible scope, confidence 0.92; (2) an exact anchor with eligible scope, 0.90; (3) the first lexicographically ordered approximate anchor with eligible scope, 0.82. Priority 3 does not select by nearest distance. Scope eligibility is a consumer responsibility. The kernel supplies edit semantics, candidate admission and approximate acquisition only.

The profile does not claim complete Alex parity. It claims parity only for sections 8.1 to 8.6 and for the three selection priorities demonstrated in the Pharos-oriented example.

## 9. Evidence shape and ordering

```rust
struct ApproximateMatch { key_id: u64, edit_distance: u8 }
```

The kernel decides acceptance and exact distance. The dictionary adapter attaches identifiers. The result buffer carries query identity, policy, radius, normalization identity, the dictionary generation and revision of the snapshot consulted, and a completion status. Every detached match preserves those associations.

Default order is key order, as produced by the FST. Distance ranking is an explicit consumer operation. All admitted candidates are retained by default. An edit distance of one does not establish identity.

## 10. Dictionary integration boundary

Facts verified from `rust/incremental-fst` at the release commit:

- `IncrementalFstMap::search<A: Automaton + Clone>` holds the read lock (`core::read_lock`) for the entire call. Writers wait for the traversal.
- It runs `persisted.search(aut.clone())`. Pruning inside the FST traversal depends only on `Automaton::can_match`.
- It then scans every mutation-buffer entry (`entry_at` over all buffer entries) and runs `automaton_matches` on each live entry. That scan does not depend on the query, and nothing stops it.
- Results are materialized into a `BTreeMap` and returned as `Vec<(Vec<u8>, u64)>`. There is no cancellation hook.
- `checkpoint()` captures base, buffer and revision under one read lock, and is immutable and lock-free afterwards. `from_checkpoint` builds a coherent read view from a checkpoint clone.

Consequences for the adapter:

- Impossible prefixes are removed by `can_match` inside the FST traversal and inside the buffer scan. The automaton must be conservative (section 5).
- The adapter bounds traversal work with an execution budget counted in automaton `accept` calls. The counter is shared between clones through `Rc<Cell<_>>`. On exhaustion the automaton becomes nonviable, the traversal stops, and the result is reported as `Incomplete(Work)`.
- The adapter cannot bound the always-complete buffer scan or the lock hold. Both are disclosed as limitations.
- A result cap applied after materialization is not an execution budget. It is reported as `Incomplete(Results)` and disclosed as such.

## 11. Resource envelope

| Scope | V01 envelope |
|---|---:|
| Query length | 32 Unicode scalars (refused above) |
| Edit radius | 0, 1 or 2 (refused above) |
| Maximum DP band width | 5 |
| Candidate length | at most `n + k` scalars |
| Dictionary base keys | 200,000 |
| Dictionary logical keys | 200,000 |
| Dictionary key length | 256 bytes (refused above, at the adapter) |
| Policies | `Levenshtein`, `Osa` |
| Encoding | valid UTF-8 |
| Queries per batch | 1,024 (refused above) |
| Work budget per query | 20,000,000 automaton `accept` calls (proposed; refined only prospectively) |
| Result cap per query | 10,000 (proposed; `Incomplete(Results)` above) |
| Transition allocations | 0 |

The work budget and result cap are engineering proposals, not measured guarantees. The original rationale is preserved here, and any later revision records the new rationale beside it.

## 12. Measurement and completion semantics

- Every refusal is typed: `QueryTooLong`, `UnsupportedRadius`, `KeyTooLong`, `BatchTooLarge`, `Unsupported` for the legacy profile.
- Every search returns an explicit `Status`: `Complete`, `Incomplete(Work)` or `Incomplete(Results)`.
- A timed experiment is recorded only with its explicit status.

## 13. Performance criteria and measurement budget

Thresholds are frozen by amendment A1, after a labelled calibration run and before any authoritative screen. Calibration cannot pass or fail a gate, and no threshold may be lowered after an unfavourable result.

Criteria to be frozen (in A1):

| ID | Criterion |
|---|---|
| PF-A1 | Zero heap allocations per edit-state transition (counted) |
| PF-A2 | Standalone transition throughput, median of 7 after 3 warm-ups |
| PF-B1 | Pruned integrated search, comparative against the unpruned full-dictionary reference scan on the same queries and outputs |
| PF-B2 | Integrated query latency, median of 7 after 3 warm-ups, on W0 and W1 at 25,000 keys |
| PF-B3 | Mutable-dictionary cost: dirty buffer compared with base-only, reported as a measured ratio |
| PF-B4 | W4 final confirmation at 200,000 keys, median of 5 |

Workloads:

| ID | Question |
|---|---|
| W0 | Ordinary anchor queries, one edit, 25,000 keys |
| W1 | Rare-match and no-match queries, 25,000 keys |
| W2 | Dense similar-key population, many matches per query, 25,000 keys |
| W3 | Dirty buffer: pending additions, deletions and overrides, 25,000 keys |
| W4 | Selective confirmation at 200,000 keys |

The comparison references are: a full-dictionary scan with the independent reference distance (the transparency baseline), and the legacy first-character comparator, which runs the same admission policy and is not used for the general-distance comparison.

**Measurement budget: 15 minutes of aggregate wall-clock time** on a monotonic clock, covering calibration, the screen, any single correction and final confirmation, including setup and teardown inside measured runs. A correction cycle is one isolated mechanism, its correctness checks, and a re-measurement of the affected workload only. The budget is not extended automatically.

## 14. Verification scope

- **Independent oracle** (`tests/oracle.rs`): full-matrix Levenshtein and OSA over scalar slices. It shares no production band, clipping, transition, pruning or UTF-8 code.
- **Hand fixtures** first, including the discriminating table and every control named in the owner's list.
- **Exhaustive domains:** all strings over `{a, b}` up to length 5, and over `{a, b, c}` up to length 4, for both policies and all radii. A small Unicode domain of composed and decomposed forms.
- **Seeded random Unicode cases:** modest count, deterministic seed, query lengths up to 32.
- **Prefix-viability oracle:** for every nonviable prefix in a small exhaustive domain, no bounded continuation produces an accepted key.
- **UTF-8 exhaustive byte sequences** up to length four over a set of interesting bytes, including every lead, continuation, overlong, surrogate and out-of-range pattern.
- **Targeted fault sensitivity:** nine faults in production code, gated by `cfg(test)`. Each must be detected: missing insertion, missing deletion, incorrect substitution cost, missing transposition, incorrect band boundary, incorrect saturation, premature path pruning, incorrect UTF-8 handling, incorrect accepting-state distance.
- **Logical dictionary model** (integration crate): inserts, removals, overrides, bulk loads, rebuilds, checkpoints, restores and older readers, compared with a model that applies the reference distance to complete logical keys.

## 15. Release shape

- `dragonfly-lev` v0.1.0 at `rust/dragonfly/crates/dragonfly-lev`, a workspace member, `publish = false`.
- `dragonfly-lev-chrysalis` at `rust/dragonfly/crates/dragonfly-lev-chrysalis`, depending on `incremental-fst` by path (`../../../incremental-fst`) with default features.
- Production guide `rust/dragonfly/DRAGONFLY-III-PRODUCTION-GUIDE.md`.
- Examples: standalone, Chrysalis integration, and a Pharos-oriented candidate selection example.
- Tag `dragonfly-iii-v0.1.0`, local only.

## 16. Gates

DL-G00 protected inheritance · DL-G01 frozen contract · DL-G02 banded state integrity · DL-G03 Levenshtein parity · DL-G04 OSA parity · DL-G05 conservative pruning · DL-G06 UTF-8 correctness · DL-G07 refusal and completion · DL-G08 operational performance and allocation · DL-G09 Chrysalis logical search integration · DL-G10 snapshot consistency and immutable execution · DL-G11 consumer readiness · DL-G12 reproduction, packaging and identity.

Statuses: `PASS`, `PASS_SCOPED`, `PARTIAL`, `FAIL`, `NOT_APPLICABLE`. An unresolved correctness defect cannot be waived. An unexercised optional comparison is not a failed mandatory gate. If the standalone kernel qualifies and the Chrysalis adapter cannot satisfy a required responsibility, the release is restricted to the demonstrated standalone scope.

## 17. Exclusions

No general fuzzy-search engine. No arbitrary weighted distances. No unrestricted Damerau–Levenshtein. No radius above two. No grapheme-cluster recognition. No general Unicode normalization. No fuzzy substring scanning over documents. No full DFA representation research. No universal parametric automaton. No Myers bit-vector tournament. No BK-tree. No semantic entity inference. No authoritative dictionary duplication. No Alex, Discovery Virus, Chrysalis, Dragonfly I or Dragonfly II modification or requalification. No double-array Aho. No exhaustive benchmark matrix. No remote push, public publication or downstream deployment. Double Wing begins only after this eye reaches terminal disposition and receives its own commission.
