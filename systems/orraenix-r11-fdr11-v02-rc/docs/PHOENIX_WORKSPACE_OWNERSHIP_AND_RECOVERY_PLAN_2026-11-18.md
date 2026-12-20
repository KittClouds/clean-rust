# Phoenix workspace ownership and portable recovery

**Implementation plan · November 18, 2026**

Close this gate when one Phoenix process owns writes to a workspace and a verified backup can reopen at a different path with the same authored data, scene dependencies, and recall source identities. Prove it on a fixture and a private copy of the pinned manuscript before changing the live launch.

[Workspace, memory, and storage audit](/D:/phoenix-story-gate0-20261114/docs/PHOENIX_WORKSPACE_MEMORY_STORAGE_AUDIT_2026-11-18.md)

## Contract to preserve

| Concept | Role |
|---|---|
| Workspace ID | A durable ID stored beside the manifest. It survives a move and a recovery restore. An intentional fork receives a new ID and a new recall namespace. |
| Recall namespace | A versioned binding stored with the workspace ID. New workspaces derive it from the stable ID. Existing workspaces can carry their verified legacy namespace forward, keeping extant source IDs intact. |
| Writer lease | One live Windows file handle that gates writes to a physical workspace directory. It covers manifest and sibling stores. A separate publication root that Phoenix may write also needs ownership. |
| Backup identity | A versioned manifest with the workspace ID, namespace binding, canonical relative file roles, lengths and hashes, and a receipt identifying the source snapshot. A restore keeps the original workspace ID, even though its path may change. |

A folder alias must resolve to the same lease, including another manifest filename in the same directory. An offline copy is a separate physical root, so its lease cannot see the original. The restore workflow should surface the original identity and require an explicit cutover before using the recovered copy as production. Retain the original as rollback through cutover. Cross-machine locking and fork tooling are separate work.

| Recovery operation | Identity and access |
|---|---|
| Inspect a restore | Keep its workspace ID and recall namespace. Its standby marker permits inspection through the recovery CLI. |
| Activate a restore | Keep its identity and register its physical root as the active lineage in the current Windows user profile. Activation requires confirmation that the original writable lineage has been retired or isolated. A running compliant writer blocks activation. |
| Fork a workspace | Create a new workspace ID and recall namespace and retain the source receipt. Independent fork tooling is outside this implementation. |

The local registry also blocks writes to the former active root after activation. Use the same Windows user profile for activation and normal launch. Each Windows user profile and machine has its own registry. Older executables and other tools can write without consulting it.

## Gate 0 · Capture the baseline

- Record the executable hash, source commit, absolute launch arguments, live workspace root and active scene receipt. Map local commands that can write there, including launch, CLI edits, analysis publication, backup, and restore.
- Create an isolated fixture with two notes, one unsaved-edit scenario, a registry/tag redirect, a story fact, a thread, one committed recall turn, and representative Reader state. Capture a private product copy that includes the 85-entity scene, its source graph and compiler receipts, and Reader state required for the intended recovery. Assign the fixture and QA independent writable asset roots.
- Record content hashes and revisions, recall namespace and source IDs, the current scene generation and verified bindings, and startup timing on the fixture. Use the same release profile, fixture, and launch method for pre- and post-change timing comparisons.

**Close when** the test runner can identify each fixture root and refuses to write outside it. A copied archive is traceable to its source. Select a product implementation base that retains the staged Search work and the Gate 5 baseline.

## Gate 1 · Enforce one writable owner

1. Create a shared workspace-open path in `phoenix-workspace`. Resolve the existing root before opening the lease so case variants, relative paths, and junctions converge on the same OS object. Use an exclusive Windows file handle with a persistent lock filename. The handle itself conveys ownership, following the Reader store pattern.
2. Acquire ownership before seeding a manifest, replaying state that may publish artifacts, opening writable stores, or starting command workers. Keep the handle alive until those workers drain and their last writes finish. If a separately configured scene root is writable, acquire its lease as well. Use a deterministic order when taking multiple leases. Refuse startup if any required lease is busy or unavailable.
3. Make the privileged open flow common to the shell and product CLI paths. A second writer receives an actionable “Workspace in use” error for the resolved root. Verification tools can open immutable snapshots. A future live read-only viewer needs a separate contract for consistent reads.
4. Keep note revision/hash checks for stale clients operating under the owner. Surface the executable path, workspace ID when available, and resolved root in the startup receipt or existing diagnostics surface.

