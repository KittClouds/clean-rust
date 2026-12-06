# DRAGONFLY-GENERATION-ABI-V01

Status: DA-04 interface contract for generation bundles and publication, amended in DA-05 (recognition fingerprint, reuse fast path, sections 1 and 1a, and section 5). AI-only engineering review.

Implementation: `rust/dragonfly/crates/dragonfly-chrysalis/src/generation.rs`. Automaton: `dragonfly-aho`. Inventory: `dragonfly-alex`.

## 1. Generation

`Generation` fields (public):

| Field | Meaning |
| --- | --- |
| `publication_id` | `0` until published; then the publication identifier (1, 2, ...). |
| `lexical_revision` | Revision of the snapshot the generation was built from. |
| `map_generation` | Chrysalis map generation of that snapshot. |
| `profile` | Normalization and admission profile. Currently `alex-surface-v1`. |
| `kernel_limits` | `dragonfly_aho::Limits` the automaton was built under. |
| `surface_count` | Number of surfaces (equal to `inventory.surfaces.len()`). |
| `inventory_digest` | 32-byte BLAKE3 digest, section 3. |
| `bundle_digest` | 32-byte BLAKE3 digest, section 4. |
| `recognition_fingerprint` | `u128` fingerprint of the snapshot the generation was built from, section 1a. |
| `automaton_reused` | True when the automaton was reused from the predecessor. On the fast path (section 1a) the inventory is shared too. |
| `automaton` | `Arc<Automaton>`, the kernel automaton. |
| `inventory` | `Arc<Inventory>`, the Alex inventory the automaton was compiled from. |

Build entry points:

- `Generation::build(&Snapshot, BuildLimits)`: full build.
- `Generation::build_reusing(&Snapshot, BuildLimits, &Generation)`: reuses the predecessor's work by one of the two paths in section 1a.

## 1a. Reuse paths and the recognition fingerprint

`build_reusing` takes the fast path when all four hold: the predecessor's profile equals `PROFILE`; its kernel limits equal the candidate's; its recognition fingerprint equals the snapshot's; and its surface count does not exceed `max_surfaces`. The candidate then shares the predecessor's automaton and inventory (`Arc::ptr_eq`), copies its digests, and sets `automaton_reused = true`. Nothing is derived. The fast path does not run `Snapshot::surface_records()`, so it does not re-check map against catalog. `Snapshot::check_coherence()` does that check in O(surfaces). The store maintains the fingerprint under the same writer lock and the same mutation as the map.

Otherwise the candidate derives its surface records, its inventory and both digests. It reuses the predecessor's automaton only when the inventory digest, the profile and the kernel limits all equal the predecessor's. Otherwise it compiles the automaton and sets `automaton_reused = false`.

The recognition fingerprint is a `u128` that the store keeps exact by XOR of contributions:

- surface contribution, for each surface with at least one reference: the truncated BLAKE3 of the domain `dragonfly-recognition-surface-v1`, the surface identifier, the pattern, the phrase key and the lowest-rank source (`Canonical` 0, `Alias` 1, `AutoAlias` 2). A surface with no references contributes nothing;
- member contribution, for each pair (phrase key, entry) that at least one surface of that phrase key carries: the truncated BLAKE3 of the domain `dragonfly-recognition-member-v1`, the phrase key, the entity identifier and the scope. A member is counted once however many of its surface's references carry it.

These are exactly the fields that sections 3 and 4 read. Therefore equal fingerprints mean equal digests, and equal digests mean equal fingerprints, both up to a 128-bit collision. The fingerprint does not depend on labels, the lexical revision, the map generation or the physical layout of the map. Casing changes, cancelled changes and physical reconstruction therefore leave it unchanged.

Maintenance: each reference added or removed moves the fingerprint by the change in its surface's contribution, and by the member contribution when the surface's membership of an entry starts or stops. A change set's net effect is the XOR of these moves.

A full build records the ledger's fingerprint in the generation; it does not re-derive it from the surfaces. `Snapshot::check_coherence()` derives the fingerprint and the member multiplicities from the surfaces, compares them with the ledger, and also checks the map against the catalog. It is linear in the surfaces and references, and it is not on the build or publication path.

## 2. Limits and failures

`BuildLimits { max_surfaces, kernel }`. `BuildLimits::CONSUMER` is `max_surfaces = 200_000` and `kernel = Limits::ENVELOPE` (256 bytes per pattern, 200,000 patterns, 64 MiB of pattern bytes, 2^26 states).

`BuildFailure`:

