//! Bridge from the native V3 generation verifier to the workspace identity.
use std::fs;
use std::path::Path;

use phoenix_memory_contract::{OpenExpectation, VerifiedGraphGenerationV3};
use phoenix_workspace::{WorkspaceError, WorkspaceRootLease, WorkspaceWriteGuard};

pub fn open_workspace_writer(
    path: &Path,
    publication_root: Option<&Path>,
    legacy_launch_path: &Path,
) -> Result<WorkspaceWriteGuard, WorkspaceError> {
    WorkspaceRootLease::acquire(path, publication_root, true)?
        .open_writer(legacy_launch_path, |root| legacy_namespace(root, legacy_launch_path))
}

fn legacy_namespace(root: &Path, launch_path: &Path) -> Result<Option<[u8; 32]>, WorkspaceError> {
    let directory = root.join("memory-authority-v3");
    let entries = match fs::read_dir(&directory) {
        Ok(entries) => entries,
        Err(error) if error.kind() == std::io::ErrorKind::NotFound => return Ok(None),
        Err(source) => {
            return Err(WorkspaceError::Io {
                path: directory,
                source,
            })
        }
    };
    let candidate = *blake3::hash(launch_path.as_os_str().to_string_lossy().as_bytes()).as_bytes();
    let mut found_artifacts = false;
    for entry in entries {
        let entry = entry.map_err(|source| WorkspaceError::Io {
            path: directory.clone(),
            source,
        })?;
        let path = entry.path();
        if path.extension().and_then(|extension| extension.to_str()) != Some("phxgg3") {
            continue;
        }
        found_artifacts = true;
        let regular = entry.file_type().map_err(|source| WorkspaceError::Io {
            path: path.clone(),
            source,
        })?;
        if !regular.is_file() || regular.is_symlink() {
            continue;
        }
        // An exact matching generation is required. Other historical
        // namespaces are not reinterpreted as the active launch namespace.
        if VerifiedGraphGenerationV3::open_expected(
            &path,
            OpenExpectation {
                namespace_hash: Some(candidate),
                ..OpenExpectation::default()
            },
        )
        .is_ok()
        {
            return Ok(Some(candidate));
        }
    }
    if found_artifacts {
        return Err(WorkspaceError::InvalidOwnership(
            "legacy memory exists but the launch path does not match a verified namespace; use the recorded legacy launch path",
        ));
    }
    Ok(None)
}
