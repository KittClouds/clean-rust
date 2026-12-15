//! Small host integration: compile once, reopen in a child process, query, then resolve bytes
//! through a host-owned permission gate and source provider.

use std::path::PathBuf;
use std::process::{Command, Stdio};

use genesis_core::{
    CompiledQuery, GenerationSpec, NativeIndex, SearchBudget, SourceIdentity, SourcePermissionGate,
    SourceRevisionInput, SourceRevisionProvider, SUPPORTED_CONFIGURATION_ID,
};
use sha2::{Digest, Sha256};

const BODY: &str = "Aster café 🌌 keeps its source bytes with the host.";

struct AllowRead;
impl SourcePermissionGate for AllowRead {
    fn may_read(&self, _source: &SourceIdentity) -> bool {
        true
    }
}

struct HostSource;
impl SourceRevisionProvider for HostSource {
    fn read_revision(&self, source: &SourceIdentity) -> Result<Vec<u8>, String> {
        if source.resource_id != "example-note" {
            return Err("unknown host resource".to_owned());
        }
        Ok(BODY.as_bytes().to_vec())
    }
}

fn main() -> Result<(), Box<dyn std::error::Error>> {
    let mut args = std::env::args().skip(1);
    if args.next().as_deref() == Some("child") {
        return child(
            args.next().ok_or("missing compiled path")?.into(),
            args.next().ok_or("missing generation id")?,
            args.next().ok_or("missing configuration id")?,
            parse_hex(args.next().ok_or("missing generation SHA-256")?.as_str())?,
        );
    }

    let path = std::env::temp_dir().join(format!("genesis-native-host-{}.gnr", std::process::id()));
    let _ = std::fs::remove_file(&path);
    let input = SourceRevisionInput {
        namespace: "synthetic-host-example".to_owned(),
        resource_id: "example-note".to_owned(),
        doc_id: 41,
        revision_id: 3,
        title: "Aster field note".to_owned(),
        text: BODY.to_owned(),
        attachment_bytes: 0,
        validity_from_ms: None,
        validity_to_ms: None,
        revision_group: None,
        is_stale_revision: false,
    };
    let compiled = NativeIndex::build(
        GenerationSpec {
            generation_id: "synthetic-host-example-g1".to_owned(),
            configuration_id: SUPPORTED_CONFIGURATION_ID.to_owned(),
            multi_field: true,
        },
        vec![input],
    )?;
    compiled.write_compiled(&path)?;
    let identity = compiled.identity().clone();
    drop(compiled);

    let output = Command::new(std::env::current_exe()?)
        .arg("child")
        .arg(&path)
        .arg(&identity.generation_id)
        .arg(&identity.configuration_id)
        .arg(hex(&identity.generation_sha256))
        .stdout(Stdio::piped())
        .stderr(Stdio::piped())
        .output()?;
    let _ = std::fs::remove_file(&path);
    if !output.status.success() {
        return Err(format!(
            "fresh-process reopen failed: {}",
            String::from_utf8_lossy(&output.stderr)
        )
        .into());
    }
    print!("{}", String::from_utf8(output.stdout)?);
    Ok(())
}

fn child(
    path: PathBuf,
    generation_id: String,
    configuration_id: String,
    expected_sha256: [u8; 32],
) -> Result<(), Box<dyn std::error::Error>> {
    let before = NativeIndex::source_index_build_count();
    let index =
        NativeIndex::open_compiled(&path, &generation_id, &configuration_id, expected_sha256)?;
    let after_open = NativeIndex::source_index_build_count();
    if after_open != before {
        return Err("compiled open invoked source-to-index construction".into());
    }
    let mut workspace = index.workspace();
    let result = index.search(
        &mut workspace,
        &CompiledQuery::from_text("Aster café"),
        SearchBudget { candidate_limit: 8 },
    )?;
    let first = result
        .hits()
        .next()
        .ok_or("query produced no expected hit")?;
    let start = "Aster ".len() as u32;
    let end = ("Aster café 🌌".len()) as u32;
    let bytes = index
        .resolve_source_slice(
            first.binding,
            genesis_types::SourceByteSpan::new(start, end).ok_or("invalid example span")?,
            &AllowRead,
            &HostSource,
        )
        .map_err(|error| std::io::Error::new(std::io::ErrorKind::Other, format!("{error:?}")))?;
    let delivered_sha: [u8; 32] = Sha256::digest(&bytes).into();
    println!(
        "{{\"schema\":\"genesis.native-host-example/v1\",\"fresh_process_reopen\":true,\"builder_calls_during_open\":{},\"hits\":{},\"source_bytes_returned\":{},\"returned_slice_sha256\":\"{}\",\"raw_source_emitted\":false}}",
        after_open - before,
        result.hits().count(),
        bytes.len(),
        hex(&delivered_sha),
    );
    Ok(())
}

fn parse_hex(value: &str) -> Result<[u8; 32], Box<dyn std::error::Error>> {
    if value.len() != 64 {
        return Err("SHA-256 must have 64 hexadecimal characters".into());
    }
    let mut out = [0; 32];
    for (index, pair) in value.as_bytes().chunks_exact(2).enumerate() {
        out[index] = u8::from_str_radix(std::str::from_utf8(pair)?, 16)?;
    }
    Ok(out)
}

fn hex(value: &[u8]) -> String {
    value.iter().map(|byte| format!("{byte:02x}")).collect()
}
