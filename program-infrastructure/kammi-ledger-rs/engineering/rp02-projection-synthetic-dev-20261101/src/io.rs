//! Fixed-slot bounded private I/O. The trusted broker supplies immutable ACL-isolated roots.
//! Preflight containment checks are additional checks, not a sandbox or race-proof isolation.
use std::{ffi::OsString, fs::{self, File, OpenOptions}, io::{Read, Write}, path::{Component, Path, PathBuf}};
use crate::{bind_manifest, model::{Identity, Refusal}, output::Packet, BoundManifest, Draft,
    Result, MAX_MANIFEST_BYTES, MAX_OUTPUT_BYTES};

pub const INPUT_ROOT_NAME: &str = "synthetic-input";
pub const KEY_ROOT_NAME: &str = "synthetic-signing";
pub const MANIFEST_SLOT: &str = "manifest.json";

fn reject_reparse(metadata: &fs::Metadata) -> Result<()> {
    if metadata.file_type().is_symlink() { return Err(Refusal::IsolationFailure); }
    #[cfg(windows)] {
        use std::os::windows::fs::MetadataExt;
        if metadata.file_attributes() & 0x400 != 0 { return Err(Refusal::IsolationFailure); }
    }
    Ok(())
}

fn clean_absolute(path: &Path) -> Result<()> {
    if !path.is_absolute() || path.components().any(|component| matches!(component, Component::CurDir | Component::ParentDir)) {
        return Err(Refusal::IsolationFailure);
    }
    #[cfg(windows)] {
        use std::path::Prefix;
        // Only local drive roots: refuse UNC, device namespaces and global-root escapes.
        if !matches!(path.components().next(), Some(Component::Prefix(prefix))
            if matches!(prefix.kind(), Prefix::Disk(_) | Prefix::VerbatimDisk(_))) {
            return Err(Refusal::IsolationFailure);
        }
    }
    for ancestor in path.ancestors() {
        // The broker pins the local drive root. LPAC principals may lack
        // permission to query drive-root metadata even when all descendant
        // directory ACLs explicitly grant the required traversal.
        #[cfg(windows)]
        if ancestor.parent().is_none() { continue; }
        let metadata = fs::symlink_metadata(ancestor).map_err(|_| Refusal::SourceUnavailable)?;
        reject_reparse(&metadata)?;
    }
    Ok(())
}

pub struct ReadRoot { path: PathBuf }
impl ReadRoot {
    pub fn open(path: &Path, required_name: Option<&str>) -> Result<Self> {
        clean_absolute(path)?;
        if required_name.is_some_and(|name| path.file_name() != Some(std::ffi::OsStr::new(name))) {
            return Err(Refusal::SourceNotAuthorized);
        }
        let path = fs::canonicalize(path).map_err(|_| Refusal::SourceUnavailable)?;
        clean_absolute(&path)?;
        if !path.is_dir() { return Err(Refusal::UnknownLayout); }
        Ok(Self { path })
    }

    pub fn read_slot(&self, slot: &str, limit: usize) -> Result<Vec<u8>> {
        if slot.is_empty() || !slot.bytes().all(|b| b.is_ascii_alphanumeric() || matches!(b, b'-' | b'.'))
            || slot == "." || slot == ".." { return Err(Refusal::SourceNotAuthorized); }
        let path = self.path.join(slot);
        let metadata = fs::symlink_metadata(&path).map_err(|_| Refusal::SourceUnavailable)?;
        reject_reparse(&metadata)?;
        if !metadata.is_file() { return Err(Refusal::UnknownLayout); }
        if metadata.len() > limit as u64 { return Err(Refusal::ResourceLimit); }
        let mut options = OpenOptions::new();
        options.read(true);
        #[cfg(windows)] {
            use std::os::windows::fs::OpenOptionsExt;
            // Open the link itself and deny concurrent write/delete while the handle is held.
            options.custom_flags(0x0020_0000).share_mode(0x0000_0001);
        }
        let file = options.open(&path).map_err(|_| Refusal::SourceUnavailable)?;
        let actual = file.metadata().map_err(|_| Refusal::SourceUnavailable)?;
        reject_reparse(&actual)?;
        if !actual.is_file() || actual.len() > limit as u64 { return Err(Refusal::ResourceLimit); }
        let mut bytes = Vec::with_capacity(actual.len() as usize);
        file.take(limit as u64 + 1).read_to_end(&mut bytes).map_err(|_| Refusal::SourceUnavailable)?;
        if bytes.len() > limit || bytes.len() as u64 != actual.len() { return Err(Refusal::ResourceLimit); }
        Ok(bytes)
    }

    pub fn require_inventory(&self, slots: &[String]) -> Result<()> {
        let mut seen = 0usize;
        for entry in fs::read_dir(&self.path).map_err(|_| Refusal::SourceUnavailable)? {
            let entry = entry.map_err(|_| Refusal::SourceUnavailable)?;
            let name = entry.file_name();
            if !slots.iter().any(|slot| name == std::ffi::OsStr::new(slot)) {
                return Err(Refusal::SourceNotAuthorized);
            }
            seen += 1;
            if seen > slots.len() { return Err(Refusal::ResourceLimit); }
        }
        if seen != slots.len() { return Err(Refusal::IncompleteBatch); }
        Ok(())
    }
}

