use std::{
    fs,
    path::PathBuf,
    process::{Command, Stdio},
    time::{Duration, Instant},
};

use phoenix_app_core::{KernelCommand, KernelError, PhoenixKernel};
use phoenix_workspace::{EntryId, WorkspaceDocument, WorkspaceError};

const CHILD_PATH: &str = "PHOENIX_RECOVERY_TEST_CHILD_PATH";
const NEW_BYTES: usize = 4 * 1024 * 1024;

#[test]
fn owner_survives_competition_and_process_death_during_a_save() -> anyhow::Result<()> {
    let root = std::env::temp_dir().join(format!("phoenix-process-lease-{}", uuid::Uuid::new_v4()));
    let path = root.join("workspace.json");
    let workspace = WorkspaceDocument::seeded();
    workspace.save_atomic(&path)?;
    let initial = phoenix_workspace::open_document(&path, &workspace, EntryId(3))?;
    phoenix_workspace::commit_document(&path, &workspace, initial.token(), "Original body.")?;

    let mut child = Command::new(std::env::current_exe()?)
        .args(["--exact", "lease_child", "--nocapture"])
        .env(CHILD_PATH, &path)
        .stdout(Stdio::null())
        .spawn()?;
    let deadline = Instant::now() + Duration::from_secs(10);
    let ready = root.join("child-ready");
    while !ready.try_exists()? {
        if child.try_wait()?.is_some() || Instant::now() > deadline {
            let _ = child.kill();
            let _ = child.wait();
            anyhow::bail!("owner subprocess did not enter the save loop");
        }
        std::thread::sleep(Duration::from_millis(5));
    }
    let competing = PhoenixKernel::start(root.join("alternate.json"), None);
    let alias = root.join("subdir");
    fs::create_dir(&alias)?;
    let alias = PhoenixKernel::start(alias.join("..").join("workspace.json"), None);
    child.kill()?;
    child.wait()?;
    assert!(matches!(
        competing,
        Err(KernelError::Workspace(WorkspaceError::WorkspaceInUse(_)))
    ));
    assert!(matches!(
        alias,
        Err(KernelError::Workspace(WorkspaceError::WorkspaceInUse(_)))
    ));
    let next = PhoenixKernel::start(path, None)?;
    let reopened = next
        .snapshot()?
        .active_document_lease
        .expect("recovered lease");
    assert!(
        reopened.content.as_ref() == "Original body."
            || (reopened.content.len() == NEW_BYTES
                && reopened
                    .content
                    .bytes()
                    .all(|byte| byte == reopened.content.as_bytes()[0])
                && matches!(reopened.content.as_bytes()[0], b'a' | b'b'))
    );
    next.shutdown()?;
    drop(next);
    fs::remove_dir_all(root)?;
    Ok(())
}

#[test]
fn lease_child() -> anyhow::Result<()> {
    let Some(path) = std::env::var_os(CHILD_PATH).map(PathBuf::from) else {
        return Ok(());
    };
    let kernel = PhoenixKernel::start(path.clone(), None)?;
    let mut lease = kernel
        .snapshot()?
        .active_document_lease
        .expect("fixture lease");
    let left: std::sync::Arc<str> = "a".repeat(NEW_BYTES).into();
    let right: std::sync::Arc<str> = "b".repeat(NEW_BYTES).into();
    fs::write(
        path.parent().expect("fixture root").join("child-ready"),
        b"writing",
    )?;
    for text in [&left, &right].into_iter().cycle() {
        kernel.execute(KernelCommand::SaveDocument {
            lease: lease.token(),
            content: text.clone(),
        })?;
        lease = kernel
            .snapshot()?
            .active_document_lease
            .expect("updated fixture lease");
    }
    unreachable!()
}
