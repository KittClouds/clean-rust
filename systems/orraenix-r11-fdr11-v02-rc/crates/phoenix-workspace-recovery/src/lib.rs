//! Quiescent, verified Phoenix workspace backup and standby restore.
mod files;
mod inspect;
mod inventory;

use anyhow::{ensure, Context, Result};
use hashbrown::HashSet;
use phoenix_workspace::{RecoveryLineage, WorkspaceIdentity, WorkspaceRootLease, RECOVERY_FILE};
use serde::{Deserialize, Serialize};
use std::fs;
use std::path::{Path, PathBuf};

const MANIFEST: &str = "phoenix-backup-v1.json";
const PAYLOAD: &str = "payload";
const FORMAT: &str = "phoenix.native.portable-backup/v1";
const MAX_FILES: usize = 64_000;
const MAX_MANIFEST: u64 = 32 * 1024 * 1024;
const SCENES: &str = "scene-publications-v1";
const READER_STORAGE: &str = "reader-storage-v1";

#[derive(Clone, Debug, Deserialize, Eq, PartialEq, Serialize)]
#[serde(deny_unknown_fields)]
struct FileRecord {
    path: String,
    bytes: u64,
    hash: [u8; 32],
}

#[derive(Clone, Debug, Deserialize, Eq, PartialEq, Serialize)]
#[serde(deny_unknown_fields)]
struct NoteRecord {
    entry_id: u64,
    revision: u64,
    hash: [u8; 32],
}

#[derive(Clone, Debug, Deserialize, Eq, PartialEq, Serialize)]
#[serde(deny_unknown_fields)]
struct PayloadInspection {
    remembered_note: Option<u64>,
    notes: Vec<NoteRecord>,
    scene: Option<SceneBinding>,
    reader: Option<phoenix_reader_session::ReaderRecoverySummary>,
    kammi_history: bool,
    rebindable_runtimes: Vec<RuntimeDependency>,
}

#[derive(Clone, Debug, Deserialize, Eq, PartialEq, Serialize)]
#[serde(deny_unknown_fields)]
struct SceneBinding {
    generation: u64,
    source_note: Option<u64>,
    nodes: u64,
    edges: u64,
    entities: u64,
    archive_hash: [u8; 32],
    product_index_hash: [u8; 32],
}

#[derive(Debug, Deserialize, Serialize)]
#[serde(deny_unknown_fields)]
struct BackupManifest {
    format: String,
    manifest_name: String,
    identity: Option<WorkspaceIdentity>,
    source: PayloadInspection,
    files: Vec<FileRecord>,
}

#[derive(Clone, Debug, Deserialize, Eq, PartialEq, Serialize)]
#[serde(deny_unknown_fields)]
pub struct RuntimeDependency {
    pub component: String,
    pub configured_path: String,
}

#[derive(Debug, Serialize)]
pub struct RecoveryReceipt {
    pub location: PathBuf,
    pub workspace: PathBuf,
    pub workspace_id: Option<String>,
    pub recall_namespace: Option<[u8; 32]>,
    pub backup_hash: [u8; 32],
    pub operation: &'static str,
    pub files: usize,
    pub bytes: u64,
    pub remembered_note: Option<u64>,
    pub scene_source_note: Option<u64>,
    pub scene_generation: Option<u64>,
    pub scene_entities: Option<u64>,
    pub reader: Option<phoenix_reader_session::ReaderRecoverySummary>,
    pub kammi_history: bool,
    pub rebindable_runtimes: Vec<RuntimeDependency>,
}

impl BackupManifest {
    fn inspect(&self, root: &Path) -> Result<PayloadInspection> {
        let path = files::anchored(root, &self.manifest_name)?;
        inspect::payload(root, &path)
    }

    fn receipt(
        &self,
        location: PathBuf,
        root: &Path,
        hash: [u8; 32],
        operation: &'static str,
    ) -> RecoveryReceipt {
        RecoveryReceipt {
            workspace: root.join(&self.manifest_name),
            location,
            workspace_id: self
                .identity
                .as_ref()
                .map(|identity| identity.workspace_id.clone()),
            recall_namespace: self
                .identity
                .as_ref()
                .map(|identity| identity.recall_namespace),
            backup_hash: hash,
            operation,
            files: self.files.len(),
            bytes: self.files.iter().map(|file| file.bytes).sum(),
            remembered_note: self.source.remembered_note,
            scene_source_note: self
                .source
                .scene
                .as_ref()
                .and_then(|scene| scene.source_note),
            scene_generation: self.source.scene.as_ref().map(|scene| scene.generation),
            scene_entities: self.source.scene.as_ref().map(|scene| scene.entities),
            reader: self.source.reader.clone(),
            kammi_history: self.source.kammi_history,
            rebindable_runtimes: self.source.rebindable_runtimes.clone(),
        }
    }

