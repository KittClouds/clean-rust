use crate::correctness::feed_plain_semantics;
use crate::source::{freeze_corpus, verify_content, verify_corpus_unchanged, with_source, Access};
use crate::variants::plan_plain_source_view;
use crate::{invalid, RunResult};
use blake3::Hasher as Blake3;
use phoenix_reader_session::{plan_plain_chapter, DocumentBinding, MappingKind};
use phoenix_reader_session::{ByteRange, MappingRun, Segment};
use serde::Serialize;
use std::fs::{self, File, OpenOptions};
use std::io::{self, BufReader, BufWriter, Read, Write};
use std::path::{Path, PathBuf};
use std::time::{SystemTime, UNIX_EPOCH};

const ARTIFACT_NAME: &str = "phoenix-forge-lane-a-source-views-v01.bin";

#[derive(Serialize)]
pub(crate) struct PersistReceipt {
    pub(crate) schema: &'static str,
    pub(crate) status: &'static str,
    pub(crate) completed_unix_ns: u128,
    pub(crate) corpus_files: usize,
    pub(crate) corpus_bytes: u64,
    pub(crate) corpus_manifest_sha256: String,
    pub(crate) source_text_embedded: bool,
    pub(crate) source_files_copied: bool,
    pub(crate) mapping_runs: u64,
    pub(crate) segments: u64,
    pub(crate) line_count: u64,
    pub(crate) core_derived_payload_bytes: u64,
    pub(crate) artifact_bytes: u64,
    pub(crate) artifact_payload_blake3: String,
    pub(crate) artifact_path: String,
}

struct TempCleanup {
    path: PathBuf,
    committed: bool,
}

impl Drop for TempCleanup {
    fn drop(&mut self) {
        if !self.committed {
            let _ = fs::remove_file(&self.path);
        }
    }
}

struct DigestWriter {
    inner: BufWriter<File>,
    hasher: Blake3,
    bytes: u64,
}

impl DigestWriter {
    fn new(file: File) -> Self {
        Self {
            inner: BufWriter::with_capacity(64 * 1024, file),
            hasher: Blake3::new_derive_key("phoenix-forge-lane-a/source-view-artifact/v1"),
            bytes: 0,
        }
    }

    fn put(&mut self, bytes: &[u8]) -> io::Result<()> {
        self.inner.write_all(bytes)?;
        self.hasher.update(bytes);
        self.bytes += bytes.len() as u64;
        Ok(())
    }

    fn put_u32(&mut self, value: u32) -> io::Result<()> {
        self.put(&value.to_le_bytes())
    }

    fn put_u64(&mut self, value: u64) -> io::Result<()> {
        self.put(&value.to_le_bytes())
    }

    fn finish(mut self) -> io::Result<(File, [u8; 32], u64)> {
        self.inner.flush()?;
        let checksum = *self.hasher.finalize().as_bytes();
        self.inner.get_mut().write_all(&checksum)?;
        self.inner.flush()?;
        let file = self
            .inner
            .into_inner()
            .map_err(|error| error.into_error())?;
        file.sync_all()?;
        Ok((file, checksum, self.bytes + checksum.len() as u64))
    }
}

