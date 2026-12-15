use anyhow::{ensure, Context, Result};
use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};
use std::fs;
use std::path::{Path, PathBuf};

#[derive(Clone, Debug, Deserialize, Serialize)]
pub struct FinalExecutionLock {
    pub schema: String,
    pub status: String,
    pub protocol_sha256: String,
    pub source_manifest_sha256: String,
    pub executable_sha256: String,
    pub track1_input_sha256: String,
    pub track2_input_sha256: String,
    pub role_isolation_receipt_sha256: String,
    pub forecast_custody_receipt_sha256: String,
    pub preflight_receipt_sha256: String,
    pub private_output_root: String,
    pub scientist_2_concurrence: bool,
    pub prospective_inputs_opened_before_release: bool,
    pub forecast_bodies_synthesized_or_modified: bool,
}

#[derive(Clone, Debug, Deserialize, Serialize)]
pub struct ReleaseGrant {
    pub schema: String,
    pub grant_id: String,
    pub explicit_owner_go: bool,
    pub dual_scientist_concurrence: bool,
    pub protocol_sha256: String,
    pub source_manifest_sha256: String,
    pub executable_sha256: String,
    pub track1_input_sha256: String,
    pub track2_input_sha256: String,
    pub role_isolation_receipt_sha256: String,
    pub forecast_custody_receipt_sha256: String,
    pub preflight_receipt_sha256: String,
    pub private_output_root: String,
}

#[derive(Clone, Debug, Serialize)]
pub struct GateReceipt {
    pub schema: &'static str,
    pub disposition: &'static str,
    pub grant_id: String,
    pub exact_bindings_verified: bool,
    pub source_files_verified: usize,
    pub private_root_binding_verified: bool,
    pub role_isolation_receipt_verified: bool,
    pub prospective_bytes_opened: bool,
    pub binary_sha256: String,
}

#[derive(Clone, Debug, Deserialize, Serialize)]
pub struct SourceManifest {
    pub schema: String,
    pub repository_root: String,
    pub files: Vec<SourceFileBinding>,
}

#[derive(Clone, Debug, Deserialize, Serialize)]
pub struct SourceFileBinding {
    pub path: String,
    pub sha256: String,
}

pub fn sha256(bytes: &[u8]) -> String {
    format!("{:x}", Sha256::digest(bytes))
}

pub fn sha256_file(path: &Path) -> Result<String> {
    let bytes =
        fs::read(path).with_context(|| format!("read hash-bound file {}", path.display()))?;
    Ok(sha256(&bytes))
}

fn verify_source_manifest(path: &Path, expected_manifest_sha256: &str) -> Result<usize> {
    let bytes =
        fs::read(path).with_context(|| format!("read source manifest {}", path.display()))?;
    ensure!(bytes.len() <= 1024 * 1024, "SOURCE_MANIFEST_TOO_LARGE");
    ensure!(
        sha256(&bytes).eq_ignore_ascii_case(expected_manifest_sha256),
        "BOUND_ARTIFACT_HASH_MISMATCH:source_manifest"
    );
    let manifest: SourceManifest = serde_json::from_slice(&bytes)?;
    ensure!(
        manifest.schema == "genesis_gen.gen04_source_manifest/v1",
        "SOURCE_MANIFEST_SCHEMA_MISMATCH"
    );
    ensure!(!manifest.files.is_empty(), "SOURCE_MANIFEST_EMPTY");
    let root = PathBuf::from(&manifest.repository_root)
        .canonicalize()
        .context("canonicalize source repository root")?;
    let mut paths = std::collections::BTreeSet::new();
    for entry in &manifest.files {
        ensure!(!entry.path.trim().is_empty(), "SOURCE_MANIFEST_EMPTY_PATH");
        ensure!(
            valid_digest(&entry.sha256),
            "SOURCE_MANIFEST_INVALID_DIGEST:{}",
            entry.path
        );
        let relative = Path::new(&entry.path);
        ensure!(
            !relative.is_absolute(),
            "SOURCE_MANIFEST_PATH_NOT_RELATIVE:{}",
            entry.path
        );
        ensure!(
            relative.components().all(|component| matches!(
                component,
                std::path::Component::Normal(_) | std::path::Component::CurDir
            )),
            "SOURCE_MANIFEST_INVALID_PATH_COMPONENT:{}",
            entry.path
        );
        let resolved = root
            .join(relative)
            .canonicalize()
            .with_context(|| format!("canonicalize manifest source {}", entry.path))?;
        ensure!(
            resolved.starts_with(&root),
            "SOURCE_MANIFEST_PATH_ESCAPES_ROOT:{}",
            entry.path
        );
        ensure!(
            resolved.is_file(),
            "SOURCE_MANIFEST_ENTRY_NOT_FILE:{}",
            entry.path
        );
        ensure!(
            paths.insert(resolved.clone()),
            "SOURCE_MANIFEST_DUPLICATE_RESOLVED_PATH:{}",
            entry.path
        );
        ensure!(
            fs::metadata(&resolved)?.len() <= 64 * 1024 * 1024,
            "SOURCE_MANIFEST_FILE_TOO_LARGE:{}",
            entry.path
        );
        let actual = sha256_file(&resolved)?;
        ensure!(
            actual.eq_ignore_ascii_case(&entry.sha256),
            "SOURCE_FILE_HASH_MISMATCH:{}",
            entry.path
        );
    }
    Ok(manifest.files.len())
}

