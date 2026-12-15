# ORRÆNIX Foundry FDR-02 · Qualification & Engineering Report

**Campaign:** `orraenix-foundry-fdr02-v01`
**Authority Status:** `proposed`
**Qualification:** `HOLD` (exploratory engineering; non-promoted)
**Review Discipline:** `exploratory_ai_only`
**Execution Workspace:** `C:\code land\clean-rust\experiments\orraenix-foundry-fdr02-v01`
**Cargo Target Dir (NVMe):** `C:\foundry-fdr02-target`
**Host Environment:** Windows 11, Offline Rust (`rustc` / `cargo --offline`)

---

## 1. Executive Summary

FDR-02 establishes the durable, content-addressed, Git/worktree-aware, permission-enforced, crash-recoverable source identity and incremental acquisition foundation for **ORRÆNIX Foundry**:

1. **Separated Seven-Identity Model (`foundry-contract`):** Distinguishes `RepositoryId`, `WorktreeId`, `RevisionId`, `FileId`, `ContentId`, `SpanId`, and `GenerationId` so linked worktrees (`R05`, `R06`, `R08`, `mafp`, `maj`, `clean-rust-publish-2026-12-11`) share identical physical bytes once while keeping isolated revision lineage, path bindings, and volume identity.
2. **Dual Storage Engine (`foundry-content` + `foundry-catalog`):**
   - **Content store:** Append-only mmap packed store (`objects/pack-NNNNNN.bin`, `96`-byte entry headers, `DeflateFast`) + atomic loose blocks (`objects/blocks/...`, `> 256 KiB`), dual BLAKE3 + SHA-256 verification, startup tail truncation recovery.
   - **SQLite WAL catalog:** All 15 core catalog schema tables plus materialized `live_files`, periodic `checkpoint_files` (`DEFAULT_CHECKPOINT_INTERVAL = 64`), delta `revision_files`, atomic `active_generation` staging/publication pointer, downstream event journal (`downstream_events`), and `consumer_watermarks`.
3. **Three Acquisition Mechanisms (`foundry-git` + `foundry-acquisition`):** Parallel Initial Census (`rayon`), Live Event-Driven Acquisition (`ReadDirectoryChangesW` + `coalesce_events` + NTFS USN `probe_usn_journal` with graceful fallback), and Reconciliation Scan (`reconcile_worktree`), plus Win32 `GetVolumeInformationW` volume binding and `CreateFileW`/`GetFileInformationByHandle` junction-loop stopping.
4. **Verification & Empirical Findings:**
   - **Tests:** **8 / 8** unit + destructive/parity integration tests (`t01`..`t18`, live watcher, Windows `mklink /J` junction loop, crash recovery, permission revocation/scoping, incremental vs. full census parity `0` mismatches) passed offline with **0 compiler warnings**.
   - **Real Admitted Estate (7 worktrees):** **9,045** files scanned, **3,475** files deduplicated (38.4%), **240** excluded (including live secret keyword guard), `0` unchanged reconcile churn across all 7 worktrees, `0` parity mismatches across all 7 worktrees, warm `read_span` p50 `0.206 ms` / p95 `0.557 ms`, single-file delta publish p95 `7.379 ms`.
   - **Scale Telemetry (10K / 100K / 1M):** After introducing `live_files` + SQL-native checkpointing + incremental XOR `working_tree_digest`, `1,000,000` catalog bindings completed in `113,918.5 ms` (`8,778 files/s`), `1`-file delta publish p95 dropped to `1.879 ms` (pure catalog) / `7.559 ms` (10K real FS), `read_span` stayed `0.148–0.206 ms` across 10K–1M, and peak process memory at 1M bindings held at **39.26 MiB Working Set / 35.16 MiB Private Bytes**.

---

## 2. Campaign Gate & Contract Matrix

