# PH-04 · Native Consumer Guide

**Crate:** `pharos-lexicon` ([workspace](file:///C:/code%20land/clean-rust/experiments/pharos-ph04-conservation-of-identity-v01/workspace))  
**Executable 11-Step Demo:** [ph04_conservation_demo.rs](file:///C:/code%20land/clean-rust/experiments/pharos-ph04-conservation-of-identity-v01/workspace/crates/pharos-lexicon/examples/ph04_conservation_demo.rs) (`cargo run --offline -p pharos-lexicon --example ph04_conservation_demo`)

## 1. Read-Only Source Access Over Memory Ascent BC1-03
External writers create and supersede revisions directly through `memory_ascent_bc1_03::Database::apply_change(&ChangeSet)`. Consumers grant Pharos read-only visibility by constructing `Bc1SourceProvider::new(&db, store_instance, store_namespace)`.

- Verify exact bytes for any conserved occurrence binding with `provider.resolve_verified_interval(&occ.source_binding)?`.

## 2. Inspecting Identity Lifecycles & Canonical Merges
- Query single-hop state with `lex.inspect_identity_lifecycle(&id, ext_subject, ext_target)`.
- Resolve bounded multi-hop merge chains with `lex.resolve_canonical_identity(&id, max_hops, &authority_map)`.
- Notice: `FixtureAuthority::with_explicit_withdrawals` enables `Withdrawn` vs `Missing`; bare snapshot-only authorities report `Unknown(OmissionCannotDistinguishWithdrawal)` instead of manufacturing tombstones.

## 3. Conserved Forward, Three Eyes & Reverse Queries
- **Forward:** `acquire_conserved_in_source(&lex, &gen, &provider, &rev_ref, &[&auth], &access, ReadPolicy::RequireCurrent, PopulationMode::SelectedPopulation, ReverseInterpretation::ObservedIdentity, &scope, AcquisitionBudget::FROZEN)`.
- **Three Eyes Composition:** `acquire_conserved_three_eyes_in_source(&lex, &gen, &provider, &rev_ref, &[&auth], &access, ReadPolicy::RequireCurrent, &coop_policy, &scope)`.
- **Batched Reverse:** Construct `AuthorizedSourcePopulation::new(instance, namespace, resources)` and call `occurrences_for_identities(..., &requested_identities, ..., MultiSourceBudget::FROZEN, Some(&cancel_flag), Some(&mut cache))`.
- Check `result.complete_within_authorized_population` (or `incomplete_reasons`) and compare `ReadPolicy::RequireCurrent` vs `ReadPolicy::AllowHistorical`.

## 4. Invalidation & Recovery
- After BC1 revision supersession: call `cache.invalidate_resource(&resource_id)`.
- After alias/lexicon updates or authority merges/withdrawals: call `lex.sync(&auth)?`, `lex.build_generation()?`, and `cache.invalidate_for_lexical_change()`.
- On authority quarantine: recover cleanly via `lex.resynchronise(&auth)?` and validate `lex.verify().ok()`.