**Close when** two child processes racing to open the same root yield exactly one writer. Repeat through a junction, a relative spelling, an alternate manifest filename, and competing use of an external scene root. Verify unrelated roots can open concurrently. Terminate the winning process during a controlled save and confirm the next process can take ownership and sees a complete old or new note, never a partial file. Verify orderly shutdown releases the lease after the last worker exits.

[Kernel startup seam](/D:/phoenix-story-gate0-20261114/crates/phoenix-app-core/src/lib.rs:370) · [Existing Reader ownership primitive](/D:/phoenix-story-gate0-20261114/crates/phoenix-reader-session/src/storage.rs:17) · [Note commit](/D:/phoenix-story-gate0-20261114/crates/phoenix-workspace/src/documents.rs:98)

## Gate 2 · Bind recall to a durable identity

1. Add a versioned identity record with the stable workspace ID, namespace binding, and migration provenance. Publish it atomically under the writer lease. Feed the verified binding to both `ResidentMemory` and the coordinator from the same loaded value. Preserve the existing source-ID derivation. Pin tests against hashing a recorded namespace digest a second time.
2. For a legacy workspace, establish the namespace from verified product artifacts and the known launch identity. For example, verify that the namespace produced by the last known launch spelling matches the authoritative generation and that known note source IDs resolve. Carry that legacy binding into the new record. A workspace with no existing memory authority can create a new binding. Conflicting, ambiguous, or missing identity evidence for a workspace with legacy memory artifacts produces a migration error and a report for review.
3. Preserve legacy artifacts during migration and record the old hash, new workspace ID, and verified source-ID examples in a receipt. Repeat the migration against the same root to prove it is idempotent. Reopen the fixture after a move to a new absolute path and through an equivalent path spelling.
4. Preserve the exact old launch spelling in the identity as a hash input for saved Reader narrator choices. Resolve Reader storage and assets relative to the active workspace. A relocated copy can look up existing narrator choices without opening the old path.

**Close when** the workspace ID, recall namespace, existing note IDs, and representative document and conversation source IDs survive migration and relocation. A new workspace receives a distinct namespace. Corrupt identity, a conflicting legacy namespace, or an interrupted identity write fails before adding new memory artifacts. Migration remains additive, and the previous executable and source workspace are available during testing.

**Boundary.** Stable identity makes the same input produce the same source ID. The current coordinator still starts with an empty serving corpus and restores the active note through analysis. Test identity equality separately from source availability. A fixture can replay a known committed turn through the existing kernel ingest API on both sides to prove its ID. Full corpus replay and Kammi recall integration have their own acceptance criteria.

[Resident namespace and source-ID seams](/D:/phoenix-story-gate0-20261114/crates/phoenix-app-core/src/resident_memory.rs:155) · [Coordinator namespace seam](/D:/phoenix-story-gate0-20261114/crates/phoenix-memory-coordinator/src/state.rs:42) · [Current startup ingestion](/D:/phoenix-story-gate0-20261114/crates/phoenix-app-core/src/lib.rs:411)

## Gate 3 · Produce and verify a portable backup

Start with a CLI that can inventory, create, verify, and restore a backup. Version 1 takes a quiescent snapshot. It acquires the workspace and applicable asset-store leases, verifies the source relationships, and reports busy when a writer prevents a consistent copy.

