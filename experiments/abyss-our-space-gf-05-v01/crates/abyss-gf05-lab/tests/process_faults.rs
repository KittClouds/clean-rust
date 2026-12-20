use abyss_gf05_lab::generation::{ChildExitProof, GenerationStore};
use std::process::Command;
use tempfile::tempdir;

#[test]
fn process_exit_before_and_after_commit_recovers_without_mixed_generation() {
    let tmp = tempdir().unwrap();
    let store = GenerationStore::open(tmp.path()).unwrap();
    let child = Command::new(env!("CARGO_BIN_EXE_gf05_fault_child"))
        .arg(tmp.path())
        .arg("before-commit")
        .spawn()
        .unwrap();
    let proof = ChildExitProof::wait(child).unwrap();
    assert_eq!(proof.exit_code(), Some(70));
    assert!(store.head().unwrap().is_none());
    assert!(store.recover_abandoned(&proof).unwrap());
    std::fs::remove_file(tmp.path().join("staging/crash-before-commit.payload")).unwrap();

    let first = store.publish(None, "first", b"base").unwrap();
    let child = Command::new(env!("CARGO_BIN_EXE_gf05_fault_child"))
        .arg(tmp.path())
        .arg("after-commit")
        .arg(&first.id)
        .arg("second")
        .spawn()
        .unwrap();
    let proof = ChildExitProof::wait(child).unwrap();
    assert_eq!(proof.exit_code(), Some(71));
    assert!(!store.recover_abandoned(&proof).unwrap());
    let head = store.head().unwrap().unwrap();
    assert_eq!(head.id, "second");
    assert_eq!(
        store.pin("second").unwrap().payload.as_ref(),
        b"committed then process exit"
    );
}
