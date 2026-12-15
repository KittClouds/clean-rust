use std::collections::BTreeSet;
use std::path::{Path, PathBuf};
use std::process::Command;

use hashbrown::HashMap;
use serde::{Deserialize, Serialize};

use crate::governance::WorkingStateClass;

#[derive(Clone, Debug, Default, Serialize, Deserialize)]
pub struct GitWorktreeInspection {
    pub has_enclosing_git: bool,
    pub state_known: bool,
    pub head_commit: Option<String>,
    pub branch: Option<String>,
    pub repo_prefix: String,
    pub head_committed_paths: BTreeSet<String>,
    pub modified_paths: BTreeSet<String>,
    pub untracked_paths: BTreeSet<String>,
    pub diagnostic: Option<String>,
}

impl GitWorktreeInspection {
    pub fn classify_rel_path(&self, rel_path: &str) -> WorkingStateClass {
        if !self.has_enclosing_git || !self.state_known {
            return WorkingStateClass::Unknown;
        }
        let norm = rel_path.replace('\\', "/");
        if self.untracked_paths.contains(&norm) {
            return WorkingStateClass::UntrackedUncommitted;
        }
        if self.modified_paths.contains(&norm) {
            return WorkingStateClass::ModifiedUncommitted;
        }
        if self.head_committed_paths.contains(&norm) {
            WorkingStateClass::Committed
        } else {
            WorkingStateClass::UntrackedUncommitted
        }
    }
}

pub fn has_enclosing_dot_git(root: &Path) -> bool {
    let mut cur = Some(root);
    while let Some(dir) = cur {
        if dir.join(".git").exists() {
            return true;
        }
        cur = dir.parent();
    }
    false
}

fn run_git_bytes(cwd: &Path, args: &[&str]) -> Result<Vec<u8>, String> {
    let out = Command::new("git")
        .arg("-C")
        .arg(cwd)
        .args(args)
        .output()
        .map_err(|e| format!("spawn git {:?}: {e}", args))?;
    if !out.status.success() {
        let err = String::from_utf8_lossy(&out.stderr).trim().to_owned();
        return Err(format!("git {:?} failed ({}): {}", args, out.status, err));
    }
    Ok(out.stdout)
}

fn strip_repo_prefix(repo_rel_raw: &str, prefix: &str) -> Option<String> {
    let norm = repo_rel_raw.replace('\\', "/");
    let stripped = if prefix.is_empty() {
        norm
    } else if let Some(rest) = norm.strip_prefix(prefix) {
        rest.to_owned()
    } else {
        return None;
    };
    Some(stripped.trim_start_matches('/').to_owned())
}