| File role | Backup treatment |
|---|---|
| Authored workspace state | Include the identity, tree, existing body packs, entity registry and redirects, approved decisions, story facts, thread anchors, continuity decisions, palette, and authored media links and portraits. Explicitly record any valid empty note with no pack, so a missing expected pack fails verification. |
| Reader and Kammi state | Include saved voice profiles and their reference assets, authored casts, session positions and bookmarks with required source snapshots, and Kammi history. Rewrite resolved paths in the recovered configuration to point at isolated restored stores. Leave plaintext credentials outside the backup and rebind Windows Credential Manager entries through the normal app flow. |
| Verified graph and memory authority | Follow the current scene receipt to the exact archive/index pair, compiler sidecars, source graph and matching analysis dependencies. Preserve review and policy ledger records and the artifacts they reference. Include the verified memory generations needed by the supported restore. Keep unrelated historical generations out of the initial compact bundle only when the reference inventory proves they are outside its restore contract. |
| Runtime dependencies and disposable data | Record model and runtime identities needed to use the recovered workspace. Restore can explicitly rebind those paths. Regenerate Search postings and PCM caches. Build targets, logs, and temporary files remain outside the portable bundle. |

- Write the bundle in a new staging directory. Stream each file with bounded buffers while hashing it. Validate manifest paths, reject escapes and duplicate destinations, and verify file hashes and graph bindings with the existing readers before sealing. Record external mutable stores and their permissions explicitly.
- Verify dependency closure for each supported recovery capability independently from the manifest hashes. Historical assets whose source is already unavailable remain identified in the receipt. Saved notes are authoritative for this backup workflow. An unsaved editor buffer has no recovery guarantee.
- Restore into a new, empty destination. Verify the bundle before making it openable. Install the final recovery root from staging on the destination volume. Leave the source backup and original workspace available. Receipts should record the identity, source scene, file counts, hashes, and runtime dependencies that require rebinding.
- A corrupt file, missing portrait or voice reference, missing graph dependency, insufficient disk space, or interruption must leave a clearly incomplete staging location. Recovery from a failed restore uses a fresh destination or an explicitly verified resume path. A restored copy with declared unavailable models should still open saved notes and verified existing assets that need no inference.

**Close when** a fresh process opens the recovered copy on a different path and verifies note hashes and revisions, registry redirects, authored decisions, cast and voice-reference resolution, bookmarks, portraits, Kammi history, and the exact scene generation. Check that the supported recall sources keep the same IDs. Confirm the recovered app does not read mutable assets from the original root.

[Scene receipt and publication order](/D:/phoenix-story-gate0-20261114/crates/phoenix-scene-publisher/src/store.rs:91) · [Analysis binding verification](/D:/phoenix-story-gate0-20261114/crates/phoenix-app-core/src/analysis.rs:994) · [Reader storage configuration](/D:/phoenix-story-gate0-20261114/apps/phoenix-shell-proof/src/shell/reader/worker.rs:102) · [Entity portrait storage](/D:/phoenix-story-gate0-20261114/crates/phoenix-workspace/src/entity_media.rs:78)

## Gate 4 · Qualify the packaged binary and cutover

- Run unit tests for identity encoding and migration, namespace/source-ID equivalence, lease error handling, and bundle path and hash verification. Run process-level contention, crash-window, and restore tests on the fixture.
- Stage the exact release on C: from the D:-backed product target. Record the executable SHA-256. On an isolated manuscript copy, test simultaneous launch, shutdown, recovery to a different path, saved-note search and click-to-source, the 85-entity graph, and Reader reference reopening. Use the fixture to exercise fault injection and actual committed-turn replay.
- Compare median and p95 startup timings on repeated launches of both builds, with model workers off and the same scene. Report lease and identity time separately. The steady-state startup path should read the small identity record and avoid a corpus scan or whole-workspace hash. Measure backup and verification throughput and peak private bytes independently.
- Keep the current pinned launch in place until the copied-workspace checks pass. The lease governs launch paths that acquire it. Close legacy writers and update the pinned shortcut before enabling the new build on the live root. Retain the prior executable and a verified pre-migration backup, and qualify rollback against an isolated restore of that backup. Reopen after cutover and compare the same receipt fields.

**Final acceptance.** One writable owner is proven, the recovered copy preserves authored state and source identity, and both properties are verified against the exact packaged app. Any broader promise about recall completeness requires its own restart and deletion tests. Scene retention and memory expansion can follow once recovery is proven.



## Operator workflow

