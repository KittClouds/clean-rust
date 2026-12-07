# PH-02 First Light · frozen amendment v01

Directive: `PHAROS-PH02-FIRST-LIGHT-V01`. Campaign: `pharos-ph02-first-light-v01`.
Predecessor: PH-01 checkpoint commit `4c2312c8` (source manifest `experiments/pharos-ph01-living-lexicon-v01/PH01-SOURCE-MANIFEST-V01.sha256`).

This amendment is frozen **before** any authoritative PH-02 measurement. Values below may change only by a new amendment that records the change, the reason and every measurement invalidated by it.

## 1. Predecessor inspection (recorded before any change)

Read: `lexicon.rs`, `generation.rs`, `authority.rs`, `profile.rs`, `identity.rs`, and the substrate APIs they call (`dragonfly-alex` `canonicalize_with_offsets`, `admit`, `plan_entry`, `Inventory::build`, `scan`; `dragonfly-aho` `overlapping`, `leftmost_longest`, `Budget`).

Findings that change the PH-02 design:

- **F-A1 `acquire_exact` is not an overlapping population.** PH-01 calls `dragonfly_alex::scan`, which runs leftmost-longest arbitration over every admitted surface **first**, then applies the scope post-filter. A longer out-of-scope match therefore consumes its span and hides shorter in-scope matches (Alex H-5). The PH-01 path is retained for compatibility and is not the PH-02 evidence path.
- **F-A2 Surfaces carry one source role, but identities carry several.** `Surface.source` is the lowest rank among references. Per-identity role must be derived from the reference list, not from the surface.
- **F-A3 Phrase-key buckets are not surface reference lists.** A bucket holds every entry of every surface sharing a phrase key. Surface references are recovered by admitting each mirror entry with `plan_entry`, which is the same admission the store applies.
- **F-A4 The four-token limit is enforced inside the store.** `LexiconStore::apply` calls `plan_entry` / `admit`. Pharos cannot lift the limit through the store without modifying `dragonfly-chrysalis` or `dragonfly-alex`, both protected. See Section 4.
- **F-A5 Non-ASCII letters are separators.** `canonicalize_with_offsets` maps any character that is not ASCII alphanumeric, whitespace or joiner to a separator. `Café` canonicalizes to `caf`. This is the inherited normalization and is documented, not changed.
- **F-A6 Partial application leaves store and mirror agreeing, but the authority pin does not describe the mirror.** The failed change set does not advance the mirror revision, while the mirror content already includes the applied prefix. The next generation would therefore carry a pin that does not describe its contents. This is the defect addressed by quarantine (Section 6).

## 2. Lexical profile

- `LexicalProfile::v2()`: name `pharos-lexical`, version **2**, normalization `alex-canonical-v1 (inherited)`, alias limit **64**, key bytes **256** (inherited), anchor minimum **4** bytes, boundary **TokenBoundary**.
- `LexicalProfile::v1()` is unchanged. Its digest and the PH-01 registered hashes are preserved.
- A profile's **content** digest identifies it. The name is not the identity.

## 3. Recognition policy (new, digested with the profile)

| Field | Frozen value |
|---|---|
| Lexical authority precedence | Canonical < Alias < AutoAlias (lower rank wins), fixed order |
| Scope eligibility | Dragonfly `scope_matches` semantics, field-wise, applied per candidate before selection |
| Boundary policy | `TokenBoundary`: a neighbouring character that is ASCII alphanumeric makes the occurrence ineligible. Joiners and spaces are boundaries. |
| Strict word boundary (available, not default) | `StrictWord`: neighbours that are alphanumeric **or** joiners make the occurrence ineligible |
| Overlap selection | Two policies: **Evidence** (every admitted occurrence, Aho overlapping order: end ascending, length descending) and **Selected** (leftmost-longest over eligible candidates only) |
| Phrase token limit | `MAX_PHRASE_TOKENS` = **4** (the value enforced by the store; see Section 4) |

Ordering inside a selected span: lower source-role rank wins; equal-rank distinct identities are reported **Ambiguous** and are not chosen by insertion, hash or pattern order.

