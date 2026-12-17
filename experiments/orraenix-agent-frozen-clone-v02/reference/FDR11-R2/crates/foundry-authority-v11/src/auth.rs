use std::collections::BTreeMap;
use std::fs;
use std::path::{Path, PathBuf};

use crate::governance::FoundryPrincipal;

fn mint_csprng_token_hex() -> Result<String, String> {
    let mut raw = [0u8; 32];
    getrandom::fill(&mut raw).map_err(|e| format!("getrandom failed: {e}"))?;
    let mut out = String::with_capacity(64);
    for b in raw {
        use std::fmt::Write;
        let _ = write!(out, "{b:02x}");
    }
    Ok(out)
}

fn constant_time_eq(a: &[u8], b: &[u8]) -> bool {
    if a.len() != b.len() {
        return false;
    }
    let mut diff = 0u8;
    for (&x, &y) in a.iter().zip(b.iter()) {
        diff |= x ^ y;
    }
    diff == 0
}

/// Cryptographic local-transport credential registry owned strictly by `foundry-host-v11`.
/// Per-principal bearer tokens are written to separate files under `<state_dir>/tokens/`
/// and NEVER placed in `foundry-endpoint.json`, so restricted clients cannot access owner tokens
/// and the host binds permissions exclusively from the verified token — never request metadata!
#[derive(Clone)]
pub struct HostTokenRegistry {
    tokens_dir: PathBuf,
    /// `(token_bytes, verified_principal)` — intentionally small fixed table for constant-time scan.
    entries: Vec<(String, FoundryPrincipal)>,
}

impl HostTokenRegistry {
    pub fn init_for_state_dir(state_dir: &Path) -> Result<Self, String> {
        let tokens_dir = state_dir.join("tokens");
        fs::create_dir_all(&tokens_dir).map_err(|e| format!("create tokens dir: {e}"))?;

        let roles = [
            FoundryPrincipal::DesktopOwner,
            FoundryPrincipal::LocalEngineeringAgent,
            FoundryPrincipal::RemoteScientificAgent,
            FoundryPrincipal::SpecializedLaboratory,
            FoundryPrincipal::CreativeAgent,
            FoundryPrincipal::DeniedAgent,
        ];

        let mut entries = Vec::with_capacity(roles.len());
        let mut by_role = BTreeMap::new();
        for role in roles {
            let tok = mint_csprng_token_hex()?;
            let p = tokens_dir.join(role.token_filename());
            let tmp = tokens_dir.join(format!("{}.tmp", role.token_filename()));
            fs::write(&tmp, format!("{tok}\n")).map_err(|e| format!("write token {}: {e}", p.display()))?;
            fs::rename(&tmp, &p).map_err(|e| format!("rename token {}: {e}", p.display()))?;
            by_role.insert(role, tok.clone());
            entries.push((tok, role));
        }

        Ok(Self { tokens_dir, entries })
    }

    pub fn tokens_dir(&self) -> &Path {
        &self.tokens_dir
    }

    /// Constant-time verification of a presented bearer token -> verified host-bound principal.
    pub fn verify_token(&self, presented: &str) -> Option<FoundryPrincipal> {
        let clean = presented.trim();
        if clean.is_empty() {
            return None;
        }
        let mut matched: Option<FoundryPrincipal> = None;
        for (tok, principal) in &self.entries {
            if constant_time_eq(clean.as_bytes(), tok.as_bytes()) {
                matched = Some(*principal);
            }
        }
        matched
    }
}