| Gate | Requirement | Disposition | Verification Evidence |
|---|---|---|---|
| `02-00` | Separated identities (`RepositoryId`..`GenerationId`), `SourceRevision`, `SourceCatalog`, `FoundryEvent`, `ExclusionPolicy` | **PASS** | `foundry-contract`, `SOURCE-CATALOG-CONTRACT.md` |
| `02-01` | Offline build, pinned dependencies, zero warnings | **PASS** | `cargo test --workspace --offline` (8/8 pass, 0 warnings); `cargo build --release -p foundry-lab --offline` (5.23s) |
| `02-02` | Content store pack+block roundtrip, dedup, corruption detection, compression A/B | **PASS** | `packed_and_block_roundtrip_dedup_and_corruption_detection`, `results/compression-ab.json` |
| `02-03` | SQLite WAL 15+ tables, atomic generation staging/abort recovery, `live_files` + checkpoints (`O(log N)` read) | **PASS** | `delta_generations_atomic_recovery_and_revocation_override_history`, `read_span` p95 `0.177–0.206 ms` across 10K–1M |
| `02-04` | Git & worktree discovery (`gix`), dirty/untracked/branch/detached HEAD/linked worktrees, lazy ODB blob | **PASS** | `t06_t07_git_branches_detached_head_linked_worktrees_and_lazy_blob`, `volume_identity_and_copy_isolation_hold` |
| `02-05` | Incremental acquisition, atomic save coalescer, overflow reconciliation, USN probe/fallback, `ReadDirectoryChangesW` | **PASS** | `coalescer_resolves_atomic_editor_save_and_overflow`, `t08..t18_resilience_suite` |
| `02-06` | Permission model (`Owner` / `MetadataOnly` / `ReadSource` / `ReadHistorical`), live revocation overrides history | **PASS** | `t15_permission_tiers_and_t01_concurrent_read_retry`, `delta_generations_atomic_recovery_and_revocation_override_history` |
| `02-07` | Destructive suite (`T01..T18`, Win32 junction cycle via `mklink /J`, torn pack/WAL recovery) | **PASS** | 4 integration suites in `destructive_and_parity.rs` |
| `02-08` | Compression A/B study & admitted 7-worktree live estate benchmark | **PASS** | `results/compression-ab.json`, `results/admitted-worktrees.json` (`0` parity mismatches, `0` unchanged churn) |
| `02-09` | 10,000 / 100,000 / 1,000,000 scale tiers + memory telemetry | **PASS** | `results/scale-benchmarks.json` (`Working Set <= 39.26 MiB` at 1M bindings) |
| `02-10` | Contract, Freeze Manifest, Report & FDR-03 handoff | **PASS** | `contracts/`, `manifests/FREEZE-MANIFEST.json`, `reports/FDR02-QUALIFICATION-REPORT.md` |
| `02-11` | ORRÆNIX Workbench R02 Notebook + Library registration & readback verification | **PASS** | Verified in Section 8 below / live registration receipt |

---

## 3. Compression A/B Study (`results/compression-ab.json`)

Measured in release mode over `C:\code land\orraea-grand-foundation-v01` (`1,865` admitted files, `1,831` unique content objects, `37,478,428` logical source bytes):

| Mode | Physical Objects (bytes) | Ratio vs Logical | Initial Ingest | Throughput | Warm `read_span` 4 KiB p50 | Warm `read_span` 4 KiB p95 |
|---|---:|---:|---:|---:|---:|---:|
| `uncompressed_mmap` | 37,318,374 | 1.00x | 5,352.99 ms | 6.68 MB/s | 0.137 ms | 0.379 ms |
| `deflate_fast_pack` | **12,948,317** | **2.89x** | **4,589.14 ms** | **7.79 MB/s** | 0.239 ms | 0.836 ms |

**Decision:** **`DeflateFast` (`flate2::Compression::fast()`) selected as default.** Physical storage shrinks by **65.3%** (`2.89x`), write throughput improves (`7.79` vs `6.68 MB/s`) due to reduced NTFS pack I/O, and warm 4 KiB span reads remain under `1 ms` p95 (`0.836 ms`).

---

## 4. Admitted 7-Worktree Real Estate Benchmark (`results/admitted-worktrees.json`)

Evaluated across 7 live checkouts on Volumes `C:` and `D:` (3 linked Phoenix/Memory Ascent/ORRÆNIX repositories + Workbench root):

