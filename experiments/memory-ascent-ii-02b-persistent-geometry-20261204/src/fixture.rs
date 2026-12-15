use std::path::{Path, PathBuf};

use phoenix_memory_embeddings::{
    EmbeddingPageHeaderV1, EmbeddingPageWriteAuthority, EmbeddingRowV1, ROW_FLAG_NORMALIZED,
    write_embedding_pages_new,
};
use phoenix_turboquant::{ArtifactAuthority, write_quantized_artifact_new};
use sha2::{Digest, Sha256};

use memory_ascent_bc1::{PayloadIdentity, RevisionRef};

pub const ROWS: usize = 4096;
pub const DIMENSION: usize = 768;
pub const SOURCE_COUNT: usize = 64;
pub const ROWS_PER_SOURCE: usize = ROWS / SOURCE_COUNT;
pub const TOP_K: usize = 64;
pub const OUTPUT_K: usize = 10;
pub const QUERIES_PER_WIDTH: usize = 16;

#[derive(Clone, Debug)]
pub struct SourceDocument {
    pub source_id: u64,
    pub reference: RevisionRef,
    pub bytes: Vec<u8>,
    pub digest: [u8; 32],
    pub content_hash: [u8; 32],
}

#[derive(Clone, Debug)]
pub struct Fixture {
    pub run_dir: PathBuf,
    pub exact_path: PathBuf,
    pub quantized_paths: [(u8, PathBuf); 2],
    pub rows: Vec<EmbeddingRowV1>,
    pub vector_value_count: usize,
    pub vector_values_sha256: [u8; 32],
    pub queries: Vec<Vec<f32>>,
    pub sources: Vec<SourceDocument>,
    pub collection: RevisionRef,
    pub header: EmbeddingPageHeaderV1,
    pub producer_id: String,
    pub config_digest: PayloadIdentity,
}

pub fn create(run_dir: impl AsRef<Path>) -> Result<Fixture, Box<dyn std::error::Error>> {
    let run_dir = run_dir.as_ref().to_path_buf();
    let p0_dir = run_dir.join("p0-file-reference");
    std::fs::create_dir_all(&p0_dir)?;
    let sources = synthetic_sources()?;
    let (rows, vectors, queries) = synthetic_vectors(&sources);
    let seed = 2026120402_u64;
    let hash = |label: &[u8]| {
        let mut state = blake3::Hasher::new();
        state.update(b"memory-ascent-ii-02b-synthetic-space-v1");
        state.update(label);
        state.update(&seed.to_le_bytes());
        *state.finalize().as_bytes()
    };
    let authority = EmbeddingPageWriteAuthority {
        generation_hash: hash(b"generation"),
        source_set_hash: source_set_hash(&sources),
        model_identity_hash: hash(b"deterministic-vector-generator"),
        model_asset_hash: hash(b"no-model-assets"),
        config_hash: hash(b"unit-f32-inner-product-d768"),
        dimension: DIMENSION as u32,
    };
    let exact_path = p0_dir.join("exact.phxe1");
    let pages = write_embedding_pages_new(&exact_path, authority, &rows, &vectors)?;
    let header = *pages.header();
    let ids: Vec<u64> = rows.iter().map(|row| row.subject_id).collect();
    let tq_authority = ArtifactAuthority::from_embedding_header(&header);
    let quantized_paths = [
        (2_u8, p0_dir.join("quantized-2bit.phxq1")),
        (4_u8, p0_dir.join("quantized-4bit.phxq1")),
    ];
    for (bits, path) in &quantized_paths {
        let _verified =
            write_quantized_artifact_new(path, tq_authority, &ids, &vectors, DIMENSION, *bits)?;
    }
    let vector_value_count = vectors.len();
    let vector_values_sha256 = Sha256::digest(bytemuck::cast_slice(&vectors)).into();
    let producer_id = "deterministic-synthetic-vector-generator/v1".to_owned();
    let config_digest = PayloadIdentity(hash(b"numerical-space-config"));
    let collection = RevisionRef::new("ma:vector-population:synthetic-ii02b", "members-v1");
    Ok(Fixture {
        run_dir,
        exact_path,
        quantized_paths,
        rows,
        vector_value_count,
        vector_values_sha256,
        queries,
        sources,
        collection,
        header,
        producer_id,
        config_digest,
    })
}

