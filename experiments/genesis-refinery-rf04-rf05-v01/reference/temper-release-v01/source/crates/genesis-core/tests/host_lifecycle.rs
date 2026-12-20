use std::fs::{self, File, OpenOptions};
use std::io::{Read, Write};
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::Arc;

use genesis_core::{
    CompiledQuery, GenerationSpec, NativeIndex, NativeWorkspace, SearchBudget, SourceIdentity,
    SourcePermissionGate, SourceRevisionInput, SourceRevisionProvider, SUPPORTED_CONFIGURATION_ID,
};
use genesis_types::{Blake3Digest, SourceBinding, SourceByteSpan};
use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};

const MAX_ARTIFACT_BYTES: u64 = 1024 * 1024;

#[derive(Clone, Debug, Serialize, Deserialize, PartialEq, Eq)]
struct GenerationDescriptor {
    generation_id: String,
    configuration_id: String,
    generation_manifest_sha256: [u8; 32],
    artifact_sha256: [u8; 32],
    artifact_bytes: u64,
    population_sha256: [u8; 32],
    source_head_sha256: [u8; 32],
    path: PathBuf,
}

struct PinnedReader {
    index: Arc<NativeIndex>,
    workspace: NativeWorkspace,
}

impl PinnedReader {
    fn new(index: Arc<NativeIndex>) -> Self {
        let workspace = index.workspace();
        Self { index, workspace }
    }

    fn query_digest(&mut self, text: &str) -> String {
        let result = self
            .index
            .search(
                &mut self.workspace,
                &CompiledQuery::from_text(text),
                SearchBudget {
                    candidate_limit: 32,
                },
            )
            .unwrap();
        digest_hits(result.hits())
    }
}

#[derive(Serialize, Deserialize, Clone, Debug, PartialEq, Eq)]
struct PublicationRecord {
    sequence: u64,
    generation_id: String,
    population_sha256: [u8; 32],
    source_head_sha256: [u8; 32],
    artifact_sha256: [u8; 32],
    previous_record_sha256: Option<[u8; 32]>,
    record_sha256: [u8; 32],
}

#[derive(Serialize)]
struct PublicationBody<'a> {
    sequence: u64,
    generation_id: &'a str,
    population_sha256: [u8; 32],
    source_head_sha256: [u8; 32],
    artifact_sha256: [u8; 32],
    previous_record_sha256: Option<[u8; 32]>,
}

struct HostCatalog {
    root: PathBuf,
}

impl HostCatalog {
    fn new(root: PathBuf) -> Self {
        fs::create_dir_all(&root).unwrap();
        Self { root }
    }

    fn current(&self) -> Result<Option<PublicationRecord>, String> {
        let mut rows = Vec::new();
        for entry in fs::read_dir(&self.root).map_err(|error| error.to_string())? {
            let path = entry.map_err(|error| error.to_string())?.path();
            if path.extension().and_then(|value| value.to_str()) != Some("json") {
                continue;
            }
            let row: PublicationRecord =
                serde_json::from_slice(&fs::read(&path).map_err(|error| error.to_string())?)
                    .map_err(|error| error.to_string())?;
            let body = PublicationBody {
                sequence: row.sequence,
                generation_id: &row.generation_id,
                population_sha256: row.population_sha256,
                source_head_sha256: row.source_head_sha256,
                artifact_sha256: row.artifact_sha256,
                previous_record_sha256: row.previous_record_sha256,
            };
            let actual = sha256(&serde_json::to_vec(&body).map_err(|error| error.to_string())?);
            if actual != row.record_sha256 {
                return Err("publication record checksum mismatch".into());
            }
            rows.push(row);
        }
        rows.sort_unstable_by_key(|row| row.sequence);
        let mut previous = None;
        for (position, row) in rows.iter().enumerate() {
            if row.sequence != position as u64 + 1 || row.previous_record_sha256 != previous {
                return Err("publication history is not a continuous append-only chain".into());
            }
            previous = Some(row.record_sha256);
        }
        Ok(rows.pop())
    }

