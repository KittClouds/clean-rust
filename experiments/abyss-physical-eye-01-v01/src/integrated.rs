use crate::{
    CostVector,
    acquisition::{blocks_for_records, coalesce, transfer_bytes},
    auth::MerkleTree,
    placement::{Placement, Request, Workload},
};
use bytemuck::{Pod, Zeroable};
use memchr::memchr_iter;
use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};
#[cfg(not(windows))]
use std::io::Read;
use std::{
    fs::{File, OpenOptions},
    path::Path,
};
use thiserror::Error;
use wide::i64x4;

#[derive(Clone, Copy, Debug, Pod, Zeroable)]
#[repr(C)]
pub struct RecordHeader {
    pub logical_id: u32,
    pub byte_len: u32,
    pub offset: u64,
}
#[derive(Debug, Error)]
pub enum RunError {
    #[error("input parse failed: {0}")]
    Parse(String),
    #[error("file I/O failed: {0}")]
    Io(String),
    #[error("invalid data: {0}")]
    Invalid(&'static str),
}
#[derive(Clone, Copy, Debug, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "SCREAMING_SNAKE_CASE")]
pub enum IntegrityContract {
    NoAuthentication,
    SelectedRecords,
    WholePayload,
}
#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct StrategyRow {
    pub id: String,
    pub applicable: bool,
    pub integrity: IntegrityContract,
    pub output_sha256: String,
    pub costs: CostVector,
    pub note: String,
}

pub fn count_lines(bytes: &[u8]) -> usize {
    memchr_iter(b'\n', bytes).count()
        + usize::from(!bytes.is_empty() && bytes.last() != Some(&b'\n'))
}
pub fn header_bytes(headers: &[RecordHeader]) -> &[u8] {
    bytemuck::cast_slice(headers)
}
pub fn exact_dot_i32(a: &[i32], b: &[i32]) -> Result<i64, &'static str> {
    if a.len() != b.len() {
        return Err("LENGTH_MISMATCH");
    }
    a.iter().zip(b).try_fold(0i64, |s, (&x, &y)| {
        let p = (x as i64).checked_mul(y as i64).ok_or("DOT_OVERFLOW")?;
        s.checked_add(p).ok_or("DOT_OVERFLOW")
    })
}
pub fn lane_dot_i32(a: &[i32], b: &[i32]) -> Result<i64, &'static str> {
    if a.len() != b.len() {
        return Err("LENGTH_MISMATCH");
    }
    let full = a.len() / 4 * 4;
    let mut sum = 0i64;
    for (x, y) in a[..full].chunks_exact(4).zip(b[..full].chunks_exact(4)) {
        let x = <[i32; 4]>::try_from(x).map_err(|_| "LANE_SHAPE")?;
        let y = <[i32; 4]>::try_from(y).map_err(|_| "LANE_SHAPE")?;
        let xa = i64x4::from(x.map(i64::from));
        let ya = i64x4::from(y.map(i64::from));
        for v in (xa * ya).to_array() {
            sum = sum.checked_add(v).ok_or("DOT_OVERFLOW")?;
        }
    }
    sum = sum
        .checked_add(exact_dot_i32(&a[full..], &b[full..])?)
        .ok_or("DOT_OVERFLOW")?;
    Ok(sum)
}
pub fn output_hash(rows: &[(u32, Vec<u8>)]) -> String {
    let mut h = Sha256::new();
    for (id, b) in rows {
        h.update(id.to_le_bytes());
        h.update((b.len() as u64).to_le_bytes());
        h.update(b);
    }
    format!("{:x}", h.finalize())
}

