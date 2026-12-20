use loom_contracts::ClientChannel;
use loom_sandbox::{SandboxBudget, SandboxError};
use serde::{Deserialize, Serialize};
use serde_json::Value;
use std::collections::BTreeSet;
use std::path::PathBuf;

/// Transport/launcher-derived identity. Never deserialized from guest code or tool arguments.
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct ActorSession {
    pub principal_id: String,
    pub channel: ClientChannel,
    pub domains: BTreeSet<String>,
    pub writable: BTreeSet<String>,
    pub oauth_scopes: BTreeSet<String>,
    pub allow_disposable_foundry: bool,
    pub database_path: PathBuf,
    pub foundry_fixture_path: Option<PathBuf>,
    pub workspace_exe: PathBuf,
    #[serde(default)]
    pub max_budget: SandboxBudget,
}

impl ActorSession {
    pub fn can_read(&self) -> bool {
        self.oauth_scopes.contains("memory:read") && !self.principal_id.is_empty() && !self.domains.is_empty()
    }

    pub fn can_write_notebook(&self) -> bool {
        self.can_read()
            && self.oauth_scopes.contains("notebook:write")
            && self.writable.contains("notebook")
    }
}

/// Rejects any attempt by a guest program or untrusted caller to spoof actor, scopes, or authority fields.
pub fn reject_actor_override_in_args(args: &Value) -> Result<(), SandboxError> {
    const FORBIDDEN_ARG_KEYS: &[&str] = &[
        "principal",
        "principal_id",
        "actor",
        "actor_principal_id",
        "owner_principal_id",
        "writable",
        "oauth_scopes",
        "authority_status",
        "bypass_acl",
    ];
    if let Some(obj) = args.as_object() {
        for key in FORBIDDEN_ARG_KEYS {
            if obj.contains_key(*key) {
                return Err(SandboxError::HostCallRejected(format!(
                    "ACTOR_OVERRIDE_FORBIDDEN: guest args cannot specify `{key}`"
                )));
            }
        }
        // Reject unsupported domains such as custody/phoenix immediately
        if let Some(dom) = obj.get("domain").and_then(Value::as_str) {
            if matches!(dom, "custody" | "phoenix" | "custody-v01" | "custody-v02") {
                return Err(SandboxError::HostCallRejected(
                    "RESOURCE_UNAVAILABLE_OR_DENIED".into(),
                ));
            }
        }
    }
    Ok(())
}

/// Redact filesystem paths, sqlite errors, or internal tokens before returning an error string to guest JS.
pub fn sanitize_error_for_guest(raw: &str) -> String {
    let lower = raw.to_ascii_lowercase();
    if lower.contains("resource_unavailable_or_denied") || lower.contains("permission") || lower.contains("denied") {
        return "RESOURCE_UNAVAILABLE_OR_DENIED".into();
    }
    if lower.contains("generation_stale") {
        return "GENERATION_STALE".into();
    }
    if lower.contains("range_out_of_bounds") {
        return "RANGE_OUT_OF_BOUNDS".into();
    }
    if lower.contains("handle_expired") {
        return "HANDLE_EXPIRED".into();
    }
    if lower.contains("actor_override_forbidden") {
        return "ACTOR_OVERRIDE_FORBIDDEN".into();
    }
    if lower.contains("c:\\") || lower.contains("d:\\") || lower.contains(".sqlite") || lower.contains("token") {
        return "NATIVE_RESOURCE_ERROR".into();
    }
    raw.chars().take(180).collect()
}
