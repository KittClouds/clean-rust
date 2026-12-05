use std::path::Path;
use std::process::Command;

use memory_ascent_bc1::{ChangeSet, Database, ResourceMutation, RevisionInput, RevisionRef};
use serde::Serialize;
use sha2::{Digest, Sha256};

#[derive(Clone, Debug, Serialize)]
pub struct InterruptionReceipt {
    pub before_commit_child_aborted: bool,
    pub before_commit_state_empty: bool,
    pub after_commit_child_aborted: bool,
    pub after_commit_state_complete: bool,
    pub after_commit_retry_replayed: bool,
}

pub fn run_controls(run_dir: &Path) -> Result<InterruptionReceipt, Box<dyn std::error::Error>> {
    let before_db = run_dir.join("interrupt-before.sqlite");
    let after_db = run_dir.join("interrupt-after.sqlite");
    let before_marker = run_dir.join("interrupt-before.marker");
    let after_marker = run_dir.join("interrupt-after.marker");
    drop(Database::open(&before_db)?);
    drop(Database::open(&after_db)?);
    let executable = std::env::current_exe()?;
    let before = Command::new(&executable)
        .arg("--ii02b-child-before")
        .arg(&before_db)
        .arg(&before_marker)
        .status()?;
    let before_commit_child_aborted = !before.success()
        && std::fs::read_to_string(&before_marker)
            .map(|value| value == "start-before")
            .unwrap_or(false);
    let before_check = Database::open(&before_db)?;
    let before_counts = before_check.counts()?;
    let before_commit_state_empty = before_counts.resources == 0
        && before_counts.revisions == 0
        && before_counts.payloads == 0
        && before_counts.commits == 0
        && before_check.integrity_check()?.is_ok();
    drop(before_check);

    let after = Command::new(&executable)
        .arg("--ii02b-child-after")
        .arg(&after_db)
        .arg(&after_marker)
        .status()?;
    let after_commit_child_aborted = !after.success()
        && std::fs::read_to_string(&after_marker)
            .map(|value| value == "committed-before-ack")
            .unwrap_or(false);
    let mut after_check = Database::open(&after_db)?;
    let reference = RevisionRef::new("ii02b:interruption:payload", "revision-1");
    let revision = after_check.get_revision(&reference)?;
    let actual: [u8; 32] = Sha256::digest(&revision.payload).into();
    let after_commit_state_complete = revision.payload.len() == 1_048_576
        && actual == revision.payload_digest
        && after_check.counts()?.commits == 1
        && after_check.integrity_check()?.is_ok();
    let replay = after_check.apply_change(&change())?;
    let after_commit_retry_replayed = replay.replayed;
    Ok(InterruptionReceipt {
        before_commit_child_aborted,
        before_commit_state_empty,
        after_commit_child_aborted,
        after_commit_state_complete,
        after_commit_retry_replayed,
    })
}

pub fn child(mode: &str, db_path: &Path, marker: &Path) -> Result<(), Box<dyn std::error::Error>> {
    let mut db = Database::open(db_path)?;
    match mode {
        "before" => {
            std::fs::write(marker, b"start-before")?;
            match db.apply_change_crash_before_commit(&change()) {
                Err(error) => {
                    std::fs::write(marker, format!("method-error:{error}"))?;
                    Err(error.into())
                }
                Ok(_) => {
                    std::fs::write(marker, b"method-returned")?;
                    Err("fault-injection call unexpectedly returned".into())
                }
            }
        }
        "after" => {
            let receipt = db.apply_change(&change())?;
            if receipt.replayed {
                return Err("fresh child operation unexpectedly replayed".into());
            }
            std::fs::write(marker, b"committed-before-ack")?;
            std::process::abort();
        }
        _ => Err("unknown interruption child mode".into()),
    }
}

fn change() -> ChangeSet {
    ChangeSet {
        commit_id: "ii02b:interruption:commit-1".into(),
        idempotency_key: "ii02b:interruption:idempotency-1".into(),
        resources: vec![ResourceMutation {
            resource_id: "ii02b:interruption:payload".into(),
            expected_current: None,
            revision: RevisionInput {
                revision_id: "revision-1".into(),
                format_id: "application/octet-stream".into(),
                schema_id: "ii02b/interruption-fixture/v1".into(),
                payload: vec![0x5a; 1_048_576],
            },
        }],
        relations: Vec::new(),
    }
}
