//! End-to-end lifecycle qualification with the real native watcher on temporary roots
//! (lexical path; the hybrid path is qualified against a real model by the gateway harness).

use std::fs;
use std::path::{Path, PathBuf};
use std::time::{Duration, Instant};

use kammi_link_library::{LabLibrary, LibraryRoot};
use kammi_live_library::{LiveLibrary, LiveLibraryConfig};

fn cfg(data: &Path) -> LiveLibraryConfig {
    let mut c = LiveLibraryConfig::with_defaults(data);
    c.debounce = Duration::from_millis(300);
    c.reconcile_interval = Duration::from_secs(3600);
    c.v3_poll_interval = None;
    c.watcher_retry_interval = Duration::from_millis(500);
    c
}

fn open_lib(db: &Path, root: &Path) -> LabLibrary {
    LabLibrary::open(
        db,
        vec![LibraryRoot {
            label: "experiments".into(),
            path: root.to_path_buf(),
        }],
        None,
    )
    .unwrap()
}

fn hits(lib: &LabLibrary, q: &str) -> Vec<String> {
    let mut v: Vec<String> = lib
        .search_artifacts(q, None, 50)
        .unwrap()
        .into_iter()
        .map(|h| h.rel_path)
        .collect();
    v.sort();
    v
}

async fn wait_for<F: Fn() -> bool>(what: &str, timeout: Duration, f: F) -> Duration {
    let t0 = Instant::now();
    while t0.elapsed() < timeout {
        if f() {
            return t0.elapsed();
        }
        tokio::time::sleep(Duration::from_millis(25)).await;
    }
    panic!("timed out after {timeout:?} waiting for: {what}");
}

async fn idle_reconcile(ll: &LiveLibrary) -> u64 {
    let before = ll.status()["reconcile"]["counters"]["runs"]
        .as_u64()
        .unwrap();
    ll.request_reconcile("test_check");
    wait_for("reconcile run", Duration::from_secs(20), || {
        ll.status()["reconcile"]["counters"]["runs"]
            .as_u64()
            .unwrap()
            > before
    })
    .await;
    ll.status()["reconcile"]["counters"]["last_missed_event_corrections"]
        .as_u64()
        .unwrap()
}

fn setup() -> (tempfile::TempDir, PathBuf, PathBuf) {
    let tmp = tempfile::tempdir().unwrap();
    let root = tmp.path().join("experiments");
    let data = tmp.path().join("data");
    fs::create_dir_all(root.join("camp")).unwrap();
    fs::create_dir_all(&data).unwrap();
    (tmp, root, data)
}

#[tokio::test(flavor = "multi_thread", worker_threads = 4)]
async fn watcher_drives_create_modify_delete_rename_and_atomic_replace() {
    let (_tmp, root, data) = setup();
    let lib = open_lib(&data.join("lib.sqlite"), &root);
    let ll = LiveLibrary::start(lib.clone(), cfg(&data), None).unwrap();
    wait_for("startup reconcile", Duration::from_secs(10), || {
        ll.status()["reconcile"]["counters"]["runs"]
            .as_u64()
            .unwrap()
            >= 1
    })
    .await;
    let camp = root.join("camp");

    // create
    fs::write(camp.join("a.md"), "# A\nzebraone initial").unwrap();
    let t = wait_for("create", Duration::from_secs(10), || {
        hits(&lib, "zebraone") == ["camp/a.md"]
    })
    .await;
    assert!(t < Duration::from_secs(5), "create took {t:?}");

    // modify
    fs::write(camp.join("a.md"), "# A\nzebratwo modified and longer").unwrap();
    wait_for("modify", Duration::from_secs(10), || {
        hits(&lib, "zebratwo") == ["camp/a.md"] && hits(&lib, "zebraone").is_empty()
    })
    .await;

    // rename
    fs::rename(camp.join("a.md"), camp.join("b.md")).unwrap();
    wait_for("rename", Duration::from_secs(10), || {
        hits(&lib, "zebratwo") == ["camp/b.md"]
    })
    .await;

    // atomic replacement (write temp, rename over target)
    fs::write(camp.join("b.md.tmp"), "# B\nzebrathree atomically replaced").unwrap();
    let _ = fs::remove_file(camp.join("b.md"));
    fs::rename(camp.join("b.md.tmp"), camp.join("b.md")).unwrap();
    wait_for("atomic replace", Duration::from_secs(10), || {
        hits(&lib, "zebrathree") == ["camp/b.md"] && hits(&lib, "zebratwo").is_empty()
    })
    .await;

    // directory create + rename + delete
    let d1 = camp.join("phase-a");
    fs::create_dir_all(&d1).unwrap();
    fs::write(d1.join("x.md"), "# X\nzebrafour in dir").unwrap();
    wait_for("dir file", Duration::from_secs(10), || {
        hits(&lib, "zebrafour") == ["camp/phase-a/x.md"]
    })
    .await;
    let d2 = camp.join("phase-b");
    fs::rename(&d1, &d2).unwrap();
    wait_for("dir rename", Duration::from_secs(10), || {
        hits(&lib, "zebrafour") == ["camp/phase-b/x.md"]
    })
    .await;
    fs::remove_dir_all(&d2).unwrap();
    wait_for("dir delete", Duration::from_secs(10), || {
        hits(&lib, "zebrafour").is_empty()
    })
    .await;

    // delete
    fs::remove_file(camp.join("b.md")).unwrap();
    wait_for("delete", Duration::from_secs(10), || {
        hits(&lib, "zebrathree").is_empty()
    })
    .await;

    // excluded content never becomes searchable
    fs::write(
        camp.join("cred.md"),
        "worker_token = \"AbCdEfGhIjKlMnOpQrStUvWxYz0123456789\" zebrafive",
    )
    .unwrap();
    fs::create_dir_all(camp.join("sealed-labels")).unwrap();
    fs::write(camp.join("sealed-labels").join("l.md"), "zebrafive sealed").unwrap();
    tokio::time::sleep(Duration::from_secs(2)).await;
    assert!(hits(&lib, "zebrafive").is_empty());

    assert_eq!(
        idle_reconcile(&ll).await,
        0,
        "watcher missed events that reconcile had to fix"
    );
    let st = ll.status();
    assert!(
        st["freshness"]["event_to_lexical_searchable"]["samples"]
            .as_u64()
            .unwrap()
            >= 6
    );
    ll.shutdown().await;
}

