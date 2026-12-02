# Kammi Live Library v01

A self-maintaining Library lifecycle that runs inside the permanent Kammi Link gateway
(`127.0.0.1:4196`).

There is no extra daemon and no routine script, and agents need not remember to refresh anything.
Implemented under **OWNER:GO · Kammi Live Library** (2026-11-29).

> **Freshness is not authority.** Indexing makes an artifact *discoverable*. It never verifies,
> promotes, grants execution authority, or admits protected data. Every admission decision is
> still made by the existing `kammi-link-library` rules and the FOB-01 access policy.

## What runs, and where

```text
 native FS notifications ─┐   (notify → ReadDirectoryChangesW; I/O-free pre-filter)
 V3 registration commits ─┼─► durable coalescing queue ─► debounced targeted indexing ─► SQLite / FTS5
 admin notify / restart  ─┘    live_library.sqlite (WAL)    (same admission rules)          │ (searchable on commit)
 periodic reconciliation ─────────────────────────────────► full incremental walk ─────────┤
                                                                                            ▼
                         batched FOB-01 hybrid refresh ─► staged generation ─► atomic CURRENT swap ─► hot reload
```

| Component | Where it lives |
|---|---|
| Watcher, queue, debounce, reconcile, V3 trigger, hybrid batching, telemetry | `kammi-link-v01/crates/kammi-live-library` (new) |
| Targeted per-path indexing (`apply_path_changes`), reconcile with change lists, Phoenix vault rescan, event pre-filter, read-only `graph_stats` | `kammi-link-v01/crates/kammi-link-library` |
| Live operational-generation refresh (`refresh_live_generation`), pruning of `live-*` generations only | `kammi-hybrid-runtime/src/live_refresh.rs` (new) |
| Non-blocking generation hot-swap; shared embedder; reload status | `kammi-hybrid-runtime/src/service.rs` |
| Admin routes, `/health` block, `library:admin` scope | `kammi-link-v01/crates/kammi-link-mcp` |
| Windows SCM service host (`--service`), log redirection | `kammi-link-mcp/src/winsvc.rs` |
| OAuth can never grant `library:*` scopes | `kammi-board-store` |

## Behaviour

**Lexical (SQLite/FTS5).**
- Each path is processed after **2 s** with no further writes (debounce measured from the last
  event).
- The debounce is bounded by a **30 s** maximum wait, so a file rewritten more often than every
  2 s (a live log, for example) is still reindexed at least every 30 s.
- Bursts on one path coalesce into one row.
- A path is completed only if no newer event arrived while it was being processed
  (compare-and-delete on `last_event_ms`). A concurrent writer therefore can never be lost.
- Transient read errors (sharing violations, a writer mid-write) back off at 2, 4, 8 s and so on,
  up to 5 min. They never delete an existing row.
- Deletes and renames work for files and whole directories.
- A file that turns into credential-shaped content is removed from the catalog.

**Phoenix vaults.**
- The gateway watches the vault workspace and `documents-v1` (non-recursive).
- Only these files trigger a vault rescan:
  - the manifest;
  - the policy database and its WAL or journal;
  - `*.phxdoc` notes.
- The SQLite `-shm` index is ignored, because every *reader* rewrites it. Before this filter,
  the gateway's own rescans re-triggered themselves every ~2 s; the real-scale run found this.
- Policy revocations still propagate live, and are also enforced at read time.

**Reconciliation.**
- Every **15 min**, at startup, after a watcher overflow, error or re-arm, after a queue overflow,
  or on admin request.
- It is the existing incremental walk. It now reports what it corrected, so missed events are
  counted.

**V3 registration trigger.**
- Polls V3 read-only `graph_stats` every **15 s**.
- When the revision moves, it reads the newest `research:` nodes and queues any `source_uri` that
  resolves inside an allowlisted root.
- Actor attribution (`<node key> by <written_by>`) is preserved in freshness records.

