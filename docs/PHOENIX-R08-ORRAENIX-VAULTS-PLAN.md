# Phoenix × ORRÆNIX R03 | Vault and manuscript closeout

11 December 2026 • Proposed R08 • Read-only audit and implementation plan

**Decision to make first** — Phoenix is the place to write. For a mounted Hall chapter, Foxglove holds the committed manuscript and its history. The editor owns unsaved changes and recovery drafts. ORRÆNIX serves authorized, revision-bound search and analysis. Loose files become explicit imports and exports. Existing unmounted Phoenix notes keep their current storage until deliberately migrated.

## The owner experience

Open Phoenix directly into the last vault and chapter. Expand the existing Files pane, choose a series, and write in the current editor. Keep Listen, highlights, threads, Atlas and Kammi beside the manuscript. Never require a JSON ID, a tunnel or an external editor to open and save.

~~~text
Files                         Search  [This vault ▾]
▾ Foxglove
  ▾ Hall of Chronicles
    ▾ V5 Rewrite Series                 vault
      ▸ Book A
      ▾ Book H
        008     The Land of the Golden Lyre
        008.5   Before They Became Stories
        …
        023     The Feast of Three Marvel
      ▸ Story notes
      ▸ Characters
      ▸ Worldbuilding
    ▸ Another series                    separate vault
  ▸ Standalone stories
▸ Personal notes                        private vault
▸ Research                              separate vault

Footer   Saved · revision 18    Search updating · revision 17
~~~

Illustrative organization and footer. Use actual titles and authoritative reading order. The V5 series name is provisional. Allow one vault per series by default, any folder as a new vault, and ordinary nested folders inside one vault. Offer This note, This folder, This vault and All accessible vaults. Always show the scope beside the query. Reset global scope on vault switch and restart. Opening a global result visibly switches to its vault.

## Source audit and reuse map

Paths below are relative to P = C:/code land/orraenix-r01, F = C:/code land/orraea-grand-foundation-v01/experiments, and C = C:/code land/clean-rust. S = P/apps/phoenix-shell-proof/src/shell. These are distinct repositories.

| Observed seam | Evidence | Closure |
|---|---|---|
| Two Phoenix Native processes share a window name. One uses the older shortrun workspace. The R06 launcher uses the R05 Library workspace. Neither executable path is R07. | Process workspace arguments, C:/phoenix-bin/phoenix-library-shell-integrated-20261203-r06/release-stage.json and Launch-Phoenix-Library-R06.ps1 | Start an isolated successor from P at bd2e13c07869987c884b4813080aaa7c91dc131b. Its history includes R06 shell ancestor 5d16cb29. Carry forward the R06 analysis bridge and frozen Arm D pins separately. Identify the workspace by path and immutable ID. |
| R07 already displays native research data. Its tested launcher creates a fixture and selects an alignment project. The provider spawns a worker per call. | F/orraenix-r01/PHOENIX-R07-INTEGRATION-REPORT.md and scripts/Start-Orraenix.ps1:11–24, S/kammi/provider/orraenix.rs:119–198 | Replace fixture launch with a persistent local session. Show backend, actor, workspace and live generation in Diagnostics. Never fall back to demo data. |
| The Foxglove desk lists 12 summaries, sets revision to 0, puts the actual revision in a snippet and maps access tier to authority. | S/kammi/provider/orraenix.rs:375–418 | Preserve opaque revision IDs, permission, lifecycle and authority separately. Load catalogs and page children. A ranked search or capped list cannot enumerate a book. |
| Phoenix already has folders, document leases, explicit book reading order, and save paths for editor and agent. | P/crates/phoenix-workspace/src/story.rs:10–75, S.rs:859–1116, S/agent_control.rs:570, P/crates/phoenix-app-core/src/lib.rs:856 and entity_tags.rs:242 | Reuse kernel commands and lease validation. Select a storage provider inside the kernel for all content writes. Cover tagging, programmatic edits and recovery as well as Ctrl+S. |
| Local search has Workspace and Note. Existing folder policy is path-based. The UI toggle opts into Research or Private. | P/crates/phoenix-app-core/src/workspace_search.rs:28, S/workspace_search.rs:113, P/crates/phoenix-kammi-store/src/lib.rs:173–207, S/kammi/lab_ui.rs:82–153 | Separate organizational scope, owner access, lab sharing, remote projection and model delivery. Introduce stable vault membership across all acquisition paths. |
| Enabling ORRÆNIX disables the legacy MCP-augmented chat path. The screenshot's Library badges do not demonstrate R03 tools. | S/kammi/provider.rs:552, S/kammi/provider/lab.rs:12, S/kammi/provider/orraenix.rs:442 | Connect chat and panels to the same scoped provider. Attach actual receipts and retain model choice. |
| R03 projection follows authorized main-branch fragment heads. The current worker starts with the tunnel, rebuilds archive and lexical snapshots and swaps vector partitions. Its guard applies to its own dispatch. | C/program-infrastructure/orraenix-hall-sync-v01/hall_source.py, hall_build.py, hall_runtime.py:45–166 and D:/orraenix-hall-sync-v01/active.json | Share a local coordinator and current generation pointer. A direct SQLite reader or raw subprocess with an old config bypasses the guard. Treat authorization, source commits and derived index publication as separate checks. |
| The Notebook API checks expected_revision for a single note. A body is limited to 65,536 bytes. | C/program-infrastructure/kammi-link-v01/crates/kammi-notebook-store/src/store.rs:160–484 and types.rs:10 | Add a native atomic chapter operation. Independent per-fragment saves can expose a torn chapter. |