fn valid_digest(s: &str) -> bool {
    s.len() == 64 && s.bytes().all(|b| b.is_ascii_hexdigit())
}

fn canonical_private_root(path: &str, label: &str) -> Result<PathBuf> {
    ensure!(
        !path.trim().is_empty(),
        "PRIVATE_ROOT_BINDING_MISSING:{label}"
    );
    let input = Path::new(path);
    ensure!(input.is_absolute(), "PRIVATE_ROOT_NOT_ABSOLUTE:{label}");
    let root = input
        .canonicalize()
        .with_context(|| format!("canonicalize private root {label}"))?;
    ensure!(root.is_dir(), "PRIVATE_ROOT_NOT_A_DIRECTORY:{label}");
    Ok(root)
}

fn ensure_same(label: &str, locked: &str, granted: &str) -> Result<()> {
    ensure!(valid_digest(locked), "INVALID_LOCK_DIGEST:{label}");
    ensure!(valid_digest(granted), "INVALID_GRANT_DIGEST:{label}");
    ensure!(
        locked.eq_ignore_ascii_case(granted),
        "LOCK_GRANT_DIGEST_MISMATCH:{label}"
    );
    Ok(())
}

/// Verifies authority documents and non-prospective artifacts before any evaluation input is read.
pub fn authorize_before_input_read(
    lock_path: &Path,
    grant_path: &Path,
    protocol_path: &Path,
    source_manifest_path: &Path,
    role_isolation_receipt_path: &Path,
    forecast_receipt_path: &Path,
    preflight_receipt_path: &Path,
) -> Result<(FinalExecutionLock, ReleaseGrant, GateReceipt)> {
    let lock: FinalExecutionLock = serde_json::from_slice(
        &fs::read(lock_path).with_context(|| format!("read final lock {}", lock_path.display()))?,
    )?;
    let grant: ReleaseGrant = serde_json::from_slice(
        &fs::read(grant_path)
            .with_context(|| format!("read Owner release grant {}", grant_path.display()))?,
    )?;
    ensure!(
        lock.schema == "genesis_gen.gen04_ai_track2_final_lock/v1",
        "FINAL_LOCK_SCHEMA_MISMATCH"
    );
    ensure!(
        lock.status == "READY_FOR_RELEASE",
        "FINAL_LOCK_NOT_RELEASE_READY"
    );
    ensure!(
        grant.schema == "genesis_gen.owner_ai_track2_release_grant/v1",
        "RELEASE_GRANT_SCHEMA_MISMATCH"
    );
    ensure!(!grant.grant_id.trim().is_empty(), "EMPTY_RELEASE_GRANT_ID");
    ensure!(grant.explicit_owner_go, "OWNER_GO_NOT_PRESENT");
    ensure!(
        grant.dual_scientist_concurrence && lock.scientist_2_concurrence,
        "DUAL_SCIENTIST_CONCURRENCE_MISSING"
    );
    ensure!(
        !lock.prospective_inputs_opened_before_release,
        "PRE_RELEASE_INPUT_OPEN_ASSERTION_FALSE"
    );
    ensure!(
        !lock.forecast_bodies_synthesized_or_modified,
        "FORECAST_CUSTODY_INVARIANT_FALSE"
    );
    let locked_private_root = canonical_private_root(&lock.private_output_root, "lock")?;
    let granted_private_root = canonical_private_root(&grant.private_output_root, "grant")?;
    ensure!(
        locked_private_root == granted_private_root,
        "LOCK_GRANT_PRIVATE_ROOT_MISMATCH"
    );

    for (label, a, b) in [
        (
            "protocol",
            lock.protocol_sha256.as_str(),
            grant.protocol_sha256.as_str(),
        ),
        (
            "source_manifest",
            lock.source_manifest_sha256.as_str(),
            grant.source_manifest_sha256.as_str(),
        ),
        (
            "executable",
            lock.executable_sha256.as_str(),
            grant.executable_sha256.as_str(),
        ),
        (
            "track1",
            lock.track1_input_sha256.as_str(),
            grant.track1_input_sha256.as_str(),
        ),
        (
            "track2",
            lock.track2_input_sha256.as_str(),
            grant.track2_input_sha256.as_str(),
        ),
        (
            "role_isolation_receipt",
            lock.role_isolation_receipt_sha256.as_str(),
            grant.role_isolation_receipt_sha256.as_str(),
        ),
        (
            "forecast_receipt",
            lock.forecast_custody_receipt_sha256.as_str(),
            grant.forecast_custody_receipt_sha256.as_str(),
        ),
        (
            "preflight_receipt",
            lock.preflight_receipt_sha256.as_str(),
            grant.preflight_receipt_sha256.as_str(),
        ),
    ] {
        ensure_same(label, a, b)?;
    }

    for (name, path, expected) in [
        ("protocol", protocol_path, lock.protocol_sha256.as_str()),
        (
            "role_isolation_receipt",
            role_isolation_receipt_path,
            lock.role_isolation_receipt_sha256.as_str(),
        ),
        (
            "forecast_receipt",
            forecast_receipt_path,
            lock.forecast_custody_receipt_sha256.as_str(),
        ),
        (
            "preflight_receipt",
            preflight_receipt_path,
            lock.preflight_receipt_sha256.as_str(),
        ),
    ] {
        let actual = sha256_file(path)?;
        ensure!(
            actual.eq_ignore_ascii_case(expected),
            "BOUND_ARTIFACT_HASH_MISMATCH:{name}"
        );
    }
    let source_files_verified =
        verify_source_manifest(source_manifest_path, &lock.source_manifest_sha256)?;
    let exe = std::env::current_exe().context("resolve current executable")?;
    let executable_sha256 = sha256_file(&exe)?;
    ensure!(
        executable_sha256.eq_ignore_ascii_case(&lock.executable_sha256),
        "BOUND_EXECUTABLE_HASH_MISMATCH"
    );

    Ok((
        lock,
        grant.clone(),
        GateReceipt {
            schema: "genesis_gen.gen04_release_gate_receipt/v1",
            disposition: "AUTHORIZED_EXACT_BINDINGS_VERIFIED_INPUTS_NOT_YET_OPENED",
            grant_id: grant.grant_id,
            exact_bindings_verified: true,
            source_files_verified,
            private_root_binding_verified: true,
            role_isolation_receipt_verified: true,
            prospective_bytes_opened: false,
            binary_sha256: executable_sha256,
        },
    ))
}