pub struct MappedGeneration {
    #[cfg(windows)]
    _file: File,
    #[cfg(windows)]
    map: memmap2::Mmap,
    #[cfg(not(windows))]
    bytes: Vec<u8>,
}
impl MappedGeneration {
    pub fn bytes(&self) -> &[u8] {
        #[cfg(windows)]
        {
            &self.map[..]
        }
        #[cfg(not(windows))]
        {
            &self.bytes
        }
    }
}
#[cfg(windows)]
pub fn read_generation_mapped(path: &Path) -> Result<MappedGeneration, RunError> {
    use std::os::windows::fs::OpenOptionsExt;
    let file = OpenOptions::new()
        .read(true)
        .share_mode(0x00000001)
        .open(path)
        .map_err(|e| RunError::Io(e.to_string()))?;
    // SAFETY: fixtures are closed immutable generations in the private campaign directory. The retained Windows handle denies later write/delete opens while the mapping exists; the map is read-only and never escapes its owning wrapper.
    let map = unsafe { memmap2::MmapOptions::new().map(&file) }
        .map_err(|e| RunError::Io(e.to_string()))?;
    Ok(MappedGeneration { _file: file, map })
}
#[cfg(not(windows))]
pub fn read_generation_mapped(path: &Path) -> Result<MappedGeneration, RunError> {
    let mut f = OpenOptions::new()
        .read(true)
        .open(path)
        .map_err(|e| RunError::Io(e.to_string()))?;
    let mut b = Vec::new();
    f.read_to_end(&mut b)
        .map_err(|e| RunError::Io(e.to_string()))?;
    Ok(MappedGeneration { bytes: b })
}

