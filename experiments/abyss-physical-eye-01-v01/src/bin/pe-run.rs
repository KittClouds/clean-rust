use abyss_physical_eye::{
    CAMPAIGN, CostVector,
    acquisition::{blocks_for_records, coalesce, transfer_bytes},
    auth::{verify_multi, verify_selected},
    integrated::{
        build_authenticated_tree, execute_request, load_workload_json, output_hash,
        read_generation_mapped, whole_payload_digest,
    },
    placement::Placement,
    reference,
};
use serde::{Deserialize, Serialize};
use sha2::Digest;
use std::{fs, path::PathBuf, time::Instant};

#[derive(Serialize, Deserialize)]
struct PopulationMeta {
    population: String,
    objects: usize,
    requests: usize,
    path: String,
    bytes: u64,
    sha256: String,
}
#[derive(Serialize)]
struct Sample {
    population: String,
    objects: usize,
    placement_strategy: String,
    requests_checked: usize,
    mismatches: u64,
    strategies: Vec<StrategySummary>,
    elapsed_ns: u128,
}
#[derive(Serialize)]
struct StrategySummary {
    id: String,
    integrity: String,
    costs: CostVector,
    warm_batch_ns: Vec<u128>,
    warm_median_ns: u128,
    warm_p95_ns: u128,
}
#[derive(Serialize)]
struct Receipt {
    schema: String,
    campaign: String,
    attempt: String,
    host: String,
    fixture_manifest_sha256: String,
    scale_manifest_sha256: String,
    samples: Vec<Sample>,
    all_output_hashes_equal: bool,
    qualification: String,
}
fn main() -> Result<(), Box<dyn std::error::Error>> {
    let root = PathBuf::from(env!("CARGO_MANIFEST_DIR"));
    let manifest_bytes = fs::read(root.join("PE-02-POPULATION-MANIFEST-V01.json"))?;
    let manifest: serde_json::Value = serde_json::from_slice(&manifest_bytes)?;
    let pops: Vec<PopulationMeta> = serde_json::from_value(manifest["populations"].clone())?;
    let scale_manifest_bytes = fs::read(root.join("PE-02-POPULATION-MANIFEST-V02.json"))?;
    let scale_manifest: serde_json::Value = serde_json::from_slice(&scale_manifest_bytes)?;
    let mut metas = pops;
    let scale_pops: Vec<PopulationMeta> =
        serde_json::from_value(scale_manifest["populations"].clone())?;
    metas.extend(scale_pops.into_iter().filter(|p| {
        p.population.starts_with("SCALE_")
            || p.population == "SELECT_MATCHED"
            || p.population == "STRESS_MATCHED"
    }));
    let placement_receipt: serde_json::Value = serde_json::from_slice(&fs::read(
        root.join("results/PE-10-PLACEMENT-ATLAS-V01.json"),
    )?)?;
    let selected_layout = placement_receipt["layouts"]
        .as_array()
        .ok_or("missing frozen layout set")?
        .iter()
        .find(|x| x["name"] == placement_receipt["select_chosen"])
        .ok_or("SELECT placement not found")?;
    let selected_order: Vec<u32> = serde_json::from_value(selected_layout["order"].clone())?;
    let selected_name = placement_receipt["select_chosen"]
        .as_str()
        .ok_or("missing SELECT choice")?
        .to_string();
    let mut samples = Vec::new();
    for meta in metas {
        let start = Instant::now();
        let map = read_generation_mapped(&root.join(&meta.path))?;
        if map.bytes().len() as u64 != meta.bytes
            || format!("{:x}", sha2::Sha256::digest(map.bytes())) != meta.sha256
        {
            return Err(format!("frozen fixture integrity mismatch: {}", meta.population).into());
        }
        let (n, w) = load_workload_json(map.bytes())?;
        if n != meta.objects {
            return Err("object count mismatch".into());
        }
        let records: Vec<Vec<u8>> = (0..n)
            .map(|i| {
                (0..64)
                    .map(|j| ((i.wrapping_mul(31) + j * 17) % 251) as u8)
                    .collect()
            })
            .collect();
        let use_selected = (meta.population == "SELECT_MATCHED"
            || meta.population == "STRESS_MATCHED")
            && n == selected_order.len();
        let placement = Placement::from_order(
            if use_selected {
                selected_order.clone()
            } else {
                (0..n as u32).collect()
            },
            16,
        )?;
        let generation = meta
            .population
            .bytes()
            .fold(0u64, |a, b| a.wrapping_mul(131).wrapping_add(b as u64));
        let trusted = whole_payload_digest(&records, &placement)?;
        let tree = build_authenticated_tree(&records, &placement, generation)?;
        let auth_root = tree.root();
        let mut seen = 0usize;
        let mut mismatch = 0u64;
        let mut totals = std::collections::BTreeMap::<String, (String, CostVector)>::new();
        let requests: Vec<_> = w.requests.iter().take(64).collect();
        let expected_outputs: Vec<String> = requests
            .iter()
            .map(|req| output_hash(&selected_records(req, &records)))
            .collect();
        for (request_index, req) in requests.iter().enumerate() {
            let rows = execute_request(
                req, &records, &placement, 1024, 4096, trusted, auth_root, generation, &tree,
            )?;
            for row in &rows {
                if row.applicable && row.output_sha256 != expected_outputs[request_index] {
                    mismatch += 1
                }
            }
            seen += 1;
            for row in rows {
                let e = totals
                    .entry(row.id)
                    .or_insert_with(|| (format!("{:?}", row.integrity), CostVector::default()));
                e.1 = e.1.checked_add(row.costs).ok_or("cost overflow")?;
            }
        }
        let strategy_ids = ["B0", "B1", "B2", "B2G", "B3", "B4I", "B4"];
        let mut timings = std::collections::BTreeMap::<String, Vec<u128>>::new();
        for repeat in 0..5 {
            for offset in 0..strategy_ids.len() {
                let strategy = strategy_ids[(offset + repeat) % strategy_ids.len()];
                let t = Instant::now();
                for (req, expected) in requests.iter().zip(&expected_outputs) {
                    let got = run_strategy(
                        strategy, req, &records, &placement, 1024, 4096, trusted, generation, &tree,
                    )?;
                    if &got != expected {
                        mismatch += 1;
                    }
                }
                timings
                    .entry(strategy.to_string())
                    .or_default()
                    .push(t.elapsed().as_nanos());
            }
        }
        let strategies = totals
            .into_iter()
            .map(|(id, (integrity, costs))| {
                let mut samples = timings.remove(&id).unwrap_or_default();
                samples.sort_unstable();
                let median = samples.get(samples.len() / 2).copied().unwrap_or(0);
                let p95_index = samples
                    .len()
                    .saturating_mul(95)
                    .div_ceil(100)
                    .saturating_sub(1);
                let p95 = samples.get(p95_index).copied().unwrap_or(0);
                StrategySummary {
                    id,
                    integrity,
                    costs,
                    warm_batch_ns: samples,
                    warm_median_ns: median,
                    warm_p95_ns: p95,
                }
            })
            .collect();
        samples.push(Sample {
            population: meta.population,
            objects: n,
            placement_strategy: if use_selected {
                selected_name.clone()
            } else {
                "identity".into()
            },
            requests_checked: seen,
            mismatches: mismatch,
            strategies,
            elapsed_ns: start.elapsed().as_nanos(),
        });
    }
    let ok = samples.iter().all(|s| s.mismatches == 0);
    let r = Receipt {
        schema: "abyss.physical_eye.integrated_receipt.v1".into(),
        campaign: CAMPAIGN.into(),
        attempt: "pe06-native-smoke-v01-a001".into(),
        host: format!("{} / {}", std::env::consts::OS, std::env::consts::ARCH),
        fixture_manifest_sha256: format!("{:x}", sha2::Sha256::digest(&manifest_bytes)),
        scale_manifest_sha256: format!("{:x}", sha2::Sha256::digest(&scale_manifest_bytes)),
        samples,
        all_output_hashes_equal: ok,
        qualification: "HOLD".into(),
    };
    let dst = root.join("results/PE-17-INTEGRATED-EXECUTION-RECEIPT-V01.json");
    fs::write(&dst, serde_json::to_vec_pretty(&r)?)?;
    println!("{}", serde_json::to_string_pretty(&r)?);
    if !ok {
        return Err("integrated parity mismatch".into());
    }
    Ok(())
}