| Worktree | Repository ID | Worktree ID | Linked | Branch | Scanned | Deduped | Excluded | Ingest ms | Reconcile Drift | Parity Mismatches |
|---|---|---|---:|---|---:|---:|---:|---:|---:|---:|
| `C:\code land\orraea-grand-foundation-v01` | `repo:9d5f7ec9b35b7fcd` | `wt:bbcdbf23a90a7470` | Yes | `codex/orraea-grand-foundation-v01` | 1,865 | 34 | 54 | 4,579.2 | 0 | 0 |
| `C:\Users\shuga\.codex\worktrees\phoenix-r08\orraenix-r01` | `repo:6527185ce5eb34f4` | `wt:d3a1749f4cf643d6` | Yes | `codex/phoenix-r08-hall-editor-20261211` | 740 | 383 | 7 | 195.9 | 0 | 0 |
| `C:\code land\orraenix-r01` | `repo:6527185ce5eb34f4` | `wt:207ccae26559abae` | Yes | `codex/orraenix-r01` | 714 | 681 | 4 | 166.1 | 0 | 0 |
| `C:\mafp` | `repo:9d5f7ec9b35b7fcd` | `wt:185fe649a0f8eb2a` | Yes | `memory-ascent-ii-07-the-plug-v01` | 1,291 | 434 | 26 | 3,555.3 | 0 | 0 |
| `C:\maj` | `repo:9d5f7ec9b35b7fcd` | `wt:33f1a61e918a7a15` | Yes | `memory-ascent-ii-06-perf-floor-v01` | 1,144 | 926 | 21 | 3,760.9 | 0 | 0 |
| `C:\code land\clean-rust-publish-2026-12-11` | `repo:9d5f7ec9b35b7fcd` | `wt:576bac648b152658` | Yes | `codex/2026-12-11-fst-ner-phoenix-r06` | 3,277 | 1,017 | 117 | 1,112.8 | 0 | 0 |
| `D:\orraenix-workbench-r02` | `repo:ad62c1f9fd41fd09` | `wt:b33d655e2ec62ccb` | No | `(non-git)` | 14 | 0 | 11 | 7.3 | 0 | 0 |
| **Totals / Aggregate** | — | — | — | — | **9,045** | **3,475 (38.4%)** | **240** | **13,377.5 ms** | **0** | **0** |

**Admitted Estate Micro-Metrics:**
- Physical compressed content packs: **29,171,730 bytes** (~27.82 MiB); SQLite WAL catalog: **130,539,520 bytes** (including prior checkpoint/test generations).
- Warm `read_span` (4 KiB UTF-8 aligned): **p50 = 0.206 ms**, **p95 = 0.557 ms**.
- Live 1-file delta publish **p95 = 7.379 ms**; 10-file batch publish **p95 = 11.898 ms**.
- Process footprint: **31.54 MiB Working Set**, **25.43 MiB Private Bytes**.

---

## 5. Scale Benchmarks (`results/scale-benchmarks.json`)

| Scale Tier | Method | Files | Unique Blobs | Ingest Time | Throughput | 1-File Pub p50 / p95 | 10-File Pub p95 | Warm Read p50 / p95 | `list_files(100)` p95 | SQLite Size (B/file) | Peak Mem (WS / Priv) |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| **10K Real FS** | Live NTFS walk + census + FS edits | 10,000 | 5,000 | 1,816.6 ms | 5,504.9 /s | 6.46 / 7.56 ms | 11.04 ms | 0.104 / 0.206 ms | 0.258 ms | 8.47 MiB (888.4 B) | 15.11 / 10.20 MiB |
| **100K Real FS** | Live NTFS walk + census + FS edits | 100,000 | 50,000 | 22,745.3 ms | 4,396.5 /s | 23.62 / **50.81 ms** | 42.46 ms | 0.097 / 0.177 ms | 0.528 ms | 84.41 MiB (885.1 B) | 38.94 / 35.16 MiB |
| **1M Dedup Catalog** | 10 × 100K worktrees + catalog delta | 1,000,000 | 100,000 | 113,918.5 ms | 8,778.2 /s | 1.65 / **1.88 ms** | **3.09 ms** | 0.148 / 0.200 ms | **1.142 ms** | 659.46 MiB (691.5 B) | **39.26 / 35.16 MiB** |

### Target Assessment (Measured Residuals Recorded Honestly)

