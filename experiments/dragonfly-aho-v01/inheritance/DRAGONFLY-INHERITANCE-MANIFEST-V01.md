# DRAGONFLY-INHERITANCE-MANIFEST-V01

Campaign: `dragonfly-aho-v01` · Directive: `DRAGONFLY-I-DA-01-V01` · Phase: DA-00 (anatomy)
Branch: `dragonfly-aho-v01` (created from `2c672ccd`, the Chrysalis owner-acceptance commit)
Status: recorded 2026-12-06. Inheritance facts only. Nothing here is qualification evidence.

Directive text (protected input, verbatim): `inheritance/DRAGONFLY-I-DIRECTIVE-DA-01-V01.md`
(sha256 `3265df7d41f3f553e79909aec99085711efa03f7a1abafde63d1089d19d785ef`).

## 1. The intended consumer

The directive requires the exact Alex lineage that will consume Dragonfly to be confirmed before compatibility is frozen. Two Alex trees exist in this repository.

| Tree | Alex crate | Last change to the Alex path | Consumers that depend on it by path |
|---|---|---|---|
| `rust-native/phoenix` | `phoenix-alex` | `b0127026` (2026-06-13) | `program-infrastructure/kammi-hybrid-runtime` (`crates/p3-runner`), `phoenix-graph-rebuild`, `phoenix-rel-post`, `phoenix-api`, `phoenix-dynamic-ner`, `phoenix-analysis-bridge`, `phoenix-analytics`, `phoenix-automata`, `phoenix-ingest-overgraph`, `phoenix-text`; the Tauri host reaches it through `phoenix-graph-rebuild` |
| `rust/phoenix` | `phoenix-alex` | older line (`rust/phoenix` tree last changed 2026-08-08) | `phoenix-analytics`, `phoenix-automata`, `phoenix-dynamic-ner`, `phoenix-graptor`, `phoenix-index`, and others inside that workspace |

**Determination.** The intended consumer is `rust-native/phoenix/crates/phoenix-alex`. It is the tree the Kammi hybrid runtime and the Tauri graph-rebuild path build against, and it carries the most recent activity. The `rust/phoenix` tree is recorded as a sibling line, not the consumer. Its matcher behaviour is shown to be identical (section 4), so the contract is written once and applies to both.

## 2. Dependency pins and lockfiles

| Item | Value |
|---|---|
| Workspace pin, native tree | `rust-native/phoenix/Cargo.toml:82` `daachorse = "=0.4.1"` |
| Workspace pin, sibling tree | `rust/phoenix/Cargo.toml:60` `daachorse = "=0.4.1"` |
| Locked version, native tree | `rust-native/phoenix/Cargo.lock` `daachorse 0.4.1`, checksum `96cc885f4286070f147ac1359bcd6d21eabe792074cfea05886744e57c81a82f` |
| Locked version, sibling tree | `rust/phoenix/Cargo.lock` `daachorse 0.4.1`, same checksum |
| Historical protocol pin | `experiments/bend-ac-00/oracle/Cargo.toml` `daachorse = "=0.4.1"`, `Cargo.lock` same checksum |
| Cached crate | `~/.cargo/registry/cache/.../daachorse-0.4.1.crate`, sha256 `96cc885f4286070f147ac1359bcd6d21eabe792074cfea05886744e57c81a82f` (equal to the lock checksum) |
| Other Daachorse lineages in lockfiles (verified by grep over all `Cargo.lock` files) | 21 lockfiles resolve to `0.4.1` (including `kammi-hybrid-runtime`, `kammi-link-v01`, `src-tauri`, `rust/phoenix`, `rust-native/phoenix`, and the `phoenix-spikes` and `forge` trees). Four GLiNER-related lockfiles resolve to `1.0.1` (`experiments/phoenix-gliner25-eval`, `experiments/phoenix-forge-lane-a-20261127/vendor/gliner25-rs-f01`) and `3.0.3` (`rust-native/phoenix-gliner25`, `experiments/phoenix-forge-lane-a-20261127/f01-gpu`). Those lineages are not Alex and are outside this contract. |

**Primary behavioural reference, frozen:** Daachorse `=0.4.1`. **Additional reference:** Daachorse 5.1.0, upstream commit `7e94aa16917fd97c19f77f5791117bd1ba4018f4` (directive §10). It is not a production dependency.

## 3. Matcher construction sites in the native Alex tree

| Site | Construction | Pattern source | Purpose |
|---|---|---|---|
| `phoenix-alex/src/lib.rs:226-235` (`Lexicon::from_snapshot`) | `DoubleArrayAhoCorasickBuilder::new().match_kind(MatchKind::LeftmostLongest).build(&snapshot.exact_surfaces)` | normalized surfaces from the snapshot | exact surface recognition (the Alex "known match" path) |
| `phoenix-alex/src/surface.rs:154-168` (`cue_matcher`, `OnceLock`) | same builder and match kind | `CUE_PATTERNS` (22 surfaces, IDs 10001–50002) | cue recognition with a token-boundary post-filter |

