//! Physical workspace ownership and the local recovery lineage registry.
use std::fs::{self, File, OpenOptions};
use std::io::{self, Write};
use std::os::windows::{
    fs::{MetadataExt, OpenOptionsExt},
    io::AsRawHandle,
};
use std::path::{Path, PathBuf};

use serde::{Deserialize, Serialize};
use uuid::Uuid;
use windows::Win32::{
    Foundation::HANDLE,
    Storage::FileSystem::{
        FileIdInfo, GetFileInformationByHandleEx, FILE_ATTRIBUTE_REPARSE_POINT,
        FILE_FLAG_BACKUP_SEMANTICS, FILE_FLAG_OPEN_REPARSE_POINT, FILE_ID_INFO, FILE_SHARE_READ,
        FILE_SHARE_WRITE,
    },
};

use crate::{move_new_file, replace_file, EntryId, WorkspaceError};

pub const IDENTITY_FILE: &str = "phoenix-workspace-identity-v1.json";
pub const RECOVERY_FILE: &str = "phoenix-recovery-standby-v1.json";
const WRITE_LOCK: &str = ".phoenix-workspace-writer";
const RECORD_LIMIT: u64 = 32 * 1024;
const IDENTITY_VERSION: u32 = 1;

#[derive(Clone, Debug, Deserialize, Eq, PartialEq, Serialize)]
#[serde(deny_unknown_fields)]
pub struct WorkspaceIdentity {
    version: u32,
    pub workspace_id: String,
    pub recall_namespace: [u8; 32],
    pub legacy_namespace: bool,
    // Legacy Reader selections hashed the exact launch spelling with the
    // note ID. Keep that spelling as a hash input only.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    legacy_reader_key_prefix: Option<String>,
}

impl WorkspaceIdentity {
    pub fn read(root: &Path) -> Result<Option<Self>, WorkspaceError> {
        let identity = read_record::<Self>(&root.join(IDENTITY_FILE))?;
        if let Some(identity) = &identity {
            identity.validate()?;
        }
        Ok(identity)
    }

    fn new(legacy_namespace: Option<[u8; 32]>, legacy_reader_key_prefix: Option<String>) -> Self {
        let id = Uuid::new_v4();
        let mut hasher = blake3::Hasher::new();
        hasher.update(b"phoenix/managed-workspace/v1");
        hasher.update(id.as_bytes());
        Self {
            version: IDENTITY_VERSION,
            workspace_id: id.hyphenated().to_string(),
            recall_namespace: legacy_namespace.unwrap_or(*hasher.finalize().as_bytes()),
            legacy_namespace: legacy_namespace.is_some(),
            legacy_reader_key_prefix,
        }
    }

    pub fn reader_book_key(&self, entry: EntryId) -> [u8; 32] {
        let mut hash = blake3::Hasher::new();
        if let Some(prefix) = &self.legacy_reader_key_prefix {
            hash.update(prefix.as_bytes());
        } else {
            hash.update(b"phoenix/reader-book/v1\0");
            hash.update(self.workspace_id.as_bytes());
        }
        hash.update(&entry.0.to_le_bytes());
        *hash.finalize().as_bytes()
    }

    fn validate(&self) -> Result<(), WorkspaceError> {
        let id = Uuid::parse_str(&self.workspace_id)
            .map_err(|_| WorkspaceError::InvalidOwnership("invalid workspace ID"))?;
        if id.is_nil()
            || id.hyphenated().to_string() != self.workspace_id
            || self.version != IDENTITY_VERSION
            || self.recall_namespace == [0; 32]
        {
            return Err(WorkspaceError::InvalidOwnership(
                "invalid workspace identity",
            ));
        }
        if !self.legacy_namespace {
            let mut hasher = blake3::Hasher::new();
            hasher.update(b"phoenix/managed-workspace/v1");
            hasher.update(id.as_bytes());
            if hasher.finalize().as_bytes() != &self.recall_namespace {
                return Err(WorkspaceError::InvalidOwnership(
                    "workspace namespace changed",
                ));
            }
        }
        if let Some(prefix) = &self.legacy_reader_key_prefix {
            if prefix.is_empty()
                || prefix.len() > 16 * 1024
                || (self.legacy_namespace
                    && blake3::hash(prefix.as_bytes()).as_bytes() != &self.recall_namespace)
            {
                return Err(WorkspaceError::InvalidOwnership(
                    "invalid legacy Reader key prefix",
                ));
            }
        }
        Ok(())
    }
}