pub(crate) fn persist_source_views(
    root: &Path,
    expected_files: usize,
    expected_bytes: u64,
    expected_manifest_sha256: &str,
    requested_artifact_name: Option<&str>,
) -> RunResult<PersistReceipt> {
    let corpus = freeze_corpus(root)?;
    if corpus.files.len() != expected_files
        || corpus.bytes != expected_bytes
        || corpus.manifest_sha256 != expected_manifest_sha256
    {
        return Err(invalid(
            "source corpus does not match the winning benchmark receipt",
        ));
    }

    let artifacts_dir = PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("artifacts");
    fs::create_dir_all(&artifacts_dir)?;
    let artifact_name = requested_artifact_name.unwrap_or(ARTIFACT_NAME);
    if artifact_name.len() > 128
        || !artifact_name.ends_with(".bin")
        || !artifact_name
            .bytes()
            .all(|byte| byte.is_ascii_alphanumeric() || matches!(byte, b'-' | b'_' | b'.'))
        || artifact_name.starts_with('.')
    {
        return Err(invalid("artifact name must be a safe .bin filename"));
    }
    let artifact_path = artifacts_dir.join(artifact_name);
    let receipt_path = artifact_path.with_extension("receipt.json");
    if artifact_path.exists() || receipt_path.exists() {
        return Err(invalid(
            "source-view artifact already exists; refusing to overwrite",
        ));
    }
    let temporary_path = artifact_path.with_extension(format!("bin.tmp-{}", std::process::id()));
    let mut cleanup = TempCleanup {
        path: temporary_path.clone(),
        committed: false,
    };
    let file = OpenOptions::new()
        .write(true)
        .create_new(true)
        .open(&temporary_path)?;
    let mut writer = DigestWriter::new(file);
    writer.put(b"PFVIEW01")?;
    writer.put_u32(1)?;
    writer.put_u32(u32::try_from(corpus.files.len())?)?;
    writer.put(corpus.manifest_sha256.as_bytes())?;

    let mut mapping_runs = 0_u64;
    let mut segments = 0_u64;
    let mut line_count = 0_u64;
    let mut core_derived_payload_bytes = 0_u64;
    for (index, file) in corpus.files.iter().enumerate() {
        let metrics = with_source(file, Access::OwnedRead, |bytes| {
            verify_content(file, bytes)?;
            let source = std::str::from_utf8(bytes)?;
            let binding = DocumentBinding {
                workspace: [0x4b; 32],
                entry: index as u64 + 1,
                revision: 1,
                content: file.blake3,
            };
            let plan = plan_plain_chapter(source, binding)?;
            let view = plan_plain_source_view(source);
            let spec = plan.spec();
            if view.mappings.as_slice() != spec.mappings.as_ref()
                || view.segments.as_slice() != spec.segments.as_ref()
                || view.spoken_len != spec.spoken.len()
            {
                return Err(invalid(format!(
                    "source-view parity check failed: {}",
                    file.relative_name
                )));
            }
            let mut planned = Blake3::new_derive_key("phoenix-forge-lane-a/persist-parity/v1");
            let mut viewed = Blake3::new_derive_key("phoenix-forge-lane-a/persist-parity/v1");
            feed_plain_semantics(
                &mut planned,
                source,
                binding,
                spec.spoken.len(),
                &spec.mappings,
                &spec.segments,
            );
            feed_plain_semantics(
                &mut viewed,
                source,
                binding,
                view.spoken_len,
                &view.mappings,
                &view.segments,
            );
            if planned.finalize() != viewed.finalize() {
                return Err(invalid(format!(
                    "source-view digest check failed: {}",
                    file.relative_name
                )));
            }

            writer.put_u32(u32::try_from(file.relative_name.len())?)?;
            writer.put(file.relative_name.as_bytes())?;
            writer.put_u64(file.bytes)?;
            writer.put(&file.blake3)?;
            writer.put_u32(u32::try_from(view.line_count)?)?;
            writer.put_u64(view.spoken_len as u64)?;
            writer.put_u32(u32::try_from(view.mappings.len())?)?;
            writer.put_u32(u32::try_from(view.segments.len())?)?;
            for mapping in &view.mappings {
                writer.put_u32(mapping.source.start)?;
                writer.put_u32(mapping.source.end)?;
                writer.put_u32(mapping.spoken.start)?;
                writer.put_u32(mapping.spoken.end)?;
                writer.put(&[mapping_kind_tag(mapping.kind)])?;
                writer.put_u32(mapping.rule)?;
            }
            for segment in &view.segments {
                writer.put_u32(segment.chapter)?;
                writer.put_u32(segment.sentence)?;
                writer.put_u32(segment.source.start)?;
                writer.put_u32(segment.source.end)?;
                writer.put_u32(segment.spoken.start)?;
                writer.put_u32(segment.spoken.end)?;
            }
            Ok((
                view.line_count as u64,
                view.mappings.len() as u64,
                view.segments.len() as u64,
                (view.mappings.capacity()
                    * std::mem::size_of::<phoenix_reader_session::MappingRun>()
                    + view.segments.capacity()
                        * std::mem::size_of::<phoenix_reader_session::Segment>())
                    as u64,
            ))
        })?;
        line_count += metrics.0;
        mapping_runs += metrics.1;
        segments += metrics.2;
        core_derived_payload_bytes += metrics.3;
    }
    verify_corpus_unchanged(&corpus)?;
    let (file, checksum, artifact_bytes) = writer.finish()?;
    drop(file);
    fs::rename(&temporary_path, &artifact_path)?;
    cleanup.committed = true;
    if let Err(error) = verify_artifact(&artifact_path, &corpus) {
        let _ = fs::remove_file(&artifact_path);
        return Err(error);
    }
    verify_corpus_unchanged(&corpus)?;

    let receipt = PersistReceipt {
        schema: "phoenix-forge-source-view-snapshot-v1",
        status: "PASS",
        completed_unix_ns: SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .unwrap_or_default()
            .as_nanos(),
        corpus_files: corpus.files.len(),
        corpus_bytes: corpus.bytes,
        corpus_manifest_sha256: corpus.manifest_sha256,
        source_text_embedded: false,
        source_files_copied: false,
        mapping_runs,
        segments,
        line_count,
        core_derived_payload_bytes,
        artifact_bytes,
        artifact_payload_blake3: crate::hex(&checksum),
        artifact_path: artifact_path.display().to_string(),
    };
    match write_receipt(&receipt_path, &receipt) {
        Ok(()) => Ok(receipt),
        Err(error) => {
            let _ = fs::remove_file(&artifact_path);
            Err(error)
        }
    }
}

