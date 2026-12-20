use std::collections::HashSet;
use std::env;
use std::fs;
use std::path::{Path, PathBuf};
use std::time::Instant;

use foundry_contract::{ActorContext, Digest, ExclusionPolicy, GenerationId, WorktreeId};
use foundry_graph::{
    ComputationalGraph, GraphScratch, MappedGraphPack, ReactiveGraphEngine, TraversalCompleteness,
};
use foundry_resolution::{
    BuildProvenanceMap, CodeNodeKind, ComputeEnvironmentKey, ResolvedFileUnit,
    extract_file_resolution_unit, resolve_workspace_graph,
};
use foundry_syntax::{LanguageId, ParserConfig, parse_and_extract};
use hashbrown::HashMap;
use rayon::prelude::*;
use serde::Serialize;
use windows_sys::Win32::System::ProcessStatus::{
    K32GetProcessMemoryInfo, PROCESS_MEMORY_COUNTERS,
};
use windows_sys::Win32::System::Threading::GetCurrentProcess;

#[derive(Debug, Serialize)]
struct EdgeCertaintyBreakdown {
    total_edges: usize,
    structurally_resolved: usize,
    syntax_observed: usize,
    candidates: usize,
    unresolved: usize,
    cross_language_edges: usize,
}

#[derive(Debug, Serialize)]
struct GraphBenchmarkReport {
    roots_scanned: usize,
    unique_rust_py_files: usize,
    files_extracted: usize,
    total_nodes: usize,
    edge_breakdown: EdgeCertaintyBreakdown,
    witnesses_count: usize,
    code_edge_struct_bytes: usize,
    extract_wall_ms: f64,
    resolve_wall_ms: f64,
    csr_pack_build_ms: f64,
    mmap_pack_bytes: u64,
    mmap_seal_verified: bool,
    direct_adj_p50_ms: f64,
    direct_adj_p95_ms: f64,
    two_hop_traversal_p50_ms: f64,
    two_hop_traversal_p95_ms: f64,
    four_hop_path_p50_ms: f64,
    four_hop_path_p95_ms: f64,
    incremental_single_file_p50_ms: f64,
    incremental_single_file_p95_ms: f64,
    incremental_full_disagreements: usize,
    clean_idle_working_set_mib: f64,
    clean_idle_private_mib: f64,
    active_working_set_mib: f64,
    cross_language_orraenix_path_ok: bool,
}

fn process_memory_mib() -> (f64, f64) {
    let mut pmc: PROCESS_MEMORY_COUNTERS = unsafe { std::mem::zeroed() };
    pmc.cb = std::mem::size_of::<PROCESS_MEMORY_COUNTERS>() as u32;
    let ok = unsafe { K32GetProcessMemoryInfo(GetCurrentProcess(), &mut pmc, pmc.cb) };
    if ok == 0 {
        return (0.0, 0.0);
    }
    (
        pmc.WorkingSetSize as f64 / (1024.0 * 1024.0),
        pmc.PagefileUsage as f64 / (1024.0 * 1024.0),
    )
}

fn percentile(sorted: &[f64], p: f64) -> f64 {
    if sorted.is_empty() {
        return 0.0;
    }
    let idx = ((sorted.len() - 1) as f64 * p).round() as usize;
    sorted[idx.min(sorted.len() - 1)]
}

fn collect_code_files(root: &Path, policy: &ExclusionPolicy) -> Vec<(PathBuf, String, LanguageId)> {
    let mut found = Vec::new();
    let mut stack = vec![root.to_path_buf()];
    while let Some(dir) = stack.pop() {
        let Ok(rd) = fs::read_dir(&dir) else {
            continue;
        };
        for entry in rd.flatten() {
            let Ok(ft) = entry.file_type() else {
                continue;
            };
            let name = entry.file_name();
            let name_str = name.to_string_lossy();
            let p = entry.path();
            if ft.is_symlink() {
                continue;
            }
            if let Ok(md) = fs::symlink_metadata(&p) {
                #[cfg(windows)]
                {
                    use std::os::windows::fs::MetadataExt;
                    if (md.file_attributes() & 0x0400) != 0 {
                        continue;
                    }
                }
                if ft.is_dir() {
                    if !policy.is_dir_excluded(&name_str) {
                        stack.push(p);
                    }
                } else if ft.is_file() {
                    let len = md.len();
                    if len > 0 && len <= policy.max_file_bytes
                        && let Some(lang) = LanguageId::from_path(&name_str)
                        && policy.is_file_excluded(&name_str, len).is_none()
                    {
                        let rel = p
                            .strip_prefix(root)
                            .map(|r| r.to_string_lossy().replace('\\', "/"))
                            .unwrap_or_else(|_| name_str.into_owned());
                        found.push((p, rel, lang));
                    }
                }
            }
        }
    }
    found
}

