use std::path::Path;
use std::process::Command;

use serde::{Deserialize, Serialize};

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct WorkspaceTargetInfo {
    pub name: String,
    pub kind: Vec<String>,
    pub src_path: String,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct WorkspacePackageInfo {
    pub name: String,
    pub version: String,
    pub edition: String,
    pub manifest_path: String,
    pub targets: Vec<WorkspaceTargetInfo>,
    pub dependencies: Vec<String>,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct RustWorkspaceMetadata {
    pub workspace_root: String,
    pub packages: Vec<WorkspacePackageInfo>,
}

/// Discovers Cargo workspace packages, targets, and dependencies strictly offline (`--no-deps --offline`).
pub fn discover_cargo_workspace(root: &Path) -> Option<RustWorkspaceMetadata> {
    let cargo_toml = root.join("Cargo.toml");
    if !cargo_toml.is_file() {
        return None;
    }
    let output = Command::new("cargo")
        .args([
            "metadata",
            "--no-deps",
            "--offline",
            "--format-version",
            "1",
            "--manifest-path",
        ])
        .arg(&cargo_toml)
        .output()
        .ok()?;
    if !output.status.success() {
        return None;
    }
    let val: serde_json::Value = serde_json::from_slice(&output.stdout).ok()?;
    let ws_root = val
        .get("workspace_root")
        .and_then(|v| v.as_str())
        .unwrap_or("")
        .to_owned();
    let pkgs = val.get("packages").and_then(|v| v.as_array())?;
    let mut packages = Vec::with_capacity(pkgs.len());
    for p in pkgs {
        let name = p.get("name").and_then(|v| v.as_str()).unwrap_or("").to_owned();
        let version = p.get("version").and_then(|v| v.as_str()).unwrap_or("").to_owned();
        let edition = p.get("edition").and_then(|v| v.as_str()).unwrap_or("2021").to_owned();
        let manifest_path = p
            .get("manifest_path")
            .and_then(|v| v.as_str())
            .unwrap_or("")
            .to_owned();
        let targets = p
            .get("targets")
            .and_then(|v| v.as_array())
            .map(|arr| {
                arr.iter()
                    .map(|t| WorkspaceTargetInfo {
                        name: t.get("name").and_then(|v| v.as_str()).unwrap_or("").to_owned(),
                        kind: t
                            .get("kind")
                            .and_then(|v| v.as_array())
                            .map(|ks| {
                                ks.iter()
                                    .filter_map(|k| k.as_str().map(ToOwned::to_owned))
                                    .collect()
                            })
                            .unwrap_or_default(),
                        src_path: t
                            .get("src_path")
                            .and_then(|v| v.as_str())
                            .unwrap_or("")
                            .to_owned(),
                    })
                    .collect()
            })
            .unwrap_or_default();
        let dependencies = p
            .get("dependencies")
            .and_then(|v| v.as_array())
            .map(|arr| {
                arr.iter()
                    .filter_map(|d| d.get("name").and_then(|v| v.as_str()).map(ToOwned::to_owned))
                    .collect()
            })
            .unwrap_or_default();
        packages.push(WorkspacePackageInfo {
            name,
            version,
            edition,
            manifest_path,
            targets,
            dependencies,
        });
    }
    Some(RustWorkspaceMetadata {
        workspace_root: ws_root,
        packages,
    })
}
