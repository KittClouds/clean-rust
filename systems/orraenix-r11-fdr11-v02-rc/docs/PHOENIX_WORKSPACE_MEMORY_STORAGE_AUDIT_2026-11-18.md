# Phoenix Native workspace, memory, and storage audit

**November 18, 2026 · Source review and live storage census**

Phoenix has revision-checked note saves and verified graph publications. A complete backup, however, spans the workspace directory and assets outside it. The other gap is in memory. Kammi's chat history reopens from its own store, while the kernel starts a fresh recall corpus and, when available, ingests the active note's restored analysis. The staged Search feature can find all saved workspace notes independently of both.

## Audit scope and identity

| Item | Verified identity |
|---|---|
| Running app | PID `13912`, `C:\phoenix-bin\phoenix-story-gate5-20261118\phoenix-shell.exe` |
| Running source | Clean stage from `07cc883c7a8c737cc29acc007f031239607724a7`. Executable SHA-256 verified against its stage receipt, `3EB218BA54CA9EF277DAB5A3B1A424F393CE37EC6DA9E8B4A14DB87EC10F404B`. |
| Live workspace | `C:\phoenix-data\speaker-qa-20260928\shortrun\workspace.json` with an explicit sibling scene publication root and `--require-full-scene`. Tree revision 2, three notes, two body packs, note 3 active at body revision 2. |
| Current scene manifest | Full generation 21, note 3, registry revision 9, 85 entities, 6,384 nodes and 8,574 edges. Values decoded from current manifest metadata. |
| Search candidate | Local product worktree `D:\phoenix-story-gate0-20261114` on `codex/phoenix-workspace-search-20261118`. Search is a staged release built from local changes on the Gate 5 base. The running process is Gate 5. |

The audit examined product source, stage receipts, process identity, a workspace manifest, note-pack headers, and file metadata. Data inspection was limited to the named product roots. Workspace data and runtime state were untouched. This audit did not perform a restart, a fault-injection run, an export and restore, a model load, or an allocation profile. Findings about those paths are source findings.

[Gate 5 stage receipt](/C:/phoenix-bin/phoenix-story-gate5-20261118/release-stage.json) · [Search stage receipt](/C:/phoenix-bin/phoenix-workspace-search-20261118/release-stage.json) · [Live workspace manifest](/C:/phoenix-data/speaker-qa-20260928/shortrun/workspace.json)

## 1. Workspace and document authority

| Layer | What it owns | What happens on reopen |
|---|---|---|
| `workspace.json` | Folder and note tree, stable numerical entry IDs, next ID, tree revision, remembered entry, and optional book definitions. | Load or seed at the selected path. With the production publisher, the current full graph's note takes precedence if that entry still exists. Otherwise use the remembered entry, first note, or root. |
| `documents-v1/<entry-id>.phxdoc` | One current saved Markdown body per entry. A format header binds the entry, revision, length, and BLAKE3 content hash. | Verify the header and UTF-8 payload before handing out an immutable text lease. An absent pack for a valid note produces an empty revision-0 lease. This also means a partial restore that omits a body pack can look like an empty note. |
| Authored workspace sidecars | Entity registry and redirects, Story Bible facts, plot-thread anchors, continuity decisions, the highlight palette, and entity media links. | Loaded by their owning modules from the workspace parent. Gate 5 links voices and portraits by book and registry identity. Imported portraits live under `portraits-v1` with content verification. |
| Session and presentation sidecars | Shell layout, reader configuration, and Kammi history and settings. | Each subsystem loads its own store. A file-tree copy consisting only of `workspace.json` omits these and the note bodies. |

The default launch path is `%LOCALAPPDATA%\Phoenix\NativeShell\workspace-v1.json`. The pinned shortcut explicitly uses the workspace on `C:\phoenix-data`. A working executable alone cannot identify the workspace. The launch argument and resolved storage root matter as much as the build hash. Current limits are 16,384 tree entries and 16 MiB per saved note body.

The kernel sequences writes within a running process. A document save checks the active lease, opens the on-disk note and checks the expected revision and hash, then writes and syncs a temporary pack before replacing the original. A document lease binds source identity for highlighting, graph evidence, and Search. File replacement is atomic at the individual file boundary. The subsequent registry reanchor and derived scene updates are separate operations. The note can be durable even if the later registry save fails. The code explicitly handles that branch by updating the kernel's document lease and reporting the error.