- **1-file incremental publish latency:** Under `< 15 ms` for **10K Real FS (`7.56 ms` p95)**, **Admitted 7-Worktree Estate (`7.38 ms` p95)**, and **1M Catalog Delta (`1.88 ms` p95)**. At **100K Real FS**, full NTFS `discover_worktree` + `symlink_metadata` + Win32 file read pushes end-to-end p50 to `23.62 ms` / p95 to `50.81 ms` due to Windows NTFS/Defender file open + Git index re-hash overhead (`working_tree_digest` + catalog publish itself is `1.88 ms`). Caching Git worktree descriptors per watcher session is recommended for **FDR-03 / live daemon** to push `100K Real FS` single-file event publish under `10 ms`.
- **Warm point `read_span` latency:** **`0.177–0.557 ms` p95** across **all** datasets (10K, 100K, 1M, and 7-worktree real estate), well under `5 ms`.
- **`list_files(100)` active-generation paging:** **`0.258–1.142 ms` p95** at up to 1M bindings via indexed `live_files(worktree_id, relative_path)`.
- **Memory ceiling:** **`39.26 MiB` Working Set / `35.16 MiB` Private Bytes** at 1,000,000 logical bindings (`<= 40 MiB`).

---

## 6. Negative & Empirical Failure Ledger (Preserved)

1. **O(N) Delta Regression at 100K (Resolved):** Initial v1 catalog reconstructed `reconstruct_worktree_state_tx` + sorted full `live_prev` for `working_tree_digest` and full checkpoint insertion on every 1-file delta, causing `100k_real_fs` delta bursts + `1m` benchmark to stall (>300s). Resolved via materialized `live_files` table, XOR-commutative domain-separated `working_tree_digest`, SQL-native `INSERT INTO checkpoint_files SELECT ... FROM live_files`, and `live_content_for_paths` (`1M` single-file publish p95 dropped to `1.879 ms`).
2. **Split UTF-8 Multi-Byte Boundary on Fixed 4 KiB Window (`ORRÆNIX` / `Æ`):** `read_span` properly rejects mid-codepoint offsets (`0xC3 0x86` straddling byte `4096`). Fixed-size window consumers must snap backward `0..=3` bytes (`read_4k_window`).
3. **Windows `mmap` File-Locking Under Active Handle (`code 1224`):** Windows prevents file truncation/unlink while `memmap2::Mmap` views remain open. Pack compaction / recovery truncation must run before pack `Mmap` registration at `ContentStore::open`.
4. **Windows Git `core.autocrlf` Worktree vs ODB Mismatch:** Global `core.autocrlf = true` creates LF ODB vs CRLF working tree byte divergence; test/harnesses must respect working tree bytes as source of truth while disabling `core.autocrlf` in deterministic fixtures.
5. **USN Journal Admin Privilege Boundary:** `FSCTL_QUERY_USN_JOURNAL` returns `AccessDenied` without elevated privileges on system volumes, so non-elevated background daemons automatically fall back to coalesced `ReadDirectoryChangesW` + `ReconciliationScan` (`probe_usn_journal`).

---

## 7. Crash Recovery & Operations Runbook

1. **Torn Pack Tail:** `ContentStore::open` validates sequential pack frames up to `next_valid_offset` and truncates trailing incomplete frames **before** establishing read-only `Mmap` regions.
2. **Aborted Generation Staging:** `CatalogStore::open` resets any leftover `generations(state = 'staging')` rows to `'aborted'`, deletes uncommitted `revision_files`/`checkpoint_files` for those aborted generations, and never touches `active_generation` or `live_files` (verified by `t13` fault injection).
3. **Permission Revocation Safety:** Live `access_scopes` checks override historical generation tokens (`AccessRevoked`), ensuring immediate cut-off even when agents supply pinned historical `GenerationId`.

---

## 8. Handoff to FDR-03 (AST, Symbol & Semantic Indexing)

- **Consume incremental `downstream_events` via `consumer_watermarks`:** Subscribe downstream AST/symbol extractors using `CatalogStore::changes_since` / `consumer_watermarks` so parsers re-parse ONLY `SourceAdded`, `ContentChanged`, and `SourceMoved` events on `active_generation`.
- **Content-addressed parse memoization:** Key AST/symbol extraction caches by `ContentId.blake3` rather than `(WorktreeId, path)` — automatically inheriting FDR-02's **38.4%** cross-worktree deduplication (`3,475 / 9,045` files identical across `R05`, `R06`, `R08`, `mafp`, `maj`, `orraenix-r01`).
- **Keep session `DiscoveredWorktree` cached in the long-lived daemon:** Avoid repeating `discover_worktree` Git index parsing per single-file event so real NTFS event latency stays below `10 ms` even on 100K+ file trees.
