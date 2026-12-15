use foundry_contract::{Digest, WorktreeId};
use serde::{Deserialize, Serialize};

#[derive(Clone, Debug, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub struct ComputeEnvironmentKey {
    pub package_name: String,
    pub edition: String,
    pub features: Vec<String>,
    pub target_triple: String,
    pub cfg_flags: Vec<String>,
    pub python_env: String,
}

impl Default for ComputeEnvironmentKey {
    fn default() -> Self {
        Self {
            package_name: "default".into(),
            edition: "2024".into(),
            features: vec!["default".into()],
            target_triple: "x86_64-pc-windows-msvc".into(),
            cfg_flags: Vec::new(),
            python_env: "py3.13".into(),
        }
    }
}

impl ComputeEnvironmentKey {
    pub fn digest(&self) -> Digest {
        let mut h = blake3::Hasher::new();
        h.update(b"foundry-compute-env-v1\0");
        h.update(self.package_name.as_bytes());
        h.update(b"\0");
        h.update(self.edition.as_bytes());
        h.update(b"\0");
        for f in &self.features {
            h.update(f.as_bytes());
            h.update(b",");
        }
        h.update(b"\0");
        h.update(self.target_triple.as_bytes());
        h.update(b"\0");
        for c in &self.cfg_flags {
            h.update(c.as_bytes());
            h.update(b",");
        }
        h.update(b"\0");
        h.update(self.python_env.as_bytes());
        Digest(*h.finalize().as_bytes())
    }
}

#[derive(Clone, Debug, PartialEq, Eq, PartialOrd, Ord, Hash, Serialize, Deserialize)]
pub struct StableSymbolId(pub String);

pub fn derive_stable_symbol_id(
    worktree_id: &WorktreeId,
    env_digest: &Digest,
    file_path: &str,
    qualified_name: &str,
    kind_u16: u16,
    signature: &str,
) -> StableSymbolId {
    let mut h = blake3::Hasher::new();
    h.update(b"foundry-stable-sym-v1\0");
    h.update(worktree_id.0.as_bytes());
    h.update(b"\0");
    h.update(&env_digest.0);
    h.update(b"\0");
    h.update(file_path.as_bytes());
    h.update(b"\0");
    h.update(qualified_name.as_bytes());
    h.update(b"\0");
    h.update(&kind_u16.to_le_bytes());
    h.update(b"\0");
    h.update(signature.as_bytes());
    let hex = blake3::Hash::from_bytes(*h.finalize().as_bytes()).to_hex();
    StableSymbolId(format!("sym:{}", &hex[..20]))
}