#[derive(Clone, Debug, Deserialize, Eq, PartialEq, Serialize)]
#[serde(deny_unknown_fields)]
pub struct RecoveryLineage {
    pub workspace_id: String,
    pub recall_namespace: [u8; 32],
    pub backup_hash: [u8; 32],
    pub recovery_id: String,
}

impl RecoveryLineage {
    pub fn standby(identity: &WorkspaceIdentity, backup_hash: [u8; 32]) -> Self {
        Self {
            workspace_id: identity.workspace_id.clone(),
            recall_namespace: identity.recall_namespace,
            backup_hash,
            recovery_id: Uuid::new_v4().hyphenated().to_string(),
        }
    }

    pub fn read(root: &Path) -> Result<Option<Self>, WorkspaceError> {
        read_record(&root.join(RECOVERY_FILE))
    }

    pub fn write_to_staging(&self, root: &Path) -> Result<(), WorkspaceError> {
        write_record(&root.join(RECOVERY_FILE), self, false)
    }

    fn validate(&self, identity: &WorkspaceIdentity) -> Result<(), WorkspaceError> {
        if self.workspace_id != identity.workspace_id
            || self.recall_namespace != identity.recall_namespace
            || self.backup_hash == [0; 32]
            || Uuid::parse_str(&self.recovery_id).map_or(true, |id| id.is_nil())
        {
            return Err(WorkspaceError::InvalidOwnership("invalid recovery lineage"));
        }
        Ok(())
    }
}

#[derive(Clone, Copy, Debug, Deserialize, Eq, Ord, PartialEq, PartialOrd, Serialize)]
struct DirectoryId {
    volume: u64,
    file: [u8; 16],
}

struct Directory {
    path: PathBuf,
    id: DirectoryId,
    _handle: File,
}

impl Directory {
    fn open(path: &Path) -> Result<Self, WorkspaceError> {
        let path = fs::canonicalize(path).map_err(|err| io_error(path, err))?;
        let handle = OpenOptions::new()
            .read(true)
            .share_mode(FILE_SHARE_READ.0 | FILE_SHARE_WRITE.0)
            .custom_flags(FILE_FLAG_BACKUP_SEMANTICS.0)
            .open(&path)
            .map_err(|err| io_error(&path, err))?;
        if !handle
            .metadata()
            .map_err(|err| io_error(&path, err))?
            .is_dir()
        {
            return Err(WorkspaceError::InvalidOwnership(
                "workspace root is not a directory",
            ));
        }
        let mut info = FILE_ID_INFO::default();
        // The output points to one writable FILE_ID_INFO and the directory
        // handle remains open for this call and the lifetime of the lease.
        unsafe {
            GetFileInformationByHandleEx(
                HANDLE(handle.as_raw_handle()),
                FileIdInfo,
                (&mut info as *mut FILE_ID_INFO).cast(),
                std::mem::size_of::<FILE_ID_INFO>() as u32,
            )
        }
        .map_err(|err| io_error(&path, io::Error::from_raw_os_error(err.code().0 & 0xffff)))?;
        Ok(Self {
            path,
            id: DirectoryId {
                volume: info.VolumeSerialNumber,
                file: info.FileId.Identifier,
            },
            _handle: handle,
        })
    }
}

/// A quiescent physical root. Only controlling entrypoints may promote this
/// to a normal writer. Recovery verification can borrow it without activating.
pub struct WorkspaceRootLease {
    manifest: PathBuf,
    root: PathBuf,
    root_id: DirectoryId,
    publication: Option<PathBuf>,
    _roots: Vec<(Directory, File)>,
}

