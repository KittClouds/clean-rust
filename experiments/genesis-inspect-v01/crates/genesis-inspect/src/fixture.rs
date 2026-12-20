use std::fs;
use std::path::{Path, PathBuf};
use std::sync::Arc;

use genesis_compose::{
    build_correspondence_index, open_parent_generation, sha256_file, CorrespondenceIndex,
    SourceNamespaceId,
};
use genesis_core::Index;
use genesis_phoenix_adapter::{Pgg2Fixture, Pgg2Sidecar};
use phoenix_analysis_contract::{open_structural_artifact, PhoenixStructuralSubstrateV1};
use phoenix_document_producer::{
    publish_or_reuse_structural_generation, StructuralProducerInput, StructuralReuseState,
    VerifiedStructuralGeneration,
};
use phoenix_workspace::{open_document_revision, DocumentLease, EntryId, WorkspaceDocument};
use serde::Serialize;
use serde_json::Value;

use crate::request::{GraphProviderName, InspectorRequest, MAX_REQUEST_BYTES};
use crate::run::InspectionError;

pub(crate) const FIXTURE_MANIFEST: &str = "GE03C-FIXTURE-MANIFEST.json";
const FIXTURE_PARENT: &str = "../../fixtures";
const MAX_WORKSPACE_BYTES: usize = 64 * 1024;
const MAX_DOCUMENT_FILE_BYTES: u64 = 2 * 1024 * 1024;
const MAX_INDEX_FILE_BYTES: u64 = 64 * 1024 * 1024;
const MAX_STRUCTURAL_FILE_BYTES: u64 = 16 * 1024 * 1024;
const MAX_GRAPH_FILE_BYTES: u64 = 64 * 1024 * 1024;

pub(crate) struct FixtureDocument {
    pub(crate) lease: DocumentLease,
    pub(crate) structural: Arc<PhoenixStructuralSubstrateV1>,
    pub(crate) graph: Option<Pgg2Fixture>,
    pub(crate) sidecar: Option<Pgg2Sidecar>,
    pub(crate) correspondence: Option<CorrespondenceIndex>,
    pub(crate) topology_oracle: Option<genesis_compose::StructuralTopologyOracleReceipt>,
}

pub(crate) struct LoadedFixture {
    pub(crate) namespace: SourceNamespaceId,
    pub(crate) index: Index,
    pub(crate) documents: Vec<FixtureDocument>,
    pub(crate) source_bytes: usize,
    pub(crate) input_file_bytes: InputFileBytes,
}

#[derive(Clone, Copy, Debug, Serialize)]
pub(crate) struct InputFileBytes {
    pub(crate) request: u64,
    pub(crate) manifest: u64,
    pub(crate) workspace: u64,
    pub(crate) source_revisions: u64,
    pub(crate) index: u64,
    pub(crate) structural: u64,
    pub(crate) pgg2: u64,
    pub(crate) sidecars: u64,
    pub(crate) total: u64,
}

#[derive(Clone)]
struct ManifestDocument {
    doc_id: u64,
    revision: u64,
    byte_len: usize,
    content_blake3: [u8; 32],
    pgg2_name: String,
    pgg2_sha256: [u8; 32],
    generation_blake3: [u8; 32],
    node_count: usize,
    edge_count: usize,
    sidecar_name: String,
    sidecar_sha256: [u8; 32],
}

pub(crate) fn fixture_root(request: &InspectorRequest) -> Result<PathBuf, InspectionError> {
    let parent = Path::new(env!("CARGO_MANIFEST_DIR")).join(FIXTURE_PARENT);
    let parent = parent
        .canonicalize()
        .map_err(|_| InspectionError::input("fixture_path_invalid"))?;
    let root = parent.join(request.fixture_id());
    let root = root
        .canonicalize()
        .map_err(|_| InspectionError::input("fixture_path_invalid"))?;
    if !root.starts_with(&parent) {
        return Err(InspectionError::input(
            "fixture_path_outside_configured_root",
        ));
    }
    Ok(root)
}