    fn read(path: &Path) -> Result<(Self, [u8; 32])> {
        let bytes = files::read_bounded(path, MAX_MANIFEST)?;
        let manifest: Self = serde_json::from_slice(&bytes)?;
        ensure!(manifest.format == FORMAT, "unsupported backup format");
        ensure!(
            files::relative(&manifest.manifest_name)?
                .components()
                .count()
                == 1
                && manifest.manifest_name.ends_with(".json")
                && manifest.manifest_name != MANIFEST,
            "invalid workspace manifest name"
        );
        ensure!(
            !manifest.files.is_empty() && manifest.files.len() <= MAX_FILES,
            "backup file count"
        );
        let mut paths = HashSet::with_capacity(manifest.files.len());
        let mut total = 0_u64;
        for file in &manifest.files {
            files::relative(&file.path)?;
            ensure!(
                paths.insert(file.path.to_lowercase()),
                "duplicate recovery destination"
            );
            total = total
                .checked_add(file.bytes)
                .context("backup size overflow")?;
        }
        Ok((manifest, *blake3::hash(&bytes).as_bytes()))
    }
}

pub fn create_backup(
    workspace: &Path,
    scene_root: Option<&Path>,
    destination: &Path,
) -> Result<RecoveryReceipt> {
    let default_scene = workspace
        .parent()
        .context("workspace has no root")?
        .join(SCENES);
    let scene_root = scene_root.unwrap_or(&default_scene);
    let scene_exists = files::exists(scene_root)?;
    let lease = WorkspaceRootLease::acquire(workspace, scene_exists.then_some(scene_root), false)?;
    let path = lease.manifest();
    let root = lease.root();
    let manifest_name = path
        .file_name()
        .and_then(|name| name.to_str())
        .context("workspace filename is not UTF-8")?
        .to_owned();
    let reader = inventory::reader_for_backup(path)?;
    let _reader_ownership = reader
        .as_ref()
        .map(|reader| phoenix_reader_session::ReaderRecoveryLease::acquire(&reader.storage))
        .transpose()?;
    files::require_disjoint_destination(destination, root)?;
    if scene_exists {
        files::require_disjoint_destination(destination, &fs::canonicalize(scene_root)?)?;
    }
    if let Some(reader) = &reader {
        files::require_disjoint_destination(destination, &fs::canonicalize(&reader.storage)?)?;
    }
    let (pending, destination) = files::stage(destination)?;
    let payload = pending.join(PAYLOAD);
    fs::create_dir(&payload)?;
    let records = inventory::snapshot(root, &manifest_name, scene_root, reader, &payload)
        .with_context(|| format!("backup incomplete at {}", pending.display()))?;
    let identity = WorkspaceIdentity::read(root)?;
    let inspection = inspect::payload(&payload, &payload.join(&manifest_name))
        .with_context(|| format!("verify dependency closure in {}", payload.display()))?;
    // Compare live source dependencies after capture under the same leases.
    // The restore-facing Reader config uses a portable relative asset path.
    let source = inspect::source_summary(root, path, scene_root)?;
    ensure!(
        source == inspection,
        "recovery dependency closure changed during backup"
    );
    let manifest = BackupManifest {
        format: FORMAT.into(),
        manifest_name,
        identity,
        source: inspection,
        files: records,
    };
    let (_, hash) = files::write_json(&pending.join(MANIFEST), &manifest)?;
    verify_backup(&pending)?;
    files::publish(&pending, &destination)?;
    Ok(manifest.receipt(
        destination.clone(),
        &destination.join(PAYLOAD),
        hash,
        "backup",
    ))
}

pub fn verify_backup(bundle: &Path) -> Result<RecoveryReceipt> {
    let (manifest, hash, payload) = verified_bundle(bundle)?;
    Ok(manifest.receipt(bundle.to_path_buf(), &payload, hash, "verified"))
}

fn verified_bundle(bundle: &Path) -> Result<(BackupManifest, [u8; 32], PathBuf)> {
    files::plain(bundle, true)?;
    let payload = bundle.join(PAYLOAD);
    files::plain(&payload, true)?;
    let (manifest, hash) = BackupManifest::read(&bundle.join(MANIFEST))?;
    verify_payload(&manifest, &payload, None)?;
    Ok((manifest, hash, payload))
}

