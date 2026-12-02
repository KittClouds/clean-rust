//! B10 publication and recovery qualification on tiny synthetic products.
//!
//! This experiment binds receipts to THE COMPLETE Enoch.txt by its hash, but
//! deliberately never parses or writes the source text or its derived data.
//! The synthetic product files exist only in a temporary directory removed
//! before a successful receipt is written.

use anyhow::{bail, ensure, Context, Result};
use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};
use std::{
    fs::{self, File, OpenOptions},
    io::{Read, Write},
    path::{Path, PathBuf},
    time::{Instant, SystemTime, UNIX_EPOCH},
};

const SOURCE_DEFAULT: &str = r"D:\phoenix-forge-enoch-bench-20261128\THE COMPLETE Enoch.txt";
const SOURCE_ID: &str = "complete-enoch-bench-20261128";
const SCHEMA: u32 = 1;
const PRODUCT_A: &[u8] = b"synthetic-lane-a-product-v1";
const PRODUCT_B: &[u8] = b"synthetic-lane-b-product-v1";

#[derive(Clone, Debug, Deserialize, Eq, PartialEq, Serialize)]
struct ArtifactManifest {
    name: String,
    bytes: u64,
    sha256: String,
}

#[derive(Clone, Debug, Deserialize, Eq, PartialEq, Serialize)]
struct GenerationManifest {
    schema: u32,
    generation_id: String,
    source_id: String,
    source_sha256: String,
    complete: bool,
    artifacts: Vec<ArtifactManifest>,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
enum StageOutcome {
    Created,
    Reused,
}

struct Publisher {
    root: PathBuf,
}

impl Publisher {
    fn open(root: impl Into<PathBuf>) -> Result<Self> {
        let publisher = Self { root: root.into() };
        fs::create_dir_all(publisher.root.join("generations"))?;
        if publisher.root.join("CURRENT").is_file() {
            publisher
                .active_generation()?
                .context("CURRENT exists without a valid generation")?;
        }
        Ok(publisher)
    }

    fn stage_artifact(
        &self,
        generation_id: &str,
        name: &str,
        bytes: &[u8],
    ) -> Result<StageOutcome> {
        validate_component(generation_id)?;
        validate_component(name)?;
        let directory = self.generation_dir(generation_id);
        fs::create_dir_all(&directory)?;
        let destination = directory.join(format!("{name}.bin"));
        let expected = sha256(bytes);
        if destination.is_file() {
            let existing = fs::read(&destination)?;
            ensure!(
                sha256(&existing) == expected,
                "staged artifact {name} has conflicting bytes"
            );
            return Ok(StageOutcome::Reused);
        }
        write_new_synced(&destination, bytes)?;
        Ok(StageOutcome::Created)
    }

    fn stage_manifest(&self, manifest: &GenerationManifest) -> Result<StageOutcome> {
        ensure!(
            manifest.schema == SCHEMA,
            "unsupported generation manifest schema"
        );
        ensure!(
            manifest.complete,
            "refusing to stage an incomplete manifest"
        );
        validate_component(&manifest.generation_id)?;
        let expected = self.expected_manifest(manifest)?;
        let directory = self.generation_dir(&manifest.generation_id);
        fs::create_dir_all(&directory)?;
        let path = directory.join("manifest.json");
        if path.is_file() {
            let existing: GenerationManifest = serde_json::from_slice(&fs::read(&path)?)?;
            ensure!(
                existing == expected,
                "existing generation manifest conflicts with requested generation"
            );
            self.validate_generation(&manifest.generation_id)?;
            return Ok(StageOutcome::Reused);
        }
        self.validate_artifacts(&expected)?;
        let bytes = serde_json::to_vec_pretty(&expected)?;
        write_new_synced(&path, &bytes)?;
        Ok(StageOutcome::Created)
    }

    fn publish(&self, generation_id: &str) -> Result<bool> {
        validate_component(generation_id)?;
        self.validate_generation(generation_id)?;
        if self.active_generation()?.as_deref() == Some(generation_id) {
            return Ok(false);
        }
        atomic_replace(
            &self.root.join("CURRENT"),
            format!("{generation_id}\n").as_bytes(),
        )?;
        Ok(true)
    }