/// Must be called only after `authorize_before_input_read` succeeds.
pub fn read_bound_input(path: &Path, expected_sha256: &str) -> Result<Vec<u8>> {
    ensure!(valid_digest(expected_sha256), "INVALID_INPUT_DIGEST");
    let bytes =
        fs::read(path).with_context(|| format!("read authorized input {}", path.display()))?;
    ensure!(
        sha256(&bytes).eq_ignore_ascii_case(expected_sha256),
        "PROSPECTIVE_INPUT_HASH_MISMATCH"
    );
    Ok(bytes)
}

pub fn validate_private_output(path: &Path, grant: &ReleaseGrant) -> Result<PathBuf> {
    validate_private_output_under_root(path, Path::new(&grant.private_output_root))
}

pub fn validate_private_output_under_root(path: &Path, root: &Path) -> Result<PathBuf> {
    ensure!(root.is_absolute(), "PRIVATE_OUTPUT_ROOT_NOT_ABSOLUTE");
    ensure!(path.is_absolute(), "PRIVATE_OUTPUT_PATH_NOT_ABSOLUTE");
    let root = canonical_private_root(&root.to_string_lossy(), "output")?;
    let parent = path.parent().context("output path has no parent")?;
    let parent = parent
        .canonicalize()
        .context("canonicalize output parent")?;
    ensure!(
        parent.starts_with(&root),
        "OUTPUT_OUTSIDE_PRIVATE_CUSTODY_ROOT"
    );
    ensure!(!path.exists(), "OUTPUT_ALREADY_EXISTS_REFUSE_OVERWRITE");
    Ok(path.to_path_buf())
}

