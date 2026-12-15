use crate::persistence::{map_frozen, PageBody, TreeBody};
use crate::{read_limited, Error, MAX_FIXTURE_BYTES, MAX_TOTAL_INPUT_BYTES};
use serde::Deserialize;
use std::path::Path;
use std::time::Instant;

#[derive(Debug, Deserialize)]
struct PopulationManifest {
    population_revision: String,
    fixtures: Vec<StorageEntry>,
}
#[derive(Debug, Deserialize)]
struct StorageEntry {
    #[serde(default)]
    path: String,
    #[serde(default)]
    role: String,
    #[serde(default)]
    payload_bytes: usize,
    #[serde(default)]
    edits: Vec<StorageEdit>,
}
#[derive(Debug, Deserialize, Clone)]
struct StorageEdit {
    step: usize,
    offset: usize,
    length: usize,
    pattern: String,
}

#[derive(Debug, Clone, serde::Serialize)]
pub struct StorageCell {
    pub role: String,
    pub layout: String,
    pub page_size: usize,
    pub generations: usize,
    pub updates: usize,
    pub touched_pages_total: u64,
    pub layout_index_bytes: u64,
    pub update_discovery_ns: u128,
    pub layout_build_ns: u128,
    pub build_ns_vec: u128,
    pub build_ns_tree: u128,
    pub build_ns_full: u128,
    pub full_generation_ns: u128,
    pub vec_cow_generation_ns: u128,
    pub tree_cow_generation_ns: u128,
    pub full_retained_payload_bytes: u64,
    pub vec_retained_payload_bytes: u64,
    pub tree_retained_payload_bytes: u64,
    pub vec_index_bytes_lower_bound: u64,
    pub tree_index_bytes_lower_bound: u64,
    pub logical_bytes_read_full: u64,
    pub logical_bytes_read_cow: u64,
    pub parity: bool,
    pub full_final_sha256: String,
    pub vec_final_sha256: String,
    pub tree_final_sha256: String,
}

#[derive(Debug, Default, serde::Serialize)]
pub struct StorageReceipt {
    pub population_revision: String,
    pub cells: Vec<StorageCell>,
    pub mismatches: u64,
    pub elapsed_ns: u128,
    pub physical_io: String,
    pub cold_cache: String,
    pub peak_private_memory: String,
}

pub fn evaluate_frozen_storage(root: &Path) -> Result<StorageReceipt, Error> {
    let manifest_path = root.join("POPULATION-MANIFEST-GF05-V03.json");
    let manifest_bytes = read_limited(&manifest_path, MAX_FIXTURE_BYTES)?;
    if manifest_bytes.len() > MAX_FIXTURE_BYTES {
        return Err(Error::Limit("population manifest"));
    }
    let manifest: PopulationManifest = serde_json::from_slice(&manifest_bytes)
        .map_err(|_| Error::InvalidFixture("population manifest"))?;
    let entries: Vec<_> = manifest
        .fixtures
        .into_iter()
        .filter(|x| x.path.starts_with("storage-"))
        .collect();
    let input_total: usize = entries.iter().map(|x| x.payload_bytes).sum();
    if input_total > MAX_TOTAL_INPUT_BYTES {
        return Err(Error::Limit("storage fixture aggregate"));
    }
    let start = Instant::now();
    let mut out = StorageReceipt {
        population_revision: manifest.population_revision,
        physical_io: "not_measured; no device counters collected".into(),
        cold_cache: "unavailable; no cache flush or isolated cold runner".into(),
        peak_private_memory: "unavailable; process peak counters not captured".into(),
        ..Default::default()
    };
    for entry in entries {
        if entry.edits.is_empty()
            || entry
                .edits
                .iter()
                .any(|e| e.length == 0 || (e.pattern != "clustered" && e.pattern != "dispersed"))
        {
            return Err(Error::InvalidFixture("storage mutation contract"));
        }
        let mapped = map_frozen(
            &root.join("data/gf05-frozen").join(&entry.path),
            MAX_FIXTURE_BYTES as u64,
        )?;
        if mapped.len() != entry.payload_bytes {
            return Err(Error::InvalidFixture("storage payload length"));
        }
        for page_size in [4096usize, 16384, 65536] {
            for shuffled in [false, true] {
                let cell = run_cell(&mapped, &entry, page_size, shuffled)?;
                if !cell.parity {
                    out.mismatches += 1;
                }
                out.cells.push(cell);
            }
        }
    }
    out.elapsed_ns = start.elapsed().as_nanos();
    Ok(out)
}

