# PH-02 native consumer guide v01

Crate: `pharos-lexicon` (workspace under `experiments/pharos-ph02-first-light-v01/workspace`). Profile: `LexicalProfile::v2()`. Status of this guide: documents the PH-02 API as tested; it is not a stability promise. Readiness is scoped (gate PH02-G14).

## 1. What the crate does

Given identity authorities (read-only sources of identity records) and a piece of text, the crate returns:

1. **Evidence**: every literal occurrence of an admitted surface and every identity association, with eligibility retained, not discarded.
2. **Selection**: a non-overlapping set of spans, each carrying one of `Unique`, `Ambiguous` or `Blocked`.

It does not write to any authority, does not persist recognition results, and does not decide identity. An `Ambiguous` or `Blocked` span is a correct answer, not an error.

## 2. Setup

```rust
use pharos_lexicon::{
    AcquisitionBudget, AuthorityInstance, LexicalProfile, PharosLexicon, SourceBinding,
};
use pharos_lexicon::authority::fixture::FixtureAuthority;
use dragonfly_alex::ScopeKey;

let mut lexicon = PharosLexicon::new(LexicalProfile::v2())?;
// Optional: PharosLexicon::with_store_limits(profile, limits) for explicit bounds.

let owner = FixtureAuthority::new(AuthorityInstance::new("registry-a", "phoenix.registry.entity/v1")?);
// ... owner.commit(changes) ...
lexicon.register(&owner)?;
let generation = lexicon.build_generation()?;   // Arc<LexicalGeneration>
```

An authority is identified by `AuthorityInstance { id, namespace }`. The lexicon never writes to an authority; it reads snapshots and change sets through the read-only `IdentityAuthority` trait.

## 3. Recognition

```rust
let request = ScopeKey { world_id: Some("w1".into()), ..ScopeKey::default() };
let evidence = lexicon.acquire(
    text,
    &request,
    &SourceBinding::Unbound,
    AcquisitionBudget::FROZEN,
)?;
let selection = lexicon.select(&evidence)?;
```

- `acquire` reads the **current** generation. It refuses while any authority is quarantined (section 5) or the mirror has moved past the generation.
- `select` requires that `evidence.generation_digest` equals the current generation digest, otherwise it returns `StaleGeneration`.
- For reproducible work against an older publication, keep the `Arc<LexicalGeneration>` and call `recognise_in(&generation, text, &request, &binding, budget)`. Its evidence stays valid after the mirror moves on, but it cannot be selected against the current generation.

### 3.1 Source binding

- `SourceBinding::Unbound`: arbitrary text. Results are an unbound lexical query.
- `SourceBinding::Bound { resource, revision, content_digest }`: the BLAKE3 digest of the text is verified **before** acquisition. A mismatch returns `RecognitionError::SourceDigestMismatch`. The evidence records the binding.

### 3.2 Budget

`AcquisitionBudget::FROZEN`:

| Field | Value | On excess |
|---|---|---|
| `max_source_bytes` | 65,536 | `SourceTooLarge` (no truncation) |
| `max_literal_occurrences` | 4,096 | `evidence.completion = Some(LiteralOccurrences)` |
| `max_candidates` | 16,384 | `evidence.completion = Some(Candidates)` |

**An incomplete result is never evidence of absence.** Check `evidence.is_complete()` before concluding that nothing is present. `selection.complete` mirrors the evidence.

## 4. Reading the results

### 4.1 Evidence

`Evidence` fields: `generation_digest`, `publication`, `profile_digest`, `binding`, `source_bytes`, `occurrences`, `completion`, `candidates`.

`Candidate` fields:

| Field | Meaning |
|---|---|
| `identity: IdentityRef` | Authority-qualified identity (`authority`, `namespace`, `local_id`) |
| `surface_id: u64` | Surface identifier, **valid only within this generation** |
| `role: SurfaceSource` | Lexical role of this identity for this surface: Canonical, Alias or AutoAlias |
| `canonical_span: (usize, usize)` | Byte span in the canonicalised text |
| `source_span: (usize, usize)` | Byte span in the **original** text |
| `eligibility: Eligibility` | `Eligible`, `ScopeExcluded` or `BoundaryExcluded` |

Excluded candidates stay in the evidence. Do not discard them to look cleaner; they are the record of why a match was not selected.

### 4.2 Selection

`Selection` fields: `complete`, `spans`, `suppressed`, `excluded`.

Each `SelectedSpan` has `canonical_span`, `source_span` and one `SelectionOutcome`:

