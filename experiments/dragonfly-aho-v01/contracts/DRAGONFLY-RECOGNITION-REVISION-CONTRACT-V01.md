# DRAGONFLY-RECOGNITION-REVISION-CONTRACT-V01

Status: DA-05 contract. AI-only engineering review. Implementation: `rust/dragonfly/crates/dragonfly-chrysalis/src/store.rs` (fingerprint ledger) and `src/generation.rs` (reuse paths, publication). Evidence: `rust/dragonfly/crates/dragonfly-chrysalis/tests/recognition_renewal.rs` and `experiments/dragonfly-aho-v01/receipts/DRAGONFLY-RECOGNITION-REUSE-RECEIPTS-V01.json`.

This contract answers directive section 43 (recognition conservation), section 44 (renewal tracking) and section 45 (reuse controls). It sets out which changes renew recognition, which do not, and what the consumer can rely on.

## 1. Three identities

Directive section 43 asks the system to distinguish three identities. Each has a carrier in the implementation.

| Identity | What it is | Changed by | Carrier | Renews recognition? |
| --- | --- | --- | --- | --- |
| Physical | The representation of Chrysalis: FST base, buffer, arena, map generation. | `reconstruct` (FST rebuild, arena compaction). | `Snapshot::map_generation()`, `base_bytes()`. Informational only. It is in no digest and no fingerprint. | No. |
| Logical lexical | The authoritative contents: entries (entity, scope, label, aliases, kind) and the references they create. | Any committed mutation that changes an entry. | `LexiconStore::revision()`. Each committed change set advances it. | Not by itself. |
| Recognition | The effective recognition contract: for each surface, its identifier, normalized pattern, phrase key and lowest-rank source; and for each phrase-key bucket, its members (entity and scope). | A change to any of those fields. | The recognition fingerprint (128 bits, maintained by the store) and the two digests (inventory digest for the automaton, bundle digest for everything a scan reads). | Yes. |

The revision counter is logical lexical identity. It is recorded and reported (for freshness), and it is never used to decide renewal. A revision that changes nothing recognition-relevant leaves the fingerprint, the digests and the automaton unchanged.

## 2. Which changes renew recognition

Each row names the test that checks it in `recognition_renewal.rs`.

| Change | Physical | Logical | Recognition | Automaton rebuilt | Publication | Test |
| --- | --- | --- | --- | --- | --- | --- |
| Redundant upsert (same entry) | - | none | none | no | Redundant | `redundant_insertion_and_absent_removal_compile_nothing` |
| Removal of an absent key | - | none | none | no | Redundant | same |
| FST reconstruction, arena reclamation | yes | none | none | no | Redundant | `physical_reconstruction_and_arena_reclamation_do_not_renew_recognition` |
| Label casing change (pattern unchanged) | - | yes | none | no | Redundant | `a_metadata_only_change_reuses_the_generation_without_compilation` |
| An alias dropped that repeats the label's surface, leaving the surface's lowest-rank source (Canonical) unchanged | - | yes | none | no | Redundant | `dropping_an_alias_that_repeats_the_label_renews_nothing` |
| Remove and re-admit in one change set (identifier kept) | - | yes | none | no | Redundant | `removing_and_readmitting_within_one_change_set_keeps_the_identifier` |
| Add and remove a surface before publication (cancellation) | - | yes (revision +2) | none | no | Redundant | `a_batch_that_cancels_before_publication_publishes_nothing_and_reuses_the_automaton` |
| Return to the published inventory | - | yes | none | no | Redundant | `returning_to_the_published_effective_inventory_is_recognised` |
| New admitted pattern | - | yes | yes | yes | Published | `a_new_admitted_pattern_requires_renewal` |
| Removed admitted pattern | - | yes | yes | yes | Published | `a_removed_admitted_pattern_requires_renewal` |
| Surface identifier changed (removed, then re-admitted in a later change set) | - | yes | yes | yes | Published | `a_changed_surface_identifier_requires_renewal` |
| Eligibility (scope) change of an entry | - | yes | yes (bucket member) | no (scope is not in the automaton) | Published (bundle digest) | `an_eligibility_change_renews_the_bundle_and_reuses_the_automaton` |
| Lowest-rank source change of a surface | - | yes | yes (bundle) | no (source is not in the inventory digest) | Published (bundle digest) | `the_fingerprint_agrees_exactly_with_the_digests_on_random_sequences` (random sources) |
| Normalization profile or kernel limit change | - | - | yes | yes | Published | `a_different_kernel_envelope_or_normalization_profile_refuses_reuse` |