fn verify_artifact(path: &Path, corpus: &crate::source::Corpus) -> RunResult<()> {
    let file = File::open(path)?;
    let file_bytes = file.metadata()?.len();
    let mut reader = BufReader::with_capacity(64 * 1024, file);
    let mut hasher = Blake3::new_derive_key("phoenix-forge-lane-a/source-view-artifact/v1");
    if take::<8>(&mut reader, &mut hasher)? != *b"PFVIEW01" {
        return Err(invalid("source-view artifact magic mismatch"));
    }
    if u32::from_le_bytes(take::<4>(&mut reader, &mut hasher)?) != 1 {
        return Err(invalid("unsupported source-view artifact version"));
    }
    let documents = u32::from_le_bytes(take::<4>(&mut reader, &mut hasher)?) as usize;
    if documents != corpus.files.len() {
        return Err(invalid("source-view artifact document count mismatch"));
    }
    let manifest = take::<64>(&mut reader, &mut hasher)?;
    if manifest != *corpus.manifest_sha256.as_bytes() {
        return Err(invalid("source-view artifact corpus manifest mismatch"));
    }

    for (index, source_file) in corpus.files.iter().enumerate() {
        let name_len = u32::from_le_bytes(take::<4>(&mut reader, &mut hasher)?) as usize;
        if name_len > 1024 {
            return Err(invalid("source-view artifact filename length is invalid"));
        }
        let name = take_vec(&mut reader, &mut hasher, name_len)?;
        if name != source_file.relative_name.as_bytes() {
            return Err(invalid("source-view artifact filename order mismatch"));
        }
        let source_bytes = u64::from_le_bytes(take::<8>(&mut reader, &mut hasher)?);
        let content_hash = take::<32>(&mut reader, &mut hasher)?;
        if source_bytes != source_file.bytes || content_hash != source_file.blake3 {
            return Err(invalid("source-view artifact source identity mismatch"));
        }
        let line_count = u32::from_le_bytes(take::<4>(&mut reader, &mut hasher)?) as usize;
        let spoken_len = u64::from_le_bytes(take::<8>(&mut reader, &mut hasher)?) as usize;
        let mapping_count = u32::from_le_bytes(take::<4>(&mut reader, &mut hasher)?) as usize;
        let segment_count = u32::from_le_bytes(take::<4>(&mut reader, &mut hasher)?) as usize;
        if mapping_count as u64 > file_bytes / 21 || segment_count as u64 > file_bytes / 24 {
            return Err(invalid(
                "source-view artifact range count exceeds file bounds",
            ));
        }
        let mut mappings = Vec::with_capacity(mapping_count);
        for _ in 0..mapping_count {
            mappings.push(MappingRun {
                source: ByteRange {
                    start: u32::from_le_bytes(take::<4>(&mut reader, &mut hasher)?),
                    end: u32::from_le_bytes(take::<4>(&mut reader, &mut hasher)?),
                },
                spoken: ByteRange {
                    start: u32::from_le_bytes(take::<4>(&mut reader, &mut hasher)?),
                    end: u32::from_le_bytes(take::<4>(&mut reader, &mut hasher)?),
                },
                kind: mapping_kind_from_tag(take::<1>(&mut reader, &mut hasher)?[0])?,
                rule: u32::from_le_bytes(take::<4>(&mut reader, &mut hasher)?),
            });
        }
        let mut segments = Vec::with_capacity(segment_count);
        for _ in 0..segment_count {
            segments.push(Segment {
                chapter: u32::from_le_bytes(take::<4>(&mut reader, &mut hasher)?),
                sentence: u32::from_le_bytes(take::<4>(&mut reader, &mut hasher)?),
                source: ByteRange {
                    start: u32::from_le_bytes(take::<4>(&mut reader, &mut hasher)?),
                    end: u32::from_le_bytes(take::<4>(&mut reader, &mut hasher)?),
                },
                spoken: ByteRange {
                    start: u32::from_le_bytes(take::<4>(&mut reader, &mut hasher)?),
                    end: u32::from_le_bytes(take::<4>(&mut reader, &mut hasher)?),
                },
            });
        }

        let verified = with_source(source_file, Access::OwnedRead, |bytes| {
            verify_content(source_file, bytes)?;
            let source = std::str::from_utf8(bytes)?;
            let binding = DocumentBinding {
                workspace: [0x4b; 32],
                entry: index as u64 + 1,
                revision: 1,
                content: source_file.blake3,
            };
            let plan = plan_plain_chapter(source, binding)?;
            let view = plan_plain_source_view(source);
            let spec = plan.spec();
            Ok(view.line_count == line_count
                && view.spoken_len == spoken_len
                && view.mappings == mappings
                && view.segments == segments
                && spec.mappings.as_ref() == mappings
                && spec.segments.as_ref() == segments)
        })?;
        if !verified {
            return Err(invalid(format!(
                "source-view artifact read-back mismatch: {}",
                source_file.relative_name
            )));
        }
    }

    let mut stored_checksum = [0_u8; 32];
    reader.read_exact(&mut stored_checksum)?;
    let mut trailing = [0_u8; 1];
    if reader.read(&mut trailing)? != 0 {
        return Err(invalid("source-view artifact has trailing bytes"));
    }
    if stored_checksum != *hasher.finalize().as_bytes() {
        return Err(invalid("source-view artifact checksum mismatch"));
    }
    Ok(())
}