pub fn whole_payload_digest(
    records: &[Vec<u8>],
    placement: &Placement,
) -> Result<[u8; 32], &'static str> {
    if records.len() != placement.order.len()
        || records
            .iter()
            .any(|r| r.len() != records.first().map_or(0, Vec::len))
    {
        return Err("SOURCE_SHAPE_MISMATCH");
    }
    let mut h = Sha256::new();
    for &id in &placement.order {
        h.update(&records[id as usize]);
    }
    Ok(h.finalize().into())
}
pub fn build_authenticated_tree(
    records: &[Vec<u8>],
    placement: &Placement,
    generation: u64,
) -> Result<MerkleTree, &'static str> {
    if records.is_empty()
        || records.len() != placement.order.len()
        || placement.page_capacity == 0
        || records.iter().any(|r| r.len() != records[0].len())
    {
        return Err("AUTH_SOURCE_SHAPE_MISMATCH");
    }
    let mut pages = Vec::with_capacity(records.len().div_ceil(placement.page_capacity));
    for chunk in placement.order.chunks(placement.page_capacity) {
        let size = chunk
            .len()
            .checked_mul(records[0].len())
            .ok_or("PAGE_SIZE_OVERFLOW")?;
        let mut page = Vec::with_capacity(size);
        for &id in chunk {
            page.extend_from_slice(&records[id as usize]);
        }
        pages.push(page);
    }
    MerkleTree::new(generation, pages)
}
pub fn execute_request(
    request: &Request,
    records: &[Vec<u8>],
    placement: &Placement,
    block_bytes: u64,
    setup_byte_equiv: u64,
    trusted_whole: [u8; 32],
    trusted_auth_root: [u8; 32],
    generation: u64,
    tree: &MerkleTree,
) -> Result<Vec<StrategyRow>, &'static str> {
    if records.is_empty()
        || records.len() != placement.item_to_page.len()
        || block_bytes == 0
        || records[0].is_empty()
    {
        return Err("INTEGRATED_INPUT_SHAPE");
    }
    if tree.generation() != generation {
        return Err("STALE_AUTH_GENERATION");
    }
    if tree.root() != trusted_auth_root {
        return Err("TRUSTED_AUTH_ROOT_MISMATCH");
    }
    let mut ids = request.items.clone();
    ids.sort_unstable();
    ids.dedup();
    if ids.iter().any(|&i| i as usize >= records.len()) {
        return Err("INVALID_ITEM_ID");
    }
    let selected: Vec<(u32, Vec<u8>)> = ids
        .iter()
        .map(|&i| (i, records[i as usize].clone()))
        .collect();
    let digest = output_hash(&selected);
    let logical = selected.iter().try_fold(0u64, |s, (_, b)| {
        s.checked_add(b.len() as u64).ok_or("COST_OVERFLOW")
    })?;
    let full = records.iter().try_fold(0u64, |s, b| {
        s.checked_add(b.len() as u64).ok_or("COST_OVERFLOW")
    })?;
    let mut out = Vec::new();
    let actual = whole_payload_digest(records, placement)?;
    let whole_payload_valid = actual == trusted_whole;
    out.push(StrategyRow {
        id: "B0".into(),
        applicable: whole_payload_valid,
        integrity: IntegrityContract::WholePayload,
        output_sha256: if whole_payload_valid { digest.clone() } else { String::new() },
        costs: CostVector { logical_bytes: logical, requested_bytes: full, materialized_bytes: full, verified_bytes: full, hash_ops: 1, setup_count: 1, ..Default::default() },
        note: if whole_payload_valid { "complete scan and SHA-256 matched admitted whole-payload digest" } else { "REFUSED: whole-payload integrity mismatch; selected-record routes remain separately evaluated" }.into(),
    });
    out.push(StrategyRow {
        id: "B1".into(),
        applicable: true,
        integrity: IntegrityContract::NoAuthentication,
        output_sha256: digest.clone(),
        costs: CostVector {
            logical_bytes: logical,
            requested_bytes: logical,
            materialized_bytes: logical,
            lookup_ops: ids.len() as u64,
            setup_count: ids.len() as u64,
            ..Default::default()
        },
        note: "direct exact indexed records; no authentication claim".into(),
    });
    let row_bytes = records[0].len() as u64;
    let offsets: Vec<u64> = (0..records.len())
        .map(|i| (i as u64).checked_mul(row_bytes).ok_or("OFFSET_OVERFLOW"))
        .collect::<Result<_, _>>()?;
    let lengths: Vec<u64> = records.iter().map(|r| r.len() as u64).collect();
    let req_offsets: Vec<u64> = ids.iter().map(|&i| offsets[i as usize]).collect();
    let req_lengths: Vec<u64> = ids.iter().map(|&i| lengths[i as usize]).collect();
    let blocks = blocks_for_records(&req_offsets, &req_lengths, block_bytes, full)?;
    let block_count =
        usize::try_from(full.div_ceil(block_bytes)).map_err(|_| "RESOURCE_REFUSED_BLOCK_COUNT")?;
    let permitted = vec![true; block_count];
    let contiguous = coalesce(&blocks, block_bytes, 0, &permitted)?;
    let contiguous_bytes = transfer_bytes(&contiguous, block_bytes)?;
    out.push(StrategyRow {
        id: "B2".into(),
        applicable: true,
        integrity: IntegrityContract::NoAuthentication,
        output_sha256: digest.clone(),
        costs: CostVector {
            logical_bytes: logical,
            requested_bytes: contiguous_bytes,
            materialized_bytes: logical,
            lookup_ops: blocks.len() as u64,
            setup_count: contiguous.len() as u64,
            ..Default::default()
        },
        note: "sorted contiguous-run acquisition with zero byte-equivalent setup allowance".into(),
    });
    let runs = coalesce(&blocks, block_bytes, setup_byte_equiv, &permitted)?;
    let transfer = transfer_bytes(&runs, block_bytes)?;
    out.push(StrategyRow {
        id: "B2G".into(),
        applicable: true,
        integrity: IntegrityContract::NoAuthentication,
        output_sha256: digest.clone(),
        costs: CostVector {
            logical_bytes: logical,
            requested_bytes: transfer,
            materialized_bytes: logical,
            lookup_ops: blocks.len() as u64,
            setup_count: runs.len() as u64,
            cpu_ops: blocks.len() as u64,
            ..Default::default()
        },
        note: "exact additive gap coalescing under fixed setup and constant byte-charge assumption"
            .into(),
    });
    let touched = placement.distinct_pages(&ids);
    let placed_bytes = (touched.len() as u64)
        .checked_mul(
            (placement.page_capacity as u64)
                .checked_mul(row_bytes)
                .ok_or("COST_OVERFLOW")?,
        )
        .ok_or("COST_OVERFLOW")?;
    out.push(StrategyRow {
        id: "B3".into(),
        applicable: true,
        integrity: IntegrityContract::NoAuthentication,
        output_sha256: digest.clone(),
        costs: CostVector {
            logical_bytes: logical,
            requested_bytes: placed_bytes,
            materialized_bytes: logical,
            lookup_ops: ids.len() as u64,
            setup_count: touched.len() as u64,
            ..Default::default()
        },
        note: "fixed placement; build and relocation charged separately".into(),
    });
    let mut blockids: Vec<u32> = ids
        .iter()
        .map(|&i| placement.item_to_page[i as usize])
        .collect();
    blockids.sort_unstable();
    blockids.dedup();
    let mp = tree.multiproof(&blockids)?;
    if !crate::auth::verify_multi(&mp, generation, trusted_auth_root)
        || !crate::reference::verify_multiproof(&mp, generation, trusted_auth_root)
    {
        return Err("AUTHENTICATION_CERTIFICATE_INVALID");
    }
    for &(id, ref b) in &selected {
        let slot = placement
            .order
            .iter()
            .position(|&x| x == id)
            .ok_or("MISSING_PHYSICAL_MAPPING")?;
        let page = (slot / placement.page_capacity) as u32;
        let block = mp
            .blocks
            .binary_search_by_key(&page, |x| x.0)
            .ok()
            .and_then(|i| mp.blocks.get(i))
            .ok_or("MISSING_AUTHENTICATED_BLOCK")?;
        let from = (slot % placement.page_capacity)
            .checked_mul(records[0].len())
            .ok_or("BLOCK_OFFSET_OVERFLOW")?;
        let to = from.checked_add(b.len()).ok_or("BLOCK_OFFSET_OVERFLOW")?;
        if block.1.get(from..to) != Some(b.as_slice()) {
            return Err("AUTHENTICATED_SELECTED_DATA_MISMATCH");
        }
    }
    let k = blockids.len() as u64;
    let mut independent_bytes = 0u64;
    let mut independent_hashes = 0u64;
    for &page in &blockids {
        let proof = tree.selected(page)?;
        if !crate::auth::verify_selected(&proof, generation, trusted_auth_root)
            || !crate::reference::verify_single(&proof, generation, trusted_auth_root)
        {
            return Err("INDEPENDENT_BLOCK_PROOF_INVALID");
        }
        independent_bytes = independent_bytes
            .checked_add((proof.block.len() + proof.siblings.len() * 32 + 8) as u64)
            .ok_or("COST_OVERFLOW")?;
        independent_hashes = independent_hashes
            .checked_add((2 * (1 + proof.siblings.len() + 1)) as u64)
            .ok_or("HASH_COUNT_OVERFLOW")?;
    }
    out.push(StrategyRow {
        id: "B4I".into(),
        applicable: true,
        integrity: IntegrityContract::SelectedRecords,
        output_sha256: digest.clone(),
        costs: CostVector {
            logical_bytes: logical,
            requested_bytes: placed_bytes,
            materialized_bytes: logical,
            verified_bytes: placed_bytes,
            hash_ops: independent_hashes,
            setup_count: k,
            copied_bytes: independent_bytes,
            ..Default::default()
        },
        note: "independent per-block proofs verified by candidate and separate reference".into(),
    });
    let proof = crate::auth::proof_wire_bytes(&mp) as u64;
    let p = mp.siblings.len() as u64;
    let verify_hashes = k
        .checked_mul(2)
        .and_then(|x| x.checked_add(p))
        .and_then(|x| x.checked_mul(2))
        .ok_or("HASH_COUNT_OVERFLOW")?;
    out.push(StrategyRow{id:"B4".into(),applicable:true,integrity:IntegrityContract::SelectedRecords,output_sha256:digest,costs:CostVector{logical_bytes:logical,requested_bytes:placed_bytes,materialized_bytes:logical,verified_bytes:placed_bytes,hash_ops:verify_hashes,setup_count:k,copied_bytes:proof,..Default::default()},note:"independent candidate and reference verification of selected records against a generation-bound root; does not establish whole-payload integrity".into()});
    Ok(out)
}