fn run_cell(
    bytes: &[u8],
    entry: &StorageEntry,
    page_size: usize,
    shuffled: bool,
) -> Result<StorageCell, Error> {
    let logical_pages = bytes.len() / page_size;
    if logical_pages * page_size != bytes.len() {
        return Err(Error::InvalidFixture("non-integral page fixture"));
    }
    let layout_start = Instant::now();
    let page_map = if shuffled {
        shuffled_pages(logical_pages, entry.payload_bytes as u64 ^ page_size as u64)
    } else {
        (0..logical_pages).collect()
    };
    let mut layout_bytes = vec![0u8; bytes.len()];
    for logical_page in 0..logical_pages {
        let from = logical_page * page_size;
        let to = page_map[logical_page] * page_size;
        layout_bytes[to..to + page_size].copy_from_slice(&bytes[from..from + page_size]);
    }
    let layout_build_ns = layout_start.elapsed().as_nanos();
    let map_offset = |offset: usize| -> Result<usize, Error> {
        if offset >= bytes.len() {
            return Err(Error::InvalidFixture("edit offset"));
        }
        let page = offset / page_size;
        let mapped = page_map[page]
            .checked_mul(page_size)
            .and_then(|p| p.checked_add(offset % page_size))
            .ok_or(Error::Overflow)?;
        if mapped >= bytes.len() {
            return Err(Error::InvalidFixture("shuffled edit offset"));
        }
        Ok(mapped)
    };

    let build_full_start = Instant::now();
    let full_base = layout_bytes.clone();
    let build_ns_full = build_full_start.elapsed().as_nanos();
    let build_vec_start = Instant::now();
    let vec_base = PageBody::new(&layout_bytes, page_size)?;
    let build_ns_vec = build_vec_start.elapsed().as_nanos();
    let build_tree_start = Instant::now();
    let tree_base = TreeBody::new(&layout_bytes, page_size)?;
    let build_ns_tree = build_tree_start.elapsed().as_nanos();
    let vec_index_bytes = vec_base.pointer_bytes() as u64;
    let tree_index_bytes = tree_base.pointer_bytes_lower_bound() as u64;
    let mut vec_roots = vec![vec_base];
    let mut tree_roots = vec![tree_base];
    let mut full_roots: Vec<Vec<u8>> = vec![full_base];
    let mut vec_bytes = 0u64;
    let mut tree_bytes = 0u64;
    let mut touched_total = 0u64;
    let mut vec_time = 0u128;
    let mut tree_time = 0u128;
    let mut full_time = 0u128;
    let mut discovery_time = 0u128;
    let batch = entry.edits.len().div_ceil(16);
    for chunk in entry.edits.chunks(batch) {
        let t_discovery = Instant::now();
        let mut ops = Vec::new();
        for edit in chunk {
            for j in 0..edit.length {
                let logical = (edit.offset + j) % bytes.len();
                ops.push((map_offset(logical)?, edit_byte(edit, j)));
            }
        }
        let mut touched_pages: Vec<usize> =
            ops.iter().map(|(offset, _)| offset / page_size).collect();
        touched_pages.sort_unstable();
        touched_pages.dedup();
        discovery_time += t_discovery.elapsed().as_nanos();
        let t_full = Instant::now();
        let mut full = full_roots.last().ok_or(Error::Integrity)?.clone();
        for &(offset, value) in &ops {
            full[offset] = value;
        }
        full_time += t_full.elapsed().as_nanos();

        let t_vec = Instant::now();
        let mut vec_next = vec_roots.last().ok_or(Error::Integrity)?.clone();
        for &(offset, value) in &ops {
            vec_next.update(offset, value)?;
        }
        vec_time += t_vec.elapsed().as_nanos();

        let t_tree = Instant::now();
        let mut tree_next = tree_roots.last().ok_or(Error::Integrity)?.clone();
        for &(offset, value) in &ops {
            tree_next.update(offset, value)?;
        }
        tree_time += t_tree.elapsed().as_nanos();
        touched_total += touched_pages.len() as u64;
        vec_bytes += touched_pages.len() as u64 * page_size as u64;
        tree_bytes += touched_pages.len() as u64 * page_size as u64;
        full_roots.push(full);
        vec_roots.push(vec_next);
        tree_roots.push(tree_next);
    }
    let final_full = full_roots.last().ok_or(Error::Integrity)?;
    let vec_final = vec_roots.last().ok_or(Error::Integrity)?;
    let tree_final = tree_roots.last().ok_or(Error::Integrity)?;
    let mut parity = true;
    let mut vec_materialized = Vec::with_capacity(bytes.len());
    let mut tree_materialized = Vec::with_capacity(bytes.len());
    for physical in 0..bytes.len() {
        let v = vec_final.get(physical).ok_or(Error::Integrity)?;
        let t = tree_final.get(physical).ok_or(Error::Integrity)?;
        parity &= v == final_full[physical];
        parity &= t == final_full[physical];
        vec_materialized.push(v);
        tree_materialized.push(t);
    }
    let generations = full_roots.len().saturating_sub(1) as u64;
    let payload = bytes.len() as u64;
    let vec_index_all = vec_index_bytes * (generations + 1);
    let tree_index_all = tree_index_bytes * (generations + 1);
    Ok(StorageCell {
        role: entry.role.clone(),
        layout: if shuffled { "shuffled" } else { "natural" }.into(),
        page_size,
        generations: generations as usize,
        updates: entry.edits.len(),
        touched_pages_total: touched_total,
        layout_index_bytes: (logical_pages * std::mem::size_of::<usize>()) as u64,
        update_discovery_ns: discovery_time,
        layout_build_ns,
        build_ns_vec,
        build_ns_tree,
        build_ns_full,
        full_generation_ns: full_time,
        vec_cow_generation_ns: vec_time,
        tree_cow_generation_ns: tree_time,
        full_retained_payload_bytes: payload * (generations + 1),
        vec_retained_payload_bytes: payload + vec_bytes,
        tree_retained_payload_bytes: payload + tree_bytes,
        vec_index_bytes_lower_bound: vec_index_all,
        tree_index_bytes_lower_bound: tree_index_all,
        logical_bytes_read_full: payload * generations,
        logical_bytes_read_cow: payload + vec_bytes,
        parity,
        full_final_sha256: crate::authority::digest(final_full),
        vec_final_sha256: crate::authority::digest(&vec_materialized),
        tree_final_sha256: crate::authority::digest(&tree_materialized),
    })
}