[Workspace format and save](/D:/phoenix-story-gate0-20261114/crates/phoenix-workspace/src/lib.rs:245) · [Default path](/D:/phoenix-story-gate0-20261114/crates/phoenix-workspace/src/lib.rs:622) · [Document pack and lease](/D:/phoenix-story-gate0-20261114/crates/phoenix-workspace/src/documents.rs:35) · [Document commit](/D:/phoenix-story-gate0-20261114/crates/phoenix-workspace/src/documents.rs:98) · [Kernel save sequence](/D:/phoenix-story-gate0-20261114/crates/phoenix-app-core/src/entity_tags.rs:242) · [Startup note precedence](/D:/phoenix-story-gate0-20261114/crates/phoenix-app-core/src/lib.rs:378) · [Entity media store](/D:/phoenix-story-gate0-20261114/crates/phoenix-workspace/src/entity_media.rs:78)

## 2. Memory, search, and model context

| Path | Indexed or supplied data | Current behavior |
|---|---|---|
| Workspace Search, staged | Titles, headings, and passages from saved note packs in the manifest. | Builds a CPU QPS V2.01 index on demand. Workspace or This note scope, highlighted snippets, up to 24 results, and revision-checked source jumps. Index lives in process memory. No graph analysis is required to search saved notes. |
| Kernel recall, registered | Verified structural chunks from ingested document revisions and explicitly committed conversation turns. | A bounded worker builds a positional lexical index. It returns a provenance-bearing context packet with source locators and corpus and generation identities. Defaults are 24 items, 32 KiB, and a four-command queue. Ordinary note saves mark that source pending. Analysis publication can ingest a fresh revision and clear the pending marker. |
| Memory policy, registered | A verified V3 generation, plus the append-only policy decision ledger. | Materializes a generation- and ledger-sequence-bound `.phxmemory` projection and an in-memory working-set graph. Live disk census saw an empty policy ledger and fourteen 176-byte projections. This establishes that artifacts were published. The projection file census alone does not establish active long-term memories. |
| Kammi, shipped | Persisted chat sessions and settings. The request builder supplies chat history, the system prompt, and optionally an editor-text excerpt. | The note toggle defaults off. With it on, the note context budget is 8 KiB for local llama.cpp and 64 KiB for OpenRouter. It reads the current editor text, which can include unsaved edits. Sending through OpenRouter sends the constructed request to the configured remote provider. The send path does not call kernel recall or ingest the turn into that corpus. |
| Embeddings | Generation-bound embedding pages and experimental retrieval work. | Source and qualification docs describe mmap-backed sidecars and a proof path. The product coordinator wires positional lexical retrieval. This audit found no registered ANN path serving Kammi or Workspace Search. |

**Restart behavior matters.** The coordinator constructor initializes empty document and conversation maps with no current publication. Startup attempts to restore matching analysis for the active note and republishes that note into resident memory if the analysis verifies. Selecting an analyzed note can add it during that process lifetime. Existing `.phxgg3` generations are durable artifacts, but this startup path does not replay their full source corpus or rebuild conversation recall from Kammi history. Consequently, “a memory publication exists on disk,” “a source is available for recall,” and “Kammi received it” require three separate checks.

The coordinator rebuilds its full lexical index on each accepted ingestion before installing the next generation. It rolls back in-memory input changes if the index or publication fails. This is a simple correctness boundary. Expect more rebuild work as corpus size grows, and measure ingestion latency and peak memory separately from warm retrieval latency before carrying over the small Search benchmark.

[Staged Search index](/D:/phoenix-story-gate0-20261114/crates/phoenix-app-core/src/workspace_search.rs:97) · [Recall defaults and worker](/D:/phoenix-story-gate0-20261114/crates/phoenix-memory-coordinator/src/coordinator.rs:12) · [Fresh coordinator state and ingestion](/D:/phoenix-story-gate0-20261114/crates/phoenix-memory-coordinator/src/state.rs:42) · [Startup document ingestion](/D:/phoenix-story-gate0-20261114/crates/phoenix-app-core/src/lib.rs:411) · [Resident recall and stale filtering](/D:/phoenix-story-gate0-20261114/crates/phoenix-app-core/src/resident_memory.rs:228) · [Memory projection install](/D:/phoenix-story-gate0-20261114/crates/phoenix-app-core/src/resident_memory/runtime.rs:45) · [Kammi request assembly](/D:/phoenix-story-gate0-20261114/apps/phoenix-shell-proof/src/shell/kammi/ui.rs:1124) · [Embedding and recall capability record](/D:/phoenix-story-gate0-20261114/docs/MEMORY_CUT4_RETRIEVAL_CONTEXT.md:37)

## 3. Disk footprint and RAM

Logical file sizes were measured in the pinned workspace on November 18 at approximately 21:35 local time. MiB uses 1,048,576 bytes. The census does not measure allocated clusters, copies elsewhere, or reclaimable bytes.