pub fn load_workload_json(bytes: &[u8]) -> Result<(usize, Workload), RunError> {
    let parsed: serde_json::Value =
        serde_json::from_slice(bytes).map_err(|e| RunError::Parse(e.to_string()))?;
    let n = parsed
        .get("objects")
        .and_then(|x| x.as_u64())
        .ok_or(RunError::Invalid("MISSING_OBJECT_COUNT"))? as usize;
    let requests: Vec<Request> = serde_json::from_value(
        parsed
            .get("requests")
            .cloned()
            .ok_or(RunError::Invalid("MISSING_REQUESTS"))?,
    )
    .map_err(|e| RunError::Parse(e.to_string()))?;
    let w = Workload { requests };
    w.validate(n).map_err(RunError::Invalid)?;
    Ok((n, w))
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn simd_lanes_match_exact_scalar() {
        let a: Vec<i32> = (0..257).map(|i| i % 17 - 8).collect();
        let b: Vec<i32> = (0..257).map(|i| i % 13 - 6).collect();
        assert_eq!(lane_dot_i32(&a, &b), exact_dot_i32(&a, &b));
        let a = [i32::MIN, i32::MAX, -1, 1, i32::MIN, 3, 0, -7, 5];
        let b = [
            i32::MIN,
            i32::MAX,
            i32::MIN,
            i32::MAX,
            -1,
            -9,
            0,
            11,
            i32::MAX,
        ];
        assert_eq!(lane_dot_i32(&a, &b), exact_dot_i32(&a, &b));
    }
    #[test]
    fn cost_rows_preserve_identical_result_identity() {
        let records: Vec<Vec<u8>> = (0..32).map(|i| vec![i as u8; 64]).collect();
        let p = Placement::from_order((0..32).collect(), 4).unwrap();
        let r = Request {
            items: vec![1, 2, 2, 28],
            weight: 1,
        };
        let root = whole_payload_digest(&records, &p).unwrap();
        let tree = build_authenticated_tree(&records, &p, 7).unwrap();
        let auth = tree.root();
        let rows = execute_request(&r, &records, &p, 256, 1024, root, auth, 7, &tree).unwrap();
        assert_eq!(rows.len(), 7);
        assert!(
            rows.iter()
                .all(|x| x.output_sha256 == rows[0].output_sha256)
        );
        assert_ne!(rows[0].integrity, rows[1].integrity);
    }
    #[test]
    fn unrelated_corruption_refuses_whole_payload_but_keeps_selected_proof_scope() {
        let records: Vec<Vec<u8>> = (0..32).map(|i| vec![i as u8; 64]).collect();
        let p = Placement::from_order((0..32).collect(), 4).unwrap();
        let root = whole_payload_digest(&records, &p).unwrap();
        let tree = build_authenticated_tree(&records, &p, 7).unwrap();
        let auth = tree.root();
        let mut changed = records;
        changed[31][0] ^= 1;
        let rows = execute_request(
            &Request {
                items: vec![1, 2],
                weight: 1,
            },
            &changed,
            &p,
            256,
            1024,
            root,
            auth,
            7,
            &tree,
        )
        .unwrap();
        assert!(!rows.iter().find(|x| x.id == "B0").unwrap().applicable);
        assert!(rows.iter().find(|x| x.id == "B4").unwrap().applicable);
        assert!(rows.iter().find(|x| x.id == "B4I").unwrap().applicable);
    }
    #[test]
    fn headers_are_zero_copyable() {
        let h = [RecordHeader {
            logical_id: 4,
            byte_len: 8,
            offset: 16,
        }];
        assert_eq!(header_bytes(&h).len(), 16);
    }
    #[test]
    fn scanner_counts_records() {
        assert_eq!(count_lines(b"a\nb\n"), 2);
        assert_eq!(count_lines(b"a\nb"), 2);
        assert_eq!(count_lines(b""), 0);
    }
}
