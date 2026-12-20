use crate::{PopulationFixture, MAX_FIXTURE_BYTES};
use memmap2::MmapOptions;
use serde::Serialize;
use sha2::{Digest, Sha256};
use std::fs::File;
use std::path::Path;
use std::time::Instant;

#[derive(Debug, Clone, Serialize)]
pub struct LoadReceipt {
    pub source_bytes: u64,
    pub source_sha256: String,
    pub mapped_read_only: bool,
    pub first_line_bytes: usize,
    pub parse_ns: u128,
    pub materialized_vector_values: u64,
    pub note: String,
}

pub fn load_population(path: &Path) -> Result<(PopulationFixture, LoadReceipt), String> {
    let file = File::open(path).map_err(|e| format!("open {}: {e}", path.display()))?;
    let length = file.metadata().map_err(|e| e.to_string())?.len() as usize;
    if length == 0 || length > MAX_FIXTURE_BYTES {
        return Err("fixture byte admission failed".into());
    }
    // The fixture is frozen and opened read-only; the mapping is consumed before
    // any writer can mutate it. Parsing materializes typed vectors afterward.
    let map = unsafe { MmapOptions::new().map(&file).map_err(|e| e.to_string())? };
    if map.len() != length {
        return Err("mapped fixture length changed".into());
    }
    let first_line_bytes = memchr::memchr(b'\n', &map).unwrap_or(map.len());
    let hash = format!("{:x}", Sha256::digest(&map));
    let start = Instant::now();
    let fixture: PopulationFixture =
        serde_json::from_slice(&map).map_err(|e| format!("decode fixture: {e}"))?;
    let parse_ns = start.elapsed().as_nanos();
    let materialized_vector_values = fixture
        .candidate_vectors
        .iter()
        .map(|v| v.len() as u64)
        .sum::<u64>()
        + fixture.query.len() as u64
        + fixture
            .actions
            .iter()
            .map(|a| match a {
                crate::RankAction::Insert { vector, .. }
                | crate::RankAction::Update { vector, .. } => vector.len() as u64,
                crate::RankAction::Delete { .. } => 0,
            })
            .sum::<u64>();
    Ok((
        fixture,
        LoadReceipt {
            source_bytes: length as u64,
            source_sha256: hash,
            mapped_read_only: true,
            first_line_bytes,
            parse_ns,
            materialized_vector_values,
            note: "mmap is zero-copy byte acquisition; serde_json allocates typed vectors".into(),
        },
    ))
}