pub fn manifest(root: &ReadRoot, expected: &OsString) -> Result<BoundManifest> {
    let expected = expected.to_str().ok_or(Refusal::MalformedInput)?;
    let id = kammi_jcs::Sha256Id::parse(expected).map(Identity).map_err(|_| Refusal::MalformedInput)?;
    bind_manifest(&root.read_slot(MANIFEST_SLOT, MAX_MANIFEST_BYTES)?, id)
}

/// Stages a NEW private directory only. It never publishes into a consumer root.
/// Failure leaves partial private bytes for the Chief to preserve; retry needs a fresh slot.
pub fn stage_private(path: &Path, entries: &[(&str, &[u8])]) -> Result<()> {
    if path.file_name().is_none() { return Err(Refusal::IsolationFailure); }
    clean_absolute(path.parent().ok_or(Refusal::IsolationFailure)?)?;
    let mut names = hashbrown::HashSet::with_capacity(entries.len());
    for (slot, bytes) in entries {
        if !matches!(*slot, "payload.json" | "receipt.json" | "signature.bin" | "envelope.json" | "refusal.json")
            || !names.insert(*slot) { return Err(Refusal::OutputSchemaFailure); }
        if bytes.len() > MAX_OUTPUT_BYTES { return Err(Refusal::ResourceLimit); }
    }
    fs::create_dir(path).map_err(|_| Refusal::IsolationFailure)?;
    clean_absolute(path)?;
    for (slot, bytes) in entries {
        let mut file = OpenOptions::new().create_new(true).write(true)
            .open(path.join(slot)).map_err(|_| Refusal::IsolationFailure)?;
        file.write_all(bytes).map_err(|_| Refusal::IsolationFailure)?;
        file.sync_all().map_err(|_| Refusal::IsolationFailure)?;
    }
    // The trusted Windows publication broker supplies the directory durability protocol.
    #[cfg(unix)] File::open(path).and_then(|directory| directory.sync_all()).map_err(|_| Refusal::IsolationFailure)?;
    Ok(())
}

pub fn read_draft(path: &Path) -> Result<Draft> {
    let root = ReadRoot::open(path, None)?;
    root.require_inventory(&["payload.json".into(), "receipt.json".into()])?;
    Ok(Draft { payload: root.read_slot("payload.json", MAX_OUTPUT_BYTES)?, receipt: root.read_slot("receipt.json", MAX_OUTPUT_BYTES)? })
}

pub fn read_packet(path: &Path) -> Result<Packet> {
    let root = ReadRoot::open(path, None)?;
    root.require_inventory(&["payload.json".into(), "receipt.json".into(), "signature.bin".into(), "envelope.json".into()])?;
    let signature: [u8; 64] = root.read_slot("signature.bin", 64)?.try_into().map_err(|_| Refusal::UnknownLayout)?;
    Ok(Packet { payload: root.read_slot("payload.json", MAX_OUTPUT_BYTES)?, receipt: root.read_slot("receipt.json", MAX_OUTPUT_BYTES)?,
        signature, envelope: root.read_slot("envelope.json", MAX_OUTPUT_BYTES)? })
}

/// No flags, shell commands, environment options, stdin or arbitrary file paths.
pub fn positional_args(count: usize) -> Result<Vec<OsString>> {
    let args: Vec<_> = std::env::args_os().skip(1).take(count + 1).collect();
    if args.len() != count { return Err(Refusal::MalformedInput); }
    Ok(args)
}
