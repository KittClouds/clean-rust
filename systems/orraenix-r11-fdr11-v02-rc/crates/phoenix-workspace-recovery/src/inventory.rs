use anyhow::{ensure, Context, Result};
use hashbrown::HashSet;
use serde_json::Value;
use std::fs;
use std::path::{Path, PathBuf};

use super::{files, FileRecord, MAX_FILES, READER_STORAGE, SCENES, STANDBY_METADATA};

const SIDECARS: &[&str] = &[
    phoenix_workspace::IDENTITY_FILE,
    "entity-registry-v1.json",
    "entity-media-v1.json",
    "highlight-palette-v1.json",
    "plot-threads-v1.json",
    "story-bible-v1.json",
    "story-continuity-review-v1.json",
    "workspace-v1.json.kammi-v1.json",
];
const AUTHORITY_DIRECTORIES: &[&str] = &[
    "analysis-authority-v1",
    "atlas-decision-authority-v1",
    "atlas-decision-authority-v2",
    "atlas-run-authority-v1",
    "documents-v1",
    "graph-authority-v2",
    "memory-authority-v3",
    "memory-runtime-v1",
    "portraits-v1",
];
const READER_DIRECTORIES: &[&str] = &["sessions", "snapshots", "voices"];
const READER_CONFIG_LIMIT: u64 = 1024 * 1024;

pub(super) struct ReaderSource {
    pub storage: PathBuf,
    config: Value,
}

pub(super) fn reader_for_backup(workspace: &Path) -> Result<Option<ReaderSource>> {
    let path = workspace.with_extension("reader.json");
    if !files::exists(&path)? {
        return Ok(None);
    }
    let config: Value = serde_json::from_slice(&files::read_bounded(&path, READER_CONFIG_LIMIT)?)?;
    let storage = config
        .get("storage")
        .and_then(Value::as_str)
        .context("Reader storage path missing")?;
    ensure!(!storage.is_empty(), "Reader storage path is empty");
    let storage = if Path::new(storage).is_absolute() {
        PathBuf::from(storage)
    } else {
        workspace
            .parent()
            .context("workspace has no root")?
            .join(storage)
    };
    files::plain(&storage, true)?;
    Ok(Some(ReaderSource { storage, config }))
}

pub(super) fn portable_reader_root(workspace: &Path) -> Result<Option<PathBuf>> {
    let reader_path = workspace.with_extension("reader.json");
    if !files::exists(&reader_path)? {
        return Ok(None);
    }
    let config: Value =
        serde_json::from_slice(&files::read_bounded(&reader_path, READER_CONFIG_LIMIT)?)?;
    ensure!(
        config.get("storage").and_then(Value::as_str) == Some(READER_STORAGE),
        "backup Reader store is not portable"
    );
    let root = workspace
        .parent()
        .context("workspace has no root")?
        .join(READER_STORAGE);
    // Reader files may legitimately be empty for a configured workspace.
    if files::exists(&root)? {
        files::plain(&root, true)?;
    }
    verify_config_assets(workspace, &config)?;
    Ok(Some(root))
}

fn verify_config_assets(workspace: &Path, config: &Value) -> Result<()> {
    for voice in config
        .get("voices")
        .and_then(Value::as_array)
        .into_iter()
        .flatten()
    {
        let Some(asset) = voice.get("asset").and_then(Value::as_str) else {
            continue;
        };
        ensure!(
            asset.starts_with("reader-storage-v1/voices/"),
            "voice asset is not portable"
        );
        let root = workspace.parent().context("workspace has no root")?;
        let path = files::anchored(root, asset)?;
        verify_voice(&path, voice)?;
    }
    Ok(())
}

fn verify_voice(path: &Path, voice: &Value) -> Result<()> {
    let expected: phoenix_reader_session::VoiceReference =
        serde_json::from_value(voice["profile"]["reference"].clone())?;
    let asset = phoenix_tts_native::VoiceAsset::open(
        path,
        expected.encoded,
        expected.model,
        expected.codec,
    )?;
    ensure!(
        *blake3::hash(asset.transcript().as_bytes()).as_bytes() == expected.transcript,
        "configured voice transcript differs from enrollment"
    );
    Ok(())
}

pub(super) fn snapshot(
    root: &Path,
    manifest_name: &str,
    scene_root: &Path,
    reader: Option<ReaderSource>,
    payload: &Path,
) -> Result<Vec<FileRecord>> {
    let mut snapshot = Snapshot {
        payload,
        buffer: files::buffer(),
        records: Vec::new(),
        destinations: HashSet::new(),
    };
    snapshot.copy(&root.join(manifest_name), manifest_name)?;
    for sidecar in SIDECARS
        .iter()
        .map(|path| path.to_string())
        .chain(std::iter::once(format!(
            "{manifest_name}.shell-state-v1.json"
        )))
    {
        let path = root.join(&sidecar);
        if files::exists(&path)? {
            snapshot.copy(&path, &sidecar)?;
        }
    }
    for directory in AUTHORITY_DIRECTORIES {
        snapshot.copy_tree(&root.join(directory), directory)?;
    }
    snapshot.copy_tree(scene_root, SCENES)?;
    if let Some(mut reader) = reader {
        for directory in READER_DIRECTORIES {
            snapshot.copy_tree(
                &reader.storage.join(directory),
                &format!("{READER_STORAGE}/{directory}"),
            )?;
        }
        let workspace = root.join(manifest_name);
        for voice in reader
            .config
            .get_mut("voices")
            .and_then(Value::as_array_mut)
            .into_iter()
            .flatten()
        {
            let Some(asset) = voice.get("asset").and_then(Value::as_str) else {
                continue;
            };
            let source = if Path::new(asset).is_absolute() {
                PathBuf::from(asset)
            } else {
                workspace.parent().unwrap_or(root).join(asset)
            };
            verify_voice(&source, voice)?;
            let name = source
                .file_name()
                .and_then(|name| name.to_str())
                .context("voice asset filename")?;
            let destination = format!("{READER_STORAGE}/voices/{name}");
            if snapshot.destinations.contains(&destination.to_lowercase()) {
                verify_voice(&payload.join(files::relative(&destination)?), voice)?;
            } else {
                snapshot.copy(&source, &destination)?;
            }
            voice["asset"] = Value::String(destination);
        }
        reader.config["storage"] = Value::String(READER_STORAGE.into());
        let name = workspace.with_extension("reader.json");
        let name = name
            .file_name()
            .and_then(|name| name.to_str())
            .context("Reader config filename")?;
        snapshot.json(&reader.config, name)?;
    }
    snapshot
        .records
        .sort_unstable_by(|a, b| a.path.cmp(&b.path));
    Ok(snapshot.records)
}