impl WorkspaceRootLease {
    pub fn acquire(
        manifest: &Path,
        publication_root: Option<&Path>,
        create: bool,
    ) -> Result<Self, WorkspaceError> {
        let name = manifest
            .file_name()
            .ok_or(WorkspaceError::InvalidOwnership(
                "workspace manifest has no filename",
            ))?;
        let parent = manifest
            .parent()
            .filter(|path| !path.as_os_str().is_empty())
            .unwrap_or(Path::new("."));
        if create {
            fs::create_dir_all(parent).map_err(|err| io_error(parent, err))?;
        }
        let directory = Directory::open(parent)?;
        let root_id = directory.id;
        let root = directory.path.clone();
        let manifest = root.join(name);
        check_regular_if_present(&manifest)?;
        let mut directories = vec![directory];
        let mut publication = None;
        if let Some(path) = publication_root {
            if create {
                fs::create_dir_all(path).map_err(|err| io_error(path, err))?;
            }
            let directory = Directory::open(path)?;
            publication = Some(directory.path.clone());
            directories.push(directory);
        }
        directories.sort_unstable_by_key(|directory| directory.id);
        directories.dedup_by_key(|directory| directory.id);
        let roots = directories
            .into_iter()
            .map(|directory| {
                let lock = exclusive(&directory.path.join(WRITE_LOCK), &directory.path)?;
                Ok((directory, lock))
            })
            .collect::<Result<Vec<_>, WorkspaceError>>()?;
        Ok(Self {
            manifest,
            root,
            root_id,
            publication,
            _roots: roots,
        })
    }

    pub(crate) fn unmanaged(path: &Path, create: bool) -> Result<Self, WorkspaceError> {
        let lease = Self::acquire(path, None, create)?;
        if WorkspaceIdentity::read(lease.root())?.is_some()
            || RecoveryLineage::read(lease.root())?.is_some()
        {
            return Err(WorkspaceError::InvalidOwnership(
                "managed workspace writes require the active workspace guard",
            ));
        }
        Ok(lease)
    }

    pub fn manifest(&self) -> &Path {
        &self.manifest
    }

    pub fn root(&self) -> &Path {
        &self.root
    }

    pub fn publication_root(&self) -> Option<&Path> {
        self.publication.as_deref()
    }

    pub fn owns_directory(&self, root: &Path) -> Result<(), WorkspaceError> {
        let directory = Directory::open(root)?;
        if self
            ._roots
            .iter()
            .any(|(owned, _)| owned.id == directory.id)
        {
            Ok(())
        } else {
            Err(WorkspaceError::InvalidOwnership(
                "publication root is outside the lease",
            ))
        }
    }

    pub fn open_writer(
        self,
        legacy_launch_path: &Path,
        legacy_namespace: impl FnOnce(&Path) -> Result<Option<[u8; 32]>, WorkspaceError>,
    ) -> Result<WorkspaceWriteGuard, WorkspaceError> {
        let standby = RecoveryLineage::read(self.root())?;
        let identity = match WorkspaceIdentity::read(self.root())? {
            Some(identity) => identity,
            None if standby.is_some() => {
                return Err(WorkspaceError::InvalidOwnership(
                    "recovery identity is missing",
                ));
            }
            None => {
                let namespace = legacy_namespace(self.root())?;
                let legacy_reader_key_prefix = (namespace.is_some() || self.manifest().is_file())
                    .then(|| legacy_launch_path.as_os_str().to_string_lossy().into_owned());
                let identity = WorkspaceIdentity::new(namespace, legacy_reader_key_prefix);
                identity.validate()?;
                write_record(&self.root.join(IDENTITY_FILE), &identity, false)?;
                identity
            }
        };
        self.authorize_writer(identity, standby)
    }

