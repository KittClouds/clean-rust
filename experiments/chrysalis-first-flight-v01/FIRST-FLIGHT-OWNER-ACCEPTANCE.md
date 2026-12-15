# FIRST FLIGHT · Owner acceptance

Campaign: `LEXICON-CHRYSALIS-FIRST-FLIGHT-V01` · Date: 2026-12-06
Disposition accepted: **CHRYSALIS_PRODUCTION_QUALIFIED_SCOPED**
Status: accepted for adoption within the production contract (`CHRYSALIS-PRODUCTION-CONTRACT.md`), subject to the dependency advisory recheck before adoption (recheck completed 2026-12-06, section 4).

## 1. Owner acceptance, as given in chat

> OWNER ACCEPTANCE · CHRYSALIS FIRST FLIGHT
>
> Accept `CHRYSALIS_PRODUCTION_QUALIFIED_SCOPED`.
> Resolve D-1 through D-7 as follows:
>
> * D-1: Require the finish call after each completed bulk batch.
> * D-2: Require serialized mutation ownership at the consumer boundary.
> * D-3: Accept measured full-range search blocking. Document its operational implications.
> * D-4: Accept the observed synchronous reconstruction and bulk-finish pauses within the qualified operating contract. These measurements are not universal latency guarantees.
> * D-5: Accept the completed sustained-operation qualification. No repeat run is required.
> * D-6: Accept the documented tombstone residue behavior under the retained P0 policy, subject to successful consolidation checks.
> * D-7: Accept the inherited formatting discrepancies. Do not modify qualified source for cosmetic reasons.
>
> Authorize one documentary closeout to record these decisions and retain the FFQ-00 through FFQ-06 Library manifests using explicit paths and established evidence-hygiene rules.
> Preserve the qualified crate, package hash, release tag and protected historical records.
> No further qualification experiments are required.
> The release is approved for adoption within its established production contract, subject to the required dependency advisory recheck before adoption.
> Consumers shall enforce the operating envelope, use trusted persisted representations, preserve coherent checkpoint pairing and take responsibility for durable storage.
> No remote push, public publication or automatic downstream deployment is authorized.
>
> FIRST FLIGHT ACCEPTED.
> CHRYSALIS IS RELEASED FROM THE QUALIFICATION LABORATORY.

## 2. Decisions recorded

| ID | Owner decision | Where it is recorded | Operating limit that follows |
|---|---|---|---|
| D-1 | Require the finish call after each completed bulk batch. | Contract §4; handoff, consumer obligations | The bulk-then-finish pattern is required. Without the finish call the rebuild is deferred to a later call. |
| D-2 | Require serialized mutation ownership at the consumer boundary. | Contract §3; handoff, consumer obligations | The consumer must allow only one mutating caller at a time. The crate serialises mutations internally, but correctness of the consumer's use is the consumer's responsibility. |
| D-3 | Accept measured full-range search blocking. Document its operational implications. | Contract §3 | A full-range search at 200,000 keys holds the shared lock for about 210 ms and blocks writers for that time. Schedule such searches outside mutation-heavy windows. Bounded or prefix searches measured 0.21 to 0.39 ms with 302 hits. |
| D-4 | Accept the observed synchronous reconstruction and bulk-finish pauses within the qualified operating contract. Not universal latency guarantees. | Contract §4 | Measured on one host: rebuild-triggering mutations up to 1,077 ms, and the bulk-finish call up to 1,336 ms. These are observations for this envelope and host. They are not latency guarantees. |
| D-5 | Accept the completed sustained-operation qualification. No repeat run is required. | Contract §4 | 30 minutes, 48,540,000 operations, 0 errors. The FFQ-04 late decline of about 11% was not reproduced in FFQ-07. Its cause is still unestablished, and the owner has accepted the result without it. |
| D-6 | Accept the documented tombstone residue behaviour under the retained P0 policy, subject to successful consolidation checks. | Contract §5 | Tombstones stay below 3/7 of live keys under the 0.3 deletion ratio (about 85,714 at 200,000 keys). Peak observed: 80,000. The consolidation checks are read as in section 3. |
| D-7 | Accept the inherited formatting discrepancies. Do not modify qualified source for cosmetic reasons. | Ledger section A2; contract §8 | `cargo fmt --check` reports 23 hunks in baseline lines that FFQ did not add. Qualified source is unchanged. |

