use std::collections::BTreeSet;

use serde::{Deserialize, Serialize};

#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord, Hash, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum FoundryPrincipal {
    DesktopOwner,
    LocalEngineeringAgent,
    RemoteScientificAgent,
    SpecializedLaboratory,
    CreativeAgent,
    DeniedAgent,
    Unknown,
}

impl FoundryPrincipal {
    pub fn from_authenticated_id(name: &str) -> Self {
        match name.trim().to_ascii_lowercase().as_str() {
            "desktop-owner" | "desktop_owner" | "orraenix-local-owner" | "local-owner" => {
                Self::DesktopOwner
            }
            "local-engineering"
            | "local_engineering_agent"
            | "codex-engineering"
            | "local-agent" => Self::LocalEngineeringAgent,
            "orraenix-website-agent"
            | "website-agent"
            | "remote_scientific_agent"
            | "remote-scientist" => Self::RemoteScientificAgent,
            "specialized-lab" | "specialized_laboratory" | "lab" => Self::SpecializedLaboratory,
            "creative-agent" | "creative_agent" | "foxglove-agent" => Self::CreativeAgent,
            "denied-agent" | "denied_agent" | "untrusted" => Self::DeniedAgent,
            _ => Self::Unknown,
        }
    }

    pub fn as_str(self) -> &'static str {
        match self {
            Self::DesktopOwner => "desktop_owner",
            Self::LocalEngineeringAgent => "local_engineering_agent",
            Self::RemoteScientificAgent => "remote_scientific_agent",
            Self::SpecializedLaboratory => "specialized_laboratory",
            Self::CreativeAgent => "creative_agent",
            Self::DeniedAgent => "denied_agent",
            Self::Unknown => "unknown",
        }
    }

    pub fn token_filename(self) -> &'static str {
        match self {
            Self::DesktopOwner => "desktop-owner.token",
            Self::LocalEngineeringAgent => "local-engineering.token",
            Self::RemoteScientificAgent => "website-agent.token",
            Self::SpecializedLaboratory => "specialized-lab.token",
            Self::CreativeAgent => "creative-agent.token",
            Self::DeniedAgent => "denied-agent.token",
            Self::Unknown => "unknown.token",
        }
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord, Hash, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum FoundryCapability {
    DiscoverRepo,
    DiscoverSymbol,
    ReadSource,
    InspectWorktree,
    AccessHistory,
    TraverseGraph,
    AcquireEvidence,
    CrossRepoInvestigation,
    MaintenanceControl,
    AdminControl,
}

/// Explicitly derived file working state against its admitted Git revision.
/// Any state other than `Committed` is denied fail-closed to restricted principals lacking `InspectWorktree`.
#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord, Hash, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum WorkingStateClass {
    Committed,
    ModifiedUncommitted,
    UntrackedUncommitted,
    Unknown,
}

impl WorkingStateClass {
    #[inline]
    pub fn requires_worktree_privilege(self) -> bool {
        !matches!(self, Self::Committed)
    }

    pub fn as_str(self) -> &'static str {
        match self {
            Self::Committed => "committed",
            Self::ModifiedUncommitted => "modified_uncommitted",
            Self::UntrackedUncommitted => "untracked_uncommitted",
            Self::Unknown => "unknown",
        }
    }
}

/// Stage 11-R2 pre-retrieval governance authority.
/// Enforces host-bound principal capabilities, repository grants, pre-open protected paths,
/// strict committed-vs-modified-vs-untracked-vs-unknown isolation, and fail-closed revocation durability.
#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct GovernancePolicy {
    pub permission_epoch: u64,
    pub revoked_repos: BTreeSet<String>,
    pub revoked_paths: BTreeSet<String>,
    pub remote_shared_repos: BTreeSet<String>,
    pub lab_allowed_repos: BTreeSet<String>,
    pub creative_allowed_repos: BTreeSet<String>,
    #[serde(default)]
    pub revocation_persistence_degraded: bool,
}

impl Default for GovernancePolicy {
    fn default() -> Self {
        Self {
            permission_epoch: 1,
            revoked_repos: BTreeSet::new(),
            revoked_paths: BTreeSet::new(),
            remote_shared_repos: BTreeSet::from([
                "clean-rust".into(),
                "orraea".into(),
                "phoenix".into(),
                "foundry-archive".into(),
                "fdr11-fixture".into(),
            ]),
            lab_allowed_repos: BTreeSet::from(["clean-rust".into(), "orraea".into()]),
            creative_allowed_repos: BTreeSet::from(["foxglove".into(), "creative".into()]),
            revocation_persistence_degraded: false,
        }
    }
}

