//! PHXEM001 exact pages: write through the shared phoenix-native writer, then parse the stored
//! bytes with the header, identity and value checks needed for exact refinement.

use std::path::Path;

use phoenix_memory_embeddings::{
    compute_artifact_hash, write_embedding_pages_new, EmbeddingPageHeaderV1,
    EmbeddingPageWriteAuthority, EmbeddingRowV1,
};

use crate::error::{OrganError, Result};

const PHXEM_MAGIC: [u8; 8] = *b"PHXEM001";
const PHXEM_VERSION: u32 = 1;

/// Writes a PHXEM001 page to `path`, reads back its bytes and removes the scratch file.
pub fn write_exact_page_bytes(
    path: &Path,
    authority: EmbeddingPageWriteAuthority,
    rows: &[EmbeddingRowV1],
    vectors: &[f32],
) -> Result<Vec<u8>> {
    let _ = std::fs::remove_file(path);
    let pages = write_embedding_pages_new(path, authority, rows, vectors)?;
    drop(pages);
    let bytes = std::fs::read(path)?;
    std::fs::remove_file(path)?;
    Ok(bytes)
}

/// Parses and verifies a stored PHXEM001 payload for exact refinement.
///
/// Returns the header and the dense f32 slab. Any mismatch in magic, version, row count,
/// dimension, artifact identity, vector extent or finiteness is an integrity failure.
pub fn parse_exact_payload(
    bytes: &[u8],
    rows: usize,
    dimension: u32,
) -> Result<(EmbeddingPageHeaderV1, Vec<f32>)> {
    let header_len = std::mem::size_of::<EmbeddingPageHeaderV1>();
    let header_bytes = bytes.get(..header_len).ok_or_else(|| {
        OrganError::Integrity("stored PHXEM001 payload is shorter than its header".into())
    })?;
    let header: EmbeddingPageHeaderV1 = bytemuck::pod_read_unaligned(header_bytes);
    if header.magic != PHXEM_MAGIC || header.version != PHXEM_VERSION {
        return Err(OrganError::Integrity(
            "PHXEM001 magic or version mismatch".into(),
        ));
    }
    if header.row_count != rows as u64 || header.dimension != dimension {
        return Err(OrganError::Integrity(format!(
            "PHXEM001 declares {} rows of dimension {}; the passport requires {rows} of {dimension}",
            header.row_count, header.dimension
        )));
    }
    if header.total_len != bytes.len() as u64 {
        return Err(OrganError::Integrity(
            "PHXEM001 total length differs from the stored payload".into(),
        ));
    }
    if compute_artifact_hash(&header) != header.artifact_hash {
        return Err(OrganError::Integrity(
            "PHXEM001 artifact hash does not match its header".into(),
        ));
    }
    let expected_values = rows
        .checked_mul(dimension as usize)
        .ok_or_else(|| OrganError::Integrity("exact value count overflows".into()))?;
    let vectors_start = usize::try_from(header.vectors_offset)
        .map_err(|_| OrganError::Integrity("vector offset does not fit in memory".into()))?;
    let vectors_len = usize::try_from(header.vectors_len)
        .map_err(|_| OrganError::Integrity("vector length does not fit in memory".into()))?;
    if vectors_len
        != expected_values
            .checked_mul(4)
            .ok_or_else(|| OrganError::Integrity("exact byte count overflows".into()))?
    {
        return Err(OrganError::Integrity(
            "PHXEM001 vector extent does not match rows × dimension".into(),
        ));
    }
    let vectors_end = vectors_start
        .checked_add(vectors_len)
        .ok_or_else(|| OrganError::Integrity("vector range overflows".into()))?;
    let slab = bytes.get(vectors_start..vectors_end).ok_or_else(|| {
        OrganError::Integrity("vector bytes are absent from the stored payload".into())
    })?;
    let mut values = Vec::with_capacity(expected_values);
    for chunk in slab.chunks_exact(4) {
        let value = f32::from_le_bytes(chunk.try_into().expect("chunks_exact yields four bytes"));
        if !value.is_finite() {
            return Err(OrganError::Integrity(
                "non-finite value in the exact slab".into(),
            ));
        }
        values.push(value);
    }
    Ok((header, values))
}