    fn publish(
        &self,
        candidate: &GenerationDescriptor,
        expected: Option<&PublicationRecord>,
        acknowledge: bool,
    ) -> Result<PublicationRecord, String> {
        let current = self.current()?;
        if current.as_ref() != expected {
            return Err("expected-generation/source-head compare-and-swap failed".into());
        }
        let sequence = current.as_ref().map_or(1, |row| row.sequence + 1);
        let previous_record_sha256 = current.as_ref().map(|row| row.record_sha256);
        let body = PublicationBody {
            sequence,
            generation_id: &candidate.generation_id,
            population_sha256: candidate.population_sha256,
            source_head_sha256: candidate.source_head_sha256,
            artifact_sha256: candidate.artifact_sha256,
            previous_record_sha256,
        };
        let record = PublicationRecord {
            sequence,
            generation_id: candidate.generation_id.clone(),
            population_sha256: candidate.population_sha256,
            source_head_sha256: candidate.source_head_sha256,
            artifact_sha256: candidate.artifact_sha256,
            previous_record_sha256,
            record_sha256: sha256(&serde_json::to_vec(&body).map_err(|error| error.to_string())?),
        };
        let final_path = self.root.join(format!("commit-{sequence:08}.json"));
        let temporary = self.root.join(format!("commit-{sequence:08}.tmp"));
        let bytes = serde_json::to_vec(&record).map_err(|error| error.to_string())?;
        let mut file = OpenOptions::new()
            .write(true)
            .create_new(true)
            .open(&temporary)
            .map_err(|error| error.to_string())?;
        file.write_all(&bytes).map_err(|error| error.to_string())?;
        file.sync_all().map_err(|error| error.to_string())?;
        drop(file);
        fs::rename(&temporary, &final_path).map_err(|error| error.to_string())?;
        if !acknowledge {
            return Err("simulated lost acknowledgment after durable commit".into());
        }
        Ok(record)
    }

    fn leave_incomplete_temporary_record(&self) {
        let mut file = File::create(self.root.join("uncommitted-record.tmp")).unwrap();
        file.write_all(b"{\"sequence\":2,\"partial").unwrap();
        file.sync_all().unwrap();
    }
}

fn source_inputs_v1() -> Vec<SourceRevisionInput> {
    vec![
        source(
            6,
            1,
            "resource-6",
            "Aster café 🌌 is a pinned first revision.",
        ),
        source(7, 1, "resource-7", "Birch remains in the first generation."),
    ]
}

fn source_inputs_v2() -> Vec<SourceRevisionInput> {
    vec![
        source(
            6,
            2,
            "resource-6",
            "Aster revision two replaces the first bytes.",
        ),
        source(8, 1, "resource-8", "Cedar is an added synthetic record."),
    ]
}

fn source(doc_id: u64, revision_id: u64, resource_id: &str, text: &str) -> SourceRevisionInput {
    SourceRevisionInput {
        namespace: "rf03-synthetic-host".into(),
        resource_id: resource_id.into(),
        doc_id,
        revision_id,
        title: format!("Synthetic record {doc_id}"),
        text: text.into(),
        attachment_bytes: 0,
        validity_from_ms: None,
        validity_to_ms: None,
        revision_group: None,
        is_stale_revision: false,
    }
}

fn build_generation(
    root: &Path,
    generation_id: &str,
    source_head: &str,
    inputs: Vec<SourceRevisionInput>,
) -> GenerationDescriptor {
    let index = NativeIndex::build(
        GenerationSpec {
            generation_id: generation_id.into(),
            configuration_id: SUPPORTED_CONFIGURATION_ID.into(),
            multi_field: true,
        },
        inputs,
    )
    .unwrap();
    let path = root.join(format!("{generation_id}.gnr"));
    index.write_compiled(&path).unwrap();
    let bytes = fs::read(&path).unwrap();
    GenerationDescriptor {
        generation_id: generation_id.into(),
        configuration_id: SUPPORTED_CONFIGURATION_ID.into(),
        generation_manifest_sha256: index.identity().generation_sha256,
        artifact_sha256: sha256(&bytes),
        artifact_bytes: bytes.len() as u64,
        population_sha256: sha256(&serde_json::to_vec(index.source_identities()).unwrap()),
        source_head_sha256: sha256(source_head.as_bytes()),
        path,
    }
}

