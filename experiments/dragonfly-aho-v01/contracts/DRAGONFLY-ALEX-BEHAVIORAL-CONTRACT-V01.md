# DRAGONFLY-ALEX-BEHAVIORAL-CONTRACT-V01

Phase: DA-00 · Campaign: `dragonfly-aho-v01` · Status: frozen as the **compatibility target** for DA-01 onward. Verification against the oracle and against Daachorse 0.4.1 is DA-01's responsibility, not this document's.

Consumer: `rust-native/phoenix/crates/phoenix-alex` at `2c672ccd` (see `../inheritance/DRAGONFLY-INHERITANCE-MANIFEST-V01.md`). The matcher-relevant files are byte-identical to `rust/phoenix/crates/phoenix-alex`, so the contract applies to both.

Source identities used for this contract (git blob ids at `2c672ccd`):
`normalize.rs` `fa7174e8…`, `surface.rs` `f31a7969…`, `lib.rs` `3125ce60…` (native), `fuzzy.rs` `c1a59e0a…`.
Matcher: `daachorse = "=0.4.1"`, builder `DoubleArrayAhoCorasickBuilder`, `MatchKind::LeftmostLongest`, `leftmost_find_iter`.

Throughout, "Alex" means this exact-surface path and the cue path, and "Dragonfly semantics" means what the kernel and adapter will guarantee. Where they differ, the difference is listed in section 9.

## 1. Admitted inventory

For each `LexiconEntry` (`lib.rs:68-101`) the surface set is:

1. `label`, source `Canonical`;
2. each `aliases[i]`, source `Alias`;
3. each auto-alias from `generate_auto_aliases(label, kind)`, source `AutoAlias`.

A surface is **admitted** only if `phrase_key(surface)` is `Some`. That holds when (a) `normalize_raw(surface)` is non-empty, (b) after stop-word removal at least one token remains, and (c) the remaining token count is at most `MAX_PHRASE_TOKENS = 4` (`normalize.rs:168-180`).

Admission is a property of the **phrase key**, not of the pattern string. The pattern string that enters the automaton is `normalize_raw(surface)`, which keeps stop words. So `"the smith"` is admitted because the phrase key `smith` survives, and the pattern is `the smith`.

Deduplication: admitted surfaces are keyed by `normalize_raw(surface)` in a `BTreeMap`. When two surfaces share that key, the stored source is the one with the lowest rank (`Canonical` 0, `Alias` 1, `AutoAlias` 2). The bucket is the phrase key of the first surface inserted under that normalized key. Two different normalized strings can share a phrase key (for example `"the smith"` and `"smith"`). They then share one bucket, and that bucket carries every entry registered under the key.

## 2. Pattern identifiers and bucket identifiers

- **Pattern index** `i`: the position of the normalized surface in byte-lexicographic order among the admitted patterns (`lib.rs:134` sorts by `surface`). It is the `value()` that daachorse returns. It is **positional**: it changes whenever the admitted inventory changes, and it is not a stable identity.
- **Bucket index**: the position of the phrase key in lexicographic order among all phrase keys (`lib.rs:115`). It is also positional.
- **Entity identity**: `LexiconEntry.entity_id`, reached through the bucket.
- **Alex hit identity** (`surface.rs:89-120`): for entity-alias hits, `pattern_id = FNV-1a-64(normalize_raw(matched source text))`. This is a deterministic, stable, 64-bit identifier. It is unchecked for collisions. For cue hits, `pattern_id` is the explicit value in `CUE_PATTERNS` (`10001` … `50002`).

Dragonfly does not reuse positional indices as identities. The adapter must supply stable surface identifiers (Chrysalis value or a companion table). Reproducing Alex's FNV-1a identifier is an adapter option, not a kernel property.

## 3. Canonical text and source offsets

`canonicalize_with_offsets(text)` (`normalize.rs:81-116`) produces a canonical string and an offset table. Formally, for each `char c` at source byte `b`:

- `m = lower(c)`, where `lower` maps U+2018 and U+2019 to `'`, maps U+2013 and U+2014 to `-`, and otherwise applies ASCII lowercase (non-ASCII is unchanged).
- If `m` is ASCII alphanumeric, or `m` is in the **joiner set** `{ ' , - , . , _ , / , # , & , U+00B7 }`, `m` is emitted. Its offset is `b`, repeated once per UTF-8 byte of `m`.
- If `m` is whitespace (Unicode), or any other character, a **separator** space is emitted, unless the previous emitted byte was already a space or nothing has been emitted. The offset is `b`.
- Leading separators produce nothing. Trailing spaces are removed, together with their offsets.
- A sentinel offset `text.len()` is appended.