pub fn validate_private_input_under_root(path: &Path, root: &Path) -> Result<PathBuf> {
    ensure!(root.is_absolute(), "PRIVATE_INPUT_ROOT_NOT_ABSOLUTE");
    let root = canonical_private_root(&root.to_string_lossy(), "input")?;
    ensure!(path.is_absolute(), "PRIVATE_INPUT_PATH_NOT_ABSOLUTE");
    let path = path.canonicalize().context("canonicalize private input")?;
    ensure!(
        path.starts_with(&root),
        "INPUT_OUTSIDE_PRIVATE_CUSTODY_ROOT"
    );
    ensure!(path.is_file(), "PRIVATE_INPUT_NOT_A_FILE");
    Ok(path)
}

#[cfg(test)]
mod tests {
    use super::*;

    struct GateFixture {
        dir: PathBuf,
        lock_path: PathBuf,
        grant_path: PathBuf,
        protocol_path: PathBuf,
        manifest_path: PathBuf,
        role_receipt_path: PathBuf,
        forecast_path: PathBuf,
        preflight_path: PathBuf,
        source_path: PathBuf,
        lock: FinalExecutionLock,
        grant: ReleaseGrant,
    }

    impl GateFixture {
        fn new() -> Self {
            let nonce = std::time::SystemTime::now()
                .duration_since(std::time::UNIX_EPOCH)
                .unwrap()
                .as_nanos();
            let dir = std::env::temp_dir().join(format!(
                "genesis-valid-gate-test-{}-{nonce}",
                std::process::id()
            ));
            std::fs::create_dir_all(&dir).unwrap();
            let private_root = dir.join("private");
            std::fs::create_dir(&private_root).unwrap();
            let protocol_path = dir.join("protocol.md");
            let role_receipt_path = dir.join("role-isolation-receipt.json");
            let forecast_path = dir.join("forecast-receipt.json");
            let preflight_path = dir.join("preflight.json");
            let source_path = dir.join("source.rs");
            std::fs::write(&protocol_path, b"frozen protocol\n").unwrap();
            std::fs::write(&role_receipt_path, b"synthetic role isolation receipt\n").unwrap();
            std::fs::write(&forecast_path, b"custody receipt\n").unwrap();
            std::fs::write(&preflight_path, b"preflight receipt\n").unwrap();
            std::fs::write(&source_path, b"pub fn frozen() {}\n").unwrap();
            let manifest = SourceManifest {
                schema: "genesis_gen.gen04_source_manifest/v1".into(),
                repository_root: dir.to_string_lossy().into_owned(),
                files: vec![SourceFileBinding {
                    path: "source.rs".into(),
                    sha256: sha256_file(&source_path).unwrap(),
                }],
            };
            let manifest_path = dir.join("source-manifest.json");
            let manifest_bytes = serde_json::to_vec(&manifest).unwrap();
            std::fs::write(&manifest_path, &manifest_bytes).unwrap();
            let current_exe = std::env::current_exe().unwrap();
            let lock = FinalExecutionLock {
                schema: "genesis_gen.gen04_ai_track2_final_lock/v1".into(),
                status: "READY_FOR_RELEASE".into(),
                protocol_sha256: sha256_file(&protocol_path).unwrap(),
                source_manifest_sha256: sha256(&manifest_bytes),
                executable_sha256: sha256_file(&current_exe).unwrap(),
                track1_input_sha256: "11".repeat(32),
                track2_input_sha256: "22".repeat(32),
                role_isolation_receipt_sha256: sha256_file(&role_receipt_path).unwrap(),
                forecast_custody_receipt_sha256: sha256_file(&forecast_path).unwrap(),
                preflight_receipt_sha256: sha256_file(&preflight_path).unwrap(),
                private_output_root: private_root.to_string_lossy().into_owned(),
                scientist_2_concurrence: true,
                prospective_inputs_opened_before_release: false,
                forecast_bodies_synthesized_or_modified: false,
            };
            let grant = ReleaseGrant {
                schema: "genesis_gen.owner_ai_track2_release_grant/v1".into(),
                grant_id: "synthetic-unit-test-grant".into(),
                explicit_owner_go: true,
                dual_scientist_concurrence: true,
                protocol_sha256: lock.protocol_sha256.clone(),
                source_manifest_sha256: lock.source_manifest_sha256.clone(),
                executable_sha256: lock.executable_sha256.clone(),
                track1_input_sha256: lock.track1_input_sha256.clone(),
                track2_input_sha256: lock.track2_input_sha256.clone(),
                role_isolation_receipt_sha256: lock.role_isolation_receipt_sha256.clone(),
                forecast_custody_receipt_sha256: lock.forecast_custody_receipt_sha256.clone(),
                preflight_receipt_sha256: lock.preflight_receipt_sha256.clone(),
                private_output_root: lock.private_output_root.clone(),
            };
            let fixture = Self {
                lock_path: dir.join("lock.json"),
                grant_path: dir.join("grant.json"),
                protocol_path,
                manifest_path,
                role_receipt_path,
                forecast_path,
                preflight_path,
                source_path,
                dir,
                lock,
                grant,
            };
            fixture.write_authority();
            fixture
        }

