use std::collections::BTreeMap;
use std::fs;
use std::path::{Path, PathBuf};

use foundry_contract::{
    Digest, ExclusionPolicy, GitOid, RepositoryId, SourceError, WorkingState, WorktreeId,
    derive_repository_id, derive_worktree_id,
};
use hashbrown::{HashMap, HashSet};
use serde::{Deserialize, Serialize};

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct DiscoveredWorktree {
    pub repository_id: RepositoryId,
    pub worktree_id: WorktreeId,
    pub repository_kind: String,
    pub repository_anchor: String,
    pub repository_name: String,
    pub worktree_path: PathBuf,
    pub common_dir: Option<PathBuf>,
    pub volume_identity: String,
    pub is_linked_worktree: bool,
    pub branch: Option<String>,
    pub detached_head: bool,
    pub head_commit: Option<GitOid>,
    pub index_digest: Option<Digest>,
}

#[derive(Clone, Debug)]
pub struct WalkedFile {
    pub relative_path: String,
    pub absolute_path: PathBuf,
    pub size_bytes: u64,
    pub modified_nanos: u64,
    pub working_state: WorkingState,
}

#[derive(Clone, Debug)]
pub struct TreeWalkResult {
    pub files: Vec<WalkedFile>,
    pub deleted_tracked_paths: Vec<String>,
    pub excluded_count: usize,
    pub junction_loops_stopped: usize,
}

pub fn discover_worktree(path: impl AsRef<Path>, estate_tag: &str) -> Result<DiscoveredWorktree, SourceError> {
    let raw_path = path.as_ref();
    if !raw_path.exists() {
        return Err(SourceError::NotFound(format!(
            "worktree path does not exist: {}",
            raw_path.display()
        )));
    }
    let canon = normalize_display_path(&fs::canonicalize(raw_path)?);
    let volume_identity = volume_identity_for_path(Path::new(&canon));

    let dot_git = Path::new(&canon).join(".git");
    if dot_git.exists() {
        let is_linked = dot_git.is_file();
        let repo = gix::open(&canon).map_err(|e| SourceError::Git(format!("open {}: {e}", canon)))?;
        let common_dir_raw = fs::canonicalize(repo.common_dir())
            .unwrap_or_else(|_| repo.common_dir().to_path_buf());
        let common_anchor = normalize_display_path(&common_dir_raw);
        let display_name = Path::new(&canon)
            .file_name()
            .map(|n| n.to_string_lossy().into_owned())
            .unwrap_or_else(|| canon.clone());
        let repository_id = derive_repository_id("git", &common_anchor);
        let worktree_id = derive_worktree_id(&repository_id, &volume_identity, &canon);

        let mut head = repo.head().map_err(|e| SourceError::Git(e.to_string()))?;
        let (branch, detached_head) = match head.referent_name() {
            Some(name) => (
                Some(name.shorten().to_string()),
                false,
            ),
            None => (None, true),
        };
        let head_commit = head.try_peel_to_id().map_err(|e| SourceError::Git(e.to_string()))?.map(|id| GitOid(id.to_string()));
        let index_path = repo.git_dir().join("index");
        let index_digest = fs::read(&index_path).ok().map(|bytes| Digest::from_blake3(&bytes));

        let _ = estate_tag;
        Ok(DiscoveredWorktree {
            repository_id,
            worktree_id,
            repository_kind: "git".into(),
            repository_anchor: common_anchor,
            repository_name: display_name,
            worktree_path: PathBuf::from(&canon),
            common_dir: Some(common_dir_raw),
            volume_identity,
            is_linked_worktree: is_linked,
            branch,
            detached_head,
            head_commit,
            index_digest,
        })
    } else {
        // Standalone directory: never infer shared Git ancestry from directory similarity.
        let anchor = format!("{volume_identity}::{canon}");
        let display_name = Path::new(&canon)
            .file_name()
            .map(|n| n.to_string_lossy().into_owned())
            .unwrap_or_else(|| canon.clone());
        let repository_id = derive_repository_id("standalone", &anchor);
        let worktree_id = derive_worktree_id(&repository_id, &volume_identity, &canon);
        Ok(DiscoveredWorktree {
            repository_id,
            worktree_id,
            repository_kind: "standalone".into(),
            repository_anchor: anchor,
            repository_name: display_name,
            worktree_path: PathBuf::from(&canon),
            common_dir: None,
            volume_identity,
            is_linked_worktree: false,
            branch: None,
            detached_head: false,
            head_commit: None,
            index_digest: None,
        })
    }
}