fn selected_records(
    req: &abyss_physical_eye::placement::Request,
    records: &[Vec<u8>],
) -> Vec<(u32, Vec<u8>)> {
    let mut ids = req.items.clone();
    ids.sort_unstable();
    ids.dedup();
    ids.into_iter()
        .map(|id| (id, records[id as usize].clone()))
        .collect()
}

#[allow(clippy::too_many_arguments)]
fn run_strategy(
    strategy: &str,
    req: &abyss_physical_eye::placement::Request,
    records: &[Vec<u8>],
    placement: &Placement,
    block_bytes: u64,
    setup_byte_equiv: u64,
    trusted_whole: [u8; 32],
    generation: u64,
    tree: &abyss_physical_eye::auth::MerkleTree,
) -> Result<String, Box<dyn std::error::Error>> {
    let selected = selected_records(req, records);
    let digest = output_hash(&selected);
    let ids: Vec<u32> = selected.iter().map(|x| x.0).collect();
    match strategy {
        "B0" => {
            if whole_payload_digest(records, placement)? != trusted_whole {
                return Err("whole-payload verification refused".into());
            }
        }
        "B1" => {
            std::hint::black_box(&selected);
        }
        "B2" | "B2G" => {
            let row_bytes = records.first().map_or(0, Vec::len) as u64;
            let total = row_bytes
                .checked_mul(records.len() as u64)
                .ok_or("COST_OVERFLOW")?;
            let offsets: Vec<u64> = ids
                .iter()
                .map(|&id| (id as u64).checked_mul(row_bytes).ok_or("OFFSET_OVERFLOW"))
                .collect::<Result<_, _>>()?;
            let lengths: Vec<u64> = ids
                .iter()
                .map(|&id| records[id as usize].len() as u64)
                .collect();
            let blocks = blocks_for_records(&offsets, &lengths, block_bytes, total)?;
            let permitted = vec![
                true;
                usize::try_from(total.div_ceil(block_bytes))
                    .map_err(|_| "RESOURCE_REFUSED_BLOCK_COUNT")?
            ];
            let gap = if strategy == "B2G" {
                setup_byte_equiv
            } else {
                0
            };
            let runs = coalesce(&blocks, block_bytes, gap, &permitted)?;
            std::hint::black_box(transfer_bytes(&runs, block_bytes)?);
        }
        "B3" => {
            std::hint::black_box(placement.distinct_pages(&ids));
        }
        "B4I" => {
            let mut pages: Vec<u32> = ids
                .iter()
                .map(|&id| placement.item_to_page[id as usize])
                .collect();
            pages.sort_unstable();
            pages.dedup();
            for page in pages {
                let proof = tree.selected(page)?;
                if !verify_selected(&proof, generation, tree.root())
                    || !reference::verify_single(&proof, generation, tree.root())
                {
                    return Err("independent single-block verification failed".into());
                }
            }
        }
        "B4" => {
            let mut pages: Vec<u32> = ids
                .iter()
                .map(|&id| placement.item_to_page[id as usize])
                .collect();
            pages.sort_unstable();
            pages.dedup();
            let proof = tree.multiproof(&pages)?;
            if !verify_multi(&proof, generation, tree.root())
                || !reference::verify_multiproof(&proof, generation, tree.root())
            {
                return Err("independent multiproof verification failed".into());
            }
        }
        _ => return Err("unknown strategy".into()),
    }
    Ok(digest)
}