fn open_generation(descriptor: &GenerationDescriptor) -> Result<Arc<NativeIndex>, String> {
    let mut file = File::open(&descriptor.path).map_err(|error| error.to_string())?;
    let length = file.metadata().map_err(|error| error.to_string())?.len();
    if length == 0 || length != descriptor.artifact_bytes || length > MAX_ARTIFACT_BYTES {
        return Err("artifact size does not match bounded host admission".into());
    }
    let capacity = usize::try_from(length).map_err(|error| error.to_string())?;
    let mut bytes = Vec::new();
    bytes
        .try_reserve_exact(capacity)
        .map_err(|error| error.to_string())?;
    let mut chunk = [0_u8; 64 * 1024];
    loop {
        let count = file.read(&mut chunk).map_err(|error| error.to_string())?;
        if count == 0 {
            break;
        }
        if bytes
            .len()
            .checked_add(count)
            .filter(|size| *size <= capacity)
            .is_none()
        {
            return Err("artifact grew during admitted read".into());
        }
        bytes.extend_from_slice(&chunk[..count]);
    }
    if bytes.len() != capacity || sha256(&bytes) != descriptor.artifact_sha256 {
        return Err("exact artifact identity mismatch".into());
    }
    let index = NativeIndex::open_compiled_bytes(
        &bytes,
        &descriptor.generation_id,
        &descriptor.configuration_id,
        descriptor.generation_manifest_sha256,
        descriptor.artifact_sha256,
        MAX_ARTIFACT_BYTES,
    )
    .map_err(|error| error.to_string())?;
    let population =
        sha256(&serde_json::to_vec(index.source_identities()).map_err(|error| error.to_string())?);
    if population != descriptor.population_sha256 {
        return Err("host population identity disagrees with opened source table".into());
    }
    Ok(Arc::new(index))
}

fn digest_hits<'a>(hits: impl Iterator<Item = genesis_core::ResolvedNativeHit<'a>>) -> String {
    let mut hash = Sha256::new();
    for hit in hits {
        hash.update(hit.source.doc_id.to_le_bytes());
        hash.update(hit.source.revision_id.to_le_bytes());
        hash.update(hit.score_bits.to_le_bytes());
        hash.update(hit.source.content_blake3);
    }
    hex(&hash.finalize())
}

fn sha256(bytes: &[u8]) -> [u8; 32] {
    Sha256::digest(bytes).into()
}
fn hex(bytes: &[u8]) -> String {
    bytes.iter().map(|byte| format!("{byte:02x}")).collect()
}

struct MutablePermission(AtomicBool);
impl SourcePermissionGate for MutablePermission {
    fn may_read(&self, _source: &SourceIdentity) -> bool {
        self.0.load(Ordering::SeqCst)
    }
}

struct FixtureProvider {
    doc_id: u64,
    revision: u64,
    text: &'static str,
}
impl SourceRevisionProvider for FixtureProvider {
    fn read_revision(&self, source: &SourceIdentity) -> Result<Vec<u8>, String> {
        if source.doc_id != self.doc_id || source.revision_id != self.revision {
            return Err("host provider has no matching pinned revision".into());
        }
        Ok(self.text.as_bytes().to_vec())
    }
}