#[tokio::test(flavor = "multi_thread", worker_threads = 4)]
async fn simultaneous_writers_converge_with_no_lost_updates() {
    let (_tmp, root, data) = setup();
    let lib = open_lib(&data.join("lib.sqlite"), &root);
    let ll = LiveLibrary::start(lib.clone(), cfg(&data), None).unwrap();
    wait_for("startup reconcile", Duration::from_secs(10), || {
        ll.status()["reconcile"]["counters"]["runs"]
            .as_u64()
            .unwrap()
            >= 1
    })
    .await;
    let writers = 8;
    let files_per_writer = 25;
    let revisions = 4;
    let mut handles = Vec::new();
    for w in 0..writers {
        let dir = root.join(format!("agent-{w}"));
        handles.push(std::thread::spawn(move || {
            fs::create_dir_all(&dir).unwrap();
            for r in 0..revisions {
                for f in 0..files_per_writer {
                    let body = format!(
                        "# W{w} F{f}\nrev{r} marker w{w}f{f}r{r} {}",
                        "pad ".repeat(r)
                    );
                    fs::write(dir.join(format!("note-{f}.md")), body).unwrap();
                }
            }
        }));
    }
    // a shared file written by every agent in turn: last writer must win
    let shared = root.join("camp").join("shared.md");
    for w in 0..writers {
        fs::write(
            &shared,
            format!("# Shared\nsharedlast w{w} {}", "x".repeat(w)),
        )
        .unwrap();
    }
    for h in handles {
        h.join().unwrap();
    }
    let expected = writers * files_per_writer + 1;
    let final_rev = revisions - 1;
    wait_for(
        "all final revisions searchable",
        Duration::from_secs(60),
        || {
            lib.stats().unwrap().0 == expected
                && (0..writers).all(|w| {
                    lib.search_artifacts(
                        &format!("w{w}f{}r{final_rev}", files_per_writer - 1),
                        None,
                        5,
                    )
                    .map(|h| h.len() == 1)
                    .unwrap_or(false)
                })
        },
    )
    .await;
    wait_for("queue drained", Duration::from_secs(30), || {
        ll.status()["queue"]["pending"].as_i64().unwrap() == 0
    })
    .await;
    for w in 0..writers {
        for f in 0..files_per_writer {
            assert_eq!(
                hits(&lib, &format!("w{w}f{f}r{final_rev}")).len(),
                1,
                "w{w} f{f} final revision missing"
            );
            assert!(hits(&lib, &format!("w{w}f{f}r0")).is_empty() || final_rev == 0);
        }
    }
    assert_eq!(
        hits(&lib, &format!("sharedlast w{}", writers - 1)),
        vec!["camp/shared.md"]
    );
    assert_eq!(
        idle_reconcile(&ll).await,
        0,
        "concurrent writers produced divergence"
    );
    ll.shutdown().await;
}