    fn authorize_writer(
        self,
        identity: WorkspaceIdentity,
        standby: Option<RecoveryLineage>,
    ) -> Result<WorkspaceWriteGuard, WorkspaceError> {
        let registry = RegistrySlot::lock(&identity)?;
        let existing = registry.read()?;
        if let Some(standby) = &standby {
            standby.validate(&identity)?;
            let active = existing.as_ref().is_some_and(|entry| {
                entry.directory == self.root_id && entry.recovery.as_ref() == Some(standby)
            });
            if !active {
                return Err(WorkspaceError::RecoveryStandby(self.root));
            }
        } else if existing
            .as_ref()
            .is_some_and(|entry| entry.directory != self.root_id || entry.recovery.is_some())
        {
            return Err(WorkspaceError::WorkspaceLineageElsewhere(
                existing.expect("record checked").path,
            ));
        }

        if existing.is_none() {
            registry.write(&ActiveLineage {
                identity: identity.clone(),
                path: self.root.clone(),
                directory: self.root_id,
                recovery: None,
            })?;
        }
        Ok(WorkspaceWriteGuard {
            identity,
            physical: self,
            _logical: registry,
        })
    }

    /// Activation publishes a single local registry record. The verified
    /// standby marker stays in the recovered root across all interruptions.
    pub fn activate_recovery(
        self,
        confirmed_retirement: bool,
    ) -> Result<WorkspaceWriteGuard, WorkspaceError> {
        if !confirmed_retirement {
            return Err(WorkspaceError::InvalidOwnership(
                "confirm the original writable lineage has been retired or isolated",
            ));
        }
        let identity = WorkspaceIdentity::read(self.root())?.ok_or(
            WorkspaceError::InvalidOwnership("recovery identity is missing"),
        )?;
        let standby = RecoveryLineage::read(self.root())?.ok_or(
            WorkspaceError::InvalidOwnership("destination is not a standby recovery"),
        )?;
        standby.validate(&identity)?;
        let registry = RegistrySlot::lock(&identity)?;
        registry.read()?;
        registry.write(&ActiveLineage {
            identity: identity.clone(),
            path: self.root.clone(),
            directory: self.root_id,
            recovery: Some(standby),
        })?;
        Ok(WorkspaceWriteGuard {
            identity,
            physical: self,
            _logical: registry,
        })
    }
}

/// Product mutation capability. The root and lineage handles outlive all
/// holders, including the kernel worker and shell-owned persistence tasks.
pub struct WorkspaceWriteGuard {
    identity: WorkspaceIdentity,
    physical: WorkspaceRootLease,
    _logical: RegistrySlot,
}

impl WorkspaceWriteGuard {
    pub fn manifest(&self) -> &Path {
        self.physical.manifest()
    }
    pub fn root(&self) -> &Path {
        self.physical.root()
    }
    pub fn identity(&self) -> &WorkspaceIdentity {
        &self.identity
    }
    pub fn physical(&self) -> &WorkspaceRootLease {
        &self.physical
    }
}

#[derive(Deserialize, Serialize)]
#[serde(deny_unknown_fields)]
struct ActiveLineage {
    identity: WorkspaceIdentity,
    path: PathBuf,
    directory: DirectoryId,
    recovery: Option<RecoveryLineage>,
}

struct RegistrySlot {
    _lock: File,
    path: PathBuf,
    identity: WorkspaceIdentity,
}

impl RegistrySlot {
    fn lock(identity: &WorkspaceIdentity) -> Result<Self, WorkspaceError> {
        let local = std::env::var_os("LOCALAPPDATA").ok_or(WorkspaceError::LocalDataUnavailable)?;
        let root = PathBuf::from(local)
            .join("Phoenix")
            .join("workspace-lineages-v1");
        fs::create_dir_all(&root).map_err(|err| io_error(&root, err))?;
        let key = blake3::Hash::from(identity.recall_namespace).to_hex();
        let path = root.join(format!("{key}.json"));
        let lock = exclusive(&path.with_extension("lock"), &path)?;
        Ok(Self {
            _lock: lock,
            path,
            identity: identity.clone(),
        })
    }