#[test]
fn pinned_readers_replacement_permission_and_reclamation_are_host_owned() {
    let temp = tempfile::tempdir().unwrap();
    let artifacts = temp.path().join("generations");
    fs::create_dir_all(&artifacts).unwrap();
    let old = build_generation(
        &artifacts,
        "rf03-generation-1",
        "source-head-1",
        source_inputs_v1(),
    );
    let old_index = open_generation(&old).unwrap();
    let mut old_reader = PinnedReader::new(Arc::clone(&old_index));
    let old_result = old_reader.query_digest("Aster");

    let source = old_index
        .source_identities()
        .iter()
        .find(|source| source.doc_id == 6)
        .unwrap();
    let binding = SourceBinding {
        doc_id: source.doc_id,
        revision_id: source.revision_id,
        content_blake3: Blake3Digest(source.content_blake3),
        span: SourceByteSpan::new(0, source.source_bytes).unwrap(),
    };
    let permission = MutablePermission(AtomicBool::new(true));
    let provider = FixtureProvider {
        doc_id: 6,
        revision: 1,
        text: "Aster café 🌌 is a pinned first revision.",
    };
    let start = provider.text.find("café").unwrap() as u32;
    let end = start + "café".len() as u32;
    let returned = old_index
        .resolve_source_slice(
            binding,
            SourceByteSpan::new(start, end).unwrap(),
            &permission,
            &provider,
        )
        .unwrap();
    assert_eq!(returned, "café".as_bytes());

    let catalog = HostCatalog::new(temp.path().join("host-catalog"));
    let first_record = catalog.publish(&old, None, true).unwrap();
    catalog.leave_incomplete_temporary_record();
    assert_eq!(
        HostCatalog::new(catalog.root.clone()).current().unwrap(),
        Some(first_record.clone())
    );

    let new = build_generation(
        &artifacts,
        "rf03-generation-2",
        "source-head-2",
        source_inputs_v2(),
    );
    let new_index = open_generation(&new).unwrap();
    let independent_reference = NativeIndex::build(
        GenerationSpec {
            generation_id: new.generation_id.clone(),
            configuration_id: SUPPORTED_CONFIGURATION_ID.into(),
            multi_field: true,
        },
        source_inputs_v2(),
    )
    .unwrap();
    let mut new_reader = PinnedReader::new(Arc::clone(&new_index));
    let mut reference_reader = PinnedReader::new(Arc::new(independent_reference));
    assert_eq!(
        new_reader.query_digest("Aster"),
        reference_reader.query_digest("Aster")
    );
    let second_record = catalog.publish(&new, Some(&first_record), true).unwrap();
    assert_eq!(second_record.generation_id, new.generation_id);

    assert_eq!(
        old_reader.query_digest("Aster"),
        old_result,
        "a pinned reader cannot switch generations"
    );
    assert_ne!(
        old_reader.query_digest("Birch"),
        new_reader.query_digest("Birch")
    );

    permission.0.store(false, Ordering::SeqCst);
    assert!(matches!(
        old_index.resolve_source_slice(
            binding,
            SourceByteSpan::new(start, end).unwrap(),
            &permission,
            &provider,
        ),
        Err(genesis_core::SourceResolutionError::PermissionDenied)
    ));
    assert_eq!(Arc::strong_count(&old_index), 2);
    drop(old_reader);
    assert_eq!(
        Arc::strong_count(&old_index),
        1,
        "reader release drops its generation pin"
    );
    assert!(second_record.generation_id != old.generation_id);
}

#[test]
fn interrupted_and_competing_publication_recover_without_replacing_incumbent() {
    let temp = tempfile::tempdir().unwrap();
    let artifacts = temp.path().join("generations");
    fs::create_dir_all(&artifacts).unwrap();
    let catalog_root = temp.path().join("host-catalog");
    let catalog = HostCatalog::new(catalog_root.clone());
    let first = build_generation(&artifacts, "rf03-publish-1", "head-1", source_inputs_v1());
    let first_record = catalog.publish(&first, None, true).unwrap();

    catalog.leave_incomplete_temporary_record();
    let after_restart = HostCatalog::new(catalog_root.clone())
        .current()
        .unwrap()
        .unwrap();
    assert_eq!(after_restart, first_record);

    let candidate = build_generation(&artifacts, "rf03-publish-2", "head-2", source_inputs_v2());
    let mut invalid = candidate.clone();
    invalid.artifact_sha256[0] ^= 0x80;
    assert!(
        open_generation(&invalid).is_err(),
        "corrupt artifact must fail before publication"
    );
    assert_eq!(
        HostCatalog::new(catalog_root.clone()).current().unwrap(),
        Some(first_record.clone())
    );

    let lost_ack = catalog.publish(&candidate, Some(&first_record), false);
    assert!(lost_ack.is_err());
    let recovered = HostCatalog::new(catalog_root.clone())
        .current()
        .unwrap()
        .unwrap();
    assert_eq!(recovered.generation_id, candidate.generation_id);

    let stale_competitor =
        build_generation(&artifacts, "rf03-publish-3", "head-3", source_inputs_v1());
    assert!(catalog
        .publish(&stale_competitor, Some(&first_record), true)
        .is_err());
    assert_eq!(
        HostCatalog::new(catalog_root).current().unwrap(),
        Some(recovered)
    );
}