| Live workspace location | Files | Logical size | Role |
|---|---:|---:|---|
| `scene-publications-v1` | 81 | 300.96 MiB | Scene archive/index pairs, compiler receipts, and current manifest |
| `memory-authority-v3` | 14 | 13.11 MiB | Immutable verified memory generations |
| `graph-authority-v2` | 19 | 12.07 MiB | Verified source graph artifacts |
| `analysis-authority-v1` | 43 | 2.29 MiB | Analysis, structure, NLI, and coordinator artifacts |
| `documents-v1` | 2 | 0.15 MiB | Current note bodies |
| `atlas-run-authority-v1` | 22 | 0.09 MiB | Atlas runs and receipts |
| All files under workspace root | 220 | **328.73 MiB** | Includes entries above plus sidecars and logs |

Scene publications account for **91.6%** of workspace bytes. The current archive and product index are **21.11 MiB** together. Earlier pairs and compiler receipts account for approximately **279.86 MiB**. Those are historical files, and their value depends on restore and provenance references. There is no basis in this census to equate those bytes with safely deletable space.

Scene publication writes a verified archive and product-index pair, places both at immutable generation paths, then advances `current.pspm`. It rejects a registry-only publication replacing a full head and rejects non-increasing generations. Reopen binds the archive and index to the receipt and uses mmap for packed scene/index data. A failure between placing a file and advancing the head can strand an unreferenced artifact. The current open path verifies the current pair and fails closed on corrupt authority. Analysis restore has a separate bounded scan of at most 256 recent analysis headers, with matching note revision, content hash, and registry revision.

One live sample of the Gate 5 process showed approximately **103 MiB working set** and **304 MiB private bytes**. Working set is resident physical memory at that instant. Private bytes represent committed private virtual memory. Disk totals, mmap extent, and either process counter answer different questions. This is one sample and does not establish a leak rate or GPU usage over time.

[Scene publication sequence](/D:/phoenix-story-gate0-20261114/crates/phoenix-scene-publisher/src/store.rs:91) · [Published scene verification](/D:/phoenix-story-gate0-20261114/crates/phoenix-scene-publisher/src/store.rs:244) · [Scene mmap reader](/D:/phoenix-story-gate0-20261114/crates/phoenix-scene-archive/src/reader.rs:54) · [Analysis restore](/D:/phoenix-story-gate0-20261114/crates/phoenix-app-core/src/analysis.rs:994)

### Storage outside the workspace directory

| Location | Observed size or behavior |
|---|---|
| `C:\phoenix-tts\reader-storage` | **267.64 MiB** across 2,619 files. The main PCM cache is **261.86 MiB**. The rest includes voice profiles and reference assets, casts, session checkpoints and bookmarks, source snapshots, samples, and a warm-up cache. |
| Reader model files | Configured Breeze weights **3.32 GiB**, Qwen talker and codec **1.20 GiB** together, and Supertonic model directory **395.52 MiB**. |
| Analysis and Kammi | The configured NLI directory is **281.04 MiB**. The observed MiniCPM GGUF is **2.50 GiB** on D:. The GLiNER bundle is a small descriptor directory. Its manifest points to a separate 75-file model root of **1.05 GiB**, plus the worker and ONNX Runtime DLL. |
| Images | The default model directory is **10.41 GiB** on C:. Generated outputs sit under `%LOCALAPPDATA%\Phoenix\images`. Imported entity portraits have a verified workspace copy. |
| Build outputs and credentials | Versioned executables are staged under `C:\phoenix-bin` and the product Cargo target is `D:\phoenix-target-product-20260923`. OpenRouter credentials use Windows Credential Manager. Build outputs and OS credentials have separate restore paths. |

Reader already provides a useful ownership and retention example. Its cache takes a Windows exclusive handle, validates committed audio before use, and evicts unleased entries when an insertion needs room. Document playback opens the main cache with a 1 GiB quota. Samples and warm-up have separate smaller quotas. Voice references and listening state occupy separate directories, even though they share the configured Reader storage root. A QA workspace can point at the same Reader storage as production if its Reader config is copied unchanged.

[GLiNER bundle descriptor](/C:/phoenix-models/gliner25-bundle-nvme-20260930/gliner25.json) · [Reader storage configuration](/D:/phoenix-story-gate0-20261114/apps/phoenix-shell-proof/src/shell/reader/worker.rs:102) · [Reader cache quota and eviction](/D:/phoenix-story-gate0-20261114/crates/phoenix-reader-session/src/cache.rs:160) · [Reader exclusive ownership](/D:/phoenix-story-gate0-20261114/crates/phoenix-reader-session/src/storage.rs:18) · [Image output location](/D:/phoenix-story-gate0-20261114/apps/phoenix-shell-proof/src/shell/images.rs:100) · [Credential storage](/D:/phoenix-story-gate0-20261114/apps/phoenix-shell-proof/src/shell/kammi/settings.rs:329)