**Hybrid (FOB-01).**
- When the corpus changed, at most one build per **60 s** batch.
- The build follows the `publish-ops-generation` lifecycle exactly:
  1. fail-closed revocations;
  2. snapshot from the catalog under the ops `AccessPolicy`;
  3. B3 revision repair;
  4. embedding reuse from CURRENT, PREVIOUS and the P4 reference generation;
  5. staging build;
  6. verified manifest;
  7. atomic rename and CURRENT/PREVIOUS swap.
- A build whose source fingerprint equals CURRENT is skipped (`NO_SEMANTIC_CHANGE`), so a touched
  file never churns generations.
- **Retrieval stays available:** the running engine keeps serving the previous verified generation
  while exactly one caller opens the new one outside the lock, then swaps a pointer. A generation
  that fails to open is not retried until CURRENT moves again, and the old one keeps serving.
- Builds run with Windows background CPU and I/O priority. They are skipped below a 2 GiB
  free-disk floor, and back off exponentially after failure (cap 30 min).
- The idle embedder is released after 10 min.
- Retained generations:
  - CURRENT and PREVIOUS;
  - the 3 newest superseded `live-*` generations;
  - **every non-`live-` generation**, which is never touched (FOB-01 `gen-*`, P4, B-series).

**Startup recovery.**
- Queued work is replayed from `live_library.sqlite`.
- A persisted "hybrid dirty" flag resumes an interrupted refresh, and stale `.staging` directories
  are removed.
- A startup reconcile catches anything written while the gateway was down.

**Reference stores are protected.** Live refresh only moves CURRENT in an explicitly configured
store that is one of:
- new or empty;
- named `fob01-operational`;
- already carrying `LIVE_STATE.json`.

Any other store (P4, B-series) disables live hybrid refresh, with a startup message.

## Configuration (gateway flags)

Defaults are the owner-selected configuration. Every pre-existing flag keeps its meaning.

| Flag | Default |
|---|---|
| `--no-live-library` | live maintenance **on** when the Library is enabled |
| `--live-debounce-ms` | `2000` |
| `--live-max-wait-ms` | `30000` (upper bound on debounce deferral) |
| `--live-hybrid-batch-ms` | `60000` |
| `--live-reconcile-ms` | `900000` |
| `--live-v3-poll-ms` | `15000` (`0` disables) |
| `--no-live-hybrid-refresh` | hybrid refresh on when `--enable-hybrid-runtime-exp` and an allowed `--hybrid-store-dir` |
| `--live-bootstrap-generation <dir>` (repeatable) / `--live-no-bootstrap-generations` | P4 `gen-0004-p4-c2` when present |
| `--live-keep-generations` | `3` |
| `--live-min-free-disk-mb` | `2048` |
| `--live-embedder-idle-unload-s` | `600` |
| `--live-repo-root` | `C:\code land\clean-rust` |
| `--live-no-reconcile-on-start` | reconcile on start |
| `--service`, `--service-name` | run under SCM (`KammiLinkGatewayV01`) |
| `--log-file` | redirect stdout/stderr (service mode) |
| `--no-default-phoenix-vault`, `--no-v3-bridge` | isolation switches for qualification |

## Observability and administration

`GET /health` (unauthenticated) carries a compact, path-free `live_library` block:
- queue depth;
- oldest pending age;
- active watch targets;
- last reconcile;
- whether hybrid is dirty, and its staleness;
- the CURRENT generation.

Admin routes have four requirements:
- **loopback Host only**;
- **proxied requests rejected**;
- a bearer token with **`library:admin`**;
- the request must come from connection `conn_local_library_admin`.

The token is bootstrapped by the gateway into `<data-dir>\secrets\library_admin.token`, and every
call is audited. OAuth can never issue any `library:*` scope.