impl GovernancePolicy {
    pub fn capabilities_for(&self, principal: FoundryPrincipal) -> BTreeSet<FoundryCapability> {
        use FoundryCapability::*;
        let mut s = BTreeSet::new();
        match principal {
            FoundryPrincipal::DesktopOwner => {
                s.extend([
                    DiscoverRepo,
                    DiscoverSymbol,
                    ReadSource,
                    InspectWorktree,
                    AccessHistory,
                    TraverseGraph,
                    AcquireEvidence,
                    CrossRepoInvestigation,
                    MaintenanceControl,
                    AdminControl,
                ]);
            }
            FoundryPrincipal::LocalEngineeringAgent => {
                s.extend([
                    DiscoverRepo,
                    DiscoverSymbol,
                    ReadSource,
                    InspectWorktree,
                    AccessHistory,
                    TraverseGraph,
                    AcquireEvidence,
                    CrossRepoInvestigation,
                ]);
            }
            FoundryPrincipal::RemoteScientificAgent => {
                s.extend([
                    DiscoverRepo,
                    DiscoverSymbol,
                    ReadSource,
                    AccessHistory,
                    TraverseGraph,
                    AcquireEvidence,
                    CrossRepoInvestigation,
                ]);
            }
            FoundryPrincipal::SpecializedLaboratory => {
                s.extend([DiscoverRepo, DiscoverSymbol, ReadSource, TraverseGraph, AcquireEvidence]);
            }
            FoundryPrincipal::CreativeAgent => {
                s.extend([DiscoverRepo, DiscoverSymbol, ReadSource]);
            }
            FoundryPrincipal::DeniedAgent | FoundryPrincipal::Unknown => {}
        }
        s
    }

    #[inline]
    pub fn has_capability(&self, principal: FoundryPrincipal, cap: FoundryCapability) -> bool {
        self.capabilities_for(principal).contains(&cap)
    }

    /// Explicit repository grant check (NEVER inferred from path existence!).
    #[inline]
    pub fn can_access_repo(&self, principal: FoundryPrincipal, repo: &str) -> bool {
        if matches!(principal, FoundryPrincipal::Unknown | FoundryPrincipal::DeniedAgent)
            || self.revoked_repos.contains(repo)
        {
            return false;
        }
        if self.revocation_persistence_degraded && principal != FoundryPrincipal::DesktopOwner {
            return false;
        }
        match principal {
            FoundryPrincipal::DesktopOwner | FoundryPrincipal::LocalEngineeringAgent => true,
            FoundryPrincipal::RemoteScientificAgent => self.remote_shared_repos.contains(repo),
            FoundryPrincipal::SpecializedLaboratory => self.lab_allowed_repos.contains(repo),
            FoundryPrincipal::CreativeAgent => self.creative_allowed_repos.contains(repo),
            FoundryPrincipal::DeniedAgent | FoundryPrincipal::Unknown => false,
        }
    }

    /// Strict credential, token, custody, and sealed-slice exclusion executed BEFORE opening any file.
    pub fn is_protected_path(path_str: &str) -> bool {
        let low = path_str.to_ascii_lowercase().replace('\\', "/");
        const BLOCKED: &[&str] = &[
            ".env",
            ".pem",
            ".key",
            ".dpapi",
            "worker.token",
            "antigravity.token",
            "custody.token",
            "scorer.token",
            "reader.token",
            ".token",
            "secrets/",
            "/secrets",
            "kammiv3",
            "sealed",
            "confirmatory",
            "holdout",
            "stage-b",
            "stage_b",
            "stageb",
            "custody-v0",
            "blind-key",
            "blind_key",
            "protected-label",
            "protected_label",
            "owner-hello",
            "local-owner.json",
        ];
        BLOCKED.iter().any(|p| low.contains(p))
    }

    #[inline]
    pub fn is_revoked(&self, repo: &str, rel_path: &str) -> bool {
        self.revoked_repos.contains(repo)
            || self.revoked_paths.contains(rel_path)
            || self.revoked_paths.contains(&format!("{repo}::{rel_path}"))
            || Self::is_protected_path(rel_path)
    }

    /// Pre-retrieval authorization gate checked BEFORE candidate selection, traversal, or delivery.
    pub fn authorize(
        &self,
        principal: FoundryPrincipal,
        cap: FoundryCapability,
        repo: &str,
        rel_path: Option<&str>,
        working_state: WorkingStateClass,
    ) -> Result<(), String> {
        if self.revocation_persistence_degraded && principal != FoundryPrincipal::DesktopOwner {
            return Err("access_denied: policy durability degraded (fail-closed)".into());
        }
        if matches!(principal, FoundryPrincipal::Unknown | FoundryPrincipal::DeniedAgent) {
            return Err(format!("access_denied: principal '{}' is not authorized", principal.as_str()));
        }
        if !self.has_capability(principal, cap) {
            return Err(format!("access_denied: missing capability {:?}", cap));
        }
        if working_state.requires_worktree_privilege()
            && !self.has_capability(principal, FoundryCapability::InspectWorktree)
        {
            return Err(format!(
                "access_denied: working state '{}' requires InspectWorktree privilege",
                working_state.as_str()
            ));
        }
        if !self.can_access_repo(principal, repo) {
            return Err(format!("access_denied: repository '{repo}' not granted"));
        }
        if let Some(p) = rel_path {
            if Self::is_protected_path(p) {
                return Err(format!("access_denied: protected path '{p}' excluded"));
            }
            if self.is_revoked(repo, p) {
                return Err(format!(
                    "access_denied: path '{p}' is revoked at epoch {}",
                    self.permission_epoch
                ));
            }
        }
        Ok(())
    }

    pub fn revoke_path(&mut self, repo: &str, rel_path: &str) -> u64 {
        self.permission_epoch += 1;
        self.revoked_paths.insert(format!("{repo}::{rel_path}"));
        self.permission_epoch
    }

    pub fn revoke_repo(&mut self, repo: &str) -> u64 {
        self.permission_epoch += 1;
        self.revoked_repos.insert(repo.to_owned());
        self.permission_epoch
    }
}