## 4. Extended phrase admission (S-9): seam declared, restriction preserved

The Chrysalis store admits entries through `dragonfly-alex`, which refuses more than four meaningful tokens. Pharos may not bypass this without modifying protected machinery, and this amendment does not authorise that.

**Consequence:** PH-02 does **not** resolve S-9. Five-token and longer identity phrases are refused with `TooManyTokens`, reported explicitly, and the restriction remains in force. The gate result for extended admission is therefore `PARTIAL` or `FAIL` in scope, not `PASS`.

A separately authorised route is required, for example a Pharos-owned admission path that writes to the store through a parameterised interface. That route is outside this amendment.

## 5. Source preparation and binding

- Source preparation keeps the original UTF-8 text and the canonical text with one source byte offset per canonical byte (plus a sentinel). A canonical interval maps to the original interval `[offsets[s], offsets[e])`.
- Source binding: `Unbound` for arbitrary text, or `Bound{resource, revision, content_digest}`. A bound source is verified by BLAKE3 digest before acquisition. A mismatch is refused.
- No durable reference is created from an automaton ordinal or a process-local identifier.

## 6. Partial-update quarantine (F-A6)

- A failed change set marks its authority **Quarantined** with the failed change position and cause.
- `build_generation` refuses while any authority is quarantined. Previously published generations remain immutable and still describe their own pins.
- Recovery: **full authoritative resynchronisation** (`resynchronise`). Replay is not offered, because the substrate does not guarantee every operation is idempotent.
- A generation built after resynchronisation is compared with fresh construction from the same snapshot.

## 7. Resource bounds (initial operating contract)

| Bound | Frozen value | Behaviour on excess |
|---|---|---|
| Source bytes per acquisition | 65,536 | Refused with `SourceTooLarge` (no truncation) |
| Literal occurrences per acquisition | 4,096 | Result `Incomplete(LiteralOccurrences)`; no further expansion |
| Candidates per acquisition (all eligibility classes) | 16,384 | Result `Incomplete(Candidates)`; expansion stops |
| Store live keys | 200,000 (inherited) | Refused by store |
| Keys per bulk batch | 4,096 (inherited) | Refused by store |

An incomplete result is never evidence of absence.

## 8. Generation reuse

- Recognition-relevant change: a surface set changes. Expected: `automaton_reused() == false`.
- Scope-only or metadata-only change: expected `automaton_reused() == true`. Reuse is asserted through the Chrysalis counter, not inferred from counts.

## 9. Independent reference

A transparent reference (`tests/reference.rs`) computes occurrences by naive substring search over canonical text, using `plan_entry` for admission and its own scope and boundary checks. It does not call the Aho automaton or the Chrysalis generation. Shared with production: the canonicalizer and `plan_entry` admission (both inherited and separately qualified). This sharing is stated in the report.

## 10. Measurement screen (frozen before measurement)

- Build: `--release`.
- Populations: synthetic lexicons of **1,000** and **25,000** identities. A selective **200,000-key** build is attempted only if the remaining ceiling allows it, and is otherwise reported as not measured.
- Operations measured separately: authority snapshot preparation; inventory and generation construction; source preparation; literal recognition (Evidence); selection (Selected); recognition-relevant mutation; metadata-only mutation; resynchronisation.
- Samples: three warm-ups and seven observations for inexpensive operations; medians and sample ranges reported.
- **Aggregate timed experimental ceiling: 900 s** of monotonic wall-clock, including setup, calibration, failed attempts, and teardown. Enforced by the measurement harness. Budget ledger records every timed segment.
- Host conditions recorded: OS, CPU model if available, toolchain, build profile.

## 11. Explicit non-goals

No changes to released Chrysalis, Dragonfly I/II/III or Aho. No Phoenix, Discovery Virus, GENESIS, Firefly or Memory Ascent schema change. No Double Wing III, no Aho campaign, no Thompson, Levenshtein or OSA integration. No persistent reverse index. No remote push. No production deployment.

## 12. Change control

Any deviation from Sections 2–10 requires a new frozen amendment before the affected measurement or verification is repeated, and the earlier result is preserved, not overwritten.