## 3. Interpretation recorded for D-6

The owner's wording, "subject to successful consolidation checks", is read as the retained-policy consolidation checks from FF-G9: the rebuild-threshold behaviour exercised by `tests/e2e.rs` (explicit `rebuild_adds_count` and `rebuild_dels_ratio` settings), together with the candidate's full test run at `e19c5d36` (98 of 98 passed, 0 failed). Those checks have passed. No separate consolidation check was defined or run. If the owner intended a different check, it is not in the record, and this acceptance does not cover it.

## 4. Advisory recheck (completed before adoption)

- Tool: cargo-audit 0.23.0, run against `rust/incremental-fst/Cargo.lock`, blob `ab5377e0…`, the lockfile of the qualified candidate.
- Database: RustSec at commit `7720381b` (2026-12-05), 1,617 advisories. The database was fetched on 2026-12-06, and its head was unchanged by the fetch.
- Result: plain run exit 0, `--deny warnings` exit 0. 0 vulnerabilities, 0 warnings, 0 yanked crates across the 15 packages.
- The earlier run on the same lockfile (`receipts/ff07-advisory-cargo-audit-v01.json`) gave the same result.
- Repeat the check immediately before any adoption made after this date, and after any lockfile change.

## 5. Consumer obligations (owner acceptance)

Every consumer of this crate must:

1. **Enforce the operating envelope** (contract §2): up to 200,000 base and logical keys, keys up to 256 bytes, bulk calls up to 4,096 keys.
2. **Use trusted persisted representations** only: bytes produced by this crate and verified against a consumer-chosen digest before use. Do not restore from external FST files (R-F14).
3. **Preserve coherent checkpoint pairing**: the base bytes and the buffer must come from the same checkpoint, be stored together, and be restored together.
4. **Take responsibility for durable storage** and interruption handling. The crate writes nothing (R-DUR).
5. **Serialize mutation ownership** at the consumer boundary (D-2).
6. **Call the finish method after each completed bulk batch** (D-1).

## 6. Identities and what is preserved

- Crate: `incremental-fst` 0.1.0, `publish = false`.
- Candidate commit: `e19c5d36c0cd7d1008ba5ae73b1671be2640ccd3`. Crate tree `e3b5bd3fecba8e971a09fd8816357b1e911f1ebc`. Source tree `5cd86e4e0f069fc92f02d87c1a47cee86a7695af`.
- Package: `experiments/chrysalis-first-flight-v01/release/incremental-fst-0.1.0.crate`, sha256 `d6e0d2b79e4097737b24ac719ab5e22a682a513207930a2440b22c06464396ea`. Unchanged by this closeout.
- Final release tag: `chrysalis-first-flight-v01-scoped` at `013140cc63aacc4624eff862ea3683a1fea31c8a`. Unchanged by this closeout. No new tag is created.
- Earlier BLOCKED record: tag `chrysalis-first-flight-v01` at `29a141b3fd4149a97fac5d169634ffe0f6eea882`. Unchanged.
- Protected historical records (the FFQ-00 to FFQ-06 documents, receipts and `FF-GATE-MATRIX-V01.json`) are unchanged by this closeout.

## 7. Scope of this acceptance

- **Authorised and done:** one documentary closeout, which records the decisions and retains the FFQ-00 to FFQ-06 Library manifests by explicit path.
- **Not authorised and not done:** remote push, public publication, automatic downstream deployment.
- **No further qualification experiments** are part of this release.
- **Evidence hygiene:** Library request sidecars (`*.kammi-request.json`), logs, scratchpad files and Library read-back output are not committed. The manifests were checked for credentials, identifiers and local paths before retention.