        fn write_authority(&self) {
            std::fs::write(&self.lock_path, serde_json::to_vec(&self.lock).unwrap()).unwrap();
            std::fs::write(&self.grant_path, serde_json::to_vec(&self.grant).unwrap()).unwrap();
        }

        fn authorize(&self) -> Result<(FinalExecutionLock, ReleaseGrant, GateReceipt)> {
            authorize_before_input_read(
                &self.lock_path,
                &self.grant_path,
                &self.protocol_path,
                &self.manifest_path,
                &self.role_receipt_path,
                &self.forecast_path,
                &self.preflight_path,
            )
        }
    }

    impl Drop for GateFixture {
        fn drop(&mut self) {
            let _ = std::fs::remove_dir_all(&self.dir);
        }
    }

    #[test]
    fn digest_comparison_is_case_insensitive_but_exact() {
        let lower = "ab".repeat(32);
        let upper = lower.to_ascii_uppercase();
        assert!(ensure_same("test", &lower, &upper).is_ok());
        assert!(ensure_same("test", &lower, &"cd".repeat(32)).is_err());
        assert!(ensure_same("test", "not-a-digest", &upper).is_err());
    }

    #[test]
    fn preparation_lock_fails_before_any_bound_artifact_or_input_read() {
        let nonce = std::time::SystemTime::now()
            .duration_since(std::time::UNIX_EPOCH)
            .unwrap()
            .as_nanos();
        let dir =
            std::env::temp_dir().join(format!("genesis-gate-test-{}-{nonce}", std::process::id()));
        std::fs::create_dir(&dir).unwrap();
        let lock_path = dir.join("lock.json");
        let grant_path = dir.join("grant.json");
        std::fs::write(&lock_path, br#"{"schema":"genesis_gen.gen04_ai_track2_final_lock/v1","status":"PREPARATION_ONLY","protocol_sha256":"","source_manifest_sha256":"","executable_sha256":"","track1_input_sha256":"","track2_input_sha256":"","role_isolation_receipt_sha256":"","forecast_custody_receipt_sha256":"","preflight_receipt_sha256":"","private_output_root":"","scientist_2_concurrence":false,"prospective_inputs_opened_before_release":false,"forecast_bodies_synthesized_or_modified":false}"#).unwrap();
        std::fs::write(&grant_path, br#"{"schema":"genesis_gen.owner_ai_track2_release_grant/v1","grant_id":"","explicit_owner_go":false,"dual_scientist_concurrence":false,"protocol_sha256":"","source_manifest_sha256":"","executable_sha256":"","track1_input_sha256":"","track2_input_sha256":"","role_isolation_receipt_sha256":"","forecast_custody_receipt_sha256":"","preflight_receipt_sha256":"","private_output_root":""}"#).unwrap();
        let absent = dir.join("must-not-open.json");
        let error = authorize_before_input_read(
            &lock_path,
            &grant_path,
            &absent,
            &absent,
            &absent,
            &absent,
            &absent,
        )
        .unwrap_err();
        assert!(error.to_string().contains("FINAL_LOCK_NOT_RELEASE_READY"));
        assert!(!absent.exists());
        std::fs::remove_dir_all(dir).unwrap();
    }

    #[test]
    fn missing_or_mismatched_release_grant_fails_before_bound_artifacts() {
        let mut fixture = GateFixture::new();
        std::fs::remove_file(&fixture.grant_path).unwrap();
        let missing = fixture.authorize().unwrap_err().to_string();
        assert!(missing.contains("read Owner release grant"));

        fixture.lock.protocol_sha256.clear();
        fixture.write_authority();
        let missing_binding = fixture.authorize().unwrap_err().to_string();
        assert!(missing_binding.contains("INVALID_LOCK_DIGEST:protocol"));

        fixture.lock.protocol_sha256 = "33".repeat(32);
        fixture.grant.protocol_sha256 = "ff".repeat(32);
        fixture.write_authority();
        let mismatch = fixture.authorize().unwrap_err().to_string();
        assert!(mismatch.contains("LOCK_GRANT_DIGEST_MISMATCH:protocol"));
    }

    #[test]
    fn mismatched_bound_artifacts_and_source_files_fail_closed() {
        let fixture = GateFixture::new();
        std::fs::write(&fixture.protocol_path, b"changed protocol\n").unwrap();
        assert!(fixture
            .authorize()
            .unwrap_err()
            .to_string()
            .contains("BOUND_ARTIFACT_HASH_MISMATCH:protocol"));

        let fixture = GateFixture::new();
        std::fs::write(&fixture.role_receipt_path, b"changed role receipt\n").unwrap();
        assert!(fixture
            .authorize()
            .unwrap_err()
            .to_string()
            .contains("BOUND_ARTIFACT_HASH_MISMATCH:role_isolation_receipt"));

        let fixture = GateFixture::new();
        std::fs::write(&fixture.source_path, b"changed source\n").unwrap();
        assert!(fixture
            .authorize()
            .unwrap_err()
            .to_string()
            .contains("SOURCE_FILE_HASH_MISMATCH:source.rs"));
    }

    #[test]
    fn role_isolation_receipt_hash_must_match_in_both_lock_and_grant() {
        let mut fixture = GateFixture::new();
        fixture.grant.role_isolation_receipt_sha256 = "ff".repeat(32);
        fixture.write_authority();
        assert!(fixture
            .authorize()
            .unwrap_err()
            .to_string()
            .contains("LOCK_GRANT_DIGEST_MISMATCH:role_isolation_receipt"));
    }

    #[test]
    fn lock_and_grant_must_bind_the_same_private_root() {
        let mut fixture = GateFixture::new();
        let other_root = fixture.dir.join("other-private");
        std::fs::create_dir(&other_root).unwrap();
        fixture.grant.private_output_root = other_root.to_string_lossy().into_owned();
        fixture.write_authority();
        assert!(fixture
            .authorize()
            .unwrap_err()
            .to_string()
            .contains("LOCK_GRANT_PRIVATE_ROOT_MISMATCH"));

        fixture.grant.private_output_root.clear();
        fixture.write_authority();
        assert!(fixture
            .authorize()
            .unwrap_err()
            .to_string()
            .contains("PRIVATE_ROOT_BINDING_MISSING:grant"));
    }

    #[test]
    fn private_paths_must_be_absolute_inside_the_bound_root_and_create_new() {
        let fixture = GateFixture::new();
        let root = PathBuf::from(&fixture.lock.private_output_root);
        let inside = root.join("receipt.json");
        assert_eq!(
            validate_private_output_under_root(&inside, &root).unwrap(),
            inside
        );
        assert!(
            validate_private_output_under_root(Path::new("relative.json"), &root)
                .unwrap_err()
                .to_string()
                .contains("PRIVATE_OUTPUT_PATH_NOT_ABSOLUTE")
        );
        let outside_dir = fixture.dir.join("outside");
        std::fs::create_dir(&outside_dir).unwrap();
        let outside = outside_dir.join("receipt.json");
        std::fs::write(&outside, b"outside").unwrap();
        assert!(validate_private_output_under_root(&outside, &root)
            .unwrap_err()
            .to_string()
            .contains("OUTPUT_OUTSIDE_PRIVATE_CUSTODY_ROOT"));
        std::fs::write(&inside, b"existing").unwrap();
        assert!(validate_private_output_under_root(&inside, &root)
            .unwrap_err()
            .to_string()
            .contains("OUTPUT_ALREADY_EXISTS_REFUSE_OVERWRITE"));

        let input = root.join("input.json");
        std::fs::write(&input, b"authorized fixture").unwrap();
        assert!(validate_private_input_under_root(&input, &root).is_ok());
        assert!(validate_private_input_under_root(&outside, &root)
            .unwrap_err()
            .to_string()
            .contains("INPUT_OUTSIDE_PRIVATE_CUSTODY_ROOT"));
    }

    #[test]
    fn source_manifest_verifies_exact_files_and_rejects_escape_paths() {
        let nonce = std::time::SystemTime::now()
            .duration_since(std::time::UNIX_EPOCH)
            .unwrap()
            .as_nanos();
        let root = std::env::temp_dir().join(format!("genesis-source-manifest-{nonce}"));
        std::fs::create_dir_all(root.join("src")).unwrap();
        let source = root.join("src/lib.rs");
        std::fs::write(&source, "pub fn frozen() {}\n").unwrap();
        let manifest = SourceManifest {
            schema: "genesis_gen.gen04_source_manifest/v1".into(),
            repository_root: root.to_string_lossy().into_owned(),
            files: vec![SourceFileBinding {
                path: "src/lib.rs".into(),
                sha256: sha256_file(&source).unwrap(),
            }],
        };
        let bytes = serde_json::to_vec(&manifest).unwrap();
        let manifest_path = root.join("manifest.json");
        std::fs::write(&manifest_path, &bytes).unwrap();
        assert_eq!(
            verify_source_manifest(&manifest_path, &sha256(&bytes)).unwrap(),
            1
        );

        let mut escaped = manifest;
        escaped.files[0].path = "../outside.rs".into();
        let escaped_bytes = serde_json::to_vec(&escaped).unwrap();
        std::fs::write(&manifest_path, &escaped_bytes).unwrap();
        assert!(
            verify_source_manifest(&manifest_path, &sha256(&escaped_bytes))
                .unwrap_err()
                .to_string()
                .contains("SOURCE_MANIFEST_INVALID_PATH_COMPONENT")
        );
        std::fs::remove_dir_all(root).unwrap();
    }
}