pub(crate) fn load_fixture(request: &InspectorRequest) -> Result<LoadedFixture, InspectionError> {
    let root = fixture_root(request)?;
    let manifest_path =
        confined_file(&root, root.join(FIXTURE_MANIFEST), MAX_REQUEST_BYTES as u64)?;
    let manifest_bytes = read_bounded(&manifest_path, MAX_REQUEST_BYTES)
        .map_err(|_| InspectionError::input("fixture_manifest_unavailable"))?;
    let manifest_digest = sha256_bytes(&manifest_bytes);
    if manifest_digest != request.fixture_manifest_hash() {
        return Err(InspectionError::input("fixture_parent_binding_mismatch"));
    }
    let manifest: Value = serde_json::from_slice(&manifest_bytes)
        .map_err(|_| InspectionError::input("fixture_manifest_malformed"))?;
    if manifest.get("schema").and_then(Value::as_str) != Some("genesis.ge03c.synthetic-fixture/v1")
        || manifest.get("classification").and_then(Value::as_str)
            != Some("synthetic-development-only")
        || manifest.get("production_authority").and_then(Value::as_str) != Some("none")
    {
        return Err(InspectionError::input("fixture_classification_mismatch"));
    }
    let namespace = manifest
        .get("namespace")
        .and_then(Value::as_u64)
        .ok_or_else(|| InspectionError::input("fixture_namespace_missing"))?;
    let rows = manifest
        .get("documents")
        .and_then(Value::as_array)
        .filter(|rows| rows.len() == 2)
        .ok_or_else(|| InspectionError::input("fixture_document_set_invalid"))?;
    let mut entries = Vec::with_capacity(2);
    for row in rows {
        entries.push(parse_manifest_document(row)?);
    }
    entries.sort_by_key(|row| row.doc_id);
    let (want_namespace, wanted_doc, wanted_revision, wanted_digest, wanted_len) =
        request.source_pin();
    if want_namespace != namespace {
        return Err(InspectionError::input("source_namespace_mismatch"));
    }
    if request.graph_namespace() != namespace {
        return Err(InspectionError::input("graph_namespace_mismatch"));
    }
    let selected = entries
        .iter()
        .find(|row| row.doc_id == wanted_doc)
        .ok_or_else(|| InspectionError::input("source_document_missing"))?;
    if selected.revision != wanted_revision
        || selected.content_blake3 != wanted_digest
        || selected.byte_len != wanted_len
    {
        return Err(InspectionError::input("source_binding_mismatch"));
    }
    let declared_source_bytes = entries
        .iter()
        .try_fold(0usize, |sum, entry| sum.checked_add(entry.byte_len))
        .ok_or_else(|| InspectionError::input("source_byte_limit"))?;
    if declared_source_bytes > request.limits().max_source_bytes {
        return Err(InspectionError::input("source_byte_limit"));
    }

    let index_path = confined_file(&root, root.join("genesis-core.idx"), MAX_INDEX_FILE_BYTES)?;
    let (expected_index, _, _, _) = request.retrieval_pin();
    let expected_index = parse_hash(expected_index)?;
    if sha256_file(&index_path).map_err(|_| InspectionError::input("index_unavailable"))?
        != expected_index
    {
        return Err(InspectionError::input("index_hash_mismatch"));
    }
    let index_bytes = file_len(&index_path)?;
    let index =
        Index::open_verified(&index_path).map_err(|_| InspectionError::input("index_invalid"))?;

    let workspace_path = confined_file(
        &root,
        root.join("workspace.json"),
        MAX_WORKSPACE_BYTES as u64,
    )?;
    let workspace = WorkspaceDocument::load(&workspace_path)
        .map_err(|_| InspectionError::input("workspace_manifest_invalid"))?;
    let mut documents = Vec::with_capacity(2);
    let mut source_bytes = 0usize;
    let workspace_file_bytes = file_len(&workspace_path)?;
    let mut input_file_bytes = InputFileBytes {
        request: 0,
        manifest: manifest_bytes.len() as u64,
        workspace: workspace_file_bytes,
        source_revisions: 0,
        index: index_bytes,
        structural: 0,
        pgg2: 0,
        sidecars: 0,
        total: 0,
    };
    for entry in entries {
        let revision_path = root.join("document-revisions-v1").join(format!(
            "{:016x}_r{:08}.phxdoc",
            entry.doc_id, entry.revision
        ));
        let head_path = root
            .join("documents-v1")
            .join(format!("{:016x}.phxdoc", entry.doc_id));
        let source_path = if revision_path.is_file() {
            confined_file(&root, revision_path, MAX_DOCUMENT_FILE_BYTES)?
        } else {
            confined_file(&root, head_path, MAX_DOCUMENT_FILE_BYTES)?
        };
        input_file_bytes.source_revisions = input_file_bytes
            .source_revisions
            .checked_add(file_len(&source_path)?)
            .ok_or_else(|| InspectionError::input("resource_counter_overflow"))?;
        let lease = open_document_revision(
            &workspace_path,
            &workspace,
            EntryId(entry.doc_id),
            entry.revision,
        )
        .map_err(|_| InspectionError::input("source_revision_unavailable"))?;
        if lease.content.len() != entry.byte_len || lease.content_hash.0 != entry.content_blake3 {
            return Err(InspectionError::input("source_digest_mismatch"));
        }
        source_bytes = source_bytes
            .checked_add(lease.content.len())
            .ok_or_else(|| InspectionError::input("source_byte_limit"))?;
        let structural_path = confined_file(
            &root,
            root.join(format!("structural-{}.pnss", entry.doc_id)),
            MAX_STRUCTURAL_FILE_BYTES,
        )?;
        let structural_hash = sha256_file(&structural_path)
            .map_err(|_| InspectionError::input("structural_artifact_unavailable"))?;
        if entry.doc_id == wanted_doc && structural_hash != request.structural_hash() {
            return Err(InspectionError::input("structural_digest_mismatch"));
        }
        input_file_bytes.structural = input_file_bytes
            .structural
            .checked_add(file_len(&structural_path)?)
            .ok_or_else(|| InspectionError::input("resource_counter_overflow"))?;
        let verified = open_structural_artifact(&structural_path)
            .map_err(|_| InspectionError::input("structural_artifact_invalid"))?;
        let structural = Arc::clone(verified.structural());
        drop(verified);

        let graph_dir = confined_directory(&root, root.join(format!("graph-{}", entry.doc_id)))?;
        let pgg2_path = confined_file(
            &root,
            graph_dir.join(&entry.pgg2_name),
            MAX_GRAPH_FILE_BYTES,
        )?;
        let sidecar_path = confined_file(
            &root,
            graph_dir.join(&entry.sidecar_name),
            MAX_GRAPH_FILE_BYTES,
        )?;
        if !pgg2_path.is_file() || !sidecar_path.is_file() {
            return Err(InspectionError::input("graph_artifact_missing"));
        }
        if entry.doc_id == wanted_doc && expected_generation_name(&structural) != entry.pgg2_name {
            return Err(InspectionError::input("producer_generation_path_mismatch"));
        }
        if sha256_file(&pgg2_path).map_err(|_| InspectionError::input("pgg2_unavailable"))?
            != entry.pgg2_sha256
        {
            return Err(InspectionError::input("pgg2_hash_mismatch"));
        }
        if sha256_file(&sidecar_path).map_err(|_| InspectionError::input("sidecar_unavailable"))?
            != entry.sidecar_sha256
        {
            return Err(InspectionError::input("sidecar_hash_mismatch"));
        }
        input_file_bytes.pgg2 = input_file_bytes
            .pgg2
            .checked_add(file_len(&pgg2_path)?)
            .ok_or_else(|| InspectionError::input("resource_counter_overflow"))?;
        input_file_bytes.sidecars = input_file_bytes
            .sidecars
            .checked_add(file_len(&sidecar_path)?)
            .ok_or_else(|| InspectionError::input("resource_counter_overflow"))?;

        let selected_doc = entry.doc_id == wanted_doc;
        let (graph, producer, sidecar, correspondence, topology_oracle) = if selected_doc {
            let graph = open_parent_generation(&pgg2_path, entry.pgg2_sha256)
                .map_err(|_| InspectionError::input("pgg2_invalid"))?;
            let binding = graph.binding();
            let (pgg2_hash, generation_hash, mapping_hash, topology_revision) = request.graph_pin();
            if binding.file_sha256 != pgg2_hash
                || binding.generation_hash != generation_hash
                || binding.node_mapping_sha256 != mapping_hash
                || binding.published_generation != topology_revision
                || binding.generation_hash != entry.generation_blake3
                || graph.stats().node_count != entry.node_count
                || graph.stats().structural_edge_count != entry.edge_count
            {
                return Err(InspectionError::input("graph_generation_binding_mismatch"));
            }
            let before_graphs = graph_file_identity(&root, &graph_dir)?;
            // The expected immutable generation file is checked above. The producer API then
            // reopens and verifies it; `Produced` is rejected as an input mutation.
            let producer = publish_or_reuse_structural_generation(
                &graph_dir,
                StructuralProducerInput {
                    text: &lease.content,
                    structural: &structural,
                },
            )
            .map_err(|_| InspectionError::input("producer_identity_reopen_failed"))?;
            if producer.receipt().reuse_state != StructuralReuseState::DurableVerified
                || producer.receipt().path != pgg2_path
                || graph_file_identity(&root, &graph_dir)? != before_graphs
            {
                return Err(InspectionError::input("producer_reopen_was_not_read_only"));
            }
            let oracle = genesis_compose::verify_structural_topology_oracle(&structural, &graph)
                .map_err(|_| InspectionError::input("topology_oracle_failed"))?;
            if !oracle.exact_match || oracle.expected_edge_count != entry.edge_count {
                return Err(InspectionError::input("topology_oracle_mismatch"));
            }
            let correspondence = build_correspondence_index(
                SourceNamespaceId(namespace),
                &lease,
                &structural,
                &producer,
                &graph,
            )
            .map_err(|_| InspectionError::input("correspondence_binding_failed"))?;
            let sidecar = if request.provider() == GraphProviderName::ParentBoundMmapSidecar {
                let expected = request
                    .sidecar_hash()
                    .ok_or_else(|| InspectionError::input("sidecar_pin_missing"))?;
                if expected != entry.sidecar_sha256 {
                    return Err(InspectionError::input("sidecar_pin_mismatch"));
                }
                Some(
                    Pgg2Sidecar::open(&sidecar_path, binding, expected)
                        .map_err(|_| InspectionError::input("sidecar_binding_invalid"))?,
                )
            } else {
                None
            };
            (
                Some(graph),
                Some(producer),
                sidecar,
                Some(correspondence),
                Some(oracle),
            )
        } else {
            (None, None, None, None, None)
        };
        documents.push(FixtureDocument {
            lease,
            structural,
            graph,
            sidecar,
            correspondence,
            topology_oracle,
        });
    }
    if source_bytes > request.limits().max_source_bytes {
        return Err(InspectionError::input("source_byte_limit"));
    }
    input_file_bytes.total = [
        input_file_bytes.manifest,
        input_file_bytes.workspace,
        input_file_bytes.source_revisions,
        input_file_bytes.index,
        input_file_bytes.structural,
        input_file_bytes.pgg2,
        input_file_bytes.sidecars,
    ]
    .into_iter()
    .try_fold(0u64, u64::checked_add)
    .ok_or_else(|| InspectionError::input("resource_counter_overflow"))?;
    Ok(LoadedFixture {
        namespace: SourceNamespaceId(namespace),
        index,
        documents,
        source_bytes,
        input_file_bytes,
    })
}