Run `phoenixctl workspace backup DEST` with the workspace closed. Select the manifest with `--workspace PATH` and supply `--scene-root PATH` when the app uses a separate scene publication root. `phoenixctl workspace verify BUNDLE` verifies both the file inventory and the domain dependencies. Its receipt reports the remembered note and scene source separately, plus any historical casts whose source is already unavailable.

`phoenixctl workspace restore BUNDLE DEST` requires a new destination and creates a standby. Use `phoenixctl --workspace PATH workspace inspect-standby` to inspect it without granting writes. After retiring or isolating the original, run `phoenixctl --workspace PATH workspace activate --confirm-original-retired`. The local lineage registry records the activated root. Closing that root does not activate a different copy.

For rollback with the previous executable, use a pre-migration bundle and the explicit `workspace restore BUNDLE DEST --legacy-rollback` command. Launch the older executable against that restored copy. A renamed or separately deployed legacy executable can ignore lease markers, so keep legacy launches away from the active managed root. Reader model and worker paths appear in the receipt as external dependencies. They can be rebound, while voice profiles, reference assets, casts, checkpoints, and plans travel with the backup.

## Cutover evidence · November 19, 2026

- The exact release under `C:\phoenix-bin\phoenix-workspace-recovery-r2-20261118` reopened the manuscript at its live path with workspace ID `9dc9272a-c7a8-40dd-ad73-166fea78883d`, the existing recall namespace, and graph generation 21 with 85 entities. Both saved note packs matched their pre-cutover hashes. The previous process exited before migration. A second writer was refused after launch. [Launch receipt](/C:/phoenix-bin/phoenix-workspace-recovery-r2-20261118/live-cutover-receipt.json) · [Post-cutover receipt](/C:/phoenix-bin/phoenix-workspace-recovery-r2-20261118/live-post-cutover-receipt.json)
- An isolated copy restored and activated at a new path with its source path absent. The exact release opened it, jumped from Search to the chapter, and rejected a junction alias and a second restored copy. A separate restore reported remembered note 6 and scene source note 3. The Reader showed 13 Breeze voices. The backup verified 24 stored voice profiles, 11 encoded references, and 10 saved sessions. One historical cast had a missing revision snapshot before backup and appears in the receipt. [Package QA](/C:/phoenix-data/workspace-recovery-dev-20261118/package-r2-fresh-receipt.json) · [Reader and recovery inventory](/C:/phoenix-data/workspace-recovery-dev-20261118/r2-isolated.json) · [Distinct note receipt](/C:/phoenix-data/workspace-recovery-dev-20261118/r2-divergent-notes-receipt.json)
- The release test run passed 117 tests with two ignored. This includes recovery of a saved narrator selection, portrait, cast, and bookmark. Six warm startup samples per build recorded median and empirical p95 to the first Phoenix window of 849/1,372 ms for Gate 5 and 726/790 ms for the recovery build. Benchmark cleanup terminated isolated processes where the close request exceeded its short deadline. The fresh QA and live cutover checks independently exercised orderly exit. [Test log](/C:/phoenix-data/workspace-recovery-dev-20261118/final-test-r2.log) · [Gate 5 timing](/C:/phoenix-data/workspace-recovery-dev-20261118/legacy-startup-benchmark.json) · [Recovery timing](/C:/phoenix-data/workspace-recovery-dev-20261118/recovery-startup-benchmark.json)
- The pre-migration Gate 5 executable reopened an isolated restore of the baseline with the 85-entity scene. The cutover also sealed and independently verified a fresh pre-migration bundle before starting the new shell. Use a restored pre-migration bundle for executable rollback. In-place binary rollback is unsupported because the previous build uses path-derived state and ignores ownership. [Live rollback bundle](/C:/phoenix-data/phoenix-workspace-pre-migration-20261119) · [Backup receipt](/C:/phoenix-data/workspace-recovery-dev-20261118/live-pre-migration-receipt.json)

The physical lease uses the directory's Windows volume and file identity and a non-shared handle. The logical registry is local to the Windows user profile. Backups preserve reviewed historical files, including an already unresolved cast, and report which dependencies verified. The application continues to use its normal note revision checks inside the writer lease.