fn take<const N: usize>(reader: &mut impl Read, hasher: &mut Blake3) -> io::Result<[u8; N]> {
    let mut bytes = [0_u8; N];
    reader.read_exact(&mut bytes)?;
    hasher.update(&bytes);
    Ok(bytes)
}

fn take_vec(reader: &mut impl Read, hasher: &mut Blake3, len: usize) -> io::Result<Vec<u8>> {
    let mut bytes = Vec::new();
    bytes.try_reserve_exact(len).map_err(|_| {
        io::Error::new(
            io::ErrorKind::OutOfMemory,
            "artifact field allocation failed",
        )
    })?;
    bytes.resize(len, 0);
    reader.read_exact(&mut bytes)?;
    hasher.update(&bytes);
    Ok(bytes)
}

fn mapping_kind_from_tag(tag: u8) -> RunResult<MappingKind> {
    match tag {
        0 => Ok(MappingKind::Copy),
        1 => Ok(MappingKind::Replace),
        2 => Ok(MappingKind::Omit),
        3 => Ok(MappingKind::Insert),
        _ => Err(invalid("source-view artifact mapping kind is invalid")),
    }
}

fn mapping_kind_tag(kind: MappingKind) -> u8 {
    match kind {
        MappingKind::Copy => 0,
        MappingKind::Replace => 1,
        MappingKind::Omit => 2,
        MappingKind::Insert => 3,
    }
}

fn write_receipt(path: &Path, receipt: &PersistReceipt) -> RunResult<()> {
    let data = serde_json::to_vec_pretty(receipt)?;
    let result = (|| {
        let mut file = OpenOptions::new().write(true).create_new(true).open(path)?;
        file.write_all(&data)?;
        file.sync_all()?;
        Ok(())
    })();
    if result.is_err() {
        let _ = fs::remove_file(path);
    }
    result
}