fn parse_manifest_document(value: &Value) -> Result<ManifestDocument, InspectionError> {
    let doc_id = number(value, "doc_id")?;
    let revision = number(value, "revision")?;
    let byte_len = usize::try_from(number(value, "byte_len")?)
        .map_err(|_| InspectionError::input("fixture_manifest_invalid"))?;
    if value.get("dynamic_ner").and_then(Value::as_str) != Some("NotRun")
        || value.get("nli").and_then(Value::as_str) != Some("NotRun")
    {
        return Err(InspectionError::input("fixture_semantic_state_invalid"));
    }
    Ok(ManifestDocument {
        doc_id,
        revision,
        byte_len,
        content_blake3: parse_hash(string(value, "content_blake3")?)?,
        pgg2_name: safe_basename(string(value, "pgg2_path")?)?,
        pgg2_sha256: parse_hash(string(value, "pgg2_sha256")?)?,
        generation_blake3: parse_hash(string(value, "generation_blake3")?)?,
        node_count: usize::try_from(number(value, "graph_node_count")?)
            .map_err(|_| InspectionError::input("fixture_manifest_invalid"))?,
        edge_count: usize::try_from(number(value, "structural_edge_count")?)
            .map_err(|_| InspectionError::input("fixture_manifest_invalid"))?,
        sidecar_name: safe_basename(string(value, "sidecar_path")?)?,
        sidecar_sha256: parse_hash(string(value, "sidecar_sha256")?)?,
    })
}