**Baseline** — Live discovery returned current, zero pending heads, 572 indexed manuscript versions, 4,063 exact keys, 15,932 numerical rows and 86 registry entities. The running worker reports 43 tools. The catalog contains 559 positions, 13 with alternatives, and 12 numbering gaps. Forty-four versions exceed the note limit. The largest is 125,578 bytes. Preserve all alternatives, fractional ordering and gaps. Do not infer missing text. These counts describe the current snapshot. Re-pin them at migration.

## Implementation sequence and gates

### 0. Pin the launch target and rehearse recovery

Inventory the two running roots, R07 source, R06 bridge, R03 launcher, active pins, original catalogs, notebook revisions, workspace registry and annotations. Capture consistent snapshots using supported backup APIs. Restore into an isolated profile and verify digests. Keep existing shortcuts and processes untouched during development. Do not point two writers at one workspace.

**Pass** — Cold restart identifies the selected profile, backend and revision. A missing backend gives an explicit offline state. The restored copy opens and matches its manifest.

### 1. Mount the Hall read-only

Use a long-lived local adapter with the existing host-authenticated contracts. Keep the tunnel as a separate client. A desktop owner session must never reuse the website agent, its runtime key, or a general owner credential in chat. Mount the collection via the series catalog, ordered book pages, variants and original maps. Resolve exact byte ranges in UTF-8-safe pages and check length and digest before making a lease editable. Reuse the tree and StoryBook ordering. Load only the open chapter and visible rows.

Store a durable binding from workspace ID and EntryId to vault ID, series ID, book ID, stable chapter ID, variant ID, branch and source manifest revision. Keep the derived record key and generation as replaceable lookups. Mint chapter IDs independently of titles, paths, numbering, segment indices and content hashes. Preserve mappings across rename, reorder and a second variant appearing. Pin annotation coordinates to the source revision. A dirty editor never reloads silently.

**Pass** — Browse A–H without search, open H-023, step through H-008.5, show both A-015 variants, and restore the last selection. Round-trip every candidate digest. H-024 remains absent on the pinned baseline. No full manuscript bodies in sidebar caches or logs.

### 2. Make one chapter save indivisible

Add a narrow owner-authorized writer to the existing Foxglove store. Bind a save to operation ID, authenticated writer, vault, chapter, variant, expected manifest head, expected segment heads, byte length and digest. Confirm the writer's actual identity is admitted by the projection. Avoid impersonating writer_foxglove. Keep general remote writes restricted to the current Notebook permissions.

Commit all changed UTF-8 segments, retired tails, versioned manifest, affected catalog change and durable change notification together. A native transaction in the same store is preferred. If staging is required, readers must follow only committed manifest revisions. Upgrade the current latest-head projection before allowing staged writes. Reject independent writes around the transaction for managed chapters. Retry by operation ID. Check conflicting edits against the authoring store even if the search index is behind.

Return a committed source receipt first. Rebind the Phoenix lease and verified anchors to those bytes. Preserve a recovery draft if the commit is uncertain. Reopen by operation ID before retrying. Separate Saved, Indexing, Indexed, Conflict and Analysis failed. Restore as a new revision. Use base, local draft and current committed text for conflicts. Never silently select a variant or publish a draft to a model.