fn run_bench(out_json: &Path) {
    let policy = ExclusionPolicy::default();
    let census_path = Path::new(r"C:\code land\clean-rust\experiments\orraenix-foundry-fdr00-fdr01\fdr00-census.json");
    let raw = fs::read_to_string(census_path).unwrap();
    let val: serde_json::Value = serde_json::from_str(&raw).unwrap();
    let mut roots: Vec<PathBuf> = val["first_party_git_checkouts"]
        .as_array()
        .unwrap()
        .iter()
        .filter_map(|v| v["path"].as_str().map(PathBuf::from))
        .chain(
            val["first_party_standalone_roots"]
                .as_array()
                .unwrap()
                .iter()
                .filter_map(|v| v.as_str().map(PathBuf::from)),
        )
        .filter(|p| p.is_dir())
        .collect();
    for extra in [
        r"C:\code land\clean-rust\experiments\orraenix-foundry-fdr02-v01",
        r"C:\code land\clean-rust\experiments\orraenix-foundry-fdr03-v01",
        r"C:\code land\clean-rust\experiments\orraenix-foundry-fdr04-05-v01",
        r"C:\code land\clean-rust\experiments\orraenix-foundry-fdr06-v01",
    ] {
        let p = PathBuf::from(extra);
        if p.is_dir() && !roots.contains(&p) {
            roots.push(p);
        }
    }

    eprintln!("LAB6_STAGE: walking {} roots in parallel...", roots.len());
    let per_root: Vec<Vec<(String, PathBuf, String, LanguageId)>> = roots
        .par_iter()
        .map(|r| {
            let rtag = r.to_string_lossy().replace('\\', "/");
            collect_code_files(r, &policy)
                .into_iter()
                .map(|(p, rel, lang)| (rtag.clone(), p, rel, lang))
                .collect()
        })
        .collect();
    let mut seen_paths = HashSet::new();
    let mut all_paths = Vec::new();
    for b in per_root {
        for item in b {
            if seen_paths.insert(item.1.clone()) {
                all_paths.push(item);
            }
        }
    }

    let hashed: Vec<(String, String, LanguageId, Digest, Vec<u8>)> = all_paths
        .into_par_iter()
        .filter_map(|(rtag, p, rel, lang)| {
            let bytes = fs::read(&p).ok()?;
            let b3 = Digest(*blake3::hash(&bytes).as_bytes());
            Some((rtag, rel, lang, b3, bytes))
        })
        .collect();

    let mut unique_map: HashMap<Digest, (String, String, LanguageId, Vec<u8>)> = HashMap::new();
    for (rtag, rel, lang, b3, bytes) in hashed {
        unique_map.entry(b3).or_insert((rtag, rel, lang, bytes));
    }
    let unique_vec: Vec<(Digest, String, String, LanguageId, Vec<u8>)> = unique_map
        .into_iter()
        .map(|(b3, (rt, r, l, b))| (b3, rt, r, l, b))
        .collect();
    let unique_files = unique_vec.len();
    eprintln!("LAB6_STAGE: extracting resolution units across {unique_files} unique files...");

    let env_d = ComputeEnvironmentKey::default().digest();

    let t_ext = Instant::now();
    let units: Vec<ResolvedFileUnit> = unique_vec
        .into_par_iter()
        .filter_map(|(b3, rtag, rel, lang, bytes)| {
            let (_tree, ext) = parse_and_extract(lang, &bytes, ParserConfig::default())?;
            let wt = WorktreeId(format!("wt:{rtag}"));
            let repo_hint = if rel.contains("orraenix-library-v01") || rtag.contains("orraenix-library-v01") {
                "orraenix-library-v01"
            } else {
                "first_party"
            };
            Some(extract_file_resolution_unit(
                &wt,
                repo_hint,
                &rel,
                &bytes,
                &ext,
                b3,
                env_d,
            ))
        })
        .collect();
    let extract_wall_ms = t_ext.elapsed().as_secs_f64() * 1000.0;
    eprintln!("LAB6_STAGE: extracted {} file units in {extract_wall_ms:.1} ms; resolving graph...", units.len());

    let mut prov = BuildProvenanceMap::default();
    prov.binary_to_crate
        .insert("orraenix-workspace.exe".into(), "orraenix-library-v01".into());

    let t_res = Instant::now();
    let resolved = resolve_workspace_graph(&units, &prov);
    let resolve_wall_ms = t_res.elapsed().as_secs_f64() * 1000.0;
    let res_stats = resolved.stats.clone();

    let t_csr = Instant::now();
    let graph = ComputationalGraph::from_resolved(GenerationId(1), None, env_d, resolved);
    let tmp_dir = tempfile::tempdir().unwrap();
    let pack_path = tmp_dir.path().join("estate-graph-g1.bin");
    let mmap_pack_bytes = graph.write_mmap_pack(&pack_path).unwrap();
    let csr_pack_build_ms = t_csr.elapsed().as_secs_f64() * 1000.0;
    let mmap_seal_verified = graph.verify_seal();

    eprintln!(
        "LAB6_STAGE: built CSR graph nodes={} edges={} pack={} MB in {resolve_wall_ms:.1}+{csr_pack_build_ms:.1} ms",
        graph.nodes.len(),
        graph.outgoing_edges.len(),
        mmap_pack_bytes / (1024 * 1024)
    );

    // Measure Traversal Latencies
    let owner = ActorContext::owner("lab6");
    let mut scratch = GraphScratch::new();
    let fn_nodes: Vec<u32> = graph
        .nodes
        .iter()
        .filter(|n| matches!(n.kind, CodeNodeKind::Function | CodeNodeKind::Method) && !graph.outgoing_slice(n.node_idx).is_empty())
        .map(|n| n.node_idx)
        .collect();

    let mut adj_lat = Vec::with_capacity(1000);
    for &nid in fn_nodes.iter().take(1000) {
        let t = Instant::now();
        let _ = graph.outgoing_slice(nid).len();
        let _ = graph.incoming_ids_slice(nid).len();
        adj_lat.push(t.elapsed().as_secs_f64() * 1000.0);
    }

    let mut two_hop_lat = Vec::with_capacity(200);
    for &nid in fn_nodes.iter().step_by((fn_nodes.len() / 200).max(1)).take(200) {
        let t = Instant::now();
        let _ = graph.traverse(nid, false, 2, 1024, &[], true, &owner, None, &mut scratch);
        two_hop_lat.push(t.elapsed().as_secs_f64() * 1000.0);
    }

    let mut four_hop_lat = Vec::with_capacity(100);
    for idx in 0..100usize {
        if fn_nodes.len() < 2 {
            break;
        }
        let a = fn_nodes[(idx * 17) % fn_nodes.len()];
        let b = fn_nodes[(idx * 53 + 7) % fn_nodes.len()];
        let t = Instant::now();
        let _ = graph.bounded_paths(a, b, 4, 2048, &[], true, &owner, None, &mut scratch);
        four_hop_lat.push(t.elapsed().as_secs_f64() * 1000.0);
    }

    // Verify conservative cross-language path (`drain.py` -> `orraenix-workspace.exe` -> `run` -> `Session::drain`) in full corpus!
    let cross_ok = {
        let py_tick: Vec<u32> = graph
            .definition("tick", &owner, None)
            .into_iter()
            .filter(|&ni| graph.nodes[ni as usize].file_path.ends_with("drain.py"))
            .collect();
        let rs_drain: Vec<u32> = graph
            .definition("Session::drain", &owner, None)
            .into_iter()
            .filter(|&ni| graph.nodes[ni as usize].file_path.ends_with("outbox.rs"))
            .collect();
        let mut found = false;
        for &s in &py_tick {
            for &d in &rs_drain {
                let p = graph.bounded_paths(s, d, 6, 4096, &[], false, &owner, None, &mut scratch);
                if p.completeness == TraversalCompleteness::Complete {
                    found = true;
                    break;
                }
            }
            if found {
                break;
            }
        }
        found
    };

    adj_lat.sort_by(f64::total_cmp);
    two_hop_lat.sort_by(f64::total_cmp);
    four_hop_lat.sort_by(f64::total_cmp);
    let (active_ws, _) = process_memory_mib();

    // Incremental single-file update latency & parity over active multi-file workspace (200 files / ~4,000 nodes)
    let sub_units: Vec<ResolvedFileUnit> = units.into_iter().take(200).collect();
    let mut reactive = ReactiveGraphEngine::build_initial(
        env_d,
        prov.clone(),
        sub_units.clone(),
        GenerationId(1),
        None,
    )
    .unwrap();
    let mut inc_lat = Vec::with_capacity(20);
    let mut inc_disagreements = 0usize;
    let mut cur_units = sub_units;
    for k in 0..20usize {
        let mut modified = cur_units[k].clone();
        modified.structural_fingerprint = Digest(*blake3::hash(format!("edit-{k}").as_bytes()).as_bytes());
        cur_units[k] = modified.clone();
        let wt_id = modified.worktree_id.clone();
        let fpath = modified.file_path.clone();
        let ti = Instant::now();
        let rcpt = reactive
            .apply_file_update(&wt_id, &fpath, Some(modified), GenerationId(k as u64 + 2), None)
            .unwrap();
        inc_lat.push(ti.elapsed().as_secs_f64() * 1000.0);
        if k == 19 {
            let cold = ComputationalGraph::from_resolved(
                rcpt.new_generation,
                None,
                env_d,
                resolve_workspace_graph(&cur_units, &prov),
            );
            if reactive.active_graph.seal != cold.seal {
                inc_disagreements += 1;
            }
        }
    }
    inc_lat.sort_by(f64::total_cmp);

    // Measure clean idle mmap reader process memory!
    drop(graph);
    drop(reactive);
    let mut clean_ws = 0.0f64;
    let mut clean_priv = 0.0f64;
    if let Ok(exe) = env::current_exe()
        && let Ok(out) = std::process::Command::new(exe).arg("probe-idle").arg(&pack_path).output()
        && out.status.success()
        && let Ok(v) = serde_json::from_slice::<serde_json::Value>(&out.stdout)
    {
        clean_ws = v["working_set_mib"].as_f64().unwrap_or(0.0);
        clean_priv = v["private_mib"].as_f64().unwrap_or(0.0);
    }

    let report = GraphBenchmarkReport {
        roots_scanned: roots.len(),
        unique_rust_py_files: unique_files,
        files_extracted: res_stats.files,
        total_nodes: res_stats.nodes,
        edge_breakdown: EdgeCertaintyBreakdown {
            total_edges: res_stats.total_edges,
            structurally_resolved: res_stats.structurally_resolved,
            syntax_observed: res_stats.syntax_observed,
            candidates: res_stats.candidates,
            unresolved: res_stats.unresolved,
            cross_language_edges: res_stats.cross_language_edges,
        },
        witnesses_count: res_stats.total_edges,
        code_edge_struct_bytes: std::mem::size_of::<foundry_graph::CodeEdge>(),
        extract_wall_ms,
        resolve_wall_ms,
        csr_pack_build_ms,
        mmap_pack_bytes,
        mmap_seal_verified,
        direct_adj_p50_ms: percentile(&adj_lat, 0.50),
        direct_adj_p95_ms: percentile(&adj_lat, 0.95),
        two_hop_traversal_p50_ms: percentile(&two_hop_lat, 0.50),
        two_hop_traversal_p95_ms: percentile(&two_hop_lat, 0.95),
        four_hop_path_p50_ms: percentile(&four_hop_lat, 0.50),
        four_hop_path_p95_ms: percentile(&four_hop_lat, 0.95),
        incremental_single_file_p50_ms: percentile(&inc_lat, 0.50),
        incremental_single_file_p95_ms: percentile(&inc_lat, 0.95),
        incremental_full_disagreements: inc_disagreements,
        clean_idle_working_set_mib: clean_ws,
        clean_idle_private_mib: clean_priv,
        active_working_set_mib: active_ws,
        cross_language_orraenix_path_ok: cross_ok,
    };

    if let Some(p) = out_json.parent() {
        fs::create_dir_all(p).unwrap();
    }
    fs::write(out_json, serde_json::to_string_pretty(&report).unwrap()).unwrap();
    println!(
        "FDR06_BENCH_OK -> {} | nodes={} edges={} pack={} MiB adj_p95={:.4} ms two_hop_p95={:.3} ms four_hop_p95={:.3} ms inc_p95={:.3} ms idle_priv={:.2} MiB",
        out_json.display(),
        report.total_nodes,
        report.edge_breakdown.total_edges,
        report.mmap_pack_bytes as f64 / (1024.0 * 1024.0),
        report.direct_adj_p95_ms,
        report.two_hop_traversal_p95_ms,
        report.four_hop_path_p95_ms,
        report.incremental_single_file_p95_ms,
        report.clean_idle_private_mib,
    );
}

fn main() {
    let args: Vec<String> = env::args().collect();
    if args.len() >= 3 && args[1] == "bench" {
        run_bench(Path::new(&args[2]));
    } else if args.len() >= 3 && args[1] == "probe-idle" {
        let pack = MappedGraphPack::open(Path::new(&args[2])).unwrap();
        let n_cnt = pack.nodes().unwrap().len();
        let e_cnt = pack.outgoing_edges().unwrap().len();
        let (ws, priv_b) = process_memory_mib();
        println!(
            "{{\"nodes\":{n_cnt},\"edges\":{e_cnt},\"working_set_mib\":{ws},\"private_mib\":{priv_b}}}"
        );
    } else {
        eprintln!("Usage:\n  foundry-lab6 bench <out.json>\n  foundry-lab6 probe-idle <pack.bin>");
        std::process::exit(2);
    }
}