fn verify_payload(manifest: &BackupManifest, payload: &Path, copy_to: Option<&Path>) -> Result<()> {
    let mut buffer = files::buffer();
    for record in &manifest.files {
        let path = files::anchored(payload, &record.path)?;
        let relative = files::relative(&record.path)?;
        let output = copy_to.map(|to| to.join(relative));
        let (bytes, hash) = files::copy_hash(&path, output.as_deref(), &mut buffer)?;
        ensure!(
            bytes == record.bytes && hash == record.hash,
            "backup integrity failed for {}",
            record.path
        );
    }
    let target = copy_to.unwrap_or(payload);
    // An extra payload member could satisfy a required dependency without a
    // hash in the manifest. Reject it before interpreting dependency records.
    let actual = inventory::payload_paths(target)?;
    ensure!(
        actual.len() == manifest.files.len()
            && manifest
                .files
                .iter()
                .all(|file| actual.contains(&file.path)),
        "backup payload differs from declared file set"
    );
    ensure!(
        WorkspaceIdentity::read(target)? == manifest.identity,
        "backup identity binding changed"
    );
    ensure!(
        manifest.inspect(target)? == manifest.source,
        "backup dependency closure changed"
    );
    Ok(())
}

pub fn restore_backup(
    bundle: &Path,
    destination: &Path,
    legacy_rollback: bool,
) -> Result<RecoveryReceipt> {
    let (manifest, hash, source) = verified_bundle(bundle)?;
    ensure!(manifest.identity.is_some() != legacy_rollback,
        "managed bundles restore in standby; pre-migration bundles require explicit legacy rollback");
    files::require_disjoint_destination(destination, &fs::canonicalize(bundle)?)?;
    let (pending, destination) = files::stage(destination)?;
    verify_payload(&manifest, &source, Some(&pending))
        .with_context(|| format!("restore incomplete at {}", pending.display()))?;
    if let Some(identity) = &manifest.identity {
        let lineage = RecoveryLineage::standby(identity, hash);
        lineage.write_to_staging(&pending)?;
        files::write_json(&pending.join(MANIFEST), &manifest)?;
    } else {
        inventory::rebind_legacy_reader(&pending, &destination, &manifest.manifest_name)?;
    }
    files::publish(&pending, &destination)?;
    let operation = if legacy_rollback {
        "legacy_rollback"
    } else {
        "standby"
    };
    Ok(manifest.receipt(destination.clone(), &destination, hash, operation))
}

fn verify_standby(workspace: &Path, root: &Path) -> Result<(BackupManifest, [u8; 32])> {
    let (manifest, hash) = BackupManifest::read(&root.join(MANIFEST))?;
    ensure!(
        workspace == root.join(&manifest.manifest_name),
        "activation manifest path mismatch"
    );
    let standby = RecoveryLineage::read(root)?.context("workspace is not a standby recovery")?;
    ensure!(
        standby.backup_hash == hash,
        "standby does not bind the recovery receipt"
    );
    // The physical lease covers the verified files between inspection and
    // activation. Only listed paths may satisfy recovery dependencies.
    inventory::verify_standby_inventory(root, &manifest.files)?;
    let mut buffer = files::buffer();
    for record in &manifest.files {
        let path = files::anchored(root, &record.path)?;
        let (bytes, content_hash) = files::copy_hash(&path, None, &mut buffer)?;
        ensure!(
            bytes == record.bytes && content_hash == record.hash,
            "standby changed at {}",
            record.path
        );
    }
    ensure!(
        WorkspaceIdentity::read(root)? == manifest.identity,
        "standby identity changed"
    );
    ensure!(
        manifest.inspect(root)? == manifest.source,
        "standby dependencies changed"
    );
    Ok((manifest, hash))
}

pub fn inspect_standby(workspace: &Path) -> Result<RecoveryReceipt> {
    files::plain(workspace, false)?;
    let workspace = fs::canonicalize(workspace)?;
    let root = workspace.parent().context("workspace has no root")?;
    let (manifest, hash) = verify_standby(&workspace, root)?;
    Ok(manifest.receipt(root.to_path_buf(), root, hash, "standby_verified"))
}

pub fn activate_backup(workspace: &Path, retired_original: bool) -> Result<RecoveryReceipt> {
    ensure!(
        retired_original,
        "activation requires explicit confirmation of original lineage retirement"
    );
    let scene = workspace
        .parent()
        .context("workspace has no root")?
        .join(SCENES);
    let physical =
        WorkspaceRootLease::acquire(workspace, files::exists(&scene)?.then_some(&scene), false)?;
    let (manifest, hash) = verify_standby(physical.manifest(), physical.root())?;
    let root = physical.root().to_path_buf();
    let owner = physical.activate_recovery(retired_original)?;
    let receipt = manifest.receipt(root.clone(), &root, hash, "activated");
    debug_assert_eq!(
        receipt.workspace_id.as_deref(),
        Some(owner.identity().workspace_id.as_str())
    );
    Ok(receipt)
}

// Kept in one place so standby file-set validation never treats markers as
// optional authored payloads.
const STANDBY_METADATA: &[&str] = &[RECOVERY_FILE, MANIFEST, ".phoenix-workspace-writer"];

#[cfg(test)]
mod tests;