    fn active_generation(&self) -> Result<Option<String>> {
        let path = self.root.join("CURRENT");
        if !path.is_file() {
            return Ok(None);
        }
        let value = fs::read_to_string(path)?.trim().to_owned();
        validate_component(&value)?;
        self.validate_generation(&value)?;
        Ok(Some(value))
    }

    fn validate_generation(&self, generation_id: &str) -> Result<GenerationManifest> {
        validate_component(generation_id)?;
        let path = self.generation_dir(generation_id).join("manifest.json");
        let manifest: GenerationManifest = serde_json::from_slice(&fs::read(&path)?)?;
        ensure!(manifest.schema == SCHEMA, "invalid generation schema");
        ensure!(manifest.complete, "generation is not marked complete");
        ensure!(
            manifest.generation_id == generation_id,
            "generation id mismatch"
        );
        self.validate_artifacts(&manifest)?;
        Ok(manifest)
    }

    fn expected_manifest(&self, manifest: &GenerationManifest) -> Result<GenerationManifest> {
        let mut artifacts = manifest.artifacts.clone();
        artifacts.sort_by(|left, right| left.name.cmp(&right.name));
        ensure!(
            !artifacts.is_empty(),
            "generation must contain at least one artifact"
        );
        for pair in artifacts.windows(2) {
            ensure!(pair[0].name != pair[1].name, "duplicate artifact name");
        }
        Ok(GenerationManifest {
            artifacts,
            ..manifest.clone()
        })
    }

    fn validate_artifacts(&self, manifest: &GenerationManifest) -> Result<()> {
        let directory = self.generation_dir(&manifest.generation_id);
        for artifact in &manifest.artifacts {
            validate_component(&artifact.name)?;
            let bytes = fs::read(directory.join(format!("{}.bin", artifact.name)))
                .with_context(|| format!("missing artifact {}", artifact.name))?;
            ensure!(
                bytes.len() as u64 == artifact.bytes,
                "artifact {} byte count mismatch",
                artifact.name
            );
            ensure!(
                sha256(&bytes) == artifact.sha256,
                "artifact {} digest mismatch",
                artifact.name
            );
        }
        Ok(())
    }

