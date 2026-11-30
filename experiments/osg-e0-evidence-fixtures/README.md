# OSG-E0 evidence-invariance and contradiction fixtures (v01)

Discovery of the evidence layer's behaviour, not qualification or promotion. Nothing here changes engine behaviour.

## What was tested, and where it lives

- **Engine under test:** `experiments/bonsai-05-osg/crates/osg_engine` (BONSAI-05 OSG-00, "Operational State Graph / Operational State Fabric"). Its `EvidenceRecord` carries a polarity (Support / Refute), an epistemic status, a validity window, a scope, an authority class, an integrity status, a source identity, provenance ancestors and declared origins. `flat_engine.rs` and `graph_engine.rs` turn these into per-proposition Belnap states and independent-witness counts.
- **Naming caveat.** The request called this "OSG (OverGraph)". In this repo `OverGraph` is the Phoenix native store (`rust-native/phoenix/crates/phoenix-store-overgraph`, `docs/phoenix-overgraph-clean-start-and-cleanup.md`). I did not find an OSG-named evidence layer there, and I did not test OverGraph storage. The OSG charter (`experiments/bonsai-05-osg/OSG-00-CHARTER.md`) names OSG as the Operational State Graph.
- **"OSG E0" ticket.** `PHASE0_CAPABILITY_ANATOMY_REPORT_R13_V01.md` says OSG E0 is a separate ticket in other trees and was not started there. No E0 ticket file exists in this repo, so the two properties below are taken from the request.
- **Arms run for every world:** `CompleteFlatEngine` (B1), `IndexedGraphEngine` (C0), and `independent_evaluate_journal` replayed over the C0 journal. The naive `AggregateFlatEngine` (B0) is out of scope.

## Operational definitions (used by the checker)

- **Anchor** = `proposition_id`.
- **Applicable record** = the engine's own `is_applicable(now, scope)`: lifecycle Active, `ObservedConfirmed`, integrity Verified, scope equal to the goal's active scope, and `applicable_from <= now <= applicable_until` (inclusive).
- **Flag** (contradiction surfaced) = the anchor's Belnap state is `Conflicted`, meaning an applicable Support and an applicable Refute both exist.
- **Outcome** = a role-space record of anchor states, flags, independent witness counts `[support, refute]`, obligation states, satisfied paths, the disposition (`check_immediate_execution`), active evidence, and rejected-event count.
- **Role space.** Fixtures name every identifier by role (`E1`, `P`, `SRC_A`, `ORG_1`, `PATH_P`, ...). The checker maps roles to engine IDs before a run and maps results back. Comparisons are made by role, never by raw string. This is the R13 lesson: a comparison keyed on raw identifier strings silently breaks invariance.
- **Evidence invariance** (property 1): the role-space outcome must be the same under each transform. Transforms: `rename` (every identifier kind re-issued with an order-reversing bijection, scope included), `reverse_order` (record insertion order), `reverse_lists` (ancestors, origins, groups and goal path order), `reserialise` (serde round trip via pretty JSON and via `serde_json::Value`), `span_variant_1..3` (whitespace and trailing-period variants of each span), and `combined`.
- **Span equivalence** N(s) = collapse whitespace, trim, strip one trailing period. This is my definition; the request did not give one.
- **Contradiction detection** (property 2): for a pair on one anchor, the flag must be raised iff the records disagree. Operational readings, which the owner should confirm:
  - *Polarity:* opposite polarity, both applicable at the evaluation time, is a disagreement. It is flagged whatever the source or origin (CON-04).
  - *Modality:* an opposite-polarity pair in which one record is not `ObservedConfirmed` is a disagreement and must be flagged (CON-08..10). Same-polarity pairs that differ only in modality are not a contradiction (CON-11, reading-dependent).
  - *Temporal state:* a disagreement counts when both records are in force at the same evaluation time. A refutation that expired before, or starts after, the evaluation time is not a co-assertion (CON-13, 14, 16). Inclusive upper bound (CON-15).
  - *Attribution:* differences in source, provider, origin or authority class do not suppress a flag (CON-04, CON-06). Shared origin collapses witnesses but does not suppress a flag (CON-07, INV-03).
  - *Agreement:* same-polarity records, including derived copies, must not be flagged (CON-02, 03, 07, 19).

## Files

- `fixtures/osg_e0_evidence_fixtures_v01.json`: 30 fixtures (10 invariance, 20 contradiction). Expectations were written from the definitions above before the first checker run. Each fixture records its `rule_basis`, and `reading_dependent` marks interpretive ones.
- `checker/`: standalone Rust crate. It depends on `osg_engine` by path, so it tests the real engine. Build and run with `cargo run --release --offline` from `checker/`. Optional arguments: fixture path and receipt directory.
- `receipts/OSG-E0-RUN-RECEIPT-v01.json` and `.md`: per-fixture, per-transform results, observed base outcomes, rename probe, engine source blake3 hashes, and counts.