## 4. Findings and closure order

| Priority | Finding | Closure evidence |
|---|---|---|
| High | **Workspace ownership is process-local.** I found no workspace-wide exclusive writer on the kernel startup path. The note conflict check precedes replacement, leaving a window for two processes to pass the same check. Manifest writes use a cloned process-local tree. Sidecars such as `documents-v1`, the registry, and Kammi history also share a parent directory. Different manifest filenames in one directory do not isolate them. | Two launches against equivalent paths to the same root admit one writable owner. A second root has no shared mutable sidecars. Owner release works after graceful exit and process death. |
| High | **Backup and recovery need a workspace-wide contract.** Individual file changes can be atomic while a snapshot spans mismatched note, registry, graph and review state. The working workspace also references Reader storage and models elsewhere. The recall namespace is a hash of the supplied path string, so moving a workspace or opening it through another spelling can change memory identity. | An app-owned snapshot and restore on a second root preserve authored byte hashes, stable IDs, source bindings, casts, bookmarks, portraits, and approved decisions. A portable workspace ID survives that move. Model paths can be rebound explicitly. |
| High before wiring recall into Kammi | **Kernel recall has incomplete restart and delete semantics.** Restart does not replay the full corpus. The workspace delete path removes manifest entries and updates the active lease. It does not delete the body pack or retire an already indexed source from resident recall. An ingested note deleted in that process could remain recallable until the corpus changes or restarts. This last consequence is a source-derived risk and has not been reproduced in the UI. | Ingest two notes and a committed turn, restart, and verify exactly which sources are restored. Edit and delete a previously indexed note, then check no stale or deleted source can appear in a packet. Verify source lifecycle before sending memory to a provider. |
| Medium | **Publication history grows without an explicit retention policy in the examined publisher path.** Older scene pairs dominate measured bytes. The current manifest, compiler sidecars, source graph, and evidence decisions constrain what can be archived. The latest-256 analysis scan also makes older matching analyses harder to recover as new runs accumulate. | A read-only inventory marks exact live, referenced, historical, and incomplete artifacts. A retention dry run reports references and bytes. Recovery tests on a copy prove current reopen and intended rollback with only the retained set. |
| Medium | **Kammi history uses a weaker write path than note saves.** Its JSON is bounded to 32 sessions, 256 messages per session, and an 8 MiB save cap. It writes a temporary file, then falls back to copying over the destination if rename fails. That fallback can expose a partially written history. | Use the synced atomic-replacement pattern already used for notes or Reader. Verify restart keeps the last good history after an interrupted write and surfaces an actionable size-cap error. |
| Medium | **Reopen can appear to select the wrong note.** A live full scene's document is preferred over the remembered editor selection at startup. This is consistent with the present code and can surprise users who closed from a different note. | Reopen exposes both the active note and the scene's source. Test close and reopen from a different note with the previous scene pinned. Persist the chosen product behavior explicitly. |

[Tree deletion and save](/D:/phoenix-story-gate0-20261114/crates/phoenix-workspace/src/lib.rs:420) · [Kernel tree mutation](/D:/phoenix-story-gate0-20261114/crates/phoenix-app-core/src/lib.rs:1115) · [Path-derived memory identity](/D:/phoenix-story-gate0-20261114/crates/phoenix-app-core/src/resident_memory.rs:155) · [Kammi persistence](/D:/phoenix-story-gate0-20261114/apps/phoenix-shell-proof/src/shell/kammi/store.rs:50) · [Startup scene and note binding](/D:/phoenix-story-gate0-20261114/crates/phoenix-app-core/src/lib.rs:378)

### Recommended next cut

1. **Make workspace identity and ownership explicit.** Surface the exact executable, workspace root, stable workspace ID, and scene head in one place. Give the root one writable owner and make QA use a separate profile and mutable asset locations.
2. **Prove a portable backup.** Begin with a read-only inventory that follows authored files, Reader assets, review decisions and exact graph dependencies. Test restoring to a different path with model paths intentionally unavailable, then rebind the runtimes. Preserve the original artifacts through the test.
3. **Bound disk growth after recovery is proven.** Apply a dependency-aware retention plan to verified artifacts. Use the Reader cache as the model for separately budgeted disposable bytes. Keep authoritative notes, facts, reviews, and voice references outside cache eviction.
4. **Close memory lifecycle before enabling recall in Kammi.** Specify the durable source manifest or replay log, serve only the claimed scope, invalidate deleted and edited sources, and attach source IDs and revisions to the provider context receipt. Verify packet contents on a clean restart before widening retrieval with embeddings.
