# PH-01 The Living Lexicon: closeout and semantic change ledger v01

Status: **built and verified in isolation; not integrated, not promoted, not deployed.**
Scope: Pharos native organ inside Memory Ascent. Phoenix is an external consumer and has no adapter here.
Contract basis: `experiments/pharos-ph00-cartography-v01/PHAROS-NATIVE-CONTRACT-V01.md` (frozen) and its append-only `PHAROS-NATIVE-CONTRACT-AMENDMENT-01.md` (A1–A7). Neither document was edited.

## 1. What was built

Crate `pharos-lexicon` in `workspace/` (workspace root with its own `rust-toolchain.toml` pinned to 1.96.0, lint `unsafe_code = forbid`).

| Module | Contract item | Content |
|---|---|---|
| `identity.rs` | A1 rule 5 | `AuthorityInstance{id, namespace}`, `IdentityRef{authority, namespace, local_id}`; never a bare integer; control characters refused |
| `authority.rs` | PH-01 item 1, A1 | `IdentityAuthority` trait with **no mutating method** (`instance`, `snapshot`, `changes_since`); `Lifecycle{Live, Folded{into}}`; `Claim::Fold`; `Change{Upsert, Withdraw, Assert, Unassert, Govern}`; `fixture::FixtureAuthority` whose mutator is an inherent method, reachable only by the owner |
| `profile.rs` | PH-01 item 2, O-2 | `LexicalProfile v1` (`pharos-lexical`, version 1): alias limit 64, key bytes 256 (inherited), anchor minimum 4 bytes, boundary policy recorded; BLAKE3 digest over every policy field |
| `generation.rs` | PH-01 item 4 | `LexicalGeneration` wraps one Chrysalis generation and adds profile digest, authority pins (revision and content digest per authority), anchor view, content digest. No wall-clock input |
| `lexicon.rs` | PH-01 items 3, 5, 6 | `PharosLexicon`: one `LexiconStore`, a per-authority mirror, `register`, `sync`, `apply_change_set`, `build_generation`, `resolution`, `conflicts`, `acquire_exact`, `verify`, `store_for_audit` (doc-hidden) |

Dependencies: `dragonfly-alex` and `dragonfly-chrysalis` by path, consumed **unmodified** from `rust/dragonfly/crates`. `blake3 = 1.8.9`. No application dependency (no Phoenix, Memory Ascent or Kammi crate).

## 2. Authority model (owner decision O-1)

- Each identity is `authority/namespace#local_id`. Two authorities can issue the same local id; both survive as separate identities (test `same_local_id_in_two_authorities_stays_two_identities`).
- Pharos has no universal precedence. A registry fold governs within the registry's authority. A coordinator's claim governs only where the coordinator is explicitly **governed** by the subject's authority (`Govern` list).
- An assertion is accepted only if the asserting authority is the subject's own authority, or it governs the subject's authority, and the namespace matches. Otherwise it is **reported** as `AssertionRefused` (`UngovernedAuthority`, `UnregisteredAuthority`, `NamespaceMismatch`) and has no effect.
- `resolution()` returns one of `Live`, `Folded{into}`, `DanglingTarget{into}`, `Conflicted{targets, own_live}`, `Absent`. Conflicts are reported with every claim; Pharos never picks a winner.
- Withdrawn identities are absent. A fold into an absent target is `DanglingTarget`, never `Live` (addresses finding F1).
- Pharos is not an identity adjudicator. Nothing in the crate writes to an authority.

## 3. Lexical envelope (owner decision O-2)

| Limit | Value | Source | Behaviour on excess |
|---|---|---|---|
| Live keys per Chrysalis store | 200,000 | `StoreLimits::CONSUMER` (inherited) | Refused by the store (`KeyLimit`), reported |
| Keys per bulk batch | 4,096 | `StoreLimits::CONSUMER` (inherited) | Refused by the store (`BatchTooLarge`) |
| Lexical key bytes | 256 | `MAX_SURFACE_BYTES` (inherited, Alex) | Refused with `Refusal::TooLong`, reported as `SurfaceRefused` |
| Explicit aliases per entity | 64 (initial policy) | `LexicalProfile::alias_limit` | Extra aliases reported as `AliasRefused`, never discarded silently |
| Phrase tokens | 4 | `MAX_PHRASE_TOKENS` (inherited, Alex) | Refused with `Refusal::TooManyTokens`, reported |

The four-token restriction is inherited from the qualified admission path and was **not** lifted (amendment A6). It is a candidate semantic change S-9 for PH-02, to be made by parameterised admission in a separate, re-qualified step.

## 4. Keyspaces

