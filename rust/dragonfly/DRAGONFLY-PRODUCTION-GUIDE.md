# DRAGONFLY-PRODUCTION-GUIDE

Dragonfly I, version 0.1.0. This guide is for a team that builds, tests or consumes the release.
The promises and their limits are in `DRAGONFLY-PRODUCTION-CONTRACT.md`. Read that first if you need to know
what the release does not do.

## 1. What you get

- `dragonfly-aho`: a dependency-free Aho–Corasick kernel over bytes. It gives overlapping and leftmost-longest
  recognition, typed build errors, explicit budgets, and cancellation.
- `dragonfly-alex`: the Alex-compatible surface layer on top of the kernel. It canonicalizes text, admits and plans
  surfaces, applies the scope filter, maps matches back to source byte spans, and reports stable identifiers.
- `dragonfly-chrysalis`: a lexicon store backed by Chrysalis, a generation compiler, and a publisher. Use it when
  the lexicon changes while readers keep scanning.

Use `dragonfly-aho` alone for raw byte patterns. Add `dragonfly-alex` for Alex-shaped surfaces. Add
`dragonfly-chrysalis` when you need a mutable lexicon with coherent publication.

## 2. Requirements

- Windows 11 x86-64, the `x86_64-pc-windows-msvc` target.
- Rust 1.96.0. The workspace pins it in `rust/dragonfly/rust-toolchain.toml`.
- The protected dependency `rust/incremental-fst` must be present next to `rust/dragonfly`. The Chrysalis crate
  reaches it by path (`../../../incremental-fst`). Do not modify it.

## 3. Build and test

Run these from the workspace root `rust/dragonfly`. Every command uses `--locked`.

```powershell
cargo build --workspace --locked --release
cargo test --workspace --locked
cargo test --workspace --locked --release
cargo clippy --workspace --all-targets --locked -- -D warnings
cargo fmt --check -p dragonfly-aho -p dragonfly-alex -p dragonfly-chrysalis
```

The 60-second concurrency run is ignored by default. Run it when you need the endurance check:

```powershell
cargo test -p dragonfly-chrysalis --release --locked --test concurrency -- --ignored --nocapture
```

Consumer transcripts are compared byte for byte with the files under `tests/transcripts/`. Run the examples to see
the same output:

```powershell
cargo run --release --locked -p dragonfly-aho --example standalone_consumer
cargo run --release --locked -p dragonfly-chrysalis --example integrated_consumer
```

Feature `fault-injection` on `dragonfly-aho` is for verification only. Do not enable it in a production build.

## 4. Use the kernel

```rust
use dragonfly_aho::{Automaton, Limits, Pattern};

let patterns = [
    Pattern { bytes: b"ann", id: 1 },
    Pattern { bytes: b"ann smith", id: 2 },
];
let automaton = Automaton::build(&patterns, Limits::ENVELOPE)
    .expect("refused: the error names the limit or the offending pattern");

// Every occurrence, in contract order.
let every = automaton.collect_overlapping(b"ann smith").expect("scan");
// Leftmost-longest, non-overlapping.
let leftmost = automaton.collect_leftmost(b"ann smith").expect("scan");
```

Each `Match` carries `start`, `end` (exclusive) and the caller's `id`. For large inputs or a budget, call
`overlapping` or `leftmost_longest` with a `Budget` and a callback that returns `Control::Continue` or
`Control::Stop`. A stopped scan reports `Completion::Incomplete(StopReason::...)`. It never reports partial
matches as complete.

Identifiers must not be `u32::MAX`. Duplicate byte patterns are refused.

## 5. Use the Alex layer

`dragonfly_alex::Inventory::from_inputs` plans a list of `LexiconInput` entries, applies the Alex grouping rules,
and returns the inventory together with the refused surfaces. `compile_with` builds the automaton from an
inventory. `scan` returns `KnownMatch` values with source byte spans, canonical spans, the surface source
(`Canonical`, `Alias`, `AutoAlias`), a surface identifier, and the entity identifiers in scope.