fn edit_byte(edit: &StorageEdit, j: usize) -> u8 {
    ((edit.step.wrapping_mul(17) ^ j.wrapping_mul(31)) & 0xff) as u8
}

fn shuffled_pages(n: usize, seed: u64) -> Vec<usize> {
    let mut map: Vec<usize> = (0..n).collect();
    let mut state = seed.max(1);
    for i in (1..n).rev() {
        state ^= state << 13;
        state ^= state >> 7;
        state ^= state << 17;
        map.swap(i, (state as usize) % (i + 1));
    }
    map
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn v03_manifest_filters_non_storage_fixture_records() {
        let root = Path::new(env!("CARGO_MANIFEST_DIR")).join("../..");
        let bytes = read_limited(
            &root.join("POPULATION-MANIFEST-GF05-V03.json"),
            MAX_FIXTURE_BYTES,
        )
        .unwrap();
        let manifest: PopulationManifest = serde_json::from_slice(&bytes).unwrap();
        let entries: Vec<_> = manifest
            .fixtures
            .into_iter()
            .filter(|entry| entry.path.starts_with("storage-"))
            .collect();
        assert_eq!(entries.len(), 3);
        assert!(entries
            .iter()
            .all(|entry| entry.payload_bytes > 0 && !entry.edits.is_empty()));
    }

    #[test]
    fn page_shuffle_is_a_permutation_and_deterministic() {
        let a = shuffled_pages(128, 9);
        let b = shuffled_pages(128, 9);
        assert_eq!(a, b);
        let mut sorted = a;
        sorted.sort_unstable();
        assert_eq!(sorted, (0..128).collect::<Vec<_>>());
    }
}