/// Walks an authorized worktree root safely with Windows junction-loop protection,
/// exclusion guardrails, and Git tracked/modified/staged/untracked classification.
pub fn walk_worktree(
    wt: &DiscoveredWorktree,
    policy: &ExclusionPolicy,
) -> Result<TreeWalkResult, SourceError> {
    let tracked = if wt.common_dir.is_some() {
        load_git_tracked_states(&wt.worktree_path).unwrap_or_default()
    } else {
        HashMap::new()
    };

    let mut files = Vec::new();
    let mut seen_tracked = HashSet::new();
    let mut excluded_count = 0usize;
    let mut junction_loops_stopped = 0usize;
    let mut visited_dirs: HashSet<DirId> = HashSet::new();

    if let Some(id) = dir_identity(&wt.worktree_path) {
        visited_dirs.insert(id);
    }

    let mut stack: Vec<(PathBuf, String)> = vec![(wt.worktree_path.clone(), String::new())];
    while let Some((dir, rel_prefix)) = stack.pop() {
        let entries = match fs::read_dir(&dir) {
            Ok(e) => e,
            Err(_) => continue,
        };
        for entry in entries.flatten() {
            let file_name = entry.file_name().to_string_lossy().into_owned();
            let full_path = entry.path();
            let meta = match fs::symlink_metadata(&full_path) {
                Ok(m) => m,
                Err(_) => continue,
            };
            let is_reparse = is_reparse_point(&meta);
            let rel_path = if rel_prefix.is_empty() {
                file_name.clone()
            } else {
                format!("{rel_prefix}/{file_name}")
            };

            if meta.is_dir() || (is_reparse && full_path.is_dir()) {
                if policy.is_dir_excluded(&file_name) {
                    excluded_count += 1;
                    continue;
                }
                if is_reparse && !policy.follow_junctions {
                    junction_loops_stopped += 1;
                    continue;
                }
                if let Some(did) = dir_identity(&full_path) {
                    if !visited_dirs.insert(did) {
                        junction_loops_stopped += 1;
                        continue;
                    }
                }
                stack.push((full_path, rel_path));
                continue;
            }

            if !meta.is_file() {
                continue;
            }

            let size = meta.len();
            if policy.is_file_excluded(&file_name, size).is_some() {
                excluded_count += 1;
                continue;
            }

            let modified_nanos = meta
                .modified()
                .ok()
                .and_then(|t| t.duration_since(std::time::UNIX_EPOCH).ok())
                .map(|d| d.as_nanos() as u64)
                .unwrap_or(0);

            let working_state = if let Some(track_info) = tracked.get(&rel_path) {
                seen_tracked.insert(rel_path.clone());
                let fs_mtime_sec = meta
                    .modified()
                    .ok()
                    .and_then(|t| t.duration_since(std::time::UNIX_EPOCH).ok())
                    .map(|d| d.as_secs() as u32)
                    .unwrap_or(0);
                if track_info.stat_size != size as u32
                    || (track_info.stat_mtime_sec != 0 && track_info.stat_mtime_sec != fs_mtime_sec)
                {
                    WorkingState::Modified
                } else if track_info.staged_vs_head {
                    WorkingState::Staged
                } else {
                    WorkingState::Committed
                }
            } else if wt.common_dir.is_some() {
                WorkingState::Untracked
            } else {
                WorkingState::Committed
            };

            files.push(WalkedFile {
                relative_path: rel_path,
                absolute_path: full_path,
                size_bytes: size,
                modified_nanos,
                working_state,
            });
        }
    }

    let mut deleted_tracked_paths = Vec::new();
    for tracked_path in tracked.keys() {
        if !seen_tracked.contains(tracked_path) {
            deleted_tracked_paths.push(tracked_path.clone());
        }
    }
    files.sort_unstable_by(|a, b| a.relative_path.cmp(&b.relative_path));
    deleted_tracked_paths.sort_unstable();

    Ok(TreeWalkResult {
        files,
        deleted_tracked_paths,
        excluded_count,
        junction_loops_stopped,
    })
}