fn safe_basename(path: &str) -> Result<String, InspectionError> {
    let name = Path::new(path)
        .file_name()
        .and_then(|part| part.to_str())
        .filter(|name| !name.is_empty() && !name.chars().any(|ch| matches!(ch, '/' | '\\' | ':')))
        .ok_or_else(|| InspectionError::input("fixture_path_invalid"))?;
    Ok(name.to_owned())
}

fn graph_file_identity(
    root: &Path,
    directory: &Path,
) -> Result<Vec<(String, u64, [u8; 32])>, InspectionError> {
    let mut items = Vec::new();
    for entry in
        fs::read_dir(directory).map_err(|_| InspectionError::input("graph_dir_unavailable"))?
    {
        let path = entry
            .map_err(|_| InspectionError::input("graph_dir_unavailable"))?
            .path();
        let path = confined_file(root, path, MAX_GRAPH_FILE_BYTES)?;
        items.push((
            path.file_name()
                .and_then(|name| name.to_str())
                .ok_or_else(|| InspectionError::input("fixture_path_invalid"))?
                .to_owned(),
            file_len(&path)?,
            sha256_file(&path).map_err(|_| InspectionError::input("graph_file_unreadable"))?,
        ));
    }
    items.sort_by(|left, right| left.0.cmp(&right.0));
    Ok(items)
}