#[tokio::test(flavor = "multi_thread", worker_threads = 4)]
async fn missed_events_are_recovered_by_reconciliation() {
    let (_tmp, root, data) = setup();
    let lib = open_lib(&data.join("lib.sqlite"), &root);
    let ll = LiveLibrary::start(lib.clone(), cfg(&data), None).unwrap();
    wait_for("startup reconcile", Duration::from_secs(10), || {
        ll.status()["reconcile"]["counters"]["runs"]
            .as_u64()
            .unwrap()
            >= 1
    })
    .await;
    fs::write(root.join("camp").join("before.md"), "# Before\nyakbefore").unwrap();
    wait_for("before", Duration::from_secs(10), || {
        hits(&lib, "yakbefore").len() == 1
    })
    .await;

    ll.set_watcher_suspended(true);
    fs::write(root.join("camp").join("missed.md"), "# Missed\nyakmissed").unwrap();
    fs::remove_file(root.join("camp").join("before.md")).unwrap();
    tokio::time::sleep(Duration::from_secs(1)).await;
    assert!(
        hits(&lib, "yakmissed").is_empty(),
        "suspended watcher still delivered events"
    );
    assert_eq!(hits(&lib, "yakbefore").len(), 1);

    let missed = idle_reconcile(&ll).await;
    assert_eq!(
        missed, 2,
        "reconcile should recover one create and one delete"
    );
    assert_eq!(hits(&lib, "yakmissed").len(), 1);
    assert!(hits(&lib, "yakbefore").is_empty());
    ll.set_watcher_suspended(false);
    fs::write(root.join("camp").join("after.md"), "# After\nyakafter").unwrap();
    wait_for("after resume", Duration::from_secs(10), || {
        hits(&lib, "yakafter").len() == 1
    })
    .await;
    ll.shutdown().await;
}

#[tokio::test(flavor = "multi_thread", worker_threads = 4)]
async fn queued_work_survives_restart_and_is_replayed() {
    let (_tmp, root, data) = setup();
    let db = data.join("lib.sqlite");
    {
        let lib = open_lib(&db, &root);
        let ll = LiveLibrary::start(lib.clone(), cfg(&data), None).unwrap();
        wait_for("startup reconcile", Duration::from_secs(10), || {
            ll.status()["reconcile"]["counters"]["runs"]
                .as_u64()
                .unwrap()
                >= 1
        })
        .await;
        ll.set_paused(true);
        for i in 0..20 {
            fs::write(
                root.join("camp").join(format!("r{i}.md")),
                format!("# R{i}\nreplaymarker r{i}"),
            )
            .unwrap();
        }
        wait_for("events durably queued", Duration::from_secs(10), || {
            ll.status()["queue"]["pending"].as_i64().unwrap() >= 20
        })
        .await;
        assert!(hits(&lib, "replaymarker").is_empty());
        // process "crashes": tasks stop with work still queued
        ll.shutdown().await;
    }
    let lib = open_lib(&db, &root);
    let mut c = cfg(&data);
    c.reconcile_on_start = false; // prove replay alone recovers it
    let ll = LiveLibrary::start(lib.clone(), c, None).unwrap();
    assert!(ll.status()["queue"]["replayed_on_start"].as_i64().unwrap() >= 20);
    wait_for("replayed", Duration::from_secs(15), || {
        hits(&lib, "replaymarker").len() == 20
    })
    .await;
    ll.shutdown().await;
}

fn phxdoc(entry_id: u64, body: &str) -> Vec<u8> {
    let mut out = Vec::new();
    out.extend_from_slice(b"PHXDOCPACKV1\0\0\0\0");
    out.extend_from_slice(&1u32.to_le_bytes());
    out.extend_from_slice(&80u32.to_le_bytes());
    out.extend_from_slice(&entry_id.to_le_bytes());
    out.extend_from_slice(&1u64.to_le_bytes());
    out.extend_from_slice(&(body.len() as u64).to_le_bytes());
    out.extend_from_slice(&[0xAAu8; 32]);
    out.extend_from_slice(body.as_bytes());
    out
}