| Outcome | Meaning | Action |
|---|---|---|
| `Unique { identity, role, status }` | One identity holds the strongest role on the span | Use it; `status` says whether it is Live, Folded or otherwise resolved |
| `Ambiguous { identities, role }` | Several identities share the strongest role | Present all of them; none is chosen |
| `Blocked { identity, status }` | The chosen identity is `Conflicted`, `DanglingTarget` or `Absent` | Do not treat as recognised; the span is reserved, not resolved |

`suppressed` lists candidates that lost arbitration, with `Suppression::LexicalAuthority { stronger }` or `Suppression::Overlapped { by_span }`.

### 4.3 Ordering rules you can rely on

- Ineligible candidates are removed **before** overlap arbitration. An excluded longer match does not hide a shorter eligible one.
- Overlap is leftmost-longest over eligible candidates.
- Within a span, lower role rank wins: Canonical beats Alias, Alias beats AutoAlias.
- Equal-rank distinct identities are `Ambiguous`. Insertion order, hash order and pattern order never decide.
- A `Blocked` or `Ambiguous` span still occupies its interval, so a shorter match inside it is suppressed, not promoted (semantic change S-14).

## 5. Authority state, quarantine and recovery

An authority is **quarantined** when one of its change sets stopped part-way. While any authority is quarantined:

- `build_generation`, `acquire` and `select` return `LexiconError::Quarantined { authorities }`;
- previously published generations remain valid and immutable.

Inspect with `lexicon.quarantined()` and `lexicon.quarantine_of(authority)`, which returns `Option<Quarantine>` with `{ from_revision, failed_position, cause }`.

**Recovery is full resynchronisation only:**

```rust
lexicon.resynchronise(&owner)?;   // fresh store; committed only on full success
lexicon.build_generation()?;
```

Replay of the failed change set is refused by design (the substrate does not guarantee idempotence). If resynchronisation fails, the lexicon and its quarantine are unchanged.

## 6. Errors you must handle

| Error | Meaning | Response |
|---|---|---|
| `Quarantined { authorities }` | Publication or acquisition refused | Resynchronise the named authorities |
| `StaleGeneration` | Evidence is from another generation, or the mirror moved | Re-acquire against the current generation |
| `NoGeneration` | `build_generation` was never called | Build a generation first |
| `UnknownAuthority(id)` | Authority not registered | Register it |
| `Recognition(RecognitionError::SourceTooLarge { .. })` | Source over the frozen byte bound | Split the text; the bound is not truncated |
| `Recognition(RecognitionError::SourceDigestMismatch { .. })` | Bound text does not match its digest | Do not use the text |
| `Recognition(RecognitionError::Coordinates { .. })` | Internal coordinate mapping failed | Treat as a defect; report it |

Registration can also fail with `AlreadyRegistered`, `DuplicateLocalId`, `RevisionGap` and `RevisionOrder`. These are refusals, not partial successes; the lexicon reports them and does not choose.

## 7. Known restrictions you must not work around

- **Five or more token identity phrases are refused** (`Refusal::TooManyTokens`). This is the inherited four-token restriction (S-9). It is not lifted in PH-02 and must not be bypassed by editing protected crates.
- **Surfaces over 256 bytes are refused** and reported, not skipped silently.
- **Non-ASCII letters separate words.** `Café` canonicalises to `caf`. Match on the canonical form accordingly (F-A5).
- **Boundary rule is `TokenBoundary` in v2.** An ASCII letter or digit next to a match excludes it. `StrictWord` exists but is not the default.
- **Surface identifiers are not durable.** Store only `IdentityRef` and spans, never `surface_id`, across generations.
- **Evidence and selection are not persisted by this crate.** If you persist them, record the generation digest and profile digest with them.

## 8. Performance you should plan around

From `PH02-PERFORMANCE-RECEIPT-V01.json` (release build, synthetic fixtures):

- Recognition over 1 KiB: median 0.018 ms at 1,000 identities; 0.035 ms at 25,000.
- Selection over 1 KiB: 0.69 ms at 1,000; 18.7 ms at 25,000.
- Single-key recognition-relevant mutation (sync + rebuild): 9.2 ms at 1,000; 424 ms at 25,000. Cost is O(live keys) in the protected store (see performance receipt).
- Full resynchronisation: 12.9 ms at 1,000; 598 ms at 25,000; 16.96 s at 200,000 (single sample).

Do not treat these as production capacity numbers. They come from synthetic data, one host, and the measured segments listed in the receipt.

## 9. Things a consumer should not claim

- That a result is a complete census of the text, unless `is_complete()` is true.
- That `Unique` means the identity is authoritative. It means the lexical evidence selected it and its resolution is `status`.
- That `Ambiguous` or `Blocked` spans can be resolved by this crate. They need a decision outside it.
- That PH-02 qualifies Pharos for production. PH-02 completion is scoped First Light; it is not full production qualification.
