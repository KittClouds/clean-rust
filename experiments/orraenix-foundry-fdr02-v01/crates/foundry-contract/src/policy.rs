use serde::{Deserialize, Serialize};

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum PrincipalTier {
    Owner,
    LocalEngineeringAgent,
    RemoteScientist,
    LabAgent,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum ScopePermission {
    Denied,
    MetadataOnly,
    ReadSource,
    ReadHistorical,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct ActorContext {
    pub principal_id: String,
    pub tier: PrincipalTier,
}

impl ActorContext {
    pub fn owner(id: impl Into<String>) -> Self {
        Self {
            principal_id: id.into(),
            tier: PrincipalTier::Owner,
        }
    }
}

/// Default exclusion rules protecting credentials, model weights, build targets, and caches.
#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct ExclusionPolicy {
    pub max_file_bytes: u64,
    pub excluded_dir_names: Vec<String>,
    pub excluded_extensions: Vec<String>,
    pub sensitive_filenames: Vec<String>,
    pub follow_junctions: bool,
}

impl Default for ExclusionPolicy {
    fn default() -> Self {
        Self {
            max_file_bytes: 2 * 1024 * 1024,
            excluded_dir_names: vec![
                ".git", "target", "node_modules", "__pycache__", ".pytest_cache",
                ".mypy_cache", ".ruff_cache", ".venv", "venv", ".cargo", "secrets",
                ".vscode", ".idea", "obj", "bin", "hf-cache", "hf-cache-localdir",
                "hf-models", "pip-cache", "phoenix-models", "phoenix-bin", "phoenix-data",
                "orraenix-data", "kammi-preservation", "site-packages", "vendor",
            ]
            .into_iter()
            .map(str::to_owned)
            .collect(),
            excluded_extensions: vec![
                ".onnx", ".gguf", ".safetensors", ".pt", ".pth", ".bin", ".exe", ".dll",
                ".lib", ".pdb", ".rlib", ".rmeta", ".pyd", ".so", ".dylib", ".zip", ".7z",
                ".tar", ".gz", ".xz", ".sqlite", ".db", ".db-wal", ".wav", ".mp3", ".ogg",
                ".png", ".jpg", ".jpeg", ".webp", ".gif", ".ico", ".pdf", ".woff2",
                ".token", ".pem", ".key", ".dpapi", ".pfx", ".p12",
            ]
            .into_iter()
            .map(str::to_owned)
            .collect(),
            sensitive_filenames: vec![
                ".env", "local-owner.json", "worker.token", "antigravity.token",
                "custody.token", "scorer.token", "reader.token",
            ]
            .into_iter()
            .map(str::to_owned)
            .collect(),
            follow_junctions: false,
        }
    }
}

impl ExclusionPolicy {
    pub fn is_dir_excluded(&self, dir_name: &str) -> bool {
        let low = dir_name.to_ascii_lowercase();
        if low.ends_with("-target")
            || low.contains("-target-")
            || low.starts_with("backups-pre-")
        {
            return true;
        }
        self.excluded_dir_names.iter().any(|d| d.eq_ignore_ascii_case(&low))
    }

    pub fn is_file_excluded(&self, file_name: &str, size_bytes: u64) -> Option<&'static str> {
        let low = file_name.to_ascii_lowercase();
        if low.starts_with(".env.") || low.starts_with("owner-hello") {
            return Some("sensitive_filename_prefix");
        }
        if low.contains("secret") || low.contains("credential") || low.contains("private_key") {
            return Some("sensitive_keyword");
        }
        if self.sensitive_filenames.iter().any(|s| s.eq_ignore_ascii_case(&low)) {
            return Some("sensitive_filename");
        }
        if let Some((_, ext)) = low.rsplit_once('.') {
            let dot_ext = format!(".{ext}");
            if matches!(
                dot_ext.as_str(),
                ".token" | ".pem" | ".key" | ".dpapi" | ".pfx" | ".p12"
            ) {
                return Some("sensitive_extension");
            }
            if self.excluded_extensions.iter().any(|e| e == &dot_ext) {
                return Some("excluded_binary_or_media");
            }
        }
        if size_bytes > self.max_file_bytes {
            return Some("exceeds_max_file_bytes");
        }
        None
    }
}
