# Dragonfly III · `dragonfly-lev` v0.1.0 · Production guide

**Scope.** A bounded edit-distance automaton for dictionary acquisition, with a Chrysalis adapter
(`incremental-fst`) for product traversal. Distance is computed over Unicode scalar values. Each
state is a clipped banded dynamic-programming row, and transitions do not allocate. Radius is
0, 1 or 2. Policies are `Levenshtein` and `Osa` (restricted transposition, not unrestricted
Damerau–Levenshtein).

**Contract.** `experiments/dragonfly-lev-v01/contracts/DL-00-FROZEN-CONTRACT-V01.md`, with
amendment A1 (`DL-00-AMENDMENT-A1-V01.md`) for the performance thresholds and the clarification
record (`DL-00-CLARIFICATION-V01.md`).

**Output is candidate evidence.** A match means the key is within the radius of the query under the
stated policy. It does not establish identity. Ranking, scope and selection belong to the consumer.

## 1. Crates

| Crate | Role | Dependencies |
|---|---|---|
| `dragonfly-lev` | Kernel: `Matcher`, `EditState`, `ByteMatcher`, `ByteState`, `alex_profile` | none |
| `dragonfly-lev-chrysalis` | `ApproximateDictionary`, `Snapshot`, budgets, explicit status | `dragonfly-lev`, `incremental-fst` (path) |

Both crates use `#![forbid(unsafe_code)]`. The kernel is `publish = false` and is not published.

## 2. Kernel API

```rust
use dragonfly_lev::{Matcher, Policy, Radius};

let m = Matcher::new("dragonfly", Policy::Osa, Radius::ONE)?; // Err on envelope violation
assert_eq!(m.distance("dragonfy"), Some(1));                    // within radius, else None

// Streaming, with pruning: stop when the state can no longer accept.
let mut s = m.start();
for c in text.chars() {
    s = m.step(&s, c);
    if !m.verdict(&s).viable { break; }
}
let v = m.verdict(&s); // Verdict { accept: Option<u8>, viable: bool }
```

`Verdict::accept` is `Some(distance)` when the consumed text is admitted now. `Verdict::viable` is
conservative: `true` may be a false positive, and `false` is never a false negative.

Byte-level input uses `ByteMatcher` and `ByteState`. A key that is not well-formed UTF-8 is never
matched at the character level. A key that ends inside a scalar has no accept verdict.

## 3. Dictionary API

```rust
use dragonfly_lev_chrysalis::{ApproximateDictionary, Limits, Policy, Query, Radius, Status};

let dict = ApproximateDictionary::new()?;
dict.insert_all([("dragonfly", 1), ("dragonfy", 2)])?;
let answer = dict.search(
    Query { text: "dragonfly", policy: Policy::Osa, radius: Radius::ONE },
    Limits::ENVELOPE,
)?;
match answer.status {
    Status::Complete => { /* every admitted key was considered */ }
    Status::Incomplete(reason) => { /* matches are genuine; the set may be partial */ }
}
```

- `Limits::ENVELOPE` is 20,000,000 automaton `accept` calls and 10,000 results per query. These are
  engineering proposals, not measured guarantees. Set your own `Limits` for your workload.
- `Snapshot` (from `dict.snapshot()`) is immutable and carries a `SnapshotId`. Use it for reads
  that must be consistent across a batch.
- `search_batch` validates every query before any runs. One invalid query refuses the whole batch.
- `checkpoint()` and `restore()` round-trip the logical state.

### Refusals (typed, never silent)

| Error | Condition | Limit |
|---|---|---|
| `LevError::QueryTooLong` | query above 32 Unicode scalars | `MAX_QUERY_SCALARS = 32` |
| `LevError::UnsupportedRadius` | radius above 2 | `MAX_RADIUS = 2` |
| `LevError::KeyTooLong` | key above 256 bytes | `MAX_KEY_BYTES = 256` (adapter) |
| `LevError::BatchTooLarge` | more than 1,024 queries | `MAX_BATCH_QUERIES = 1024` |
| `LevError::Unsupported` | Alex profile, non-exact input above 32 scalars | DL-00 §8.4 |
| `DictError::Inconsistent` | internal invariant broken | not expected |

### Completion status

- `Complete`: every admitted key was considered.
- `Incomplete(Work)`: the per-query work budget was exhausted. The traversal stopped, and every
  returned match is genuine.
- `Incomplete(Results)`: the result cap truncated the set. The first matches in key order are kept.

## 4. Alex compatibility profile

`dragonfly_lev::alex_profile::admit(query, candidate)` reproduces the legacy admission rules
(`tok_match` and `dl_within`) for DL-00 §8.1–8.6:

- exact equality is accepted first, with no length restriction;
- non-exact candidates need at least 4 UTF-8 bytes on each side and the same first scalar;
- the radius is 1 when both byte lengths are at most 5, otherwise 2;
- distance is the OSA distance.

**Deliberate deviation.** The legacy path returned `false` silently for non-exact inputs above 32
scalars. The profile returns `LevError::Unsupported` instead. A consumer must handle that explicitly.

**Not claimed.** Complete Alex parity. Anchor construction, scope eligibility and the selection
priorities belong to the consumer. The Pharos-oriented example implements the three priorities
(0.92 unique token, 0.90 exact anchor, 0.82 first approximate anchor in key order) and is checked
against a transcription of the legacy selection over 1,500 seeded cases.