| Route | Purpose |
|---|---|
| `GET /admin/library/live/status` | Full snapshot: config, watcher targets and counters, queue (pending, retrying, parked, replayed), lexical counters, reconcile (runs, corrections, missed-event corrections, next due), hybrid (in-progress, dirty, staleness, last report, CPU, peak memory, reload state), V3 trigger, event→lexical and event→hybrid latency percentiles, process resources, recent jobs |
| `POST /admin/library/live/reconcile` | Request a reconciliation `{reason}` |
| `POST /admin/library/live/refresh-hybrid` | Force a hybrid build `{reason}` |
| `POST /admin/library/live/pause` | `{paused: bool}` |
| `POST /admin/library/live/watcher` | `{suspended: bool}` (maintenance / missed-event drills) |
| `POST /admin/library/live/notify` | `{paths: [...], reason}`, explicit enqueue (pre-filtered) |
| `GET /admin/library/live/freshness/{art_*}` | Event → lexical → hybrid record for one artifact |

Telemetry is written as JSONL to `<data-dir>\live_library_telemetry.jsonl`, rotated at 16 MiB. It
holds counts, ids, timings and relative paths only, never content.

Job history and freshness rows live in `live_library.sqlite`, bounded at 5k jobs and 20k freshness
rows.

## MCP compatibility

The `/mcp/*` surfaces, tool lists, tool outputs, OAuth and the actor model are unchanged. The
library tool list is asserted by the qualification. Library reads still go through the same
`LabLibrary` connection, so a committed change is searchable on the next query.

## Qualification

- **Synthetic end-to-end harness:** `qual-harness/` (standalone crate, never shipped). It runs
  against a separate gateway and a scratch V03 with synthetic credentials and a synthetic corpus.
  It covers:
  - create, modify, delete and rename;
  - atomic replacement;
  - directory rename and delete;
  - 8 simultaneous agent writers;
  - missed events;
  - registration-triggered indexing;
  - hard kill during debounce;
  - hard kill mid hybrid build;
  - restart recovery;
  - semantic freshness;
  - retrieval availability during a build;
  - admin authentication;
  - MCP surface;
  - idle resources.
- **Receipt:** `receipts/KAMMI-LIVE-LIBRARY-QUALIFICATION-r1.json`.
- **Unit and lifecycle tests:** `cargo test` in `kammi-link-v01` (workspace) and
  `kammi-hybrid-runtime` (`--lib`).

## Deployment (owner decision; not performed by agents)

`scripts/Install-KammiLiveLibraryGatewayService-v01.ps1` is run elevated and does the following:
1. **Preflight.** Checks the candidate hash against the qualification, and identifies the live
   gateway by PID and executable path.
2. **Versioned binary.** Installs the binary under `%LOCALAPPDATA%\KammiLinkV01\bin`.
3. **Service account.** Grants it "Log on as a service". The password is entered only in the
   Windows credential dialog.
4. **Service.** Stops only the verified predecessor PID and creates `KammiLinkGatewayV01`:
   - delayed automatic start;
   - restart after 5 s, 15 s, then 60 s;
   - failure flag set.
5. **Verification.** Checks health, the `live_library` block, listener ownership, admin
   authentication, and the public OAuth challenge.
6. **Automatic rollback** on any failure.
7. **Stale task.** Disables the stale `KammiLinkGatewayV01` scheduled task.

`scripts/Rollback-KammiLiveLibraryGatewayService-v01.ps1` removes the service and restarts the
recorded predecessor. It can optionally run FOB-01 `rollback-ops` to restore the PREVIOUS
generation.

## Source baseline

`kammi-link-v01` and `kammi-hybrid-runtime` are untracked in git. The exact pre-change sources were
reconstructed and verified, and are kept in `baseline/pre-live-library-sources/`; see
`BASELINE-MANIFEST.json` there.

## Known limits

- **CPU during new-span embedding.** ONNX Runtime sizes its intra-op pool to all cores; this is set
  inside the canonical `phoenix-embed` crate, which was not edited. Background priority applies to
  the refresh thread, not to ORT's pool, so embedding *new* spans can briefly use every core.
  FOB-01 reuse keeps that to changed spans only.
- **Unindexed extensions.** A directory whose name contains a dot is dropped by the I/O-free event
  filter if renamed, because it looks like a file with an unindexed extension. The next
  reconciliation (≤ 15 min) corrects it.
- **Cold lazy load.** A cold hybrid runtime still lazy-loads on the first query, by design (the
  lazy-load contract). Only a warm runtime is hot-swapped ahead of queries.
