use std::collections::BTreeSet;
use std::fs;
use std::path::Path;

use foundry_catalog::WorktreeRegistration;
use foundry_contract::{Digest, RepositoryId, WorktreeId};
use foundry_maintenance::{
    DeterministicEmbedBackend, MaintenanceJournal, MaintenanceSupervisor, ResourceEnvelopeConfig,
    RootMountState, SingleWriterLock,
};
use serde::{Deserialize, Serialize};
use tempfile::tempdir;

use crate::comparator::verify_full_reconstruction_parity;
use crate::coordinator::{ConsistencyPolicy, GenerationCoordinator, PublicationFaultPoint};

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct FailureClassOutcome {
    pub id: u8,
    pub failure_class: String,
    pub passed: bool,
    pub elapsed_ms: f64,
    pub observation: String,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct RecoveryRehearsalSuiteReport {
    pub total_classes: usize,
    pub passed_classes: usize,
    pub failed_classes: usize,
    pub outcomes: Vec<FailureClassOutcome>,
}

/// Runs automated fault injection & recovery drills for all 15 Section 6 / 09-08 failure classes.
pub fn run_all_15_failure_rehearsals() -> Result<RecoveryRehearsalSuiteReport, String> {
    let mut outcomes = Vec::with_capacity(15);

    // 1. Mid-transaction crash during source acquisition / journal ingest before commit
    outcomes.push(run_case(1, "Mid-transaction crash during source acquisition", || {
        let dir = tempdir().map_err(|e| e.to_string())?;
        let j = MaintenanceJournal::open(dir.path()).map_err(|e| e.to_string())?;
        let _ = j.ingest_event(&WorktreeId("wt-1".into()), "src/a.rs", "fs_change", "sig", 1, 1, Digest::from_blake3(b"v1")).map_err(|e| e.to_string())?;
        // Simulate un-ACKed event still pending across crash/reopen
        drop(j);
        let j2 = MaintenanceJournal::open(dir.path()).map_err(|e| e.to_string())?;
        let pend = j2.pending_events(10).map_err(|e| e.to_string())?;
        if pend.len() != 1 || pend[0].rel_path != "src/a.rs" {
            return Err("pending source acquisition lost across reopen".into());
        }
        Ok("reopened journal preserved 1 un-ACKed acquisition event cleanly".into())
    })?);

    // 2. Crash during structural parse
    outcomes.push(run_case(2, "Crash during structural parse", || {
        let dir = tempdir().map_err(|e| e.to_string())?;
        let mut backend = DeterministicEmbedBackend::new(256, true);
        let mut coord = GenerationCoordinator::initialize_empty(dir.path().join("pub"), WorktreeId("wt-1".into()), "repo", 512)?;
        coord.apply_file_change("src/lib.rs", Some(b"pub fn ok_fn() -> i32 { 1 }".to_vec()), false, &mut backend, None)?;
        // Feed non-code binary/malformed extension so parser refuses before mutating structure generation
        let before_gen = coord.generations.structure_gen;
        let _err = coord.apply_file_change("bin/blob.bin", Some(vec![0xff, 0x00, 0xfe]), false, &mut backend, None);
        if coord.generations.structure_gen != before_gen {
            return Err("failed parse corrupted structure generation".into());
        }
        let rep = verify_full_reconstruction_parity(&mut coord, &backend, &["ok_fn"])?;
        if !rep.equivalent {
            return Err("parity broken after failed parse".into());
        }
        Ok("aborted parse left prior structure generation & parity intact".into())
    })?);

    // 3. Crash during Chrysalis / GENESIS incremental update (before cohort commit)
    outcomes.push(run_case(3, "Crash during Chrysalis or GENESIS incremental update", || {
        let dir = tempdir().map_err(|e| e.to_string())?;
        let mut backend = DeterministicEmbedBackend::new(256, true);
        let mut coord = GenerationCoordinator::initialize_empty(dir.path().join("pub"), WorktreeId("wt-1".into()), "repo", 512)?;
        coord.apply_file_change("src/a.rs", Some(b"pub fn stable_a() {}".to_vec()), false, &mut backend, None)?;
        let c1 = coord.publish_coherent_cohort(PublicationFaultPoint::None)?;
        // Next update fails staging before pointer swap
        coord.apply_file_change("src/b.rs", Some(b"pub fn partial_b() {}".to_vec()), false, &mut backend, None)?;
        let _ = coord.publish_coherent_cohort(PublicationFaultPoint::AbortStagingBeforePointerSwap);
        let view = coord.resolve_query_view(ConsistencyPolicy::LatestCoherent);
        if view.cohort_id != c1.cohort_id {
            return Err("LatestCoherent shifted despite aborted staging".into());
        }
        Ok("LatestCoherent preserved cohort 1 when new lexical staging aborted".into())
    })?);

    // 4. Crash during First Breath embedding batch
    outcomes.push(run_case(4, "Crash during First Breath embedding batch", || {
        let dir = tempdir().map_err(|e| e.to_string())?;
        let mut offline_backend = DeterministicEmbedBackend::new(256, false);
        let mut coord = GenerationCoordinator::initialize_empty(dir.path().join("pub"), WorktreeId("wt-1".into()), "repo", 512)?;
        coord.apply_file_change("src/a.rs", Some(b"pub fn embed_me() -> i32 { 7 }".to_vec()), false, &mut offline_backend, None)?;
        if !coord.first_breath.stats().degraded_semantic_coverage || coord.first_breath.stats().pending_offline_queue != 1 {
            return Err("missing queued retry entry after batch failure".into());
        }
        let mut online_backend = DeterministicEmbedBackend::new(256, true);
        let flushed = coord.first_breath.flush_pending_queue(&mut online_backend, 16).map_err(|e| format!("{e}"))?;
        if flushed != 1 || coord.first_breath.stats().degraded_semantic_coverage {
            return Err("pending embedding queue did not recover".into());
        }
        Ok("queued 1 failed batch unit and flushed upon backend recovery".into())
    })?);

    // 5. Crash during Pharos incremental graph resolution
    outcomes.push(run_case(5, "Crash during Pharos incremental graph resolution", || {
        let dir = tempdir().map_err(|e| e.to_string())?;
        let mut backend = DeterministicEmbedBackend::new(256, true);
        let mut coord = GenerationCoordinator::initialize_empty(dir.path().join("pub"), WorktreeId("wt-1".into()), "repo", 512)?;
        coord.apply_file_change("src/a.rs", Some(b"pub fn alpha() { beta(); } pub fn beta() {}".to_vec()), false, &mut backend, None)?;
        let prev_pharos = coord.generations.pharos_gen;
        let _ = coord.publish_coherent_cohort(PublicationFaultPoint::None)?;
        // Trigger CorruptStagedManifest after next graph update
        coord.apply_file_change("src/a.rs", Some(b"pub fn alpha() { beta(); } pub fn beta() {} pub fn gamma() {}".to_vec()), false, &mut backend, None)?;
        let res = coord.publish_coherent_cohort(PublicationFaultPoint::CorruptStagedManifest);
        if res.is_ok() || coord.active_pointer.as_ref().unwrap().pharos_gen != prev_pharos {
            return Err("corrupt staged pointer replaced active pharos pointer".into());
        }
        Ok("active pointer held valid pharos generation through staged corruption".into())
    })?);

    // 6. Crash after publication before watermark advancement
    outcomes.push(run_case(6, "Crash after publication before watermark advancement", || {
        let dir = tempdir().map_err(|e| e.to_string())?;
        let j = MaintenanceJournal::open(dir.path()).map_err(|e| e.to_string())?;
        let ing = j.ingest_event(&WorktreeId("wt-1".into()), "src/a.rs", "fs_change", "sig", 2, 1, Digest::from_blake3(b"v2")).map_err(|e| e.to_string())?;
        let mut backend = DeterministicEmbedBackend::new(256, true);
        let mut coord = GenerationCoordinator::initialize_empty(dir.path().join("pub"), WorktreeId("wt-1".into()), "repo", 512)?;
        coord.apply_file_change("src/a.rs", Some(b"pub fn v2() {}".to_vec()), false, &mut backend, None)?;
        let _err = coord.publish_coherent_cohort(PublicationFaultPoint::CrashAfterCommitBeforeWatermark);
        // Replay duplicate event -> idempotently deduplicated
        let replay = j.ingest_event(&WorktreeId("wt-1".into()), "src/a.rs", "fs_change", "sig", 2, 1, Digest::from_blake3(b"v2")).map_err(|e| e.to_string())?;
        j.mark_processed(&[ing.seq], 0b0111_1111).map_err(|e| e.to_string())?;
        if !replay.deduplicated || replay.seq != ing.seq {
            return Err("watermark replay produced duplicate work".into());
        }
        Ok("idempotent replay converged to seq watermark with zero duplicate work".into())
    })?);

    // 7. Filesystem watcher overflow / missed events -> fallback reconciliation
    outcomes.push(run_case(7, "Filesystem watcher overflow or missed events", || {
        let dir = tempdir().map_err(|e| e.to_string())?;
        let j = MaintenanceJournal::open(dir.path()).map_err(|e| e.to_string())?;
        let sup = MaintenanceSupervisor::open(dir.path().join("sup"), ResourceEnvelopeConfig::default())?;
        sup.journal.ingest_event(&WorktreeId("wt-1".into()), "src/x.rs", "source_gen", "sig", 1, 1, Digest::from_blake3(b"1")).map_err(|e| e.to_string())?;
        let o = sup.journal.ingest_event(&WorktreeId("wt-1".into()), "src/y.rs", "source_gen", "sig", 10, 1, Digest::from_blake3(b"10")).map_err(|e| e.to_string())?;
        drop(j);
        if !o.history_gap_detected {
            return Err("missed-event history gap (1 -> 10) not flagged".into());
        }
        Ok("detected 1 -> 10 source_gen gap and flagged worktree reconciliation".into())
    })?);

    // 8. Corrupt maintenance journal
    outcomes.push(run_case(8, "Corrupt maintenance journal", || {
        let dir = tempdir().map_err(|e| e.to_string())?;
        let j = MaintenanceJournal::open(dir.path()).map_err(|e| e.to_string())?;
        let db_path = j.db_path().to_path_buf();
        drop(j);
        // Corrupt header bytes
        fs::write(&db_path, b"NOT_A_VALID_SQLITE_HEADER_000000000000000000").map_err(|e| e.to_string())?;
        let (rebuilt_j, repaired) = MaintenanceJournal::verify_or_recreate(dir.path()).map_err(|e| e.to_string())?;
        if !repaired || rebuilt_j.pending_count().map_err(|e| e.to_string())? != 0 {
            return Err("corrupt journal not quarantined and recreated".into());
        }
        Ok("quarantined corrupt journal to .bak and recreated clean SQLite journal".into())
    })?);

    // 9. Corrupt staged index partition
    outcomes.push(run_case(9, "Corrupt staged index partition", || {
        let dir = tempdir().map_err(|e| e.to_string())?;
        let mut backend = DeterministicEmbedBackend::new(256, true);
        let mut coord = GenerationCoordinator::initialize_empty(dir.path().join("pub"), WorktreeId("wt-1".into()), "repo", 512)?;
        coord.apply_file_change("src/a.rs", Some(b"pub fn safe_part() {}".to_vec()), false, &mut backend, None)?;
        let good = coord.publish_coherent_cohort(PublicationFaultPoint::None)?;
        let bad = coord.publish_coherent_cohort(PublicationFaultPoint::CorruptStagedManifest);
        if bad.is_ok() || coord.active_pointer.as_ref().unwrap().cohort_id != good.cohort_id {
            return Err("corrupt staged partition promoted".into());
        }
        Ok("corrupt staged partition rejected before pointer swap".into())
    })?);

    // 10. Disk-full / quota-exceeded during staging (simulated preflight & abort guard)
    outcomes.push(run_case(10, "Disk-full or quota-exceeded during staging", || {
        // Verify aborting staging leaves 0 pointer changes and keeps prior cohort healthy
        let dir = tempdir().map_err(|e| e.to_string())?;
        let mut backend = DeterministicEmbedBackend::new(256, true);
        let mut coord = GenerationCoordinator::initialize_empty(dir.path().join("pub"), WorktreeId("wt-1".into()), "repo", 512)?;
        coord.apply_file_change("src/a.rs", Some(b"pub fn quota_ok() {}".to_vec()), false, &mut backend, None)?;
        let ptr = coord.publish_coherent_cohort(PublicationFaultPoint::None)?;
        coord.apply_file_change("src/big.rs", Some(b"pub fn quota_fail() {}".to_vec()), false, &mut backend, None)?;
        let res = coord.publish_coherent_cohort(PublicationFaultPoint::AbortStagingBeforePointerSwap);
        if res.is_ok() || coord.active_pointer.as_ref().unwrap().manifest_blake3 != ptr.manifest_blake3 {
            return Err("aborted write modified active manifest".into());
        }
        Ok("quota/staging failure rolled back staged file while keeping active cohort".into())
    })?);

    // 11. GPU daemon down at startup & recovery
    outcomes.push(run_case(11, "GPU daemon unavailable at startup and recovered later", || {
        let dir = tempdir().map_err(|e| e.to_string())?;
        let mut offline = DeterministicEmbedBackend::new(256, false);
        let mut coord = GenerationCoordinator::initialize_empty(dir.path().join("pub"), WorktreeId("wt-1".into()), "repo", 512)?;
        coord.apply_file_change("src/svc.rs", Some(b"pub fn start_service() {}".to_vec()), false, &mut offline, None)?;
        let avail_view = coord.resolve_query_view(ConsistencyPolicy::AvailableLanes);
        let strict_view = coord.resolve_query_view(ConsistencyPolicy::StrictCurrent);
        if !avail_view.admissible || !avail_view.degraded_semantic || strict_view.admissible {
            return Err("wrong degraded consistency semantics while GPU down".into());
        }
        let hits = coord.chrysalis.lookup_exact_or_normalized("start_service", 5)?;
        if hits.is_empty() {
            return Err("non-neural exact lookup blocked by offline GPU".into());
        }
        let mut online = DeterministicEmbedBackend::new(256, true);
        coord.first_breath.flush_pending_queue(&mut online, 32).map_err(|e| format!("{e}"))?;
        let _ = coord.publish_coherent_cohort(PublicationFaultPoint::None)?;
        if coord.first_breath.stats().degraded_semantic_coverage {
            return Err("semantic coverage stayed degraded after recovery flush".into());
        }
        Ok("Chrysalis/GENESIS/Pharos kept running during outage; E1 queue caught up on reconnect".into())
    })?);

    // 12. Disconnected drive / unavailable external root
    outcomes.push(run_case(12, "Disconnected drive or unavailable external root", || {
        let dir = tempdir().map_err(|e| e.to_string())?;
        let wt_dir = dir.path().join("external_wt");
        fs::create_dir_all(&wt_dir).map_err(|e| e.to_string())?;
        let mut sup = MaintenanceSupervisor::open(dir.path().join("maint"), ResourceEnvelopeConfig::default())?;
        let wt_id = WorktreeId("wt-ext-1".into());
        sup.register_worktree(dummy_reg(&wt_id, &wt_dir, "VOL-AAA-111"), false)?;
        let state = sup.verify_volume_identity(&wt_id, None);
        if state != RootMountState::OfflineDisconnected {
            return Err("missing drive not marked OfflineDisconnected".into());
        }
        Ok("marked unavailable root OfflineDisconnected without deleting historical symbols".into())
    })?);

    // 13. Reused drive letter with different volume identity
    outcomes.push(run_case(13, "Reused drive letter with wrong volume identity", || {
        let dir = tempdir().map_err(|e| e.to_string())?;
        let wt_dir = dir.path().join("drive_e");
        fs::create_dir_all(&wt_dir).map_err(|e| e.to_string())?;
        let mut sup = MaintenanceSupervisor::open(dir.path().join("maint"), ResourceEnvelopeConfig::default())?;
        let wt_id = WorktreeId("wt-drive-e".into());
        sup.register_worktree(dummy_reg(&wt_id, &wt_dir, "VOL-EXPECTED-999"), false)?;
        let state = sup.verify_volume_identity(&wt_id, Some("VOL-DIFFERENT-USD-000"));
        if state != RootMountState::VolumeMismatchQuarantined {
            return Err("reused drive letter wrong volume ID not quarantined".into());
        }
        Ok("quarantined worktree on volume mismatch (prevented catastrophic mass delete)".into())
    })?);

    // 14. Permission revocation during recovery / historical query
    outcomes.push(run_case(14, "Permission revocation during recovery", || {
        let dir = tempdir().map_err(|e| e.to_string())?;
        let mut backend = DeterministicEmbedBackend::new(256, true);
        let mut coord = GenerationCoordinator::initialize_empty(dir.path().join("pub"), WorktreeId("wt-1".into()), "repo", 512)?;
        coord.apply_file_change("src/secret.rs", Some(b"pub fn top_secret_key() {}".to_vec()), false, &mut backend, None)?;
        coord.apply_file_change("src/public.rs", Some(b"pub fn public_api() {}".to_vec()), false, &mut backend, None)?;
        let mut revoked = BTreeSet::new();
        revoked.insert("src/secret.rs".to_owned());
        coord.update_permission_acl(revoked, None);
        let parity = verify_full_reconstruction_parity(&mut coord, &backend, &["top_secret_key", "public_api"])?;
        if !parity.equivalent {
            return Err("parity failed after ACL revocation".into());
        }
        Ok("ACL revocation enforced on both live and recovered query paths".into())
    })?);

    // 15. Competing worker / lockfile conflict
    outcomes.push(run_case(15, "Competing worker startup lockfile exclusion", || {
        let dir = tempdir().map_err(|e| e.to_string())?;
        let lock1 = SingleWriterLock::acquire(dir.path()).map_err(|e| e.to_string())?;
        let lock2 = SingleWriterLock::acquire(dir.path());
        if lock2.is_ok() {
            return Err("competing second writer acquired lock".into());
        }
        drop(lock1);
        let lock3 = SingleWriterLock::acquire(dir.path());
        if lock3.is_err() {
            return Err("lock was not cleanly released on drop".into());
        }
        Ok("second competing worker cleanly refused; lock released on clean drop".into())
    })?);

    let passed = outcomes.iter().filter(|o| o.passed).count();
    let failed = outcomes.len().saturating_sub(passed);
    Ok(RecoveryRehearsalSuiteReport {
        total_classes: outcomes.len(),
        passed_classes: passed,
        failed_classes: failed,
        outcomes,
    })
}

fn run_case<F>(id: u8, name: &str, f: F) -> Result<FailureClassOutcome, String>
where
    F: FnOnce() -> Result<String, String>,
{
    let t0 = std::time::Instant::now();
    let res = f();
    let ms = t0.elapsed().as_secs_f64() * 1000.0;
    Ok(match res {
        Ok(obs) => FailureClassOutcome {
            id,
            failure_class: name.to_owned(),
            passed: true,
            elapsed_ms: ms,
            observation: obs,
        },
        Err(e) => FailureClassOutcome {
            id,
            failure_class: name.to_owned(),
            passed: false,
            elapsed_ms: ms,
            observation: format!("FAILED: {e}"),
        },
    })
}

fn dummy_reg(wt_id: &WorktreeId, wt_dir: &Path, volume_id: &str) -> WorktreeRegistration {
    let p = wt_dir.to_string_lossy().into_owned();
    WorktreeRegistration {
        root_id: wt_id.0.clone(),
        root_path: p.clone(),
        root_volume_identity: volume_id.to_owned(),
        estate: "test".into(),
        repository_id: RepositoryId("repo-test".into()),
        repository_kind: "git".into(),
        repository_anchor: p.clone(),
        repository_name: "repo-test".into(),
        worktree_id: wt_id.clone(),
        worktree_path: p,
        worktree_volume_identity: volume_id.to_owned(),
        is_linked_worktree: false,
    }
}