**Canonical alphabet.** `[a-z0-9]`, space, `'`, `-`, `.`, `_`, `/`, `#`, `&`, and the two-byte sequence U+00B7. U+00B7 is a joiner and passes through unchanged, so **canonical text is not ASCII-only**. This is a correction to a plausible reading of `normalize.rs`.

**Span mapping.** For a match `[s, e)` in canonical bytes, the source span is `[offsets[s], offsets[e])`. A span that includes a collapsed separator covers that separator's source bytes. Example: `"a,b"` canonicalizes to `"a b"` with offsets `[0,1,2,3]`, so the match `"a b"` covers source `[0,3)`.

Unsupported: any canonical offset that is not a character boundary in the source. The code uses `text.get(start..end).unwrap_or_default()`, which returns an empty string for such a span, but the code never produces one, because every offset is a character start or the sentinel.

## 4. Pattern normalization

Patterns are `normalize_raw(surface)`, which is `canonicalize_with_offsets` without offsets, with the same alphabet and the same whitespace collapse. Matching therefore compares canonical text with canonical patterns. Case folding is applied to both sides.

## 5. Arbitration (exact path)

Alex calls `leftmost_find_iter(canonical_bytes)` on the daachorse automaton built from the admitted patterns. The recorded contract is:

```
r := 0
repeat:
    s := smallest index >= r at which some admitted pattern occurs in canonical bytes
    p := longest admitted pattern occurring at s
    emit (s, s + |p|); r := s + |p|
```

- Equal-length ties at one start cannot occur, because distinct admitted patterns are distinct byte strings. Duplicates are removed in section 1.
- Matches are emitted in increasing start order, and they never overlap.
- Matches are **non-overlapping**. The overlapping stream is not part of Alex's observable behaviour.

Verification of this recorded contract is DA-01 work (fixtures and daachorse as an external reference). The contract is the claim under test, not a verified fact.

## 6. Consumer filter after arbitration (scope)

`Lexicon::scan` (`lib.rs:294-328`) applies a scope filter **after** arbitration:

```
for each (s, e, p) from the arbitration above:
    bucket := bucket_of(p)
    entries := { entry in bucket : scope_matches(entry.scope, request_scope) }
    if entries is empty: DROP the match; span [s, e) is consumed; resume at e
    else: emit KnownMatch
```

Consequences, which are part of the contract:

- A longer out-of-scope pattern starting at `s` **shadows** a shorter in-scope pattern at the same `s`. The shorter one is never reported.
- The dropped span is consumed. Scanning does not reconsider it, even if an in-scope match starts inside it.

`scope_matches` (`normalize.rs:227-248`) is field-wise. For each of `world_id`, `narrative_id`, `folder_id`, `folder_path`: an entry value of `None` matches any request; an entry value of `Some(v)` requires the request value to equal `Some(v)`.

## 7. Boundaries

- **Exact path: no token-boundary check.** `Lexicon::scan` never tests word boundaries. `"ann"` matches inside `"hannah"`. This was verified by reading `scan` (`lib.rs:294-328`) and by the fact that `is_token_boundary` is called only from `scan_cue_hits` (`surface.rs:128`).
- **Cue path: boundary post-filter after arbitration** (`surface.rs:122-152`). For each `(s, e)` from `leftmost_find_iter`, if `is_token_boundary` fails the match is skipped. The span is already consumed, so this has the same shadowing effect as section 6. Word bytes are `[A-Za-z0-9_]`, tested on canonical bytes.

## 8. Outputs

**Exact path** (`scan`): `KnownMatch { range: TextRange{start,end} (u32, exclusive end), surface: source text slice, entries: scoped bucket entries (cloned), source: ExactCanonical | ExactAlias | ExactAutoAlias, confidence: 1.0 }`. Order is increasing start.

**Batch path** (`scan_surface_hits`, `surface.rs:89-120`): entity-alias hits are sorted together with cue hits by `(source_range.start, source_range.end, pattern_id)`. Each hit carries `snapshot_id` (see section 10), `kind`, `source_range`, `normalized_range` (canonical positions, not source positions), `surface`, `normalized`, `confidence`.

**Cue path**: `kind` from `CUE_PATTERNS`; `normalized_range` = canonical span; `normalized` = the cue surface.

## 9. Divergences and hazards in Alex that the contract records

These are recorded so that Dragonfly neither copies them silently nor claims to match them.