Read the refused list. Each `Refused` names an entity, a surface, the source and a `Refusal`
(`Empty`, `NoMeaningfulToken`, `TooManyTokens`, `TooLong`). Alex skips these silently. Dragonfly reports them.

Use `IdMode::Stable` for the surface identifier. `IdMode::AlexFnv` reports Alex's FNV-1a-64 of the normalized
text, for a consumer that must match Alex output.

## 6. Use the Chrysalis store and publisher

```rust
use dragonfly_alex::{EntityKind, IdMode, LexiconInput, ScopeKey, scan};
use dragonfly_chrysalis::{BuildLimits, Generation, LexiconStore, PublishDecision, Publisher};

let store = LexiconStore::new().expect("store");
store
    .upsert(LexiconInput {
        entity_id: "ann".into(),
        label: "Ann Smith".into(),
        aliases: vec!["ann".into()],
        kind: Some(EntityKind::Character),
        scope: ScopeKey::default(),
    })
    .expect("upsert");

let publisher = Publisher::new();
let candidate = Generation::build(&store.snapshot().expect("snapshot"), BuildLimits::CONSUMER)
    .expect("build");
assert!(matches!(
    publisher.publish(candidate, None),
    PublishDecision::Published { .. }
));

let serving = publisher.current().expect("served");
let found = scan(
    serving.automaton(),
    serving.inventory(),
    "Ann Smith and ann",
    &ScopeKey::default(),
    IdMode::Stable,
)
.expect("scan");
```

Lifecycle of a change:

1. Mutate the store: `upsert`, `remove`, `replace`, or `bulk_upsert` (at most 4,096 keys per batch).
2. Take a snapshot: `store.snapshot()`. It is a coherent view at one lexical revision.
3. Build the candidate: `Generation::build_reusing(&snapshot, BuildLimits::CONSUMER, &serving)`. The build reuses the
   automaton when the recognition is unchanged. Check `candidate.automaton_reused()` if you need to know.
4. Publish: `publisher.publish(candidate, Some(serving.publication_id()))`. Pass the publication you built against.
   Pass `None` only when nothing is served yet.

Read the decision:

| Decision | Meaning | Action |
|---|---|---|
| `Published { publication_id }` | The candidate now serves. | Continue. |
| `Redundant { current_publication_id }` | The served bundle already equals the candidate. Nothing new is published. | Continue. The served generation keeps its publication identifier. |
| `Stale { candidate_revision, current_revision }` | The candidate is older than the served generation. | Rebuild from a newer snapshot. |
| `ExpectationMismatch { expected, current }` | Another publication happened since you built. | Rebuild against the current generation. |
| `Invalid(reason)` | The candidate failed validation. | Investigate. The served generation is unchanged. |

Read currency with `publisher.status(&store.snapshot()?)`:

| `Currency` | Meaning |
|---|---|
| `Current` | The served generation was built at the live lexical revision. |
| `RecognitionCurrent` | The live lexicon has moved on, but the recognition has not. The served automaton answers as a new one would. This is the state after a casing or metadata change. |
| `RecognitionStale` | The recognition differs from the live lexicon. The served generation answers with the old recognition. Do not present it as current. |

`lexical_behind_by()` counts revisions. It does not decide recognition currency. Use `currency()`.

## 7. Limits and what they do