| Variant | Cause |
| --- | --- |
| `Store(StoreError)` | The snapshot is incoherent or otherwise unreadable. |
| `Inventory(InventoryError)` | Duplicate pattern, duplicate surface identifier, or a surface with no references. |
| `Kernel(BuildError)` | The kernel refused the automaton (for example a state limit). |
| `ResourceRefused { surfaces, max }` | More surfaces than `max_surfaces`. Checked before any inventory work. |

A failed build never changes the published generation.

## 3. Inventory digest

BLAKE3 over this byte stream, in order. `put_bytes(x)` is the 8-byte little-endian length of `x`, then `x`.

1. `put_bytes("dragonfly-inventory-v1")`
2. `put_bytes(profile)`
3. the surface count as 8-byte little-endian
4. for each surface in inventory order: `put_bytes(pattern)`, then `surface_id` as 8-byte little-endian

## 4. Bundle digest

BLAKE3 over this byte stream, in order.

1. `put_bytes("dragonfly-bundle-v1")`
2. the 32-byte inventory digest
3. `put_bytes(profile)`
4. the kernel limits: `max_pattern_bytes`, `max_patterns`, `max_total_pattern_bytes`, `max_states`, each as 8-byte little-endian
5. for each surface in order: the source byte (`Canonical` 0, `Alias` 1, `AutoAlias` 2), then the bucket index as 8-byte little-endian
6. the bucket count as 8-byte little-endian
7. for each bucket in order: `put_bytes(phrase_key)`, the entry count as 8-byte little-endian, then for each entry in order `put_bytes(entity_id)` and the scope
8. the scope is four fields in this order: `world_id`, `narrative_id`, `folder_id`, `folder_path`. Each field is the byte `0` if absent, or the byte `1` followed by `put_bytes(value)`.

The implementation collects this stream in memory and hashes it once. The byte stream is the same as an incremental hash of the same fields, so the digests are unchanged by that choice.

## 5. Validation before publication

`Publisher::publish(candidate, expected)` validates the candidate in this order. The first failure returns `Invalid` with the reason.

1. Surface count equals the inventory length.
2. Recomputed inventory digest equals the stored one. Reason: "inventory digest does not verify".
3. Recomputed bundle digest equals the stored one. Reason: "bundle digest does not verify".
4. `Automaton::verify_structure(patterns)` accepts the automaton against the inventory's patterns. Reason prefix: "automaton does not match its inventory".

Shared objects are verified once. A candidate whose inventory and automaton are the same `Arc`s as the serving generation's, and whose digests, profile and kernel limits equal the serving generation's, skips steps 2 to 4. Those objects were verified when the serving generation was published, and they are immutable. Step 1 still runs. The publication cost of a shared candidate is therefore a comparison, not a recomputation (`metadata_only.publish_redundant_ms` in the DA-05 benchmark).

A candidate that only claims to share those objects, with altered digests, takes the full path and is refused (test `a_shared_candidate_with_an_altered_digest_is_still_refused`).

`verify_structure` checks, in time linear in the states and the pattern bytes, the defining recurrences of the construction: the failure link of each state is `goto` applied to its parent's failure link; the dictionary link and the head follow from the failure link and the terminal states; terminal identifiers come from walking each pattern through the trie. `verify_structure_exhaustive` checks the same properties by definition, from each state's string, and is the reference. The two agree on 300 seeded random automata, and both reject a damaged failure link (unit test in `dragonfly-aho`).

## 6. Publication decisions

`PublishDecision`:

| Decision | Meaning |
| --- | --- |
| `Published { publication_id }` | Installed. The previous generation remains valid for readers who hold it. |
| `Redundant { current_publication_id }` | The candidate's bundle digest equals the current one. Nothing is installed. |
| `Stale { candidate_revision, current_revision }` | The candidate is older than the current generation. Nothing is installed. |
| `ExpectationMismatch { expected, current }` | The caller's expectation of the current publication identifier does not hold. |
| `Invalid(reason)` | Validation failed (section 5). |

Installation is a single assignment under a write lock. Readers obtain an `Arc<Generation>` with `current()` and keep it for the duration of their scan.

## 7. Status

`Publisher::status(live_revision)` returns `GenerationStatus { publication_id, lexical_revision, live_revision }`, or `None` if nothing is published. `behind_by()` is `live_revision - lexical_revision`. `is_current()` is `behind_by() == 0`.

A serving generation that lags the live dictionary is still valid. Its status says how far it lags.

## 8. Not in this ABI

- Persistence of generations. They are in memory only.
- Partial or interrupted installation. The installation is one assignment, so there is no partial state to observe. An interrupted publication is modelled by the single-assignment behaviour and is not injected (report, R-DA04-06).
- Serialization of the automaton.