| ID | Alex behaviour | Dragonfly stance |
|---|---|---|
| H-1 | `TextRange` is `u32`; `start as u32` truncates silently for inputs over 4 GiB. | Outside the envelope. Dragonfly refuses inputs above its input limit. |
| H-2 | Admitted surfaces have no length limit; only the token count is bounded. | Dragonfly admits at most 256 bytes (envelope). Longer patterns are **refused**. This is a compatibility gap, reported in section 11. |
| H-3 | `exact_surface_bucket_indices[pattern_index]` and `exact_surface_sources[pattern_index]` are indexed without bounds checks on a `from_bytes` snapshot. A damaged snapshot can panic. | Dragonfly adapter validates every index before use. Persisted state is treated as trusted only by digest and provenance. |
| H-4 | `LexiconBuilder::build` stores `compiled_at = now()`, so two builds of one inventory have different `snapshot_id` values even though the automaton and pattern order are identical. | Dragonfly does not treat snapshot identity as a function of time. Generation identity is a content digest (DA-05). |
| H-5 | Scope filter after arbitration (section 6) shadows shorter in-scope matches. | **Reproduced** as an adapter post-filter, because Alex compatibility is the requirement. The kernel reports full-inventory arbitration only. |
| H-6 | Exact path has no boundary check. | Reproduced: the exact adapter path has no boundary check either. |
| H-7 | `pattern_id` for entity hits is FNV-1a-64 with no collision check. | Adapter may reproduce it for bit compatibility. Kernel identifiers are explicit `u32` values. |
| H-8 | `Lexicon::from_snapshot` fails with `ExactMatcherBuild` if daachorse rejects the set. | Dragonfly kernel errors are explicit and typed. |

## 10. Snapshot, persistence and activation

- `LexiconSnapshot` (`phoenix-types`) holds `version = 1`, `compiled_at`, `fst_bytes`, `entries`, `buckets`, `exact_surfaces`, `exact_surface_bucket_indices`, `exact_surface_sources`, `unique_token_to_entry`, `anchor_to_entries`, `entry_tokens`, `stats`. It is serialized with `bincode::serialize` (`lib.rs:247-254`).
- The daachorse automaton is **not persisted**. `from_snapshot` rebuilds it from `exact_surfaces`. Rebuilding from identical `exact_surfaces` gives identical pattern indices, because the list is already sorted.
- `from_bytes` deserializes without validation beyond bincode and the FST load.

## 11. Compatibility table for DA-00

| Directive §14 item | Alex behaviour (this contract) | Dragonfly declared semantics |
|---|---|---|
| Literal pattern construction | normalized surface, admitted by phrase key (§1) | kernel accepts raw bytes; the adapter performs §1 and §4 |
| Empty pattern | cannot occur: admission requires tokens | kernel refuses with `EmptyPattern` |
| Empty inventory | no matcher; scan returns empty (`lib.rs:296`) | kernel builds an empty automaton; scan returns `Complete` with no matches |
| Duplicate pattern | merged by normalized string; source precedence (§1) | kernel refuses `DuplicatePattern`; the adapter merges per §1 before building |
| Pattern identifier | positional, unstable (§2) | caller-supplied `u32` identifier, stable by contract |
| Stable surface identifier | FNV-1a-64 of normalized matched text (H-7) | adapter supplies identifiers (Chrysalis value or companion table) |
| Match ordering | increasing start (§5) | overlapping: by end ascending, then length descending. Leftmost-longest: increasing start |
| Overlapping | not exposed | kernel mode, exact enumeration |
| Non-overlapping | exact path (§5) | kernel leftmost-longest mode |
| Leftmost-longest | §5 | kernel mode; verified against the oracle in DA-01 |
| Equal-length tie | cannot occur | cannot occur for distinct patterns; refused at build |
| UTF-8 input | `&str` only; canonicalization is over characters | adapter accepts UTF-8 through canonicalization; kernel accepts arbitrary bytes |
| Arbitrary bytes | not accepted | kernel accepts arbitrary bytes |
| Normalized input | §3 and §4 | adapter-owned profile `alex-surface-v1`; kernel receives canonical bytes |
| Source byte offsets | §3 span mapping | adapter maps canonical to source; kernel reports canonical spans |
| Consumer boundary filtering | scope post-filter (§6); cue boundary post-filter (§7) | adapter reproduces both after kernel arbitration (H-5) |
| Error behaviour | `AlexError` at build; empty result at scan | typed errors at build; `Complete` or `Incomplete{reason}` at scan |

## 12. Scope of the claims

- These claims concern the Alex **source as recorded at `2c672ccd`**. They are not claims about Daachorse's internal behaviour outside `leftmost_find_iter` with `LeftmostLongest`.
- The contract does not cover entity resolution (`lookup`, bucket contents beyond the scope filter, fuzzy anchoring, sentence splitting). Those stay with Alex.
- No Alex source is modified by this contract.