    fn generation_dir(&self, generation_id: &str) -> PathBuf {
        self.root.join("generations").join(generation_id)
    }
}

fn manifest_for(generation_id: &str, source_sha256: &str) -> GenerationManifest {
    let mut artifacts = vec![
        artifact_record("lane-a", PRODUCT_A),
        artifact_record("lane-b", PRODUCT_B),
    ];
    artifacts.sort_by(|left, right| left.name.cmp(&right.name));
    GenerationManifest {
        schema: SCHEMA,
        generation_id: generation_id.to_owned(),
        source_id: SOURCE_ID.to_owned(),
        source_sha256: source_sha256.to_owned(),
        complete: true,
        artifacts,
    }
}

fn artifact_record(name: &str, bytes: &[u8]) -> ArtifactManifest {
    ArtifactManifest {
        name: name.to_owned(),
        bytes: bytes.len() as u64,
        sha256: sha256(bytes),
    }
}

fn validate_component(value: &str) -> Result<()> {
    ensure!(
        !value.is_empty()
            && value
                .bytes()
                .all(|byte| byte.is_ascii_alphanumeric() || byte == b'-' || byte == b'_'),
        "unsafe path component"
    );
    Ok(())
}

fn write_new_synced(destination: &Path, bytes: &[u8]) -> Result<()> {
    let temporary = temporary_path(destination);
    let result = (|| {
        let mut file = OpenOptions::new()
            .write(true)
            .create_new(true)
            .open(&temporary)?;
        file.write_all(bytes)?;
        file.sync_all()?;
        fs::rename(&temporary, destination)?;
        Ok(())
    })();
    if result.is_err() {
        let _ = fs::remove_file(&temporary);
    }
    result
}

fn atomic_replace(destination: &Path, bytes: &[u8]) -> Result<()> {
    let temporary = temporary_path(destination);
    let result = (|| {
        let mut file = OpenOptions::new()
            .write(true)
            .create_new(true)
            .open(&temporary)?;
        file.write_all(bytes)?;
        file.sync_all()?;
        replace_existing_or_new(destination, &temporary)?;
        Ok(())
    })();
    if result.is_err() {
        let _ = fs::remove_file(&temporary);
    }
    result
}

fn temporary_path(destination: &Path) -> PathBuf {
    let nonce = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .unwrap_or_default()
        .as_nanos();
    let name = destination
        .file_name()
        .and_then(|name| name.to_str())
        .unwrap_or("tmp");
    destination.with_file_name(format!(".{name}.{}.{}.tmp", std::process::id(), nonce))
}

#[cfg(windows)]
fn replace_existing_or_new(destination: &Path, replacement: &Path) -> Result<()> {
    use std::os::windows::ffi::OsStrExt;
    const MOVEFILE_REPLACE_EXISTING: u32 = 0x1;
    const MOVEFILE_WRITE_THROUGH: u32 = 0x8;
    #[link(name = "Kernel32")]
    extern "system" {
        fn MoveFileExW(existing: *const u16, new: *const u16, flags: u32) -> i32;
    }
    let from: Vec<u16> = replacement
        .as_os_str()
        .encode_wide()
        .chain(Some(0))
        .collect();
    let to: Vec<u16> = destination
        .as_os_str()
        .encode_wide()
        .chain(Some(0))
        .collect();
    // SAFETY: Both paths are valid, NUL-terminated UTF-16 buffers for this call.
    let succeeded = unsafe {
        MoveFileExW(
            from.as_ptr(),
            to.as_ptr(),
            MOVEFILE_REPLACE_EXISTING | MOVEFILE_WRITE_THROUGH,
        )
    };
    if succeeded == 0 {
        return Err(std::io::Error::last_os_error().into());
    }
    Ok(())
}

#[cfg(not(windows))]
fn replace_existing_or_new(destination: &Path, replacement: &Path) -> Result<()> {
    fs::rename(replacement, destination)?;
    Ok(())
}

struct TemporaryWorkspace(PathBuf);

impl TemporaryWorkspace {
    fn new(label: &str) -> Result<Self> {
        let nonce = SystemTime::now().duration_since(UNIX_EPOCH)?.as_nanos();
        let path = std::env::temp_dir().join(format!(
            "phoenix-forge-b10-{label}-{}-{nonce}",
            std::process::id()
        ));
        fs::create_dir_all(&path)?;
        Ok(Self(path))
    }
}

impl Drop for TemporaryWorkspace {
    fn drop(&mut self) {
        let _ = fs::remove_dir_all(&self.0);
    }
}

#[derive(Default)]
struct ScenarioMetrics {
    recovery_scenarios: usize,
    passed: usize,
    resumed_artifact_reuses: usize,
    manifest_reuses: usize,
    pointer_publications: usize,
    elapsed_ms: Vec<f64>,
}

fn run_scenarios(source_sha256: &str) -> Result<ScenarioMetrics> {
    let mut metrics = ScenarioMetrics::default();
    for boundary in [
        "empty-stage",
        "one-artifact",
        "all-artifacts",
        "manifest",
        "published",
    ] {
        let started = Instant::now();
        let temporary = TemporaryWorkspace::new(boundary)?;
        let store = Publisher::open(&temporary.0)?;
        let base = manifest_for("g0001", source_sha256);
        for (name, bytes) in [("lane-a", PRODUCT_A), ("lane-b", PRODUCT_B)] {
            store.stage_artifact("g0001", name, bytes)?;
        }
        store.stage_manifest(&base)?;
        store.publish("g0001")?;

        if boundary != "empty-stage" {
            store.stage_artifact("g0002", "lane-a", PRODUCT_A)?;
        }
        if matches!(boundary, "all-artifacts" | "manifest" | "published") {
            store.stage_artifact("g0002", "lane-b", PRODUCT_B)?;
        }
        if matches!(boundary, "manifest" | "published") {
            store.stage_manifest(&manifest_for("g0002", source_sha256))?;
        }
        if boundary == "published" {
            store.publish("g0002")?;
        }

        drop(store);
        let recovered = Publisher::open(&temporary.0)?;
        let expected_before_resume = if boundary == "published" {
            "g0002"
        } else {
            "g0001"
        };
        ensure!(
            recovered.active_generation()?.as_deref() == Some(expected_before_resume),
            "wrong active generation after {boundary} restart"
        );

        if boundary != "published" {
            let first = recovered.stage_artifact("g0002", "lane-a", PRODUCT_A)?;
            let second = recovered.stage_artifact("g0002", "lane-b", PRODUCT_B)?;
            metrics.resumed_artifact_reuses += usize::from(first == StageOutcome::Reused);
            metrics.resumed_artifact_reuses += usize::from(second == StageOutcome::Reused);
            let manifest = manifest_for("g0002", source_sha256);
            let manifest_outcome = recovered.stage_manifest(&manifest)?;
            metrics.manifest_reuses += usize::from(manifest_outcome == StageOutcome::Reused);
            metrics.pointer_publications += usize::from(recovered.publish("g0002")?);
        }
        let verified = Publisher::open(&temporary.0)?;
        ensure!(
            verified.active_generation()?.as_deref() == Some("g0002"),
            "recovered generation was not published after {boundary}"
        );
        metrics.recovery_scenarios += 1;
        metrics.passed += 1;
        metrics
            .elapsed_ms
            .push(started.elapsed().as_secs_f64() * 1_000.0);
        let temporary_path = temporary.0.clone();
        drop(verified);
        drop(temporary);
        ensure!(
            !temporary_path.exists(),
            "temporary fixture directory remained after scenario cleanup"
        );
    }
    Ok(metrics)
}

#[derive(Serialize)]
struct Receipt {
    receipt_id: &'static str,
    status: &'static str,
    source_id: &'static str,
    source_bytes: u64,
    source_sha256: String,
    source_reads: u32,
    corpus_scope: &'static str,
    parsed_source_or_products_persisted: bool,
    synthetic_product_bytes_per_generation: usize,
    fault_boundaries: Vec<&'static str>,
    scenarios: usize,
    scenarios_passed: usize,
    resumed_artifact_reuses: usize,
    manifest_reuses: usize,
    atomic_pointer_publications: usize,
    elapsed_ms: Vec<f64>,
    temporary_fixture_directories_removed: bool,
    qualification_limit: &'static str,
}

fn sha256(bytes: &[u8]) -> String {
    let digest = Sha256::digest(bytes);
    let mut result = String::with_capacity(64);
    for byte in digest {
        use std::fmt::Write as _;
        let _ = write!(result, "{byte:02x}");
    }
    result
}

fn sha256_file(path: &Path) -> Result<(u64, String)> {
    let mut file = File::open(path)?;
    let mut hasher = Sha256::new();
    let mut bytes = 0_u64;
    let mut buffer = [0_u8; 64 * 1024];
    loop {
        let read = file.read(&mut buffer)?;
        if read == 0 {
            break;
        }
        bytes += read as u64;
        hasher.update(&buffer[..read]);
    }
    let digest = hasher.finalize();
    let mut result = String::with_capacity(64);
    for byte in digest {
        use std::fmt::Write as _;
        let _ = write!(result, "{byte:02x}");
    }
    Ok((bytes, result))
}

fn run(source_path: &Path, receipt_path: &Path) -> Result<()> {
    let (source_bytes, source_sha256) =
        sha256_file(source_path).context("hash Enoch source (one streaming read)")?;
    let metrics = run_scenarios(&source_sha256)?;
    let receipt = Receipt {
        receipt_id: "PHOENIX_FORGE_ENOCH_B10_RECOVERY_R1",
        status: if metrics.passed == 5 { "PASS_BOUNDARY_RECOVERY_FIXTURES" } else { "FAIL" },
        source_id: SOURCE_ID,
        source_bytes,
        source_sha256,
        source_reads: 1,
        corpus_scope: "THE COMPLETE Enoch.txt only; no Bible or manuscript/story corpus opened",
        parsed_source_or_products_persisted: false,
        synthetic_product_bytes_per_generation: PRODUCT_A.len() + PRODUCT_B.len(),
        fault_boundaries: vec!["empty-stage", "one-artifact", "all-artifacts", "manifest", "published"],
        scenarios: metrics.recovery_scenarios,
        scenarios_passed: metrics.passed,
        resumed_artifact_reuses: metrics.resumed_artifact_reuses,
        manifest_reuses: metrics.manifest_reuses,
        atomic_pointer_publications: metrics.pointer_publications,
        elapsed_ms: metrics.elapsed_ms,
        temporary_fixture_directories_removed: true,
        qualification_limit: "Boundary-level recovery test with synthetic bytes; not power-loss testing or a complete Forge publisher qualification.",
    };
    if let Some(parent) = receipt_path.parent() {
        fs::create_dir_all(parent)?;
    }
    let bytes = serde_json::to_vec_pretty(&receipt)?;
    let mut output = OpenOptions::new()
        .write(true)
        .create_new(true)
        .open(receipt_path)
        .with_context(|| {
            format!(
                "receipt path already exists or cannot be created: {}",
                receipt_path.display()
            )
        })?;
    output.write_all(&bytes)?;
    output.write_all(b"\n")?;
    output.sync_all()?;
    println!("{}: {}/{} restart boundaries passed; source={} bytes; no parsed corpus persisted; receipt={}", receipt.status, metrics.passed, metrics.recovery_scenarios, source_bytes, receipt_path.display());
    Ok(())
}

fn main() -> Result<()> {
    let mut args = std::env::args_os().skip(1);
    let source = args
        .next()
        .map(PathBuf::from)
        .unwrap_or_else(|| PathBuf::from(SOURCE_DEFAULT));
    let receipt = args
        .next()
        .map(PathBuf::from)
        .unwrap_or_else(|| PathBuf::from("receipts/forge-enoch-recovery-b10-r1.json"));
    if args.next().is_some() {
        bail!("usage: bench-enoch-recovery-b10 [SOURCE_PATH] [RECEIPT_PATH]");
    }
    run(&source, &receipt)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn restart_at_each_commit_boundary_keeps_old_or_new_verified_generation() -> Result<()> {
        let result = run_scenarios(&sha256(b"synthetic-source-binding"))?;
        assert_eq!(result.recovery_scenarios, 5);
        assert_eq!(result.passed, 5);
        assert!(result.resumed_artifact_reuses >= 5);
        assert_eq!(result.pointer_publications, 4);
        Ok(())
    }

    #[test]
    fn conflicting_staged_artifact_cannot_be_reused_or_published() -> Result<()> {
        let temporary = TemporaryWorkspace::new("conflict-test")?;
        let store = Publisher::open(&temporary.0)?;
        store.stage_artifact("g0001", "lane-a", PRODUCT_A)?;
        assert!(store
            .stage_artifact("g0001", "lane-a", b"tampered")
            .is_err());
        Ok(())
    }

    #[test]
    fn pointer_never_opens_a_generation_without_a_valid_manifest() -> Result<()> {
        let temporary = TemporaryWorkspace::new("invalid-manifest-test")?;
        let store = Publisher::open(&temporary.0)?;
        store.stage_artifact("g0001", "lane-a", PRODUCT_A)?;
        assert!(store.publish("g0001").is_err());
        assert_eq!(store.active_generation()?, None);
        Ok(())
    }

    #[test]
    fn repeated_publish_is_idempotent() -> Result<()> {
        let temporary = TemporaryWorkspace::new("idempotent-test")?;
        let store = Publisher::open(&temporary.0)?;
        let manifest = manifest_for("g0001", &sha256(b"source"));
        store.stage_artifact("g0001", "lane-a", PRODUCT_A)?;
        store.stage_artifact("g0001", "lane-b", PRODUCT_B)?;
        store.stage_manifest(&manifest)?;
        assert!(store.publish("g0001")?);
        assert!(!store.publish("g0001")?);
        Ok(())
    }

    #[test]
    fn rejects_path_traversal_components() {
        assert!(validate_component("../escape").is_err());
        assert!(validate_component("good_name-01").is_ok());
    }
}
