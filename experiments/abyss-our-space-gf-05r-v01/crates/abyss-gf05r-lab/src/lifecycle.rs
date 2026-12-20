use abyss_gf05_lab::generation::{ChildExitProof, GenerationStore};
use abyss_gf05_lab::Error;
use serde::Serialize;
use std::fs;
use std::path::{Path, PathBuf};
use std::process::Command;
use std::thread;
use std::time::{Duration, Instant};
use tempfile::tempdir;

#[derive(Debug, Clone, Serialize)]
pub struct CrashStageReceipt {
    pub stage: String,
    pub exit_code: Option<i32>,
    pub recovered_lock: bool,
    pub expected_visible_generation: String,
    pub observed_visible_generation: Option<String>,
    pub reclaimed_uncommitted_payload_bytes: u64,
    pub residual_staging_files_after_reclaim: usize,
    pub parent_payload_preserved: bool,
    pub valid_generation_only: bool,
}

#[derive(Debug, Clone, Serialize)]
pub struct LifecycleReceipt {
    pub child_publication_races: usize,
    pub single_winner_races: usize,
    pub crash_stages: Vec<CrashStageReceipt>,
    pub reclaim_preserved_history_pin_and_restore: bool,
    pub corruption_fails_closed: bool,
    pub power_loss_claim: String,
    pub reclamation_limit: String,
}

pub fn run_lifecycle(binary: &Path, race_rounds: usize) -> Result<LifecycleReceipt, String> {
    if race_rounds == 0 || race_rounds > 64 {
        return Err("publication race rounds outside admitted 1..=64".into());
    }
    let crash_stages = run_crash_matrix(binary)?;
    let single_winner_races = run_competing_publishers(binary, race_rounds)?;
    let reclaim_preserved_history_pin_and_restore = verify_reclamation()?;
    let corruption_fails_closed = verify_corruption()?;
    Ok(LifecycleReceipt {
        child_publication_races: race_rounds,
        single_winner_races,
        crash_stages,
        reclaim_preserved_history_pin_and_restore,
        corruption_fails_closed,
        power_loss_claim: "process-exit fault injection only; no OS crash, power-loss, or filesystem durability claim".into(),
        reclamation_limit: "uncommitted payloads can be reclaimed; committed history and orphan manifests/staging are retained conservatively".into(),
    })
}

fn run_crash_matrix(binary: &Path) -> Result<Vec<CrashStageReceipt>, String> {
    let stages = [
        "after-payload-stage",
        "after-manifest-stage",
        "after-payload-rename",
        "after-manifest-rename",
        "before-commit-visibility",
        "after-commit-visibility",
    ];
    let mut receipts = Vec::with_capacity(stages.len());
    for (n, stage) in stages.iter().enumerate() {
        let dir = tempdir().map_err(|e| e.to_string())?;
        let store = GenerationStore::open(dir.path()).map_err(|e| e.to_string())?;
        let base = store
            .publish(None, "base", b"committed base")
            .map_err(|e| e.to_string())?;
        let child = Command::new(binary)
            .arg("crash")
            .arg(dir.path())
            .arg(&base.id)
            .arg(format!("crash-{n}"))
            .env("GF05R_CRASH_AFTER", stage)
            .spawn()
            .map_err(|e| format!("spawn crash child at {stage}: {e}"))?;
        let proof = ChildExitProof::wait(child).map_err(|e| e.to_string())?;
        if proof.exit_code() != Some(80) {
            return Err(format!(
                "fault hook {stage} exited {:?}, expected 80",
                proof.exit_code()
            ));
        }
        let before_recovery = store.head().map_err(|e| e.to_string())?;
        let expected_new = *stage == "after-commit-visibility";
        let expected_id = if expected_new {
            format!("crash-{n}")
        } else {
            base.id.clone()
        };
        if before_recovery.as_ref().map(|c| c.id.as_str()) != Some(expected_id.as_str()) {
            return Err(format!("unexpected visible head at {stage}"));
        }
        let recovered_lock = store.recover_abandoned(&proof).map_err(|e| e.to_string())?;
        if !recovered_lock {
            return Err(format!("abandoned lock not recovered at {stage}"));
        }
        let reclaimed = store.reclaim_orphans(&[]).map_err(|e| e.to_string())?;
        let parent_payload_preserved = store
            .pin(&base.id)
            .map_err(|e| e.to_string())?
            .payload
            .as_ref()
            == b"committed base";
        let observed = store.head().map_err(|e| e.to_string())?;
        let observed_id = observed.map(|c| c.id);
        let expected_after_recovery = if expected_new {
            format!("crash-{n}")
        } else {
            base.id.clone()
        };
        let valid_generation_only = observed_id.as_deref()
            == Some(expected_after_recovery.as_str())
            && store.pin(&base.id).is_ok()
            && (!expected_new || store.pin(&format!("crash-{n}")).is_ok());
        if !parent_payload_preserved || !valid_generation_only {
            return Err(format!("recovery validation failed at {stage}"));
        }
        let residual = fs::read_dir(dir.path().join("staging"))
            .map_err(|e| e.to_string())?
            .filter_map(Result::ok)
            .count();
        receipts.push(CrashStageReceipt {
            stage: (*stage).to_string(),
            exit_code: proof.exit_code(),
            recovered_lock,
            expected_visible_generation: expected_after_recovery,
            observed_visible_generation: observed_id,
            reclaimed_uncommitted_payload_bytes: reclaimed,
            residual_staging_files_after_reclaim: residual,
            parent_payload_preserved,
            valid_generation_only,
        });
    }
    Ok(receipts)
}