/// Regression: reading a WAL-mode policy database rewrites its `-shm`. Without filtering, every
/// vault rescan triggered the next one (observed at real scale: a rescan every ~2 s forever).
#[tokio::test(flavor = "multi_thread", worker_threads = 4)]
async fn vault_rescan_does_not_retrigger_itself_and_policy_revocation_propagates() {
    let (tmp, root, data) = setup();
    let ws = tmp.path().join("phoenix-ws");
    fs::create_dir_all(ws.join("documents-v1")).unwrap();
    let manifest = ws.join("workspace-v1.json");
    fs::write(
        &manifest,
        r#"{"entries":[{"id":1,"parent":null,"kind":"folder","name":"Phoenix"},
                      {"id":2,"parent":1,"kind":"folder","name":"Research"},
                      {"id":3,"parent":2,"kind":"note","name":"Vault Note"}]}"#,
    )
    .unwrap();
    fs::write(
        ws.join("documents-v1")
            .join(format!("{:016x}.phxdoc", 3u64)),
        phxdoc(3, "# Vault\nvaultnotemarker research"),
    )
    .unwrap();
    // a long-lived WAL writer, like the Phoenix desktop app
    let writer = rusqlite::Connection::open(ws.join("workspace-v1.kammi-v2.sqlite")).unwrap();
    writer
        .execute_batch(
            "PRAGMA journal_mode=WAL;
             CREATE TABLE vault_policies (folder_prefix TEXT PRIMARY KEY, classification TEXT NOT NULL,
               allow_lab_search INTEGER NOT NULL, allow_remote_projection INTEGER NOT NULL, updated_at_ms INTEGER NOT NULL);
             INSERT INTO vault_policies VALUES ('Research','research',1,0,1);",
        )
        .unwrap();
    let lib = open_lib(&data.join("lib.sqlite"), &root).with_phoenix_vaults(vec![
        kammi_link_library::PhoenixVaultSource {
            label: "phoenix".into(),
            workspace_manifest: manifest.clone(),
        },
    ]);
    let ll = LiveLibrary::start(lib.clone(), cfg(&data), None).unwrap();
    wait_for("vault note indexed", Duration::from_secs(15), || {
        lib.search_artifacts_by_root("vaultnotemarker", None, Some("phoenix"), 5)
            .map(|h| h.len() == 1)
            .unwrap_or(false)
    })
    .await;
    // trigger one rescan explicitly via a relevant file, then watch for a loop
    fs::write(&manifest, fs::read(&manifest).unwrap()).unwrap();
    tokio::time::sleep(Duration::from_secs(2)).await;
    let before = ll.status()["recent_jobs"]
        .as_array()
        .map(|a| a.len())
        .unwrap_or(0);
    let accepted_before = ll.status()["watcher"]["accepted_paths"].as_u64().unwrap();
    tokio::time::sleep(Duration::from_secs(6)).await;
    let st = ll.status();
    let accepted_after = st["watcher"]["accepted_paths"].as_u64().unwrap();
    assert_eq!(
        accepted_after, accepted_before,
        "vault rescans are re-triggering themselves (accepted {accepted_before} -> {accepted_after})"
    );
    assert_eq!(
        st["recent_jobs"].as_array().map(|a| a.len()).unwrap_or(0),
        before
    );

    // a policy revocation by the writer still propagates through the live path
    writer
        .execute(
            "UPDATE vault_policies SET allow_lab_search = 0 WHERE folder_prefix = 'Research'",
            [],
        )
        .unwrap();
    wait_for("revocation propagated", Duration::from_secs(15), || {
        lib.search_artifacts_by_root("vaultnotemarker", None, Some("phoenix"), 5)
            .map(|h| h.is_empty())
            .unwrap_or(false)
    })
    .await;
    drop(writer);
    ll.shutdown().await;
}

#[cfg(windows)]
#[tokio::test(flavor = "multi_thread", worker_threads = 4)]
async fn locked_file_is_retried_not_dropped() {
    use std::os::windows::fs::OpenOptionsExt;
    let (_tmp, root, data) = setup();
    let lib = open_lib(&data.join("lib.sqlite"), &root);
    let ll = LiveLibrary::start(lib.clone(), cfg(&data), None).unwrap();
    wait_for("startup reconcile", Duration::from_secs(10), || {
        ll.status()["reconcile"]["counters"]["runs"]
            .as_u64()
            .unwrap()
            >= 1
    })
    .await;
    let p = root.join("camp").join("locked.md");
    fs::write(&p, "# Locked\nlockedmarker body").unwrap();
    // exclusive handle: readers get ERROR_SHARING_VIOLATION (an interrupted write in progress)
    let lock = fs::OpenOptions::new()
        .read(true)
        .write(true)
        .share_mode(0)
        .open(&p)
        .unwrap();
    use std::io::Write as _;
    (&lock).write_all(b" more").unwrap();
    wait_for("transient error recorded", Duration::from_secs(10), || {
        ll.status()["lexical"]["transient_errors"].as_u64().unwrap() >= 1
    })
    .await;
    assert!(hits(&lib, "lockedmarker").is_empty());
    drop(lock);
    wait_for("retried after release", Duration::from_secs(15), || {
        hits(&lib, "lockedmarker").len() == 1
    })
    .await;
    ll.shutdown().await;
}