fn confined_directory(root: &Path, path: PathBuf) -> Result<PathBuf, InspectionError> {
    let path = path
        .canonicalize()
        .map_err(|_| InspectionError::input("fixture_path_invalid"))?;
    if !path.starts_with(root) || !path.is_dir() {
        return Err(InspectionError::input(
            "fixture_path_outside_configured_root",
        ));
    }
    Ok(path)
}

fn confined_file(root: &Path, path: PathBuf, maximum: u64) -> Result<PathBuf, InspectionError> {
    let path = path
        .canonicalize()
        .map_err(|_| InspectionError::input("fixture_path_invalid"))?;
    if !path.starts_with(root) || !path.is_file() {
        return Err(InspectionError::input(
            "fixture_path_outside_configured_root",
        ));
    }
    if file_len(&path)? > maximum {
        return Err(InspectionError::input("fixture_file_size_limit"));
    }
    Ok(path)
}

fn read_bounded(path: &Path, maximum: usize) -> Result<Vec<u8>, std::io::Error> {
    use std::io::Read;
    let mut file = fs::File::open(path)?;
    let mut bytes = Vec::with_capacity(maximum.min(64 * 1024));
    file.take(maximum as u64 + 1).read_to_end(&mut bytes)?;
    if bytes.len() > maximum {
        return Err(std::io::Error::new(
            std::io::ErrorKind::InvalidData,
            "file too large",
        ));
    }
    Ok(bytes)
}

fn file_len(path: &Path) -> Result<u64, InspectionError> {
    fs::metadata(path)
        .map(|metadata| metadata.len())
        .map_err(|_| InspectionError::input("input_metadata_unavailable"))
}

fn number(value: &Value, key: &str) -> Result<u64, InspectionError> {
    value
        .get(key)
        .and_then(Value::as_u64)
        .ok_or_else(|| InspectionError::input("fixture_manifest_invalid"))
}

fn string<'a>(value: &'a Value, key: &str) -> Result<&'a str, InspectionError> {
    value
        .get(key)
        .and_then(Value::as_str)
        .ok_or_else(|| InspectionError::input("fixture_manifest_invalid"))
}

fn parse_hash(value: &str) -> Result<[u8; 32], InspectionError> {
    let bytes = value.as_bytes();
    if bytes.len() != 64 {
        return Err(InspectionError::input("fixture_digest_invalid"));
    }
    let mut result = [0_u8; 32];
    for (index, pair) in bytes.chunks_exact(2).enumerate() {
        result[index] = (nibble(pair[0])? << 4) | nibble(pair[1])?;
    }
    Ok(result)
}

fn sha256_bytes(bytes: &[u8]) -> [u8; 32] {
    use sha2::{Digest, Sha256};
    Sha256::digest(bytes).into()
}

fn expected_generation_name(structural: &PhoenixStructuralSubstrateV1) -> String {
    let binding = &structural.binding;
    let mut cohort = blake3::Hasher::new();
    cohort.update(b"phoenix.document-producer/v1/cohort\0");
    cohort.update(binding.source_document_id.as_bytes());
    cohort.update(&binding.content_hash);
    cohort.update(&binding.producer_binary_hash);
    cohort.update(binding.chunker.model_id.as_bytes());
    cohort.update(&binding.chunker.artifact_hash);
    cohort.update(&binding.chunker.config_hash);
    cohort.update(binding.chunker.runtime_id.as_bytes());
    let cohort = cohort.finalize();
    format!(
        "{:016x}-r{}-g{}-{}-{}.phxgg2",
        binding.native_document_id,
        binding.document_revision,
        binding.analysis_generation,
        hex_prefix(&binding.content_hash),
        hex_prefix(cohort.as_bytes())
    )
}

fn hex_prefix(bytes: &[u8; 32]) -> String {
    const DIGITS: &[u8; 16] = b"0123456789abcdef";
    let mut output = String::with_capacity(16);
    for byte in &bytes[..8] {
        output.push(DIGITS[(byte >> 4) as usize] as char);
        output.push(DIGITS[(byte & 0x0f) as usize] as char);
    }
    output
}

fn nibble(value: u8) -> Result<u8, InspectionError> {
    match value {
        b'0'..=b'9' => Ok(value - b'0'),
        b'a'..=b'f' => Ok(value - b'a' + 10),
        b'A'..=b'F' => Ok(value - b'A' + 10),
        _ => Err(InspectionError::input("fixture_digest_invalid")),
    }
}