| You hit | You see | What to do |
|---|---|---|
| More than 200,000 surfaces in a build | `BuildFailure::ResourceRefused { surfaces, max }` before any compilation | Split the lexicon by scope, or reduce it. |
| More than 200,000 live keys in a store | `StoreError::KeyLimit { keys, max }` before any write; nothing changes | Remove keys first. Replacements that do not add keys are allowed at the limit. |
| A bulk batch above 4,096 keys | `StoreError::BatchTooLarge { keys, max }` | Split the batch. |
| A pattern longer than 256 bytes | `BuildError::PatternTooLong { index, len, max }` | Shorten or exclude the pattern. |
| More than 4 meaningful tokens in a label | Reported in the refused list (`TooManyTokens`) | Shorten the label or add a scope split. |
| Input above 2^30 bytes | `ScanError::InputTooLarge` | Scan in chunks at boundaries you control. Matches that span a chunk boundary are your responsibility. |
| A state or total-byte limit | `BuildError::StateLimitExceeded` or `TotalPatternBytesExceeded` | Reduce the inventory. |

Refusals leave the served generation in place. A failed build does not change what readers see.

## 8. Operating guidance

- **Batch mutations.** A single upsert at 200,000 surfaces costs about half a second. Group changes into `bulk_upsert`
  or `replace` calls. Publish once per batch, not once per change.
- **Plan the first load.** A bulk load of 200,000 surfaces takes about 18 s on the qualification host. It is paid once.
- **Renew, do not rebuild.** Always pass the serving generation to `build_reusing`. It costs nothing when the
  recognition is unchanged.
- **Hold generations briefly.** A reader keeps a generation alive while it holds it. Drop the `Arc` after the
  scan. The sustained run kept one generation alive at a time in steady state.
- **Use budgets for untrusted text.** Pass a `Budget` with `max_matches` for input you do not control, and handle
  `Incomplete` explicitly.
- **Do not persist generations.** Rebuild from the store's records. There is no serialized format in 0.1.0.
- **Do not compare identifiers across stores.** Surface identifiers are stable inside one store lifetime
  (decision D-01). They are not cross-store entity identities.
- **Verify before you trust a fingerprint.** Recognition equality is a change-detector. For a decision that depends
  on exact equality, compare the generation digests or rebuild.

## 9. Consuming the release

Path dependency, from a sibling checkout that holds the same `rust/dragonfly` and `rust/incremental-fst` folders:

```toml
[dependencies]
dragonfly-aho = { path = "../dragonfly/crates/dragonfly-aho" }
dragonfly-alex = { path = "../dragonfly/crates/dragonfly-alex" }
dragonfly-chrysalis = { path = "../dragonfly/crates/dragonfly-chrysalis" }
```

Pin the release by tag `dragonfly-i-v0.1.0` and record the commit in your own manifest. The qualified source and package
hashes are in `experiments/dragonfly-aho-v01/release/DRAGONFLY-I-RELEASE-MANIFEST.json`.

Do not replace the R05 Phoenix Alex lineage with this release without the consumer-side filters described in
`experiments/dragonfly-aho-v01/reports/DA06-R05-COMPATIBILITY-V01.md`.

## 10. Reproduce from a clean checkout

From the repository root, extract the release tree into an empty folder and build it there with its own target directory:

```powershell
git archive --format=tar dragonfly-i-v0.1.0 rust/dragonfly rust/incremental-fst | tar -x -C C:\scratch\dragonfly-clean
cd C:\scratch\dragonfly-clean\rust\dragonfly
$env:CARGO_TARGET_DIR = "C:\scratch\dragonfly-clean-target"
cargo test --workspace --locked
```

Compare the source tree with `experiments/dragonfly-aho-v01/release/DRAGONFLY-I-SOURCE-MANIFEST.sha256`.

## 11. Troubleshooting

- `failed to read incremental-fst` or a path error: `rust/incremental-fst` is missing next to `rust/dragonfly`.
- A test fails on a transcript: compare the output with the file under `tests/transcripts/`. Do not edit the transcript
  unless the contract changed. A changed transcript is a contract change.
- Golden digest test fails: the byte stream, profile, kernel limits or admission rules changed. This is a deliberate
  change. Update the contract, the changelog and the golden values together.
- `cargo` wants to update `Cargo.lock`: you are not using `--locked`. Add it.
