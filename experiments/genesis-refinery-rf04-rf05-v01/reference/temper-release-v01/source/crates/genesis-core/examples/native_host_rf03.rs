//! Standalone synthetic host example with whole-artifact pinning and permission-aware resolution.

use std::fs::{self, File};
use std::io::Read;
use std::path::PathBuf;
use std::process::{Command, Stdio};

use genesis_core::{
    CompiledQuery, GenerationSpec, NativeIndex, SearchBudget, SourceIdentity, SourcePermissionGate,
    SourceRevisionInput, SourceRevisionProvider, SUPPORTED_CONFIGURATION_ID,
};
use genesis_types::SourceByteSpan;
use sha2::{Digest, Sha256};

const BODY: &str = "Aster café 🌌 keeps its source bytes with the synthetic host.";
const MAX_ARTIFACT_BYTES: u64 = 1024 * 1024;

struct AllowRead;
impl SourcePermissionGate for AllowRead {
    fn may_read(&self, _source: &SourceIdentity) -> bool {
        true
    }
}

struct HostSource;
impl SourceRevisionProvider for HostSource {
    fn read_revision(&self, source: &SourceIdentity) -> Result<Vec<u8>, String> {
        if source.namespace != "rf03-synthetic-host" || source.resource_id != "example-note" {
            return Err("host has no matching synthetic revision".into());
        }
        Ok(BODY.as_bytes().to_vec())
    }
}

fn main() -> Result<(), Box<dyn std::error::Error>> {
    let args = std::env::args().skip(1).collect::<Vec<_>>();
    if args.first().map(String::as_str) == Some("child") {
        return child(
            args.get(1).ok_or("missing artifact path")?.into(),
            parse_digest(args.get(2).ok_or("missing artifact digest")?)?,
            args.get(3).ok_or("missing generation id")?,
            args.get(4).ok_or("missing configuration id")?,
            parse_digest(args.get(5).ok_or("missing generation manifest digest")?)?,
        );
    }

    let artifact = std::env::temp_dir().join(format!(
        "genesis-rf03-host-{}-{}.gnr",
        std::process::id(),
        std::time::SystemTime::now()
            .duration_since(std::time::UNIX_EPOCH)?
            .as_nanos(),
    ));
    let index = NativeIndex::build(
        GenerationSpec {
            generation_id: "rf03-synthetic-host-generation-1".into(),
            configuration_id: SUPPORTED_CONFIGURATION_ID.into(),
            multi_field: true,
        },
        vec![SourceRevisionInput {
            namespace: "rf03-synthetic-host".into(),
            resource_id: "example-note".into(),
            doc_id: 41,
            revision_id: 3,
            title: "Aster field note".into(),
            text: BODY.into(),
            attachment_bytes: 0,
            validity_from_ms: None,
            validity_to_ms: None,
            revision_group: None,
            is_stale_revision: false,
        }],
    )?;
    index.write_compiled(&artifact)?;
    let identity = index.identity().clone();
    drop(index);
    let artifact_sha256: [u8; 32] = Sha256::digest(fs::read(&artifact)?).into();
    let child = Command::new(std::env::current_exe()?)
        .arg("child")
        .arg(&artifact)
        .arg(hex(&artifact_sha256))
        .arg(&identity.generation_id)
        .arg(&identity.configuration_id)
        .arg(hex(&identity.generation_sha256))
        .stdout(Stdio::piped())
        .stderr(Stdio::piped())
        .output()?;
    fs::remove_file(&artifact)?;
    if !child.status.success() {
        return Err(format!(
            "synthetic host child failed: {}",
            String::from_utf8_lossy(&child.stderr)
        )
        .into());
    }
    print!("{}", String::from_utf8(child.stdout)?);
    Ok(())
}

fn child(
    artifact: PathBuf,
    artifact_sha256: [u8; 32],
    generation_id: &str,
    configuration_id: &str,
    generation_manifest_sha256: [u8; 32],
) -> Result<(), Box<dyn std::error::Error>> {
    let builds_before = NativeIndex::source_index_build_count();
    let bytes = read_bounded(&artifact)?;
    let index = NativeIndex::open_compiled_bytes(
        &bytes,
        generation_id,
        configuration_id,
        generation_manifest_sha256,
        artifact_sha256,
        MAX_ARTIFACT_BYTES,
    )?;
    let build_calls = NativeIndex::source_index_build_count().saturating_sub(builds_before);
    if build_calls != 0 {
        return Err("open called the source index builder".into());
    }
    let mut workspace = index.workspace();
    let results = index.search(
        &mut workspace,
        &CompiledQuery::from_text("Aster café"),
        SearchBudget { candidate_limit: 8 },
    )?;
    let hit = results
        .hits()
        .next()
        .ok_or("expected synthetic hit is missing")?;
    let start = BODY.find("café").ok_or("fixture anchor missing")? as u32;
    let end = start + "café".len() as u32;
    let returned = index
        .resolve_source_slice(
            hit.binding,
            SourceByteSpan::new(start, end).ok_or("invalid UTF-8 source span")?,
            &AllowRead,
            &HostSource,
        )
        .map_err(|error| std::io::Error::other(format!("source resolution: {error:?}")))?;
    println!("{{\"schema\":\"genesis.rf03.native-host/v1\",\"fresh_process_open\":true,\"builder_calls_during_open\":{build_calls},\"hit_count\":{},\"resolved_bytes\":{},\"resolved_slice_sha256\":\"{}\",\"raw_source_emitted\":false}}",
        results.hits().count(), returned.len(), hex(&Sha256::digest(&returned)));
    Ok(())
}

fn read_bounded(path: &PathBuf) -> Result<Vec<u8>, Box<dyn std::error::Error>> {
    let mut file = File::open(path)?;
    let length = file.metadata()?.len();
    if length == 0 || length > MAX_ARTIFACT_BYTES {
        return Err("artifact exceeds host admission bound".into());
    }
    let capacity = usize::try_from(length)?;
    let mut bytes = Vec::new();
    bytes.try_reserve_exact(capacity)?;
    let mut buffer = [0_u8; 64 * 1024];
    loop {
        let count = file.read(&mut buffer)?;
        if count == 0 {
            break;
        }
        if bytes
            .len()
            .checked_add(count)
            .filter(|size| *size <= capacity)
            .is_none()
        {
            return Err("artifact grew during bounded read".into());
        }
        bytes.extend_from_slice(&buffer[..count]);
    }
    if bytes.len() != capacity {
        return Err("artifact changed length during read".into());
    }
    Ok(bytes)
}

fn parse_digest(value: &str) -> Result<[u8; 32], Box<dyn std::error::Error>> {
    if value.len() != 64 {
        return Err("SHA-256 must have 64 hexadecimal characters".into());
    }
    let mut digest = [0; 32];
    for (index, pair) in value.as_bytes().chunks_exact(2).enumerate() {
        digest[index] = u8::from_str_radix(std::str::from_utf8(pair)?, 16)?;
    }
    Ok(digest)
}

fn hex(bytes: &[u8]) -> String {
    bytes.iter().map(|byte| format!("{byte:02x}")).collect()
}
