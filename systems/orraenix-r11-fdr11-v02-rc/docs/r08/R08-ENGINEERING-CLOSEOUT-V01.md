# Phoenix R08 engineering closeout

**Attempt:** `phoenix-r08-20261211-a001`  
**Successor branch:** `codex/phoenix-r08-hall-editor-20261211`  
**Parent:** `orraenix-r01` at `bd2e13c07869987c884b4813080aaa7c91dc131b`  
**Disposition:** `BOUNDED_R08_IMPLEMENTATION_COMPLETE__SYNTHETIC_SAVE_PATH_QUALIFIED__LIVE_WRITES_OPT_IN`

## Result

R08 adds the Hall of Chronicles to an isolated Phoenix shell successor. The Hall panel navigates the existing Foxglove series, eight books, chapter positions and explicit variants. Opening a chapter follows its exact source references and validates the book-index revision, segment revision vector, UTF-8 boundaries and content digest. The editor does not re-chunk or invent source identities.

Saving is implemented in the local notebook store as an owner-scoped, idempotent compare-and-swap transaction. Changed UTF-8-safe segments, retired tail segments, the new book index revision, local FTS update and operation receipt are committed atomically. The editor exposes save, discard, history and draft restoration. Recovery snapshots are bounded and bound to source revision, chapter and variant.

## Verification

- R05 and R06 protected release files were re-hashed at closeout: **5/5 matched** the preservation receipt.
- The isolated Phoenix shell `cargo check --locked -p phoenix-shell` passed.
- Final shell binary built from the final source to `D:\phoenix-target-overgraph-r08-a001\debug\phoenix-library-shell.exe` (151,595,008 bytes; SHA-256 `7a9e747b8a54f465994f815ff0213fe671b23e0ef5227feb45bcf557e84ef3d9`). The R08 launcher points to this isolated output.
- Final `phoenix_hall_store.exe` bridge built from the repaired store source in the same target (3,747,840 bytes; SHA-256 `e0f1f2ed8bb6c777a8ab22c292bf94b7a46dc7ca16e33175068def778397ecb3`).
- The isolated Phoenix shell opened as `Phoenix Native · R08 isolated review`; the Hall catalog loaded from the disposable fixture. The final rebuilt binary was not opened over the active review window after manual user input was detected.
- Store Hall controls passed **3/3**, including atomic/idempotent saves, stale revision rejection, Unicode/CRLF, grow/shrink, history and restoring original bytes.
- Recovery binding test passed **1/1**.
- Direct API smoke committed a Unicode/CRLF edit to a disposable clone, replayed the same operation idempotently, observed history, rejected a stale revision, restored original bytes and verified the original digest.
- The final built store bridge passed the same end-to-end smoke: one series/eight books, chapter open, Unicode/CRLF edit, idempotent replay, stale revision refusal, two history rows and exact source digest restoration. The smoke emitted no source text.
- Live catalog access used read-only SQLite open. The source database, WAL and SHM hashes matched before and after.
- Default bridge mode is read-only. Fixture write mode confines writes to `D:\phoenix-r08-fixtures`; explicit local-owner mode is opt-in.

## Regression and lint status

The full `phoenix-shell` binary test target passed **115/115** with zero failures; it includes the new recovery-binding test. The Store Hall integration target passed **3/3** and the separate focused recovery test passed **1/1**. `cargo check --locked -p phoenix-shell` passed.

Strict scoped Clippy exited nonzero on five existing warnings outside the R08 files: two `too_many_arguments` warnings, `unnecessary_lazy_evaluations`, `manual_is_multiple_of`, and `redundant_pattern_matching`. The diagnostics are in the pre-existing agent-control, appearance, timeline, lab UI and reader-worker modules. No warning pointed at the new Hall module. These unrelated files were not changed to silence inherited lints. A second scoped shell pass suppressing only those four inherited lint classes passed. The changed `kammi-notebook-store` targets passed strict scoped Clippy; the Hall helper argument count, tuple complexity and capacity arithmetic were repaired without lint suppressions.

## Boundaries

- R05/R06 releases and their launch paths remain untouched; no default launcher was switched.
- The live Hall database was read only. The fixture copy is the only source altered by save qualification.
- The GUI save controls were not clicked during verification because manual user input was detected in the open review window. The store API and exact transaction path were exercised directly.
- A committed chapter edit does not automatically refresh the ORRÆNIX Chrysalis or First Breath published snapshots. Search indexing remains pending a separate publisher refresh.
- No production cutover, remote index publication or live manuscript write is claimed.
- The separate `support/hall-sync-candidate` remains a candidate only; this closeout does not qualify or activate it.

## Launch

Use `scripts/Start-Phoenix-R08.ps1` from the isolated checkout. The default bridge is read-only. `-FixtureWrites` is for disposable fixture work; `-LiveWrites` explicitly enables the existing local-owner write path for the signed-in user's Foxglove Chronicles store. R05/R06 shortcuts remain unchanged.

## Artifacts

- `R08-00-PRESERVATION.json`
- `R08-01-LIVE-HALL-RECEIPT.json`
- `R08-02-SAVE-HISTORY-RECOVERY-RECEIPT.json`
- `R08-EXECUTION-CONTRACT-V01.md`
- `R08-ARTIFACT-INVENTORY-V01.json`
- `R08-LIBRARY-REGISTRATION-READBACK.json`

Artifacts are metadata-only. Manuscript bodies and store payloads are excluded.
