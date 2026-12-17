#![forbid(unsafe_code)]

use std::path::Path;
use std::time::Duration;

use abyss_bci02_native::phase_f_continuity::{LedgerSnapshot, LedgerVerdict};

fn make_snapshots() -> (LedgerSnapshot, LedgerSnapshot) {
    let old_snap = LedgerSnapshot {
        tag: "old".into(),
        generation: 1,
        baseline: 1,
        frontier: 1,
        checked: 1,
        requested: 1,
        feasible: 0x0001,
        active: 0xFF,
        allowed: 0xFF,
        images: vec![0; 16],
        masks: {
            let mut m = vec![1u8; 16];
            m[0] = 0;
            m
        },
        payload_sha256: String::new(),
    };
    let new_snap = LedgerSnapshot {
        tag: "new".into(),
        generation: 2,
        baseline: 1,
        frontier: 2,
        checked: 2,
        requested: 2,
        feasible: 0x0003,
        active: 0x00,
        allowed: 0xFF,
        images: {
            let mut im = vec![0u8; 16];
            im[1] = 1;
            im
        },
        masks: vec![0; 16],
        payload_sha256: String::new(),
    };
    (old_snap, new_snap)
}

fn sync_write(path: &Path, data: &[u8]) -> std::io::Result<()> {
    use std::io::Write;
    let mut f = std::fs::File::create(path)?;
    f.write_all(data)?;
    f.sync_all()
}

fn main() -> Result<(), Box<dyn std::error::Error>> {
    let args: Vec<String> = std::env::args().collect();
    if args.len() < 3 {
        eprintln!("Usage:\n  bci02_recovery_worker <case_dir> <old|new|REFUSE_CORRUPT|REFUSE_SEMANTIC>\n  bci02_recovery_worker live-writer <case_dir> <before-stage|after-stage|after-publication>");
        std::process::exit(2);
    }

    if args[1] == "live-writer" {
        let dir = Path::new(&args[2]);
        let boundary = args.get(3).map(|s| s.as_str()).ok_or("missing boundary")?;
        std::fs::create_dir_all(dir)?;
        let (old_snap, new_snap) = make_snapshots();

        // Always start from committed durable old_snap on disk
        let snap_path = dir.join("snapshot.json");
        sync_write(&snap_path, old_snap.serialize_with_digest().as_bytes())?;

        if boundary == "before-stage" {
            // Signal readiness before creating staging.json; spin for external Win32 TerminateJobObject kill
            sync_write(&dir.join("ready.flag"), b"before-stage")?;
            loop { std::thread::sleep(Duration::from_secs(10)); }
        }

        // Write durable staging file (and partial orphan tmp) before publication
        let stg_path = dir.join("staging.json");
        sync_write(&stg_path, new_snap.serialize_with_digest().as_bytes())?;
        sync_write(&dir.join("staging.tmp.partial"), b"{\"incomplete\":true")?;

        if boundary == "after-stage" {
            // Signal readiness after staging on disk, BEFORE publishing snapshot.json; wait for external OS kill
            sync_write(&dir.join("ready.flag"), b"after-stage")?;
            loop { std::thread::sleep(Duration::from_secs(10)); }
        }

        if boundary == "after-publication" {
            // Atomically replace snapshot.json with published new_snap (remove old + rename staging on Windows)
            let pub_tmp = dir.join("staging.publish");
            sync_write(&pub_tmp, new_snap.serialize_with_digest().as_bytes())?;
            std::fs::rename(&pub_tmp, &snap_path)?;
            let _ = std::fs::remove_file(&stg_path);
            let _ = std::fs::remove_file(dir.join("staging.tmp.partial"));
            sync_write(&dir.join("ready.flag"), b"after-publication")?;
            loop { std::thread::sleep(Duration::from_secs(10)); }
        }

        return Err(format!("Unknown boundary {boundary}").into());
    }

    let dir = Path::new(&args[1]);
    let expected = &args[2];

    let snap_raw = std::fs::read_to_string(dir.join("snapshot.json"))?;
    let res = LedgerSnapshot::parse_and_audit(&snap_raw);

    match expected.as_str() {
        "old" | "new" => {
            let snap = res.map_err(|e| format!("Expected valid snapshot, got {e:?}"))?;
            assert_eq!(snap.tag, *expected);
            println!("RECOVERY_OK tag={} gen={} feasible={}", snap.tag, snap.generation, snap.feasible);
        }
        "REFUSE_CORRUPT" => {
            assert_eq!(res, Err(LedgerVerdict::RejectedCorruptBytes));
            println!("REFUSE_OK RejectedCorruptBytes");
        }
        "REFUSE_SEMANTIC" => {
            assert_eq!(res, Err(LedgerVerdict::RejectedSemanticAudit));
            println!("REFUSE_OK RejectedSemanticAudit");
        }
        other => return Err(format!("Unknown expectation {other}").into()),
    }
    Ok(())
}
