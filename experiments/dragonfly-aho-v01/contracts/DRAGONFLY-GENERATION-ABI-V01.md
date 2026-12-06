# DRAGONFLY-GENERATION-ABI-V01

Status: DA-04 interface contract for generation bundles and publication. AI-only engineering review.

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
| `automaton_reused` | True when the automaton was reused from the predecessor. |
| `automaton` | `Arc<Automaton>`, the kernel automaton. |
| `inventory` | `Arc<Inventory>`, the Alex inventory the automaton was compiled from. |

Build entry points:

- `Generation::build(&Snapshot, BuildLimits)`: full build.
- `Generation::build_reusing(&Snapshot, BuildLimits, &Generation)`: reuses the predecessor's automaton when the predecessor's inventory digest and kernel limits equal the candidate's. Otherwise it builds fully and sets `automaton_reused = false`.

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
