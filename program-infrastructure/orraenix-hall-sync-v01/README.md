# Hall synchronization for ORRÆNIX R03

The tunnel launcher starts one background thread and a single-writer file lock. No new service, credential, scheduled task or remote write permission is required. The worker is active while the workbench is running. It reconciles at startup, so edits made while offline are included.

## Publishing manuscripts

Use the existing Kammi Foxglove Wing writer on foxglove:chronicles, main. The admitted writer is writer_foxglove. Active and design_pending_review, proposed, domain_shared records are eligible. Private, archived, deleted and unapproved partitions are excluded. Edits to local text files do not publish anything.

1. Revise existing scene_fragment notes with the normal expected revision and idempotency key. The projection follows the latest admitted revisions of the original segment IDs in order. It recomputes byte offsets, digest and derived map when a segment advances. A replaced or added segment ID needs an updated book index.
2. For new chapters, update the outline_spec book_index/v2 in the collection schema. Preserve stable keys and explicit candidate numbering. For a new book add its note reference and minimum revision to the series catalog. For a new series publish the world_bible series_catalog/v1 last. Use the existing foxglove.hall_of_chronicles schema names. The worker follows linked books and segments only. Unlinked drafts stay out of search.
3. Call orraenix_workspace_discover for foxglove. Check hall_sync.state and pending_heads. Refresh the generation pins before lookup and numerical acquisition. Look up Hall of Chronicles or an exact series title and follow the returned revision with source_read. Multiple hits are alternatives.

## Operation and recovery

The worker polls SQLite data_version every second and coalesces changes for one second. It reconciles the admitted head set every minute. There is no polling of manuscript text when idle. Intermediate saves may coalesce. Foxglove retains their original revision history. The workbench retains published versions. On withdrawal the current source is replaced by a private tombstone. Native reads check both historical and current access.

The R03 tunnel guards Foxglove reads before and after acquisition and temporarily refuses them during pending revisions or failed synchronization. It stages derived generations, checks lexical and numerical acquisition and release, then replaces active.json atomically and swaps workers under the dispatch lock. Native source publication and archive reindexing are distinct commits. The guard applies to this R03 adapter. Independent clients of the database do not share the adapter lock. Retry after rediscovery. A pending marker survives a crash. Inspect events.jsonl for attempts and retry diagnostics. Fix malformed records in the source, never edit the derived stores.

The native helpers live under the sibling orraea-grand-foundation-v01/experiments/orraenix-hall-v01 workspace. The deployment directory is D:/orraenix-hall-sync-v01. The inherited D:/orraenix-hall-v01 supplies baseline artifacts, actor configuration, registry and adapter. Keep both folders. The live launcher is D:/orraenix-workbench-r02/serve-workbench-tunnel.py. Never roll back just the launcher to an old snapshot after manuscript changes.

The archive and shared lexical snapshot are rebuilt on publication. Only affected vector partitions are rebuilt. Exact vectors are reused for unchanged source revisions within a matching numerical space. Each partition admits 4096 passages, at most 32 partitions. The worker checks for 2 GiB free before building. Oversized or malformed populations require intervention. Full cross-client transactions and near-limit throughput were not tested.

## Isolated verification

Use prepare_test.py only against the original V5 baseline. Run test_edit.py, test_runtime.py, test_events.py, then test_retry.py. Keep the test directory private and remove the disposable copies when done. The tests modify copies only and exercise the real native tools and local encoder.