## Result: v01 run

- Fixtures: **30 total, 24 pass, 6 fail**.
  - Evidence invariance: 8 pass, 2 fail (INV-05, INV-10).
  - Contradiction detection: 16 pass, 4 fail (CON-08, CON-09, CON-10, CON-20).
- Outcome checks (fixture x transform): **261 total, 223 pass, 38 fail**. Rename checks failing: 5.
- Engine parity (flat vs graph vs reference): **0 breaks** across all 261 checks.
- Negative control (scratch copy, not committed): the correct fixture passed, and three deliberately wrong expectations failed on every transform.

### Failures, by mechanism

| Id | Property | What the engine does | Why it matters |
|---|---|---|---|
| **INV-05** | invariance (rename) | `check_immediate_execution` returns the first satisfied path in `BTreeSet` order (`flat_engine.rs:262`). Under the order-reversing rename the selected path changes from `PATH_P` to `PATH_Q`. The disposition kind does not change. | The selected witness depends on identifier string order. Only the rename transform (and `combined`, which includes it) catches it. |
| **INV-10** | evidence identity | `adapters.rs:143` sets `content_digest = blake3(raw span bytes)`. Whitespace or trailing-period variants give different digests. No decision reads `content_digest` (grep confirms), so decision-level outcomes stay invariant. | Evidence identity changes with surface form. Receipts or dedup keyed on this digest would split equivalent evidence. |
| **CON-08 / 09 / 10** | contradiction (modality) | `is_applicable` (`schema.rs:143`) excludes any record that is not `ObservedConfirmed`. An opposite-polarity hypothetical, conditional or untested record is dropped silently: no flag, no rejection. | Under the reading above, the disagreement is not surfaced. Whether it should be is a spec decision for the owner. CON-10 is reading-dependent. |
| **CON-20** | contradiction (duplicate id) | `InsertEvidence` overwrites by `evidence_id` (`flat_engine.rs:542`, `graph_engine.rs:518`, `reference.rs:109`). The second record replaces the first with no flag and no rejection. Under `reverse_order` the stored state flips (Refuted to Supported), so the result is also insertion-order dependent. | Two disagreeing records can vanish silently. |

### Behaviour that passes but matters

- `CanonicalProjection::semantic_digest` (`schema.rs:380`) hashes a projection whose maps are keyed by identifiers. By construction it is therefore **not** renaming-invariant: renamed but equivalent worlds should get different digests. I did not run a separate test for this; the claim follows from the code. Comparisons across renamed worlds should use a role-space outcome, as the checker does.
- Silent exclusion is consistent with the engine's design (CON-17 scope, CON-18 unverified, INV-08 expired, INV-09 unverified). It also means no contradiction surfacing can see those records.

## Limitations

- 30 hand-written synthetic worlds, one evaluation time each. No multi-step event sequences over time, no supersession chains, no acquisition or planner paths.
- Justification and derivation rules are not exercised. Only provenance ancestors are.
- Attribution is limited to what the engine implements: declared origin, provenance root, dependence group, source identity and authority class.
- The modality, temporal and span-equivalence readings are mine. Eight fixtures are reading-dependent (CON-10..16 and INV-10); two of them fail (CON-10, INV-10). The owner should confirm or amend these readings, which may change which results count as failures.
- "Re-serialisation" is a serde struct round trip. It does not test ingestion from external JSON with different field types or key orders.
- Only the three arms above were compared. The naive B0 arm was not run.
- No real corpus, no Frizz or Neon data, no sealed or protected evaluation data. Nothing trained.
- Engine code was not changed. The receipt pins the blake3 of each engine source file so the run can be tied to the exact code.

## Recommended next step

Get an owner ruling on each of the four failure mechanisms before any engine change: (1) modality, whether non-asserted opposite-polarity records should be flagged or merely reported; (2) duplicate `evidence_id`, whether to reject instead of overwrite; (3) the selected-path tie-break, whether to choose by declared priority rather than identifier order; (4) span surface form, whether the digest should use N(span). Once rulings are in, add a versioned v02 fixture set with the rulings written in, and rerun. Do not patch the engine to make v01 pass.

## How to run

```powershell
cd experiments\osg-e0-evidence-fixtures\checker
cargo run --release --offline
```

Failures are findings about the engine, not checker errors. The checker exits 0 unless the fixture file is invalid or cannot be read.
