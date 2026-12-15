# ORRÆA · Grand Foundation & Lifeboat Verification Receipts

**Commit Branch:** `codex/orraea-grand-foundation-v01`  
**Predecessor:** `70a79eba2af1be6a61fcb431b16e8eb31382087f`  
**Machine-Readable Receipt:** [`ORRAEA-FOUNDATION-RECEIPTS.json`](./ORRAEA-FOUNDATION-RECEIPTS.json)

## 1. Automated Verification Summary

| Suite / Check | Command | Observed Result |
|---|---|---|
| Clippy (default features) | `cargo clippy --offline --all-targets -- -D warnings` | `0` warnings, exit `0` |
| Clippy (`test-fault-injection`) | `cargo clippy --offline --all-targets --features test-fault-injection -- -D warnings` | `0` warnings, exit `0` |
| Inherited BC1 Regression Tests (`tests/bedrock_inheritance.rs`) | `cargo test --offline` | `6/6` passed (updated table count assertion `16 -> 18` for v3 Continuity schema) |
| Typed Memory Contract Tests (`tests/memory_contract.rs`) | `cargo test --offline` | `5/5` passed (all 18 families round-trip, ACL revocation across historical revisions, UTF-8 span safety, temporal unknowns, cross-domain grant isolation) |
| Lifeboat & Migration Tests (`tests/lifeboat_continuity.rs`) | `cargo test --offline` | `3/3` passed (multi-capsule project scope, multi-session continuity, condensation + accidental-drop protection, budgeted resume & zero-leak revocation revalidation, CAS conflicts, fork/merge conflict resolution & provenance, non-governing authority boundary, `v1 -> v3` and `v2 -> v3` live migrations, `Sealed` notebook, `foxglove_perspective`) |
| Integrated Release Tour (`orraea_foundation_tour`) | `cargo run --release --offline --bin orraea_foundation_tour` | `8/8` slices passed in `530.69 ms` |

## 2. Integrated Executable Tour Slices (`ORRAEA-FOUNDATION-RECEIPTS.json`)

1. **`library_v2_slice`**: 6 resources across 5 deduplicated SHA-256 payloads (identical-content `attempt-01`/`attempt-02` preserved as separate identities), exact UTF-8 citation (`"latency=9.4ms"`), custodian promotion history (`["f-r1", "f-r2"]`), legacy Kammi V3 key resolution.
2. **`notebook_v2_slice`**: private draft blocked from peer, non-mutating peer critique attached to `n-r2`, unshare at `n-r3` revoking peer reads on BOTH `n-r2` and `n-r3`, custodian-only `Sealed` entry.
3. **`foxglove_v2_slice`**: dedicated database isolation, branch-scoped timelines (`main` vs `alt-timeline`), chapter-2 disclosure filtering excluding chapter-5 twists (`ch2_reader_count = 1`), holder-qualified beliefs (`mira_holder_plus_reader_count = 2`), `world_truth` gated to owner/custodian.
4. **`agent_memory_and_functional_slice`**: LLM-free retention of raw session log, preference history `["p1", "p2"]` -> `"concise"`, functional capability & experiential tool invocation records.
5. **`cross_domain_and_external_ref_slice`**: unauthorized cross-domain `list_records` denied without count leakage, custodian-authorized external reference transitioning immutably `authorized -> revoked`, owner cross-domain `ReadContent` grant enabling targeted reads without listing.
6. **`persistence_migration_crash_backup_slice`**: SQLite schema `user_version = 3`, idempotent commit replay (`idempotent_replay = true`), online SQLite backup + full `integrity_check().is_ok()`.
7. **`representation_live_organs_slice`**: live invocation of frozen ORRÆA I `C:\ma-reality-vi-20261210\release\the-joining-prepare.exe` and `the-joining-gateway.exe --reality` (`pharos_activate` with `structural: true`, `reality_build`, `pharos_acquire`), producing generation digest `35997a0b93cc07dee741a5bc1429d648d279b1c6ddd0f1af3e68e52b7a2c698b`, `3` occurrences on `jn-harbor`, bound back into `orraea-foundation` and read cleanly via `read_source_span` (`"Secret Harbor"`).
8. **`addendum_01_lifeboat_continuity_slice`**: 3 independent capsules under project `"orraea-proj"`, checkpoint with abruptly terminated session flag, fork/update/merge with explicit conflict resolution, archival, and non-asserting `ResumePackage` (`model_instance_continuity_asserted = false`).