struct Snapshot<'a> {
    payload: &'a Path,
    buffer: Box<[u8]>,
    records: Vec<FileRecord>,
    destinations: HashSet<String>,
}

impl Snapshot<'_> {
    fn destination(&mut self, relative: &str) -> Result<PathBuf> {
        ensure!(
            self.records.len() < MAX_FILES,
            "backup exceeds file-count limit"
        );
        ensure!(
            self.destinations.insert(relative.to_lowercase()),
            "duplicate recovery destination"
        );
        Ok(self.payload.join(files::relative(relative)?))
    }

    fn copy(&mut self, path: &Path, relative: &str) -> Result<()> {
        let destination = self.destination(relative)?;
        let (bytes, hash) = files::copy_hash(path, Some(&destination), &mut self.buffer)?;
        self.records.push(FileRecord {
            path: relative.into(),
            bytes,
            hash,
        });
        Ok(())
    }

    fn json(&mut self, value: &Value, relative: &str) -> Result<()> {
        let destination = self.destination(relative)?;
        let (bytes, hash) = files::write_json(&destination, value)?;
        self.records.push(FileRecord {
            path: relative.into(),
            bytes,
            hash,
        });
        Ok(())
    }

    fn copy_tree(&mut self, source: &Path, destination: &str) -> Result<()> {
        if !files::exists(source)? {
            return Ok(());
        }
        visit_tree(source, destination, true, &mut |path, relative| {
            self.copy(path, relative)
        })
    }
}

fn transient(name: &str) -> bool {
    name.starts_with('.')
        || name.ends_with(".lock")
        || name.ends_with(".pending")
        || name.ends_with(".tmp")
        || name.ends_with(".writing")
}

fn visit_tree(
    root: &Path,
    prefix: &str,
    ignore_transient: bool,
    visit: &mut impl FnMut(&Path, &str) -> Result<()>,
) -> Result<()> {
    files::plain(root, true)?;
    for entry in fs::read_dir(root)? {
        let entry = entry?;
        let name = entry.file_name();
        let name = name.to_str().context("recovery file is not UTF-8")?;
        let ty = entry.file_type()?;
        let path = entry.path();
        files::plain(&path, ty.is_dir())?;
        if ignore_transient && transient(name) {
            continue;
        }
        let relative = if prefix.is_empty() {
            name.to_owned()
        } else {
            format!("{prefix}/{name}")
        };
        files::relative(&relative)?;
        if ty.is_dir() {
            visit_tree(&path, &relative, ignore_transient, visit)?;
        } else {
            visit(&path, &relative)?;
        }
    }
    Ok(())
}

pub(super) fn payload_paths(root: &Path) -> Result<HashSet<String>> {
    let mut paths = HashSet::new();
    visit_tree(root, "", false, &mut |_, relative| {
        ensure!(
            paths.len() < MAX_FILES + STANDBY_METADATA.len(),
            "backup exceeds file-count limit"
        );
        paths.insert(relative.to_owned());
        Ok(())
    })?;
    Ok(paths)
}

pub(super) fn verify_standby_inventory(root: &Path, records: &[FileRecord]) -> Result<()> {
    let mut actual = payload_paths(root)?;
    for name in STANDBY_METADATA {
        actual.remove(*name);
    }
    // Acquiring the publication root lease can add its private lock file.
    actual.remove("scene-publications-v1/.phoenix-workspace-writer");
    ensure!(
        actual.len() == records.len() && records.iter().all(|file| actual.contains(&file.path)),
        "standby file set changed"
    );
    Ok(())
}

pub(super) fn rebind_legacy_reader(pending: &Path, destination: &Path, name: &str) -> Result<()> {
    let workspace = pending.join(name);
    if portable_reader_root(&workspace)?.is_none() {
        return Ok(());
    }
    let path = workspace.with_extension("reader.json");
    let mut config: Value =
        serde_json::from_slice(&files::read_bounded(&path, READER_CONFIG_LIMIT)?)?;
    config["storage"] = Value::String(
        destination
            .join(READER_STORAGE)
            .to_string_lossy()
            .into_owned(),
    );
    for voice in config
        .get_mut("voices")
        .and_then(Value::as_array_mut)
        .into_iter()
        .flatten()
    {
        if let Some(asset) = voice.get("asset").and_then(Value::as_str) {
            voice["asset"] = Value::String(
                destination
                    .join(files::relative(asset)?)
                    .to_string_lossy()
                    .into_owned(),
            );
        }
    }
    // The destination is still a private staging directory at this point.
    fs::write(&path, serde_json::to_vec_pretty(&config)?)?;
    fs::OpenOptions::new().write(true).open(path)?.sync_all()?;
    Ok(())
}