- **Surface** keyspace: the Chrysalis inventory and automaton. Surface identifiers are a per-generation view (S-10).
- **Phrase** keyspace: a derived view, the phrase-key buckets of the compiled inventory. It is not a separate FST map.
- **Anchor** keyspace: a derived view (`derive_anchors`). A phrase token becomes an anchor if it is at least `anchor_min_bytes` long and is not a stop word. Anchors are stored in the generation and rederived by `verify()`.
- **Association** keyspace: the Chrysalis store catalog (`EntryKey{entity_id, scope}` → `LexiconInput`). It is the only durable keyed record of which identity carries which surfaces.

## 5. Semantic change ledger (intentional differences from Alex / Chrysalis)

| ID | Difference | Why | Where verified |
|---|---|---|---|
| S-1 | Per-entity alias cap of 64; excess reported | O-2 | `alias_beyond_the_profile_limit_is_reported_not_discarded` |
| S-2 | Surface refusals are returned as `SurfaceRefused`, not skipped silently | Alex `plan_entry` skips refusals silently (dragonfly-alex `Refused` doc) | `surface_over_256_bytes_is_refused_and_reported`, `five_token_surface_is_refused_by_the_inherited_four_token_rule` |
| S-3 | Identity is authority-qualified (`IdentityRef`); the store key is an opaque encoding of it | A1 rule 5 | `same_local_id_in_two_authorities_stays_two_identities` |
| S-4 | Explicit conflict status with every claim reported; no precedence | O-1 | `governed_conflicting_claim_is_reported_and_not_chosen` |
| S-5 | Lifecycle is explicit (Live / Folded); withdrawal makes an identity absent | O-3 | `folded_identity_reports_its_live_target`, `withdrawal_removes_recognition_and_is_reported` |
| S-6 | Generation digest is content-based and includes profile and authority pins | Alex H-4 (no wall-clock) | `identical_authority_content_gives_identical_generation_digest`, `authority_advance_without_surface_change_advances_pharos_only` |
| S-7 | Phrase and anchor views are derived, not separate stores | O-6 (no persistent reverse index in PH-01) | `verify()` rederives anchors and the digest |
| S-8 | Key bytes 256 inherited | O-2 | `profile::tests::key_bytes_cannot_diverge_from_the_qualified_bound` |
| S-9 | Four-token restriction inherited, **not** lifted | A6; reserved for PH-02 | `five_token_surface_is_refused_by_the_inherited_four_token_rule` |
| S-10 | Surface identifiers are not durable across stores or rebuilds | Chrysalis D-01; Pharos never persists them as identity | Stated, not a test |

## 6. Verification

Commands run in `workspace/` with the pinned toolchain:

- `cargo build`: succeeded.
- `cargo test`: **25 passed, 0 failed** (4 unit, 21 integration). Output: `receipts/PH01-CARGO-TEST-OUTPUT-V01.txt`.
- `cargo clippy --all-targets -- -D warnings`: **clean**. Output: `receipts/PH01-CARGO-CLIPPY-OUTPUT-V01.txt`.

Integration tests cover: same-local-id separation; determinism of digests; incremental sync equal to a fresh register (bundle and digest); alias limit; 256-byte, four-token and store key-limit refusals; folded, dangling and conflicted resolution; ungoverned assertion refusal; governed conflict not chosen; withdrawal; eligibility and redundancy classification; scope filtering; partial application of a change set; revision gap refusal; publication advancing on pin change only; publication stable on rebuild; surface-source reporting; and `verify()` detecting a store written around the mirror.

## 7. Not verified, and why

- **Performance is not measured in PH-01.** The Chrysalis costs recorded earlier (about 518 ms per recognition-relevant upsert at 200,000 surfaces; about 640 ms per metadata upsert) are inherited figures, not PH-01 measurements.
- **Recovery after `PartialApplication` is reasoned, not tested.** The mirror and store both keep the changes applied before the failure, and the revision does not advance. Re-presenting the same change set should be idempotent, because redundant upserts and withdrawals report `Redundant`. No test proves this yet.
- **Incremental equivalence is tested for one sequence only** (two inserts, one sync).
- **No concurrency test.** `LexiconStore` has a writer lock; PH-01 does not test multiple writers.
- **No property test over random authority histories.**

## 8. Open items (carry to PH-02 or later)

1. Lift or parameterise the four-token restriction (S-9) by a separately qualified admission change.
2. Measure upsert, sync and generation build on this crate at the consumer envelope.
3. Test partial-application recovery by re-presenting the change set.
4. Decide whether the 64-alias cap is an operating contract or a placeholder; the owner said it may evolve with evidence.
5. Phoenix adapters, Phoenix fold and withdrawal behaviour (O-4): deferred to application integration.
6. Persistent identity lifecycle extensions (O-3): deferred.
7. Persistent reverse occurrence index (O-6): deferred.

## 9. Constraints kept

- No file under `rust/dragonfly` was modified.
- PH-00 contract, cartography and amendment files were not edited.
- No authority, Phoenix or Custody write was made. The crate has no write path to any authority.
- No credentials were read, printed or stored.
- Nothing is committed or pushed.