/// Derives authoritative per-file working state against the admitted Git `HEAD` revision.
/// Works identically when `root_path` is a repo root OR a nested crate/src subdirectory.
/// Fail-closed: any missing `.git`, unborn HEAD, or git error marks `state_known = false` (`WorkingStateClass::Unknown`).
pub fn inspect_git_worktree_state(root_path: &Path) -> GitWorktreeInspection {
    if !root_path.exists() {
        return GitWorktreeInspection {
            has_enclosing_git: false,
            state_known: false,
            diagnostic: Some("root path does not exist".into()),
            ..Default::default()
        };
    }

    let has_git = has_enclosing_dot_git(root_path);
    if !has_git {
        return GitWorktreeInspection {
            has_enclosing_git: false,
            state_known: false,
            diagnostic: Some("no enclosing .git repository; admitted revision cannot be verified".into()),
            ..Default::default()
        };
    }

    // Run all 5 read-only git queries concurrently via thread::scope (combined with rayon across repos)
    // so wall-clock cost is 1x process spawn instead of 20x sequential!
    let (head_res, branch_res, prefix_res, tree_res, st_res) = std::thread::scope(|s| {
        let h_head = s.spawn(|| run_git_bytes(root_path, &["rev-parse", "--verify", "HEAD"]));
        let h_br = s.spawn(|| run_git_bytes(root_path, &["rev-parse", "--abbrev-ref", "HEAD"]));
        let h_pref = s.spawn(|| run_git_bytes(root_path, &["rev-parse", "--show-prefix"]));
        let h_tree = s.spawn(|| {
            run_git_bytes(
                root_path,
                &["ls-tree", "-r", "--name-only", "-z", "HEAD", "--", "."],
            )
        });
        let h_st = s.spawn(|| {
            run_git_bytes(
                root_path,
                &["status", "--porcelain=v1", "-z", "--untracked-files=all", "--", "."],
            )
        });
        (
            h_head.join().unwrap_or_else(|_| Err("git head thread panic".into())),
            h_br.join().unwrap_or_else(|_| Err("git branch thread panic".into())),
            h_pref.join().unwrap_or_else(|_| Err("git prefix thread panic".into())),
            h_tree.join().unwrap_or_else(|_| Err("git ls-tree thread panic".into())),
            h_st.join().unwrap_or_else(|_| Err("git status thread panic".into())),
        )
    });

    let head_bytes = match head_res {
        Ok(b) => b,
        Err(e) => {
            return GitWorktreeInspection {
                has_enclosing_git: true,
                state_known: false,
                diagnostic: Some(e),
                ..Default::default()
            };
        }
    };
    let head_commit = String::from_utf8_lossy(&head_bytes).trim().to_owned();
    let branch = branch_res
        .ok()
        .map(|b| String::from_utf8_lossy(&b).trim().to_owned())
        .filter(|s| !s.is_empty());
    let prefix_bytes = match prefix_res {
        Ok(b) => b,
        Err(e) => {
            return GitWorktreeInspection {
                has_enclosing_git: true,
                state_known: false,
                diagnostic: Some(e),
                ..Default::default()
            };
        }
    };
    let repo_prefix = String::from_utf8_lossy(&prefix_bytes).trim().replace('\\', "/");

    let tree_bytes = match tree_res {
        Ok(b) => b,
        Err(e) => {
            return GitWorktreeInspection {
                has_enclosing_git: true,
                state_known: false,
                head_commit: Some(head_commit),
                branch,
                repo_prefix,
                diagnostic: Some(e),
                ..Default::default()
            };
        }
    };
    let mut head_committed_paths = BTreeSet::new();
    for raw in tree_bytes.split(|&b| b == 0) {
        if raw.is_empty() {
            continue;
        }
        let s = String::from_utf8_lossy(raw);
        let clean = s.trim_start_matches("./").replace('\\', "/");
        if !clean.is_empty() {
            head_committed_paths.insert(clean);
        }
    }

    let st_bytes = match st_res {
        Ok(b) => b,
        Err(e) => {
            return GitWorktreeInspection {
                has_enclosing_git: true,
                state_known: false,
                head_commit: Some(head_commit),
                branch,
                repo_prefix,
                diagnostic: Some(e),
                ..Default::default()
            };
        }
    };

    let mut modified_paths = BTreeSet::new();
    let mut untracked_paths = BTreeSet::new();
    let mut tokens = st_bytes.split(|&b| b == 0).peekable();
    while let Some(tok) = tokens.next() {
        if tok.len() < 4 {
            continue;
        }
        let xy = std::str::from_utf8(&tok[..2]).unwrap_or("  ");
        let path_part = String::from_utf8_lossy(&tok[3..]).into_owned();
        // Renames/copies in -z emit an extra NUL-separated old path
        if xy.starts_with('R') || xy.starts_with('C') {
            let _ = tokens.next();
        }
        if let Some(rel) = strip_repo_prefix(&path_part, &repo_prefix) {
            if xy == "??" {
                untracked_paths.insert(rel);
            } else {
                modified_paths.insert(rel);
            }
        }
    }

    GitWorktreeInspection {
        has_enclosing_git: true,
        state_known: true,
        head_commit: Some(head_commit),
        branch,
        repo_prefix,
        head_committed_paths,
        modified_paths,
        untracked_paths,
        diagnostic: None,
    }
}

/// Fast single-file verification helper reusing repo inspection map cleanly.
pub fn refresh_git_map(mounts: &[(String, PathBuf)]) -> HashMap<String, GitWorktreeInspection> {
    let mut out = HashMap::new();
    for (repo, path) in mounts {
        out.insert(repo.clone(), inspect_git_worktree_state(path));
    }
    out
}
