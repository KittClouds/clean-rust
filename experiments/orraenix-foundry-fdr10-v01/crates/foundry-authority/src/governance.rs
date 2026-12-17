use std::collections::BTreeSet;

use serde::{Deserialize, Serialize};

#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum FoundryPrincipal {
    DesktopOwner,
    LocalEngineeringAgent,
    RemoteScientificAgent,
    SpecializedLaboratory,
    CreativeAgent,
    Unknown,
}

impl FoundryPrincipal {
    pub fn from_config_principal(name: &str) -> Self {
        match name.trim().to_ascii_lowercase().as_str() {
            "desktop-owner" | "orraenix-local-owner" | "local-owner" => Self::DesktopOwner,
            "local-engineering" | "codex-engineering" | "local-agent" => Self::LocalEngineeringAgent,
            "orraenix-website-agent" | "website-agent" | "remote-scientist" => Self::RemoteScientificAgent,
            "specialized-lab" | "lab" => Self::SpecializedLaboratory,
            "creative-agent" | "foxglove-agent" => Self::CreativeAgent,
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
            Self::Unknown => "unknown",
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
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct PrincipalPolicyRule {
    pub principal: FoundryPrincipal,
    pub allowed_repos: Vec<String>, // empty with all_repos=true means all non-revoked repos
    pub all_admitted_repos: bool,
    pub capabilities: BTreeSet<FoundryCapability>,
}

/// Enforces Section 7 repository-scoped authorization, independent capability checks,
/// protected-path exclusion, and immediate revocation across current and historical requests.
#[derive(Clone, Debug)]
pub struct GovernanceEngine {
    pub revoked_repos: BTreeSet<String>,
    pub revoked_paths: BTreeSet<String>,
    pub lab_allowed_repos: Vec<String>,
    pub creative_allowed_repos: Vec<String>,
}

impl Default for GovernanceEngine {
    fn default() -> Self {
        Self {
            revoked_repos: BTreeSet::new(),
            revoked_paths: BTreeSet::new(),
            lab_allowed_repos: vec!["clean-rust".into(), "orraea".into()],
            creative_allowed_repos: vec!["foxglove".into(), "creative".into()],
        }
    }
}

impl GovernanceEngine {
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
            FoundryPrincipal::Unknown => {}
        }
        s
    }

    pub fn has_capability(&self, principal: FoundryPrincipal, cap: FoundryCapability) -> bool {
        self.capabilities_for(principal).contains(&cap)
    }

    pub fn can_access_repo(&self, principal: FoundryPrincipal, repo: &str) -> bool {
        if principal == FoundryPrincipal::Unknown || self.revoked_repos.contains(repo) {
            return false;
        }
        match principal {
            FoundryPrincipal::DesktopOwner | FoundryPrincipal::LocalEngineeringAgent => true,
            FoundryPrincipal::RemoteScientificAgent => {
                // Shared research & implementation collections (excludes private unshared workspaces)
                matches!(repo, "clean-rust" | "orraea" | "phoenix" | "foundry" | "synth-test")
                    || repo.starts_with("orraenix-")
                    || repo.starts_with("clean-rust")
            }
            FoundryPrincipal::SpecializedLaboratory => {
                self.lab_allowed_repos.iter().any(|r| repo.contains(r.as_str()))
            }
            FoundryPrincipal::CreativeAgent => {
                self.creative_allowed_repos.iter().any(|r| repo.contains(r.as_str()))
            }
            FoundryPrincipal::Unknown => false,
        }
    }

    /// Strict credential, custody, and sealed-slice exclusion applied unconditionally across every caller.
    pub fn is_protected_path(rel_path: &str) -> bool {
        let low = rel_path.to_ascii_lowercase().replace('\\', "/");
        let blocked = [
            ".env",
            ".pem",
            ".key",
            ".dpapi",
            "worker.token",
            "antigravity.token",
            "custody.token",
            "secrets/",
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
        ];
        blocked.iter().any(|pat| low.contains(pat))
    }

    /// Combined gate checked BEFORE every acquisition, graph step, or source read (current OR historical!).
    pub fn authorize_target(
        &self,
        principal: FoundryPrincipal,
        cap: FoundryCapability,
        repo: &str,
        rel_path: Option<&str>,
    ) -> Result<(), String> {
        if principal == FoundryPrincipal::Unknown {
            return Err("access denied: unknown principal".into());
        }
        if !self.has_capability(principal, cap) {
            return Err(format!(
                "access denied: principal {} lacks capability {:?}",
                principal.as_str(),
                cap
            ));
        }
        if !self.can_access_repo(principal, repo) {
            return Err(format!(
                "access denied: principal {} not authorized for repository '{}'",
                principal.as_str(),
                repo
            ));
        }
        if let Some(p) = rel_path {
            if Self::is_protected_path(p) {
                return Err(format!("access denied: protected secret/custody path '{p}'"));
            }
            if self.revoked_paths.contains(p) {
                return Err(format!("access denied: path '{p}' is currently revoked"));
            }
        }
        Ok(())
    }

    pub fn permission_matrix_json(&self) -> serde_json::Value {
        let principals = [
            FoundryPrincipal::DesktopOwner,
            FoundryPrincipal::LocalEngineeringAgent,
            FoundryPrincipal::RemoteScientificAgent,
            FoundryPrincipal::SpecializedLaboratory,
            FoundryPrincipal::CreativeAgent,
            FoundryPrincipal::Unknown,
        ];
        let rows: Vec<serde_json::Value> = principals
            .iter()
            .map(|p| {
                serde_json::json!({
                    "principal": p.as_str(),
                    "capabilities": self.capabilities_for(*p),
                })
            })
            .collect();
        serde_json::json!(rows)
    }
}
