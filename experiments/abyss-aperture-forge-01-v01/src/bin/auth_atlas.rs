use serde_json::json;
use sha2::{Digest, Sha256};
use std::{collections::BTreeSet, fs, path::PathBuf, time::Instant};
const BLOCK: usize = 4096;
const GENERATION: &str = "203cbee9d569d57ee997561358982da5cddb10110b44328f7eeeddb04ae22811";
const REPRESENTATION: &str = "54038184e06c4bd23daf905f42a64653f29ad4934cd2f052174fbc3b6c31fa8e";
fn sha(bytes: &[u8]) -> [u8; 32] {
    Sha256::digest(bytes).into()
}
fn hex(bytes: &[u8]) -> String {
    bytes.iter().map(|b| format!("{b:02x}")).collect()
}
fn hash_leaf(generation: &str, rep: &str, index: usize, bytes: &[u8]) -> [u8; 32] {
    let mut h = Sha256::new();
    h.update(b"ABYSS-AF-02/merkle-leaf/v1\0");
    h.update(generation.as_bytes());
    h.update([0]);
    h.update(rep.as_bytes());
    h.update((index as u64).to_le_bytes());
    h.update((bytes.len() as u32).to_le_bytes());
    h.update(bytes);
    h.finalize().into()
}
fn hash_pad(generation: &str, rep: &str, index: usize) -> [u8; 32] {
    let mut h = Sha256::new();
    h.update(b"ABYSS-AF-02/merkle-pad/v1\0");
    h.update(generation.as_bytes());
    h.update([0]);
    h.update(rep.as_bytes());
    h.update((index as u64).to_le_bytes());
    h.finalize().into()
}
fn hash_node(left: &[u8; 32], right: &[u8; 32]) -> [u8; 32] {
    let mut h = Sha256::new();
    h.update(b"ABYSS-AF-02/merkle-node/v1\0");
    h.update(left);
    h.update(right);
    h.finalize().into()
}
fn proof(levels: &[Vec<[u8; 32]>], mut index: usize) -> Vec<String> {
    let mut siblings = Vec::with_capacity(levels.len() - 1);
    for level in levels.iter().take(levels.len() - 1) {
        siblings.push(hex(&level[index ^ 1]));
        index /= 2;
    }
    siblings
}
fn main() -> Result<(), Box<dyn std::error::Error>> {
    let root = PathBuf::from(env!("CARGO_MANIFEST_DIR"));
    let exact_path = root.join("data/admission-bundle-v01/vectors/vectors_f32.bin");
    let bytes = fs::read(&exact_path)?;
    if bytes.len() > 256 << 20 {
        return Err("source byte ceiling".into());
    }
    let run: serde_json::Value = serde_json::from_slice(&fs::read(
        root.join("results/AF-01-02-CANDIDATE-RUN-V01.json"),
    )?)?;
    if run["source_generation_id"].as_str() != Some(GENERATION)
        || run["rows"].as_u64() != Some(865)
        || run["dimension"].as_u64() != Some(768)
    {
        return Err("candidate generation binding mismatch".into());
    }
    let tree_start = Instant::now();
    let count = bytes.len().div_ceil(BLOCK);
    let padded = count.next_power_of_two();
    let mut leaves = Vec::with_capacity(padded);
    for index in 0..count {
        let start = index * BLOCK;
        let end = (start + BLOCK).min(bytes.len());
        leaves.push(hash_leaf(
            GENERATION,
            REPRESENTATION,
            index,
            &bytes[start..end],
        ));
    }
    for index in count..padded {
        leaves.push(hash_pad(GENERATION, REPRESENTATION, index));
    }
    let mut levels = vec![leaves];
    while levels.last().unwrap().len() > 1 {
        let prev = levels.last().unwrap();
        let next = prev
            .chunks_exact(2)
            .map(|pair| hash_node(&pair[0], &pair[1]))
            .collect();
        levels.push(next);
    }
    let tree_ns = tree_start.elapsed().as_nanos();
    let merkle_root = hex(&levels.last().unwrap()[0]);
    let whole_sha = hex(&sha(&bytes));
    let proof_start = Instant::now();
    let mut queries = Vec::new();
    for q in run["queries"].as_array().ok_or("query array")? {
        let mut pages = BTreeSet::new();
        let d = 768usize;
        for row in q["refined_row_indices"].as_array().ok_or("refined rows")? {
            let r = row.as_u64().ok_or("row")? as usize;
            let start = r * d * 4;
            let end = (r + 1) * d * 4 - 1;
            for page in start / BLOCK..=end / BLOCK {
                pages.insert(page);
            }
        }
        let mut proofs = Vec::with_capacity(pages.len());
        for &page in &pages {
            let start = page * BLOCK;
            let end = (start + BLOCK).min(bytes.len());
            proofs.push(json!({"block_index":page,"byte_offset":start,"byte_length":end-start,"siblings":proof(&levels,page)}));
        }
        let depth = levels.len() - 1;
        let proof_bytes = pages.len() * (depth * 32 + 12);
        queries.push(json!({"query":q["query"],"query_index":q["query_index"],"selected_rows":q["rows_refined"],"selected_page_count":pages.len(),"selected_page_bytes":pages.len()*BLOCK,"independent_proof_transport_bytes":proof_bytes,"proofs":proofs}));
    }
    let proof_ns = proof_start.elapsed().as_nanos();
    let out = json!({"schema":"abyss.aperture_forge.authentication_atlas.v1","campaign":"abyss-aperture-forge-01-v01","contract":"research SHA-256 Merkle inclusion against an explicitly trusted generation root; this proves selected page membership only, not current whole-file integrity or external authority","generation_id":GENERATION,"representation_id":REPRESENTATION,"source_exact_sha256":whole_sha,"block_bytes":BLOCK,"source_bytes":bytes.len(),"leaf_count":count,"padded_leaf_count":padded,"proof_depth":levels.len()-1,"root_sha256":merkle_root,"tree_construction_ns":tree_ns,"selected_proof_construction_ns":proof_ns,"root_metadata_bytes":32+GENERATION.len()+REPRESENTATION.len()+8,"queries":queries});
    fs::write(
        root.join("results/AF-07-AUTHENTICATION-ATLAS-V01.json"),
        serde_json::to_vec_pretty(&out)?,
    )?;
    println!(
        "pages={} depth={} root={} tree_ns={} proof_ns={} queries={}",
        count,
        levels.len() - 1,
        merkle_root,
        tree_ns,
        proof_ns,
        queries.len()
    );
    Ok(())
}