fn run_competing_publishers(binary: &Path, rounds: usize) -> Result<usize, String> {
    let dir = tempdir().map_err(|e| e.to_string())?;
    let store = GenerationStore::open(dir.path()).map_err(|e| e.to_string())?;
    let mut parent = store
        .publish(None, "race-root", b"root")
        .map_err(|e| e.to_string())?
        .id;
    let mut single_winners = 0;
    for round in 0..rounds {
        let root = dir.path().to_owned();
        let go = root.join(format!("race-{round}.go"));
        let ready_a = root.join(format!("race-{round}-a.ready"));
        let ready_b = root.join(format!("race-{round}-b.ready"));
        let mut a = spawn_racer(
            binary,
            &root,
            &parent,
            &format!("race-{round}-a"),
            &ready_a,
            &go,
        )?;
        let mut b = spawn_racer(
            binary,
            &root,
            &parent,
            &format!("race-{round}-b"),
            &ready_b,
            &go,
        )?;
        wait_for(&ready_a)?;
        wait_for(&ready_b)?;
        fs::write(&go, b"go").map_err(|e| e.to_string())?;
        let status_a = a.wait().map_err(|e| e.to_string())?;
        let status_b = b.wait().map_err(|e| e.to_string())?;
        let a_code = status_a.code();
        let b_code = status_b.code();
        if !matches!(a_code, Some(0 | 21))
            || !matches!(b_code, Some(0 | 21))
            || (a_code == Some(0)) == (b_code == Some(0))
        {
            return Err(format!(
                "race {round} did not have exactly one publisher: {a_code:?}, {b_code:?}"
            ));
        }
        let head = store
            .head()
            .map_err(|e| e.to_string())?
            .ok_or("race head vanished")?;
        if head.parent.as_deref() != Some(parent.as_str()) || store.pin(&head.id).is_err() {
            return Err(format!(
                "race {round} published mixed or detached generation"
            ));
        }
        parent = head.id;
        single_winners += 1;
    }
    Ok(single_winners)
}

fn spawn_racer(
    binary: &Path,
    root: &Path,
    parent: &str,
    id: &str,
    ready: &Path,
    go: &Path,
) -> Result<std::process::Child, String> {
    Command::new(binary)
        .arg("race")
        .arg(root)
        .arg(parent)
        .arg(id)
        .arg(ready)
        .arg(go)
        .spawn()
        .map_err(|e| e.to_string())
}

fn wait_for(path: &Path) -> Result<(), String> {
    let start = Instant::now();
    while !path.exists() {
        if start.elapsed() > Duration::from_secs(10) {
            return Err(format!("timed out waiting for {}", path.display()));
        }
        thread::sleep(Duration::from_millis(2));
    }
    Ok(())
}

fn verify_reclamation() -> Result<bool, String> {
    let dir = tempdir().map_err(|e| e.to_string())?;
    let store = GenerationStore::open(dir.path()).map_err(|e| e.to_string())?;
    let base = store
        .publish(None, "base", b"base bytes")
        .map_err(|e| e.to_string())?;
    let pin = store.pin(&base.id).map_err(|e| e.to_string())?;
    let next = store
        .publish(Some(&base.id), "next", b"next bytes")
        .map_err(|e| e.to_string())?;
    fs::write(dir.path().join("payloads/orphan.bin"), b"orphan").map_err(|e| e.to_string())?;
    fs::write(
        dir.path().join("manifests/orphan.manifest"),
        b"orphan manifest",
    )
    .map_err(|e| e.to_string())?;
    fs::write(dir.path().join("staging/orphan.tmp"), b"staged").map_err(|e| e.to_string())?;
    let reclaimed = store
        .reclaim_orphans(&[base.id.clone()])
        .map_err(|e| e.to_string())?;
    let restored = store
        .restore(&next.id, &base.id, "restored")
        .map_err(|e| e.to_string())?;
    let preserved = reclaimed == 6
        && store
            .pin(&base.id)
            .map_err(|e| e.to_string())?
            .payload
            .as_ref()
            == b"base bytes"
        && pin.payload.as_ref() == b"base bytes"
        && store
            .pin(&next.id)
            .map_err(|e| e.to_string())?
            .payload
            .as_ref()
            == b"next bytes"
        && store
            .pin(&restored.id)
            .map_err(|e| e.to_string())?
            .payload
            .as_ref()
            == b"base bytes"
        && dir.path().join("manifests/orphan.manifest").exists()
        && dir.path().join("staging/orphan.tmp").exists();
    Ok(preserved)
}

fn verify_corruption() -> Result<bool, String> {
    let dir = tempdir().map_err(|e| e.to_string())?;
    let store = GenerationStore::open(dir.path()).map_err(|e| e.to_string())?;
    store
        .publish(None, "protected", b"authoritative")
        .map_err(|e| e.to_string())?;
    fs::write(dir.path().join("payloads/protected.bin"), b"corrupted")
        .map_err(|e| e.to_string())?;
    Ok(matches!(store.head(), Err(Error::Integrity)) && store.pin("protected").is_err())
}

#[allow(dead_code)]
fn _keep_pathbuf_type_used(_: PathBuf) {}