/// Lazily reads historical file bytes for `<commit>:<relative_path>` directly from Git ODB.
pub fn read_git_blob_at_commit(
    worktree_path: impl AsRef<Path>,
    commit_hex: &str,
    relative_path: &str,
) -> Result<Vec<u8>, SourceError> {
    let repo = gix::open(worktree_path.as_ref())
        .map_err(|e| SourceError::Unavailable(format!("git repo unavailable: {e}")))?;
    let oid = gix::ObjectId::from_hex(commit_hex.as_bytes())
        .map_err(|e| SourceError::InvalidRequest(format!("invalid git oid '{commit_hex}': {e}")))?;
    let obj = repo
        .find_object(oid)
        .map_err(|_| SourceError::Unavailable(format!("git commit {commit_hex} not retained in ODB")))?;
    let commit = obj
        .try_into_commit()
        .map_err(|e| SourceError::Unavailable(format!("object {commit_hex} is not a commit: {e}")))?;
    let tree = commit
        .tree()
        .map_err(|e| SourceError::Unavailable(format!("commit tree missing: {e}")))?;
    let entry = tree
        .lookup_entry_by_path(relative_path)
        .map_err(|e| SourceError::Unavailable(format!("lookup '{relative_path}' failed: {e}")))?
        .ok_or_else(|| {
            SourceError::Unavailable(format!(
                "path '{relative_path}' absent at git commit {commit_hex}"
            ))
        })?;
    let blob = entry
        .object()
        .map_err(|e| SourceError::Unavailable(format!("blob missing at {commit_hex}: {e}")))?
        .try_into_blob()
        .map_err(|_| SourceError::Unavailable(format!("'{relative_path}' at {commit_hex} is not a blob")))?;
    Ok(blob.data.clone())
}

struct TrackedEntryInfo {
    stat_size: u32,
    stat_mtime_sec: u32,
    staged_vs_head: bool,
}

fn load_git_tracked_states(worktree_path: &Path) -> Result<HashMap<String, TrackedEntryInfo>, SourceError> {
    let repo = gix::open(worktree_path).map_err(|e| SourceError::Git(e.to_string()))?;
    let index = repo.index_or_empty().map_err(|e| SourceError::Git(e.to_string()))?;

    // Build optional map of HEAD tree path -> ObjectId to detect staged additions/modifications.
    let mut head_oids: BTreeMap<String, gix::ObjectId> = BTreeMap::new();
    if let Ok(mut head) = repo.head()
        && let Ok(Some(commit_id)) = head.try_peel_to_id()
        && let Ok(commit) = repo.find_object(commit_id).and_then(|o| Ok(o.try_into_commit().ok()))
        && let Some(commit) = commit
        && let Ok(tree) = commit.tree()
    {
        collect_tree_oids(&repo, &tree, "", &mut head_oids);
    }

    let mut out = HashMap::with_capacity(index.entries().len());
    let backing = index.path_backing();
    for entry in index.entries() {
        let raw_path = entry.path_in(backing);
        let rel = String::from_utf8_lossy(raw_path.as_ref()).into_owned();
        let staged_vs_head = match head_oids.get(&rel) {
            Some(head_id) => *head_id != entry.id,
            None => !head_oids.is_empty(), // new staged file when HEAD exists
        };
        out.insert(
            rel,
            TrackedEntryInfo {
                stat_size: entry.stat.size,
                stat_mtime_sec: entry.stat.mtime.secs,
                staged_vs_head,
            },
        );
    }
    Ok(out)
}

fn collect_tree_oids(
    repo: &gix::Repository,
    tree: &gix::Tree<'_>,
    prefix: &str,
    out: &mut BTreeMap<String, gix::ObjectId>,
) {
    for entry_ref in tree.iter().flatten() {
        let name = String::from_utf8_lossy(entry_ref.filename().as_ref());
        let rel = if prefix.is_empty() {
            name.into_owned()
        } else {
            format!("{prefix}/{name}")
        };
        if entry_ref.mode().is_tree() {
            if let Ok(obj) = repo.find_object(entry_ref.oid())
                && let Ok(sub) = obj.try_into_tree()
            {
                collect_tree_oids(repo, &sub, &rel, out);
            }
        } else if entry_ref.mode().is_blob() {
            out.insert(rel, entry_ref.oid().to_owned());
        }
    }
}

