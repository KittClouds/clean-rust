# Phoenix R08 execution contract

**Campaign:** Phoenix × ORRÆNIX R08  
**Successor branch:** `codex/phoenix-r08-hall-editor-20261211`  
**Reference:** R01 commit `bd2e13c07869987c884b4813080aaa7c91dc131b`  
**Storage fixture:** local disposable copy under `D:\phoenix-r08-fixtures`  
**Status:** isolated release candidate; no default-launcher switch

## R08-00 · Preservation

The successor is isolated from the protected R05/R06 release folders. The original worktree and running application processes remain untouched. Exact release file identities are recorded in `R08-00-PRESERVATION.json`.

The Hall fixture is a consistent SQLite backup, kept outside Git and the Library. The app workspace and recovery directory are also isolated under `D:\phoenix-r08`.

## R08-01 · Hall source mount

The `H` rail button opens the Hall of Chronicles panel. It reads the authorized local Foxglove `chronicles` store through the `phoenix_hall_store` process, scoped to that domain. It enumerates series, books, ordered chapter positions, gaps and explicitly numbered variants. The last exact series/book/chapter/variant selection is stored as metadata and reopened only if the same source identities are still present. Opening a chapter supplies its exact source index note ID, revision, chapter key and variant index. The store validates access, current index revision, segment revision heads, UTF-8 boundaries and the chapter SHA-256 before returning bytes.

The panel displays only catalog metadata until a chapter is opened. It does not re-chunk, infer a variant, or write manuscript bodies to logs. Source text is untrusted manuscript content.

## R08-02 · Editing, save and recovery

The existing embedded editor edits the selected Hall chapter. A dirty draft blocks chapter, series, book and workspace-note replacement. Save uses an owner-scoped, operation-ID-bound request with the expected book-index revision and expected source digest. One SQLite `IMMEDIATE` transaction updates or creates UTF-8-safe 48,000-byte segments, archives retired tail segments, updates the exact chapter reference and digest in a new book-index revision, refreshes local FTS, and stores the idempotent receipt. A stale revision returns conflict; retrying an operation ID with different bytes is refused. SQLite is configured for WAL and `synchronous=FULL`.

After a 700 ms quiet period, the editor writes a bounded, versioned recovery snapshot in the local R08 recovery directory. It retains at most two recovery snapshots per chapter variant. Recovery is applied only when the exact book record, chapter key, variant and base content digest still match. The History control lists up to 128 indexed source revisions. Restoring a prior revision loads it as a draft based on the current source head; saving creates a new revision.

The store bridge is read-only by default. The isolated launcher has two explicit write modes: `-FixtureWrites` confines commits to the disposable D: fixture, while `-LiveWrites` opens the signed-in account's local Foxglove store and enables the existing local Owner write contract. The bridge requires the corresponding explicit launch flag; normal launches stay read-only. The qualification run itself uses only the disposable fixture, so no manuscript body is changed during release verification.

## State and limits shown to the owner

- `Saved`: the source transaction committed and returned a revision receipt.
- `Unsaved draft`: local recovery has a durable copy.
- `Save blocked`: the draft remains recoverable; inspect the reported permission, conflict or fixture restriction.
- `Search indexing pending`: the authoring source is committed, but the separately published ORRÆNIX Chrysalis/First Breath snapshot has not been refreshed by this app.

The source commit and derived index publication are separate. R08 does not switch the ORRÆNIX synchronization worker, enable the new author identity in the live publisher, or claim that searches see a newly saved draft.

## Local test launch

From the isolated checkout, use `scripts/Start-Phoenix-R08.ps1`. Default launch is read-only against the signed-in user's local store. Use `-FixtureWrites` for disposable-fixture qualification or `-LiveWrites` when intentionally editing the local Hall; the script launches a separate R08 workspace and does not change R05/R06 shortcuts or profiles.
