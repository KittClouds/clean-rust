use abyss_physical_eye::{
    auth::{MerkleTree, verify_selected},
    integrated::{load_workload_json, read_generation_mapped},
    lifecycle::PhysicalStore,
    placement::{Placement, whole_request_order},
};
use serde::Serialize;
use sha2::{Digest, Sha256};
use std::{fs, path::PathBuf, time::Instant};

#[derive(Serialize)]
struct Receipt {
    schema: String,
    campaign: String,
    attempt: String,
    source_population_sha256: String,
    objects: usize,
    record_bytes: usize,
    source_generation: u64,
    physical_generations: Vec<u64>,
    relocation_bytes_copied: u64,
    mutation_rebuild_bytes_copied: u64,
    mapping_sha256: String,
    preserved_logical_ids: usize,
    retained_overlapping_generation_bytes: u64,
    source_proof_valid_for_relocated_generation: bool,
    predecessor_proof_valid_for_new_generation: bool,
    fresh_proof_valid: bool,
    independent_logical_reconstruction_mismatches: u64,
    build_and_relocation_ns: u128,
    qualification: String,
}

fn blocks(store: &PhysicalStore) -> Vec<Vec<u8>> {
    store
        .records
        .chunks(store.placement.page_capacity)
        .map(|page| page.iter().flatten().copied().collect())
        .collect()
}

fn main() -> Result<(), Box<dyn std::error::Error>> {
    let root = PathBuf::from(env!("CARGO_MANIFEST_DIR"));
    let manifest: serde_json::Value =
        serde_json::from_slice(&fs::read(root.join("PE-02-POPULATION-MANIFEST-V02.json"))?)?;
    let meta = manifest["populations"]
        .as_array()
        .ok_or("missing population list")?
        .iter()
        .find(|p| p["population"] == "DEV_MATCHED")
        .ok_or("missing DEV_MATCHED")?;
    let path = root.join(meta["path"].as_str().ok_or("missing path")?);
    let mapped = read_generation_mapped(&path)?;
    let bytes = mapped.bytes();
    let population_sha256 = format!("{:x}", Sha256::digest(bytes));
    if bytes.len() as u64 != meta["bytes"].as_u64().ok_or("missing byte length")?
        || population_sha256 != meta["sha256"].as_str().ok_or("missing source hash")?
    {
        return Err("frozen DEV source integrity mismatch".into());
    }
    let (n, workload) = load_workload_json(bytes)?;
    let identity = Placement::from_order((0..n as u32).collect(), 16)?;
    let records: Vec<Vec<u8>> = (0..n)
        .map(|id| (0..64).map(|j| ((id * 31 + j * 17) % 251) as u8).collect())
        .collect();
    let start = Instant::now();
    let source = PhysicalStore::new(1, 77, records.clone(), identity)?;
    let original_tree = MerkleTree::new(1, blocks(&source)).map_err(|e| format!("{e}"))?;
    let target = 17u32;
    let old_slot = source
        .placement
        .order
        .iter()
        .position(|&id| id == target)
        .ok_or("missing target ID")?;
    let old_proof = original_tree.selected((old_slot / 16) as u32)?;
    let placement = whole_request_order(n, 16, &workload)?;
    let (relocated, relocation) = source.repack(placement.order.clone(), 2)?;
    let relocated_tree = MerkleTree::new(2, blocks(&relocated))?;
    let source_proof_valid = verify_selected(&old_proof, 2, relocated_tree.root());
    let new_slot = relocated
        .placement
        .order
        .iter()
        .position(|&id| id == target)
        .ok_or("missing target after relocation")?;
    let relocated_proof = relocated_tree.selected((new_slot / 16) as u32)?;
    let (mutated, mutation) = relocated.mutate(target, vec![0xA5; 64], 3)?;
    let mutated_tree = MerkleTree::new(3, blocks(&mutated))?;
    let mutated_slot = mutated
        .placement
        .order
        .iter()
        .position(|&id| id == target)
        .ok_or("missing target after mutation")?;
    let fresh_proof = mutated_tree.selected((mutated_slot / 16) as u32)?;
    let predecessor_valid = verify_selected(&relocated_proof, 3, mutated_tree.root());
    let fresh_valid = verify_selected(&fresh_proof, 3, mutated_tree.root());
    let mut mismatches = 0u64;
    for id in 0..n as u32 {
        let expected = if id == target {
            &[0xA5; 64][..]
        } else {
            records[id as usize].as_slice()
        };
        if mutated.read(id)? != expected {
            mismatches += 1;
        }
    }
    let retained = source.retained_bytes() + relocated.retained_bytes() + mutated.retained_bytes();
    let receipt = Receipt {
        schema: "abyss.physical_eye.lifecycle_receipt.v1".into(),
        campaign: "abyss-physical-eye-01-v01".into(),
        attempt: "pe04-lifecycle-native-v01-a001".into(),
        source_population_sha256: population_sha256,
        objects: n,
        record_bytes: 64,
        source_generation: source.source_generation,
        physical_generations: vec![source.generation, relocated.generation, mutated.generation],
        relocation_bytes_copied: relocation.moved_bytes,
        mutation_rebuild_bytes_copied: mutation.moved_bytes,
        mapping_sha256: mutation.mapping_sha256,
        preserved_logical_ids: mutation.preserved_logical_ids,
        retained_overlapping_generation_bytes: retained,
        source_proof_valid_for_relocated_generation: source_proof_valid,
        predecessor_proof_valid_for_new_generation: predecessor_valid,
        fresh_proof_valid: fresh_valid,
        independent_logical_reconstruction_mismatches: mismatches,
        build_and_relocation_ns: start.elapsed().as_nanos(),
        qualification: "HOLD".into(),
    };
    fs::write(
        root.join("results/PE-12-13-LIFECYCLE-RECEIPT-V01.json"),
        serde_json::to_vec_pretty(&receipt)?,
    )?;
    println!("{}", serde_json::to_string_pretty(&receipt)?);
    if source_proof_valid || predecessor_valid || !fresh_valid || mismatches != 0 {
        return Err("generation or logical reconstruction invariant failed".into());
    }
    Ok(())
}