    fn read(&self) -> Result<Option<ActiveLineage>, WorkspaceError> {
        let entry = read_record::<ActiveLineage>(&self.path)?;
        if let Some(entry) = &entry {
            if entry.identity != self.identity {
                return Err(WorkspaceError::InvalidOwnership(
                    "registered lineage identity conflicts",
                ));
            }
            if let Some(recovery) = &entry.recovery {
                recovery.validate(&entry.identity)?;
            }
        }
        Ok(entry)
    }

    fn write(&self, entry: &ActiveLineage) -> Result<(), WorkspaceError> {
        write_record(&self.path, entry, true)
    }
}

fn exclusive(path: &Path, reported_root: &Path) -> Result<File, WorkspaceError> {
    let file = OpenOptions::new()
        .read(true)
        .write(true)
        .create(true)
        .truncate(false)
        .share_mode(0)
        .custom_flags(FILE_FLAG_OPEN_REPARSE_POINT.0)
        .open(path)
        .map_err(|err| match err.raw_os_error() {
            Some(32 | 33) => WorkspaceError::WorkspaceInUse(reported_root.to_path_buf()),
            _ => io_error(path, err),
        })?;
    let meta = file.metadata().map_err(|err| io_error(path, err))?;
    require_regular(&meta)?;
    Ok(file)
}

fn require_regular(meta: &fs::Metadata) -> Result<(), WorkspaceError> {
    if !meta.is_file() || meta.file_attributes() & FILE_ATTRIBUTE_REPARSE_POINT.0 != 0 {
        return Err(WorkspaceError::InvalidOwnership("expected a regular file"));
    }
    Ok(())
}

fn check_regular_if_present(path: &Path) -> Result<(), WorkspaceError> {
    match fs::symlink_metadata(path) {
        Ok(meta) => require_regular(&meta),
        Err(err) if err.kind() == io::ErrorKind::NotFound => Ok(()),
        Err(err) => Err(io_error(path, err)),
    }
}

fn read_record<T: serde::de::DeserializeOwned>(path: &Path) -> Result<Option<T>, WorkspaceError> {
    let meta = match fs::symlink_metadata(path) {
        Ok(meta) => meta,
        Err(err) if err.kind() == io::ErrorKind::NotFound => return Ok(None),
        Err(err) => return Err(io_error(path, err)),
    };
    require_regular(&meta)?;
    if meta.len() > RECORD_LIMIT {
        return Err(WorkspaceError::InvalidOwnership(
            "workspace identity record exceeds size bound",
        ));
    }
    let bytes = fs::read(path).map_err(|err| io_error(path, err))?;
    let record = serde_json::from_slice(&bytes).map_err(|source| WorkspaceError::Json {
        path: path.to_path_buf(),
        source,
    })?;
    Ok(Some(record))
}

fn write_record(path: &Path, record: &impl Serialize, replace: bool) -> Result<(), WorkspaceError> {
    let bytes = serde_json::to_vec_pretty(record).map_err(|source| WorkspaceError::Json {
        path: path.to_path_buf(),
        source,
    })?;
    let pending = path.with_extension(format!("{}.pending", Uuid::new_v4()));
    let mut file = OpenOptions::new()
        .write(true)
        .create_new(true)
        .open(&pending)
        .map_err(|err| io_error(&pending, err))?;
    let write = file
        .write_all(&bytes)
        .and_then(|_| file.sync_all())
        .map_err(|err| io_error(&pending, err));
    drop(file);
    let publish = || {
        if replace && path.exists() {
            replace_file(path, &pending)
        } else {
            move_new_file(path, &pending)
        }
    };
    let result = write.and_then(|_| publish());
    if result.is_err() {
        let _ = fs::remove_file(&pending);
    }
    result
}

fn io_error(path: &Path, source: io::Error) -> WorkspaceError {
    WorkspaceError::Io {
        path: path.to_path_buf(),
        source,
    }
}