Scanning call sites: `Lexicon::scan` (`lib.rs:294-328`) with `leftmost_find_iter`, and `scan_cue_hits` (`surface.rs:122-152`) with `leftmost_find_iter`.

Downstream callers of `scan_text` / `scan_surface_hits` / `build_lexicon` (25 Rust files reference `phoenix_alex`): `phoenix-graph-rebuild/src/builder.rs:57-58`, `phoenix-rel-post/src/worker.rs:2176,2274`, `kammi-hybrid-runtime/crates/p3-runner/src/main.rs:1082-1086`, `phoenix-api/src/lib.rs:488-505`, `phoenix-dynamic-ner/src/known_lane.rs:64` (`fuzzy_anchor`). Dragonfly does not replace the entity-resolution stage behind these calls.

## 4. Demonstrated correspondence between the two Alex trees

Git blob identities, `HEAD` at `2c672ccd`, computed with `git hash-object`:

| File | `rust/phoenix` | `rust-native/phoenix` | Result |
|---|---|---|---|
| `src/surface.rs` | `f31a7969a243002fc321778d8506a4c186e3d7f9` | same | identical |
| `src/normalize.rs` | `fa7174e831ec9f1bf991d2ea2906900b06bf03a3` | same | identical |
| `src/fuzzy.rs` | `c1a59e0a9379b9c7c9b68a6296515b18e9229037` | same | identical |
| `src/lib.rs` | `e4253b3a47dd7bacac2c2e42168d36b5837cfe4b` | `3125ce609bfe64b770935d6a3c87a679031dec9e` | differs only by `pub mod api;` (diff: one added line) |
| `src/sentence.rs` | `c520fa65d2164cdf04467fafef1cc6116a8d119d` | `971b5964c2002401334fa0a97d87768e37ad4f3c` | differs; sentence segmentation, not matching; outside the contract |

The matcher, canonicalization, admission and cue code are therefore byte-identical in both trees. The claims in `DRAGONFLY-ALEX-BEHAVIORAL-CONTRACT-V01.md` apply to both.

Note: `rust-native/phoenix/crates/phoenix-alex/src/api.rs` exists only in the native tree (43 lines). It is a thin wrapper that calls `LexiconBuilder::build`, `Lexicon::from_entries`, `Lexicon::from_snapshot`, `Lexicon::lookup`, `scan`, `scan_surface_hits`, `fuzzy_anchor` and `exact_surface_patterns`. It adds no matching logic.

## 5. Inventory, identifiers and normalization sources (pointers)

- Entry shape: `phoenix-types/src/lib.rs:651` (`LexiconEntry`: `entity_id`, `label`, `aliases`, `kind`, `gender`, `number`, `scope`).
- Scope shape: `phoenix-types/src/lib.rs:103` (`ScopeKey`: `world_id`, `narrative_id`, `folder_id`, `folder_path`).
- Normalization and admission: `phoenix-alex/src/normalize.rs` (`normalize_raw` 52, `canonicalize_with_offsets` 81, `strip_possessive` 146, `phrase_key` 168, `scope_matches` 227, `MAX_PHRASE_TOKENS = 4` at line 7, `LEGACY_STOP_WORDS` at 10-16).
- Builder: `phoenix-alex/src/lib.rs:58-195`.
- Persistence: `LexiconSnapshot` (bincode), `Lexicon::to_bytes` / `from_bytes` (`lib.rs:247-254`).

## 6. Recovered inheritance from the Kammi Library and experiments

- `experiments/bend-ac-00/` (README, PROTOCOL `DRAFT_NOT_SEALED`, `oracle/` Rust fixture generator with `daachorse = "=0.4.1"`, `fixtures/`). Phase 1 never ran Bend (Windows host has no supported Bend host). Its oracle definition is the source of the three-part contract in the directive (`DoubleArrayAhoCorasickBuilder`, `MatchKind::LeftmostLongest`, `leftmost_find_iter`). It states that Alex's use site exposes only matching, not states or failure links. It is inheritance material and not qualification evidence.
- Discovery Virus native recognition instruments (`experiments/discovery-virus-dv-00a-v01/`), a `phoenix-alex` consumer. Not reviewed beyond its Cargo manifest in this phase.
- Chrysalis cancellation and consolidation research: `experiments/chrysalis-first-flight-v01/` (FF-G9, D-6, tombstone residue bound 3/7). This is the protected baseline for DA-04 and DA-05.

## 7. Not done in DA-00 (scope statement)

- No Daachorse source file was opened in this phase. Only lockfiles, manifests and the cached `.crate` checksum were inspected. See `DRAGONFLY-CLEAN-ROOM-PROVENANCE-V01.md`.
- No Alex or Chrysalis production source was modified.
- `BEND-AC-00` was not executed. It is cited for lineage only.