fn synthetic_sources() -> Result<Vec<SourceDocument>, Box<dyn std::error::Error>> {
    let mut bytes = Vec::with_capacity(ROWS_PER_SOURCE * 48);
    let mut intervals = Vec::with_capacity(ROWS_PER_SOURCE);
    for occurrence in 0..ROWS_PER_SOURCE {
        let start = u32::try_from(bytes.len())?;
        let text = format!("Occurrence {occurrence:02}: bounded source evidence.\r\n");
        bytes.extend_from_slice(text.as_bytes());
        let end = u32::try_from(bytes.len())?;
        intervals.push((start, end));
    }
    let content_hash = *blake3::hash(&bytes).as_bytes();
    let digest: [u8; 32] = Sha256::digest(&bytes).into();
    let mut sources = Vec::with_capacity(SOURCE_COUNT);
    for index in 0..SOURCE_COUNT {
        sources.push(SourceDocument {
            source_id: index as u64 + 1,
            reference: RevisionRef::new(
                format!("ma:source:synthetic:{index:04}"),
                format!("source-v1-{index:04}"),
            ),
            bytes: bytes.clone(),
            digest,
            content_hash,
        });
    }
    if intervals.len() != ROWS_PER_SOURCE {
        return Err("source interval fixture cardinality mismatch".into());
    }
    Ok(sources)
}

fn synthetic_vectors(sources: &[SourceDocument]) -> (Vec<EmbeddingRowV1>, Vec<f32>, Vec<Vec<f32>>) {
    let mut vectors = Vec::with_capacity(ROWS * DIMENSION);
    for row in 0..ROWS {
        let mut rng =
            SplitMix64(0x9e37_79b9_7f4a_7c15 ^ (row as u64).wrapping_mul(0xd6e8_feb8_6659_fd93));
        let start = vectors.len();
        for _ in 0..DIMENSION {
            let value = ((rng.next() >> 40) as i32 - (1 << 23)) as f32 / (1 << 23) as f32;
            vectors.push(value);
        }
        normalize(&mut vectors[start..]);
    }
    let mut rows = Vec::with_capacity(ROWS);
    for index in 0..ROWS {
        let source_index = index / ROWS_PER_SOURCE;
        let local = index % ROWS_PER_SOURCE;
        let (source_start, source_end) = if index == 1 {
            // Two distinct typed occurrences intentionally share a source interval.
            let first_end = sources[0]
                .bytes
                .windows(2)
                .position(|window| window == b"\r\n")
                .map(|position| position + 2)
                .unwrap_or(0);
            (0, first_end as u32)
        } else {
            let before = if local == 0 {
                0
            } else {
                sources[source_index].bytes[..]
                    .split_inclusive(|byte| *byte == b'\n')
                    .take(local)
                    .map(<[u8]>::len)
                    .sum::<usize>()
            };
            let line = sources[source_index]
                .bytes
                .split_inclusive(|byte| *byte == b'\n')
                .nth(local)
                .expect("source line exists");
            (before as u32, (before + line.len()) as u32)
        };
        rows.push(EmbeddingRowV1 {
            subject_id: index as u64 + 1,
            source_id: sources[source_index].source_id,
            content_hash: sources[source_index].content_hash,
            vector_start: (index * DIMENSION) as u64,
            source_start,
            source_end,
            ordinal: index as u32,
            dimension: DIMENSION as u32,
            source_kind: 1,
            content_kind: if index == 1 { 2 } else { 1 },
            flags: ROW_FLAG_NORMALIZED,
            reserved: [0; 2],
        });
    }
    let queries = (0..QUERIES_PER_WIDTH)
        .map(|index| {
            let mut rng = SplitMix64(
                0xa076_1d64_78bd_642f ^ (index as u64).wrapping_mul(0xe703_7ed1_a0b4_28db),
            );
            let mut query: Vec<f32> = (0..DIMENSION)
                .map(|_| ((rng.next() >> 40) as i32 - (1 << 23)) as f32 / (1 << 23) as f32)
                .collect();
            normalize(&mut query);
            query
        })
        .collect();
    (rows, vectors, queries)
}

fn normalize(values: &mut [f32]) {
    let norm = values
        .iter()
        .map(|value| f64::from(*value).powi(2))
        .sum::<f64>()
        .sqrt();
    for value in values {
        *value = (f64::from(*value) / norm) as f32;
    }
}

fn source_set_hash(sources: &[SourceDocument]) -> [u8; 32] {
    let mut hash = blake3::Hasher::new();
    hash.update(b"memory-ascent-ii-02b-source-set-v1");
    for source in sources {
        hash.update(source.reference.resource_id.as_bytes());
        hash.update(source.reference.revision_id.as_bytes());
        hash.update(&source.digest);
    }
    *hash.finalize().as_bytes()
}

#[derive(Clone, Copy)]
struct SplitMix64(u64);

impl SplitMix64 {
    fn next(&mut self) -> u64 {
        self.0 = self.0.wrapping_add(0x9e37_79b9_7f4a_7c15);
        let mut value = self.0;
        value = (value ^ (value >> 30)).wrapping_mul(0xbf58_476d_1ce4_e5b9);
        value = (value ^ (value >> 27)).wrapping_mul(0x94d0_49bb_1331_11eb);
        value ^ (value >> 31)
    }
}