pub fn normalize_display_path(p: &Path) -> String {
    let raw = p.to_string_lossy();
    let stripped = raw.strip_prefix(r"\\?\").unwrap_or(&raw);
    stripped.replace('\\', "/")
}

#[derive(Clone, Copy, Eq, Hash, PartialEq)]
struct DirId {
    vol: u32,
    high: u32,
    low: u32,
}

#[cfg(windows)]
fn dir_identity(path: &Path) -> Option<DirId> {
    use std::os::windows::ffi::OsStrExt;
    use windows_sys::Win32::Foundation::{CloseHandle, INVALID_HANDLE_VALUE};
    use windows_sys::Win32::Storage::FileSystem::{
        BY_HANDLE_FILE_INFORMATION, CreateFileW, FILE_FLAG_BACKUP_SEMANTICS,
        FILE_SHARE_DELETE, FILE_SHARE_READ, FILE_SHARE_WRITE, GetFileInformationByHandle,
        OPEN_EXISTING,
    };

    let wide: Vec<u16> = path.as_os_str().encode_wide().chain(Some(0)).collect();
    // SAFETY: Win32 handle opened read-only without sharing restrictions and closed immediately.
    unsafe {
        let handle = CreateFileW(
            wide.as_ptr(),
            0,
            FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE,
            std::ptr::null(),
            OPEN_EXISTING,
            FILE_FLAG_BACKUP_SEMANTICS,
            std::ptr::null_mut(),
        );
        if handle == INVALID_HANDLE_VALUE {
            return None;
        }
        let mut info: BY_HANDLE_FILE_INFORMATION = std::mem::zeroed();
        let ok = GetFileInformationByHandle(handle, &mut info) != 0;
        let _ = CloseHandle(handle);
        ok.then_some(DirId {
            vol: info.dwVolumeSerialNumber,
            high: info.nFileIndexHigh,
            low: info.nFileIndexLow,
        })
    }
}

#[cfg(not(windows))]
fn dir_identity(_path: &Path) -> Option<DirId> {
    None
}

#[cfg(windows)]
fn is_reparse_point(meta: &fs::Metadata) -> bool {
    use std::os::windows::fs::MetadataExt;
    const FILE_ATTRIBUTE_REPARSE_POINT: u32 = 0x400;
    (meta.file_attributes() & FILE_ATTRIBUTE_REPARSE_POINT) != 0 || meta.file_type().is_symlink()
}

#[cfg(not(windows))]
fn is_reparse_point(meta: &fs::Metadata) -> bool {
    meta.file_type().is_symlink()
}

#[cfg(windows)]
pub fn volume_identity_for_path(path: &Path) -> String {
    use std::os::windows::ffi::OsStrExt;
    use windows_sys::Win32::Storage::FileSystem::GetVolumeInformationW;

    let norm = normalize_display_path(path);
    let root = if norm.len() >= 2 && norm.as_bytes()[1] == b':' {
        format!("{}:\\", &norm[..1])
    } else {
        norm.clone()
    };
    let wide: Vec<u16> = std::ffi::OsStr::new(&root)
        .encode_wide()
        .chain(Some(0))
        .collect();
    let mut serial: u32 = 0;
    let mut max_comp: u32 = 0;
    let mut flags: u32 = 0;
    let mut fs_name = [0u16; 32];
    // SAFETY: Valid NUL-terminated root path and sized output buffers.
    let ok = unsafe {
        GetVolumeInformationW(
            wide.as_ptr(),
            std::ptr::null_mut(),
            0,
            &mut serial,
            &mut max_comp,
            &mut flags,
            fs_name.as_mut_ptr(),
            fs_name.len() as u32,
        ) != 0
    };
    if ok {
        let len = fs_name.iter().position(|&c| c == 0).unwrap_or(fs_name.len());
        let fs_label = String::from_utf16_lossy(&fs_name[..len]);
        format!("vol:{serial:08x}:{fs_label}")
    } else {
        "vol:unknown".to_owned()
    }
}

#[cfg(not(windows))]
pub fn volume_identity_for_path(_path: &Path) -> String {
    "vol:posix".to_owned()
}

pub fn discover_worktree_offline_marker(path: impl AsRef<Path>, prior_volume: &str) -> bool {
    let p = path.as_ref();
    if !p.exists() {
        return true;
    }
    let current = volume_identity_for_path(p);
    current != prior_volume
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn volume_identity_and_copy_isolation_hold() {
        let tmp = tempfile::tempdir().unwrap();
        let a = tmp.path().join("copy_a");
        let b = tmp.path().join("copy_b");
        fs::create_dir_all(&a).unwrap();
        fs::create_dir_all(&b).unwrap();
        fs::write(a.join("lib.rs"), "pub fn f() {}").unwrap();
        fs::write(b.join("lib.rs"), "pub fn f() {}").unwrap();

        let da = discover_worktree(&a, "test").unwrap();
        let db = discover_worktree(&b, "test").unwrap();
        // Directory copies do NOT inherit the same RepositoryId or WorktreeId!
        assert_ne!(da.repository_id, db.repository_id);
        assert_ne!(da.worktree_id, db.worktree_id);
        assert!(da.volume_identity.starts_with("vol:"));
    }
}