**Pass** — Save and reopen a long multibyte chapter, grow and shrink across segment limits, preserve CRLF and Unicode, crash between each write, replay a lost acknowledgement, and race an agent edit. A reader sees one complete revision. The original is recoverable. A failed registry reanchor or indexing job cannot duplicate a source save.

### 3. Enforce vault boundaries before enabling search or chat

Persist vault_id, root_entry_id, policy_revision and membership separately from folder names. An explicitly vaulted child is a new boundary. A parent search excludes it. Default new vaults to private. Map legacy path rules once with a preview and report collisions. Resolve moves across vaults as a permission-checked transfer, including descendants, links, caches and old index entries. Rename does not change identity. Archive and revoke must deny access immediately.

Resolve the actor and permitted vault set locally on every operation. Intersect the requested scope before reading, scoring, truncating, graph expansion or evidence assembly. Partition or supply authorized selectors to Chrysalis, contextual search, First Breath, Atlas, NER rescue, graph, autocomplete, history and Kammi. Existing A–H vector shards are performance partitions. They are insufficient as access boundaries. A hidden match must not consume top-k or leak through counts, labels or snippets. All accessible vaults is an explicit owner action and never grants model or remote sharing. Keep research and creative results labeled separately. Bind caches and continuations to actor, vault set, policy revision and generation.

**Pass** — Use two vaults with the same names and identical text, a private child, and a stronger hidden match. Verify scoped ranking, global opt-in, stale cursors, denied graph crossings, move, rename, revoke during delivery, offline caches and no outbound model text by default. A lane unable to enforce scope is visibly unavailable.

### 4. Connect save events, search and the assistant

Move synchronization ownership out of the tunnel lifecycle. Start or connect to one local writer-coordinator when Phoenix opens. Use committed changes and existing reconciliation for restart recovery. Keep source saves and local reading available without a network, GPU, model or tunnel. Group rapid saves, reuse unchanged exact vectors, rebuild affected partitions and preserve the last healthy generation. Guard all readers against revocation and mixed generations. Initially retain pending-read refusal on affected derived queries. Show missing or stale lanes explicitly. Measure the cost of rebuilding shared lexical and archive indexes before changing algorithms.

Bind sidebar search, Ctrl+P, backlinks, graph, selected text and Kammi to one scoped request. Use existing lexical_lookup, numerical_search, recall, graph_explore, evidence_collect, ner_extract and connection_propose contracts. Clicking a result opens the exact version and selection, with an explicit comparison when stale. Keep mention, resolved entity, proposed relationship and canonical claim distinct. Persist conversation continuity through existing Notebook and Lifeboat paths. Show what text will leave the machine before model delivery. Preserve all 43 current tools and the four remote exclusions research_publish, agent_message, capability_invoke and maintenance_tick.

**Pass** — Edit, save, search by phrase and meaning, reopen exact evidence, inspect an entity and stage a proposal. Repeat after restart and during encoder outage. Check source and level of completion at each hop. Verify the desktop and remote clients agree where their grants overlap. Record cold launch, chapter open, save acknowledgement, search and indexing lag, memory, worker count and UI responsiveness against matched R06/R07 baselines.

### 5. Rehearse migration, then switch the default launcher

Bring existing local notes into a comparison view. Classify bound, unbound, identical-content/different-ID, divergent and missing histories. Never merge by title or digest alone. Keep Windows files as read-only backup and export targets. Confirm manual export and restore of one book, then verify all 572 versions, annotations, ordering and permissions. Exercise a rollback after new saves, preserving those revisions. Switch the shortcut only after isolated tests and a small owner pilot. Remove the old write route for mounted chapters. Keep the original installation and recovery material.

**Release gate** — From a cold launch with the tunnel stopped, the owner can choose a vault, open and edit a chapter, save, restart, recover its prior revision, search the intended vault and opt into wider search. Reconnect the scientist client and demonstrate only permitted changes appear. No manual reindex, external editor, accidental cross-vault disclosure or second source of truth.

## First engineering slice

Build the isolated R07 launcher and a read-only Hall mount, then prove one long chapter can be committed and recovered in a disposable vault. Keep live writes and broader search disabled until the chapter transaction and isolation tests pass. This slice settles the highest-risk question early — whether the same revision can drive the editor, sidebar, recovery, and retrieval without two competing copies.
