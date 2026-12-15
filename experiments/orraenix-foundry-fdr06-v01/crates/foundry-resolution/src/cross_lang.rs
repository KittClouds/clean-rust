use std::collections::HashMap;
use serde::{Deserialize, Serialize};

/// Verified build provenance binding an executable artifact name to a Cargo crate/CLI binary source.
#[derive(Clone, Debug, Default, Serialize, Deserialize)]
pub struct BuildProvenanceMap {
    /// Maps lowercase binary filename (e.g. `"orraenix-workspace.exe"`) -> crate/worktree name or path hint
    pub binary_to_crate: HashMap<String, String>,
}
