# FDR-09 · 15-Class Recovery Rehearsal Runbook (`RECOVERY-REHEARSAL-RUNBOOK-V01`)

**Campaign:** `orraenix-foundry-fdr09-v01`  
**Automated Receipt:** [RECOVERY-REHEARSAL-V01.json](file:///C:/code%20land/clean-rust/experiments/orraenix-foundry-fdr09-v01/receipts/RECOVERY-REHEARSAL-V01.json) (`15/15` passed, `0` failed)

| # | Failure Class | Trigger / Rehearsal Mechanism | Verified Outcome | Elapsed (ms) |
|---:|---|---|---|---:|
| 1 | Mid-transaction crash during source acquisition | Journal ingest without ACK -> drop -> reopen `MaintenanceJournal` | Preserved 1 un-ACKed acquisition event cleanly | `16.83` |
| 2 | Crash during structural parse | Invalid binary extension triggers parse error before generation bump | Prior structure generation & parity intact | `14.60` |
| 3 | Crash during Chrysalis/GENESIS update | `AbortStagingBeforePointerSwap` during staging | `LatestCoherent` kept cohort 1 undisturbed | `21.84` |
| 4 | Crash during First Breath embedding batch | Offline backend failure queued unit -> flushed upon reconnect | `1` deferred unit recovered; degraded flag cleared | `12.11` |
| 5 | Crash during Pharos graph resolution | `CorruptStagedManifest` after incremental graph update | Active pointer held previous valid Pharos generation | `22.34` |
| 6 | Crash after publication before watermark ACK | `CrashAfterCommitBeforeWatermark` + replay duplicate event | Idempotent dedup converged to original seq | `32.92` |
| 7 | Filesystem watcher overflow / missed events | Inject `source_gen` jump `1 -> 10` | `history_gap_detected=true` triggered reconciliation | `25.63` |
| 8 | Corrupt maintenance journal | Overwrite SQLite header bytes -> `verify_or_recreate` | Quarantined corrupt DB to `.bak`, recreated clean | `26.63` |
| 9 | Corrupt staged index partition | Corrupt staged JSON manifest before pointer swap | Rejected before pointer swap; active cohort intact | `23.32` |
| 10 | Disk-full / quota-exceeded during staging | Simulated staging abort prior to atomic rename | Rolled back staging without corrupting active cohort | `22.66` |
| 11 | GPU daemon unavailable at startup & recovered | Offline `DeterministicEmbedBackend` -> `AvailableLanes` vs `StrictCurrent` -> reconnect flush | Non-neural lanes served queries; E1 caught up cleanly | `20.14` |
| 12 | Disconnected drive / external root | `verify_volume_identity(..., None)` | Marked `OfflineDisconnected`; preserved historical symbols | `15.10` |
| 13 | Reused drive letter with wrong volume ID | `verify_volume_identity(..., Some("WRONG-DISK"))` | Quarantined `VolumeMismatchQuarantined`; prevented mass delete | `16.45` |
| 14 | Permission revocation during recovery | `update_permission_acl` revoking `src/secret.rs` + full parity check | Enforced ACL across incremental & reconstructed paths | `15.23` |
| 15 | Competing worker lockfile exclusion | Acquire `SingleWriterLock` twice on same maintenance root | Second writer refused cleanly; lock released on drop | `5.64` |
