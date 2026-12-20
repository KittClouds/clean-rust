use abyss_physical_eye::{
    integrated::{load_workload_json, read_generation_mapped},
    lifecycle::PhysicalStore,
    placement::{Placement, Workload, bounded_swap_search, pairwise_sampled, whole_request_order},
};
use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};
use std::{collections::BTreeMap, fs, path::PathBuf, time::Instant};

#[derive(Deserialize)]
struct Meta {
    population: String,
    objects: usize,
    path: String,
    bytes: u64,
    sha256: String,
}
#[derive(Clone, Serialize)]
struct Family {
    requests: usize,
    mean_touches: f64,
    p95_touches: u32,
}
#[derive(Clone, Serialize)]
struct Layout {
    name: String,
    order: Vec<u32>,
    construction_ns: u128,
    retained_metadata_bytes: u64,
    dev_mean: f64,
    select_mean: f64,
    stress_mean: f64,
    dev: BTreeMap<String, Family>,
    select: BTreeMap<String, Family>,
    stress: BTreeMap<String, Family>,
    relocation_bytes: u64,
    relocation_ns: u128,
}
#[derive(Serialize)]
struct Receipt {
    schema: String,
    campaign: String,
    attempt: String,
    cohort_objects: usize,
    dev_sha256: String,
    select_sha256: String,
    stress_sha256: String,
    dev_training_rows: usize,
    matched_training_rows: usize,
    local_swap_proposals: u64,
    select_chosen: String,
    layouts: Vec<Layout>,
    selection_rule: String,
    integrity_scope: String,
    qualification: String,
}
fn random_order(n: usize, seed: u64) -> Vec<u32> {
    let mut x = seed | 1;
    let mut a: Vec<u32> = (0..n as u32).collect();
    for i in (1..n).rev() {
        x ^= x << 13;
        x ^= x >> 7;
        x ^= x << 17;
        a.swap(i, (x as usize) % (i + 1));
    }
    a
}
fn family_values(bytes: &[u8]) -> Result<(usize, Vec<String>), Box<dyn std::error::Error>> {
    let v: serde_json::Value = serde_json::from_slice(bytes)?;
    let n = v["objects"].as_u64().ok_or("missing objects")? as usize;
    let f = v["requests"]
        .as_array()
        .ok_or("missing requests")?
        .iter()
        .map(|r| {
            let family = r["family"].as_str().unwrap_or("unknown");
            let mode = r["mode"].as_str().unwrap_or("read");
            let id = r["request_id"].as_str().unwrap_or("");
            let index = id
                .rsplit('-')
                .next()
                .and_then(|x| x.parse::<usize>().ok())
                .unwrap_or(0);
            match family {
                "read_update_conflict" => format!("{family}_{mode}"),
                "drift" => format!("drift_{}", if index % 2 == 0 { "lower" } else { "upper" }),
                _ => family.to_string(),
            }
        })
        .collect();
    Ok((n, f))
}
fn stats(p: &Placement, w: &Workload, families: &[String]) -> BTreeMap<String, Family> {
    let mut raw: BTreeMap<String, Vec<u32>> = BTreeMap::new();
    for (i, r) in w.requests.iter().enumerate() {
        raw.entry(families[i].clone())
            .or_default()
            .push(p.request_pages(&r.items));
    }
    raw.into_iter()
        .map(|(k, mut v)| {
            v.sort_unstable();
            let count = v.len();
            let sum: u64 = v.iter().map(|&x| x as u64).sum();
            let i = ((count.saturating_mul(95).div_ceil(100)).saturating_sub(1))
                .min(count.saturating_sub(1));
            (
                k,
                Family {
                    requests: count,
                    mean_touches: sum as f64 / count.max(1) as f64,
                    p95_touches: v.get(i).copied().unwrap_or(0),
                },
            )
        })
        .collect()
}
fn mean(s: &BTreeMap<String, Family>) -> f64 {
    let n: usize = s.values().map(|x| x.requests).sum();
    s.values()
        .map(|x| x.mean_touches * x.requests as f64)
        .sum::<f64>()
        / n.max(1) as f64
}
fn main() -> Result<(), Box<dyn std::error::Error>> {
    let root = PathBuf::from(env!("CARGO_MANIFEST_DIR"));
    let b = fs::read(root.join("PE-02-POPULATION-MANIFEST-V02.json"))?;
    let v: serde_json::Value = serde_json::from_slice(&b)?;
    let metas: Vec<Meta> = serde_json::from_value(v["populations"].clone())?;
    let mut sets = BTreeMap::<String, (usize, Workload, Vec<String>, String)>::new();
    for m in metas
        .into_iter()
        .filter(|m| m.population.ends_with("_MATCHED"))
    {
        let mapped = read_generation_mapped(&root.join(&m.path))?;
        let raw = mapped.bytes();
        if raw.len() as u64 != m.bytes || format!("{:x}", Sha256::digest(raw)) != m.sha256 {
            return Err(format!("frozen fixture integrity mismatch: {}", m.population).into());
        }
        let (n, w) = load_workload_json(raw)?;
        let (nn, f) = family_values(raw)?;
        if n != nn || n != m.objects {
            return Err("population size mismatch".into());
        }
        sets.insert(m.population.clone(), (n, w, f, m.sha256));
    }
    let (n, dev, _, dev_hash) = sets.remove("DEV_MATCHED").ok_or("missing dev")?;
    let (_, select, sf, select_hash) = sets.remove("SELECT_MATCHED").ok_or("missing select")?;
    let (_, stress, tf, stress_hash) = sets.remove("STRESS_MATCHED").ok_or("missing stress")?;
    let identity = Placement::from_order((0..n as u32).collect(), 16)?;
    let dev_sample = Workload {
        requests: dev.requests.iter().step_by(11).cloned().collect(),
    };
    let build_start = Instant::now();
    let pair = pairwise_sampled(n, 16, &dev, 16)?;
    let pair_ns = build_start.elapsed().as_nanos();
    let build_start = Instant::now();
    let hyper = whole_request_order(n, 16, &dev)?;
    let hyper_ns = build_start.elapsed().as_nanos();
    let build_start = Instant::now();
    let pair_small = pairwise_sampled(n, 16, &dev_sample, 16)?;
    let pair_small_ns = build_start.elapsed().as_nanos();
    let build_start = Instant::now();
    let hyper_small = whole_request_order(n, 16, &dev_sample)?;
    let hyper_small_ns = build_start.elapsed().as_nanos();
    let build_start = Instant::now();
    let (hyper_local, local_tries) =
        bounded_swap_search(hyper.clone(), &dev_sample, 256, 0x20261213)?;
    let local_ns = build_start.elapsed().as_nanos();
    let build_start = Instant::now();
    let mut semantic_order: Vec<u32> = (0..n as u32).collect();
    semantic_order.sort_unstable_by_key(|&i| (i % 16, i / 16));
    let semantic = Placement::from_order(semantic_order, 16)?;
    let semantic_ns = build_start.elapsed().as_nanos();
    let build_start = Instant::now();
    let random = Placement::from_order(random_order(n, 0x706879736963616c), 16)?;
    let random_ns = build_start.elapsed().as_nanos();
    let rows: Vec<Vec<u8>> = (0..n)
        .map(|i| {
            (0..64)
                .map(|j| ((i.wrapping_mul(31) + j * 17) % 251) as u8)
                .collect()
        })
        .collect();
    let base_store = PhysicalStore::new(1, 1, rows, identity.clone())?;
    let candidates = vec![
        ("identity".to_string(), identity.clone(), 0u128),
        ("semantic_synthetic".into(), semantic, semantic_ns),
        ("random_fixed_seed".into(), random, random_ns),
        ("pairwise_natural".into(), pair, pair_ns),
        ("hyperedge_natural".into(), hyper, hyper_ns),
        ("pairwise_matched_budget".into(), pair_small, pair_small_ns),
        (
            "hyperedge_matched_budget".into(),
            hyper_small,
            hyper_small_ns,
        ),
        ("hyperedge_local_repair".into(), hyper_local, local_ns),
    ];
    let mut layouts = Vec::new();
    for (name, p, build_ns) in candidates {
        let ds = stats(&p, &dev, &vec!["dev".into(); dev.requests.len()]);
        let ss = stats(&p, &select, &sf);
        let ts = stats(&p, &stress, &tf);
        let (relocation_bytes, relocation_ns) = if p.order == identity.order {
            (0, 0)
        } else {
            let t = Instant::now();
            let (_, r) = base_store.repack(p.order.clone(), 2)?;
            (r.moved_bytes, t.elapsed().as_nanos())
        };
        layouts.push(Layout {
            name,
            order: p.order.clone(),
            construction_ns: build_ns,
            retained_metadata_bytes: (n * 8) as u64,
            dev_mean: mean(&ds),
            select_mean: mean(&ss),
            stress_mean: mean(&ts),
            dev: ds,
            select: ss,
            stress: ts,
            relocation_bytes,
            relocation_ns,
        });
    }
    let chosen = layouts
        .iter()
        .min_by(|a, b| {
            a.select_mean
                .total_cmp(&b.select_mean)
                .then_with(|| a.name.cmp(&b.name))
        })
        .ok_or("no layouts")?
        .name
        .clone();
    let receipt=Receipt{schema:"abyss.physical_eye.placement_atlas.v1".into(),campaign:"abyss-physical-eye-01-v01".into(),attempt:"pe03-placement-native-v01-a001".into(),cohort_objects:n,dev_sha256:dev_hash,select_sha256:select_hash,stress_sha256:stress_hash,dev_training_rows:dev.requests.len(),matched_training_rows:dev_sample.requests.len(),local_swap_proposals:local_tries,select_chosen:chosen,layouts,selection_rule:"Select minimum SELECT mean page touches among frozen layouts; evaluate once on STRESS. DEV only for construction; costs remain separate.".into(),integrity_scope:"Selected records; placement metrics do not imply authentication.".into(),qualification:"HOLD".into()};
    fs::write(
        root.join("results/PE-10-PLACEMENT-ATLAS-V01.json"),
        serde_json::to_vec_pretty(&receipt)?,
    )?;
    println!("{}", serde_json::to_string_pretty(&receipt)?);
    Ok(())
}