## 5. Examples

| Example | Command | What it shows |
|---|---|---|
| `standalone` | `cargo run -p dragonfly-lev --example standalone` | The kernel alone, the discriminating pairs of §2, streaming pruning |
| `chrysalis_search` | `cargo run -p dragonfly-lev-chrysalis --example chrysalis_search` | Live search, snapshot immutability, a work budget |
| `pharos_candidates` | `cargo run -p dragonfly-lev-chrysalis --example pharos_candidates` | Selection priorities over the dictionary, explicit refusal |
| comparison | `cargo test -p dragonfly-lev-chrysalis --example pharos_candidates` | Seeded comparison with a transcription of the legacy selection |

## 6. Verification

```powershell
cd rust\dragonfly
cargo test -p dragonfly-lev -p dragonfly-lev-chrysalis
cargo test -p dragonfly-lev-chrysalis --example pharos_candidates
cargo clippy -p dragonfly-lev -p dragonfly-lev-chrysalis --all-targets -- -D warnings
cargo fmt -p dragonfly-lev -p dragonfly-lev-chrysalis -- --check
```

What the tests check (DL-00 §14):

- An independent full-matrix oracle, with no band, clipping or pruning, over exhaustive domains:
  `{a,b}` up to length 5, `{a,b,c}` up to length 4, and the composed and decomposed forms of one
  letter up to length 3. Every radius and both families.
- Seeded mixed pairs, and seeded long pairs with queries up to 32 scalars.
- Prefix viability: no nonviable prefix in a small exhaustive domain has an admitted continuation.
- UTF-8: every byte sequence up to length 2, every sequence of length 1 to 4 over 21 bytes that probe
  each RFC 3629 boundary, and every three-byte lead against `"€"`.
- Nine targeted faults, each gated by `cfg(test)`. Each must be detected by the batteries.
- A logical model of the dictionary across inserts, removals, overrides, bulk loads, rebuilds,
  checkpoints, restores and snapshots. It is compared with the oracle over complete logical keys.

## 7. Performance

Screen (authoritative), run once on the calibrated machine. Thresholds are frozen by amendment A1
as regression bounds derived from calibration. They are not absolute targets.

| Gate | Measured | Threshold | Result |
|---|---:|---:|---|
| PF-A1 kernel and byte allocations | 0 and 0 | 0 and 0 | PASS |
| PF-A2 kernel throughput (median of 7) | 18.09 M transitions/s | ≥ 11.6 M/s | PASS |
| PF-B1 pruned / unpruned scan | 0.224 | ≤ 0.50 | PASS |
| PF-B2 W0 latency (25k, radius 1) | 1,610 µs/query | ≤ 2,500 µs | PASS |
| PF-B2 W1 latency (25k, radius 2, rare and no-match) | 4,725 µs/query | ≤ 7,100 µs | PASS |
| PF-B3 dirty / base ratio (reported only) | 1.43 | none | reported |
| PF-B4 W4 latency (200k, median of 5) | 3,795 µs/query | ≤ 5,800 µs | PASS |
| CORRECTNESS (reference scan checks, W0–W2) | 0 mismatches | 0 | PASS |

Screen receipt: `experiments/dragonfly-lev-v01/receipts/DL-SCREEN-01.json`. Disposition: ALL GATES PASS.

Environment: rustc 1.96.0 (ac68faa20 2026-05-25), release profile, Windows 11. These figures describe
this machine. They do not establish performance on other hardware.

## 8. Operational guidance

- Normalize tokens before they enter the kernel. The kernel never lowercases, strips accents or
  normalizes Unicode. Composed and decomposed forms remain distinct.
- Always read `Status`. An incomplete answer is a partial set, and it must not be treated as a
  complete negative.
- Use `Limits` appropriate to your workload. Do not rely on `ENVELOPE` as a guarantee.
- Use a snapshot when reads must be consistent across several queries.
- Expect the buffer scan to run to completion regardless of the work budget. Long buffers add latency
  that the budget does not bound, and writers wait on the read lock during a search.
- Keys longer than 256 bytes are refused at the adapter. The 200,000-key envelope is documented and
  is not enforced by the adapter.
- The automaton holds an `Rc` budget, so it is single-threaded. Multi-threaded use of the
  dictionary was not qualified.

## 9. Residual limitations

1. The work budget bounds traversal `accept` calls only. The buffer scan and the read-lock hold are
   not bounded (DL-00 §10).
2. `viable` is conservative. Pruning may keep paths that cannot accept. The cost is measured by
   PF-B1, not assumed to be zero.
3. The 200,000-key dictionary envelope is documented but not enforced by the adapter.
4. Alex parity is claimed only for §8.1–8.6 and the three selection priorities. The legacy
   first-character comparator was not exercised.
5. Calibration 02 and the screen are one run each, on one machine. Variance across sessions and
   hardware is not measured.
6. Thread safety of the dictionary was not qualified. The automaton is single-threaded by design.
7. "Older readers" in DL-00 §14 are covered by snapshot-immutability and checkpoint tests, not by
   a separate on-disk format test.
8. Grapheme-cluster distance, Unicode normalization and fuzzy substring scanning are outside
   V01 (DL-00 §17).