Two rows need care.

- The eligibility row reuses the automaton but not the publication. The bundle digest covers every bucket entry with its scope, so a scope change is recognition-relevant, and it renews the bundle. It does not renew the automaton, because the automaton reports surface identifiers and not scopes.
- The identifier rows show that a surface's identifier is part of the recognition contract, because the automaton reports identifiers. A surface removed in one change set and re-admitted in a later one gets a new identifier. That renews recognition even when the lexical content is the same. Section 5 discusses this horizon.

## 3. The ledger: how renewal is decided without hashing the dictionary

Directive section 44 asks for economical tracking that does not require full dictionary hashing after every ordinary mutation.

The store keeps a 128-bit recognition fingerprint, updated by each mutation:

- A surface contributes a value derived from its identifier, pattern, phrase key and lowest-rank source. A surface with no references contributes nothing.
- A bucket member contributes a value derived from its phrase key, entity and scope. A member exists when at least one surface of that phrase key carries the entry. The store keeps a count per member, so that two surfaces carrying the same entry count once in the bundle and the fingerprint.

The fingerprint is the XOR of these contributions. A mutation moves it by the change in the contributions of the surfaces it touches, so its cost is proportional to the references it touches, not to the dictionary. The consumer's decision is a snapshot and a 128-bit comparison.

These fields are exactly the fields the inventory and bundle digests read. Therefore the fingerprint is an exact instrument:

- equal fingerprints mean equal digests (up to a 128-bit collision);
- equal digests mean equal fingerprints.

The second direction matters: a change that leaves the digests unchanged must not renew recognition. It is tested on random mutation sequences (three seeds, 200 steps each). Each consecutive pair of states is checked both ways, and every unchanged pair is checked to reuse the automaton and the inventory by identity (`the_fingerprint_agrees_exactly_with_the_digests_on_random_sequences`).

The digests remain the independent verification. A new recognition object is verified by both digests and by the automaton's structural check before publication (`generation.rs`, section 5 of the ABI). `Snapshot::check_coherence()` recomputes the fingerprint and the member counts from the surfaces and compares them with the ledger.

## 4. What the consumer can rely on

- A published generation recognizes what a fresh compile of the snapshot it was built from recognizes. This is checked as digest equality for reuse and as equal scan output at 200,000 entries (benchmark `metadata_only.reuse_equals_fresh_compile_on_scan`), and as equal recognition on random sequences (the random test).
- Mutations are committed when the call returns. Publication is a separate step that the consumer controls. The serving generation may lag the store. `Publisher::status(live_revision).behind_by()` reports the lag, and a lagging generation is never reported as current.
- A candidate that shares the serving objects is verified once, when it was published (ABI section 5). A candidate that claims to share them with altered digests is refused.
- A reused generation retains only its own small state. It shares the automaton and the inventory with its predecessor (`Arc::ptr_eq`); the benchmark reports its retained bytes.

What the consumer cannot rely on:

- The fast path does not re-run the map against the catalog, and a full build does not re-derive the fingerprint from the surfaces. Both trust the ledger, which is maintained under the same writer lock as the map. `Snapshot::check_coherence()` performs both checks, in time linear in the surfaces. The random sequence test runs it after every mutation, and the consumer can run it at its own boundary if it needs the stronger guarantee on every build.
- Recognition identifiers persist only within one store. A surface removed and re-admitted in a later change set gets a new identifier (section 2).

## 5. Limits of this contract

- Identifier retention across separate change sets. A surface removed and re-admitted in a later change set renews recognition, although its lexical content has returned. To recognize that return without renewal, the store would keep retired identifiers until the next publication. That is a bounded change, and it is listed as an owner decision in the cancellation horizon report. It is not implemented here.
- Matching semantics and the normalization contract are constants of the profile (`alex-surface-v1`) and the kernel version. Changing them is a code change, not a data change, and the profile is part of the inventory digest, so such a change renews recognition by construction.
- Scale. The contract holds at the consumer limit of 200,000 live keys. Above it the store refuses the change with `KeyLimit`. The DA-05 harness hit that refusal once, when its first run added a surface to a full population (`KeyLimit { keys: 200001, max: 200000 }`); the harness now reserves one slot. The refusal path has no dedicated test yet (residual R-DA04-05 stays open).
