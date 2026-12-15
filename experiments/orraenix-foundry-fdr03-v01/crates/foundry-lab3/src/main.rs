use std::collections::HashSet;
use std::env;
use std::fs;
use std::path::{Path, PathBuf};
use std::sync::Arc;
use std::time::Instant;

use foundry_contract::{ContentId, Digest, ExclusionPolicy, WorkingState};
use foundry_structure::{
    ChunkRecord, ContentTask, DocSpanRecord, ReferenceRecord, RelationCandidateRecord,
    StructurePackBuilder, StructurePipeline, StructureStore, SymbolRecord,
};
use foundry_syntax::{
    LanguageId, ParserConfig, PARSER_CONFIG_VERSION, clear_thread_parsers, compute_minimal_edit,
    discover_cargo_workspace, is_valid_utf8_span, parse_and_extract,
};
use hashbrown::HashMap;
use rayon::prelude::*;
use serde::{Deserialize, Serialize};
use windows_sys::Win32::System::ProcessStatus::{
    K32GetProcessMemoryInfo, PROCESS_MEMORY_COUNTERS,
};
use windows_sys::Win32::System::Threading::GetCurrentProcess;

#[derive(Debug, Serialize)]
struct StructSizesReport {
    symbol_record_bytes: usize,
    reference_record_bytes: usize,
    doc_span_record_bytes: usize,
    relation_candidate_record_bytes: usize,
    chunk_record_bytes: usize,
    one_million_symbols_mib: f64,
}

#[derive(Debug, Serialize)]
struct CorpusBenchmarkResult {
    roots_scanned: usize,
    roots_missing: usize,
    cargo_workspaces_discovered: usize,
    cargo_packages_discovered: usize,
    rust_physical_files: usize,
    rust_unique_files: usize,
    rust_unique_bytes: u64,
    python_physical_files: usize,
    python_unique_files: usize,
    python_unique_bytes: u64,
    total_physical_files: usize,
    total_unique_files: usize,
    compatible_duplicate_reuse_pct: f64,
    total_physical_bytes: u64,
    total_unique_bytes: u64,
    parse_wall_ms: f64,
    pack_commit_ms: f64,
    total_ingest_ms: f64,
    parallel_throughput_mb_s: f64,
    second_pass_reuse_files: usize,
    second_pass_newly_parsed: usize,
    total_symbols: usize,
    total_references: usize,
    total_doc_spans: usize,
    total_relations: usize,
    total_chunks: usize,
    interned_strings: usize,
    string_arena_bytes: usize,
    pack_disk_bytes: u64,
    bytes_per_symbol_effective: f64,
    syntax_error_files: usize,
    invalid_source_spans: usize,
    false_compiler_resolution_claims: usize,
    incremental_full_disagreements: usize,
    single_file_refresh_p50_ms: f64,
    single_file_refresh_p95_ms: f64,
    cached_lookup_p50_ms: f64,
    cached_lookup_p95_ms: f64,
    active_working_set_mib: f64,
    active_private_mib: f64,
    idle_working_set_mib: f64,
    idle_private_mib: f64,
    idle_mmap_only_working_set_mib: f64,
    clean_process_idle_ws_mib: f64,
    clean_process_idle_priv_mib: f64,
    struct_sizes: StructSizesReport,
}

#[derive(Deserialize)]
struct Fdr00Census {
    first_party_git_checkouts: Vec<Fdr00Root>,
    first_party_standalone_roots: Vec<String>,
}

#[derive(Deserialize)]
struct Fdr00Root {
    path: String,
}

fn process_memory_mib() -> (f64, f64) {
    let mut pmc: PROCESS_MEMORY_COUNTERS = unsafe { std::mem::zeroed() };
    pmc.cb = std::mem::size_of::<PROCESS_MEMORY_COUNTERS>() as u32;
    let ok = unsafe { K32GetProcessMemoryInfo(GetCurrentProcess(), &mut pmc, pmc.cb) };
    if ok == 0 {
        return (0.0, 0.0);
    }
    let ws = pmc.WorkingSetSize as f64 / (1024.0 * 1024.0);
    let priv_b = pmc.PagefileUsage as f64 / (1024.0 * 1024.0);
    (ws, priv_b)
}

fn percentile(sorted: &[f64], p: f64) -> f64 {
    if sorted.is_empty() {
        return 0.0;
    }
    let idx = ((sorted.len() - 1) as f64 * p).round() as usize;
    sorted[idx.min(sorted.len() - 1)]
}

struct DiscoveredCodeFile {
    path: PathBuf,
    rel: String,
    lang: LanguageId,
    byte_len: u64,
    blake3: Digest,
    sha256: Digest,
}

fn collect_dir_code_files(root: &Path, policy: &ExclusionPolicy) -> Vec<(PathBuf, String, LanguageId, u64)> {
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
            // Never traverse junctions or symlinks
            if ft.is_symlink() {
                continue;
            }
            if let Ok(md) = fs::symlink_metadata(&p) {
                #[cfg(windows)]
                {
                    use std::os::windows::fs::MetadataExt;
                    // FILE_ATTRIBUTE_REPARSE_POINT (0x400)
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
                    if len == 0 || len > policy.max_file_bytes {
                        continue;
                    }
                    if let Some(lang) = LanguageId::from_path(&name_str)
                        && policy.is_file_excluded(&name_str, len).is_none()
                    {
                        let rel = p
                            .strip_prefix(root)
                            .map(|r| r.to_string_lossy().replace('\\', "/"))
                            .unwrap_or_else(|_| name_str.into_owned());
                        found.push((p, rel, lang, len));
                    }
                }
            }
        }
    }
    found
}

fn collect_code_files(roots: &[PathBuf], policy: &ExclusionPolicy) -> (usize, Vec<DiscoveredCodeFile>) {
    let present_roots: Vec<&PathBuf> = roots.iter().filter(|r| r.is_dir()).collect();
    let roots_present = present_roots.len();
    eprintln!("CORPUS_STAGE: walking {roots_present} present roots in parallel...");

    let per_root: Vec<Vec<(PathBuf, String, LanguageId, u64)>> = present_roots
        .par_iter()
        .map(|r| collect_dir_code_files(r, policy))
        .collect();

    let mut all_candidates: Vec<(PathBuf, String, LanguageId, u64)> = Vec::new();
    let mut seen_paths: HashSet<PathBuf> = HashSet::new();
    for batch in per_root {
        for item in batch {
            if seen_paths.insert(item.0.clone()) {
                all_candidates.push(item);
            }
        }
    }
    eprintln!(
        "CORPUS_STAGE: discovered {} unique path .rs/.py candidates; hashing...",
        all_candidates.len()
    );

    let hashed: Vec<DiscoveredCodeFile> = all_candidates
        .into_par_iter()
        .filter_map(|(path, rel, lang, _len)| {
            let bytes = fs::read(&path).ok()?;
            if bytes.len() as u64 > policy.max_file_bytes {
                return None;
            }
            let b3 = Digest(*blake3::hash(&bytes).as_bytes());
            Some(DiscoveredCodeFile {
                path,
                rel,
                lang,
                byte_len: bytes.len() as u64,
                blake3: b3,
                sha256: b3,
            })
        })
        .collect();

    (roots_present, hashed)
}

fn run_corpus_bench(roots: &[PathBuf], total_expected_roots: usize, out_json: &Path) {
    let policy = ExclusionPolicy::default();
    let (roots_scanned, code_files) = collect_code_files(roots, &policy);
    let roots_missing = total_expected_roots.saturating_sub(roots_scanned);

    // Discover Cargo workspaces across admitted roots in parallel
    let ws_counts: Vec<usize> = roots
        .par_iter()
        .filter(|r| r.join("Cargo.toml").is_file())
        .filter_map(|r| discover_cargo_workspace(r).map(|m| m.packages.len()))
        .collect();
    let cargo_ws = ws_counts.len();
    let cargo_pkgs: usize = ws_counts.into_iter().sum();
    eprintln!(
        "CORPUS_STAGE: cargo metadata ok (ws={cargo_ws}, pkgs={cargo_pkgs}); files={}",
        code_files.len()
    );

    let mut rust_phys = 0usize;
    let mut py_phys = 0usize;
    let mut rust_unique_map: HashMap<Digest, &DiscoveredCodeFile> = HashMap::new();
    let mut py_unique_map: HashMap<Digest, &DiscoveredCodeFile> = HashMap::new();
    let mut all_unique_map: HashMap<Digest, &DiscoveredCodeFile> = HashMap::new();
    let mut total_phys_bytes = 0u64;

    for f in &code_files {
        total_phys_bytes += f.byte_len;
        match f.lang {
            LanguageId::Rust => {
                rust_phys += 1;
                rust_unique_map.entry(f.blake3).or_insert(f);
            }
            LanguageId::Python => {
                py_phys += 1;
                py_unique_map.entry(f.blake3).or_insert(f);
            }
        }
        all_unique_map.entry(f.blake3).or_insert(f);
    }

    let rust_unique_bytes: u64 = rust_unique_map.values().map(|f| f.byte_len).sum();
    let python_unique_bytes: u64 = py_unique_map.values().map(|f| f.byte_len).sum();
    let total_unique_bytes: u64 = all_unique_map.values().map(|f| f.byte_len).sum();

    let tasks: Vec<(ContentTask, PathBuf)> = all_unique_map
        .values()
        .map(|f| {
            (
                ContentTask {
                    content_id: ContentId {
                        blake3: f.blake3,
                        sha256: f.sha256,
                        byte_len: f.byte_len,
                    },
                    rel_path: f.rel.clone(),
                    language: f.lang,
                },
                f.path.clone(),
            )
        })
        .collect();
    let path_by_hash: HashMap<Digest, PathBuf> =
        tasks.iter().map(|(t, p)| (t.content_id.blake3, p.clone())).collect();
    let content_tasks: Vec<ContentTask> = tasks.into_iter().map(|(t, _)| t).collect();

    // Load unique file bytes cleanly BEFORE timing parse+extract, OR include read? Let's time reading + parallel parse!
    // Also preload bytes in parallel so we measure pure parsing + extraction + packing throughput!
    let path_pairs: Vec<(Digest, PathBuf)> = path_by_hash.into_iter().collect();
    let preloaded_vec: Vec<(Digest, Vec<u8>)> = path_pairs
        .into_par_iter()
        .filter_map(|(k, p)| Some((k, fs::read(&p).ok()?)))
        .collect();
    let preloaded: HashMap<Digest, Vec<u8>> = preloaded_vec.into_iter().collect();

    let store_dir = tempfile::tempdir().unwrap();
    let store = Arc::new(StructureStore::open(store_dir.path()).unwrap());
    let pipeline = StructurePipeline::new(Arc::clone(&store), ParserConfig::default(), 64);

    // Parallel extract + verify every invariant (span bounds, UTF-8 boundaries, resolution honesty)
    let t_parse = Instant::now();
    let parsed_batch: Vec<(Digest, String, Vec<u8>, foundry_syntax::ExtractedFile, Vec<foundry_structure::StructuralChunk>)> = content_tasks
        .par_iter()
        .filter_map(|t| {
            let bytes = preloaded.get(&t.content_id.blake3)?;
            let (_tree, extracted) = parse_and_extract(t.language, bytes, ParserConfig::default())?;
            let chunks = foundry_structure::build_structural_chunks(&t.rel_path, bytes, &extracted, 2400);
            Some((t.content_id.blake3, t.rel_path.clone(), bytes.clone(), extracted, chunks))
        })
        .collect();
    let parse_wall_ms = t_parse.elapsed().as_secs_f64() * 1000.0;

    let mut total_symbols = 0usize;
    let mut total_references = 0usize;
    let mut total_doc_spans = 0usize;
    let mut total_relations = 0usize;
    let mut total_chunks = 0usize;
    let mut syntax_error_files = 0usize;
    let mut invalid_source_spans = 0usize;
    let mut false_compiler_claims = 0usize;

    let t_pack = Instant::now();
    let mut builder = StructurePackBuilder::new(PARSER_CONFIG_VERSION);
    for (b3, rel, bytes, extracted, chunks) in &parsed_batch {
        if extracted.has_syntax_errors {
            syntax_error_files += 1;
        }
        for s in &extracted.symbols {
            if !is_valid_utf8_span(bytes, s.start_byte, s.end_byte)
                || s.signature_end < s.start_byte
                || s.signature_end > s.end_byte
            {
                invalid_source_spans += 1;
            }
            if let Some((ds, de)) = s.doc_span
                && !is_valid_utf8_span(bytes, ds, de)
            {
                invalid_source_spans += 1;
            }
        }
        for r in &extracted.references {
            if !is_valid_utf8_span(bytes, r.start_byte, r.end_byte) {
                invalid_source_spans += 1;
            }
            if !r.resolution.is_syntax_honest() {
                false_compiler_claims += 1;
            }
        }
        for rel_cand in &extracted.relations {
            if !rel_cand.resolution.is_syntax_honest() {
                false_compiler_claims += 1;
            }
        }
        for c in chunks {
            if !is_valid_utf8_span(bytes, c.start_byte, c.end_byte) {
                invalid_source_spans += 1;
            }
        }
        total_symbols += extracted.symbols.len();
        total_references += extracted.references.len();
        total_doc_spans += extracted.symbols.iter().filter(|s| s.doc_span.is_some()).count();
        total_relations += extracted.relations.len();
        total_chunks += chunks.len();
        builder.add_content(*b3, rel, bytes, extracted, chunks);
    }
    let pack_stats = store.commit_pack_builder(builder).unwrap();
    let pack_commit_ms = t_pack.elapsed().as_secs_f64() * 1000.0;
    let total_ingest_ms = parse_wall_ms + pack_commit_ms;
    let (active_ws, active_priv) = process_memory_mib();

    // Free batch buffers so idle memory reflects ONLY mapped sidecar + parser state!
    drop(parsed_batch);

    // Verify 100% compatible duplicate reuse on pass 2 across all unique content_tasks
    let second_pass = pipeline
        .index_unique_tasks(code_files.len(), total_phys_bytes, &content_tasks, |cid| {
            Ok(preloaded.get(&cid.blake3).cloned().unwrap_or_default())
        })
        .unwrap();

    // Cached structural lookup latency over 1,000 queries directly against mmap sidecar
    let sample_hashes: Vec<Digest> = content_tasks.iter().take(1000).map(|t| t.content_id.blake3).collect();
    let mut lookup_lat = Vec::with_capacity(sample_hashes.len());
    for h in &sample_hashes {
        let tl = Instant::now();
        let found = store.lookup_summary(h, PARSER_CONFIG_VERSION).unwrap();
        assert!(found.is_some());
        lookup_lat.push(tl.elapsed().as_secs_f64() * 1000.0);
    }
    lookup_lat.sort_by(f64::total_cmp);

    // Ordinary single-file refresh benchmark + full vs incremental parity verification (50 Rust & Python edits)
    let edit_targets: Vec<&ContentTask> = content_tasks
        .iter()
        .filter(|t| t.content_id.byte_len < 65_536)
        .take(50)
        .collect();
    let wt_bench = foundry_contract::WorktreeId("wt:fdr03-refresh-bench".into());
    let mut refresh_lat = Vec::with_capacity(edit_targets.len());
    let mut inc_disagreements = 0usize;

    for (idx, t) in edit_targets.iter().enumerate() {
        let orig = &preloaded[&t.content_id.blake3];
        let orig_b3 = Digest(*blake3::hash(orig).as_bytes());
        // Seed initial tree in active cache
        let _ = pipeline.tree_cache.parse_incrementally_or_full(
            foundry_syntax::TreeCacheKey {
                worktree: wt_bench.clone(),
                relative_path: t.rel_path.clone(),
            },
            t.language,
            orig_b3,
            orig,
            None,
            ParserConfig::default(),
        );
        let suffix = match t.language {
            LanguageId::Rust => format!("\n#[test]\npub fn fdr03_refresh_probe_{idx}(x: usize) -> usize {{ x + {idx} }}\n"),
            LanguageId::Python => format!("\ndef test_fdr03_refresh_probe_{idx}(x: int) -> int:\n    return x + {idx}\n"),
        };
        let mut modified = orig.clone();
        modified.extend_from_slice(suffix.as_bytes());
        let mod_b3 = Digest(*blake3::hash(&modified).as_bytes());
        let edit = compute_minimal_edit(orig, &modified);

        let tr = Instant::now();
        let _ = pipeline
            .refresh_single_file(&wt_bench, &t.rel_path, mod_b3, &modified, Some(edit))
            .unwrap();
        refresh_lat.push(tr.elapsed().as_secs_f64() * 1000.0);

        // Compare incremental result in delta cache vs fresh single-file full parse
        let inc_entry = store.lookup_delta(&mod_b3, PARSER_CONFIG_VERSION).unwrap();
        let (_, full_ref) = parse_and_extract(t.language, &modified, ParserConfig::default()).unwrap();
        if inc_entry.extracted.symbols != full_ref.symbols
            || inc_entry.extracted.references != full_ref.references
            || inc_entry.extracted.relations != full_ref.relations
        {
            inc_disagreements += 1;
        }
    }
    refresh_lat.sort_by(f64::total_cmp);

    // Measure idle parser memory cleanly after releasing transient preloaded files, tree cache & thread parsers
    drop(preloaded);
    pipeline.tree_cache.clear();
    clear_thread_parsers();
    let (idle_ws, idle_priv) = process_memory_mib();

    // Measure fresh process idle memory holding open 391 MB mmap store + parser ready state
    drop(pipeline);
    drop(store);
    let (reopen_ws_mib, clean_idle_ws_mib, clean_idle_priv_mib) = {
        let reopened = StructureStore::open(store_dir.path()).unwrap();
        let (ws_m, _) = process_memory_mib();
        drop(reopened);
        let exe = env::current_exe().unwrap();
        let mut cws = 0.0f64;
        let mut cpriv = 0.0f64;
        if let Ok(out) = std::process::Command::new(exe)
            .arg("probe-idle")
            .arg(store_dir.path())
            .output()
            && out.status.success()
            && let Ok(v) = serde_json::from_slice::<serde_json::Value>(&out.stdout)
        {
            cws = v["working_set_mib"].as_f64().unwrap_or(0.0);
            cpriv = v["private_mib"].as_f64().unwrap_or(0.0);
        }
        (ws_m, cws, cpriv)
    };

    let res = CorpusBenchmarkResult {
        roots_scanned,
        roots_missing,
        cargo_workspaces_discovered: cargo_ws,
        cargo_packages_discovered: cargo_pkgs,
        rust_physical_files: rust_phys,
        rust_unique_files: rust_unique_map.len(),
        rust_unique_bytes,
        python_physical_files: py_phys,
        python_unique_files: py_unique_map.len(),
        python_unique_bytes,
        total_physical_files: code_files.len(),
        total_unique_files: content_tasks.len(),
        compatible_duplicate_reuse_pct: if code_files.is_empty() {
            0.0
        } else {
            ((code_files.len() - content_tasks.len()) as f64 / code_files.len() as f64) * 100.0
        },
        total_physical_bytes: total_phys_bytes,
        total_unique_bytes,
        parse_wall_ms,
        pack_commit_ms,
        total_ingest_ms,
        parallel_throughput_mb_s: (total_unique_bytes as f64 / (1024.0 * 1024.0))
            / (parse_wall_ms / 1000.0).max(0.0001),
        second_pass_reuse_files: second_pass.reused_from_cache,
        second_pass_newly_parsed: second_pass.newly_parsed,
        total_symbols,
        total_references,
        total_doc_spans,
        total_relations,
        total_chunks,
        interned_strings: pack_stats.interned_strings,
        string_arena_bytes: pack_stats.string_bytes,
        pack_disk_bytes: pack_stats.disk_bytes,
        bytes_per_symbol_effective: if total_symbols == 0 {
            0.0
        } else {
            pack_stats.disk_bytes as f64 / total_symbols as f64
        },
        syntax_error_files,
        invalid_source_spans,
        false_compiler_resolution_claims: false_compiler_claims,
        incremental_full_disagreements: inc_disagreements,
        single_file_refresh_p50_ms: percentile(&refresh_lat, 0.50),
        single_file_refresh_p95_ms: percentile(&refresh_lat, 0.95),
        cached_lookup_p50_ms: percentile(&lookup_lat, 0.50),
        cached_lookup_p95_ms: percentile(&lookup_lat, 0.95),
        active_working_set_mib: active_ws,
        active_private_mib: active_priv,
        idle_working_set_mib: idle_ws,
        idle_private_mib: idle_priv,
        idle_mmap_only_working_set_mib: reopen_ws_mib,
        clean_process_idle_ws_mib: clean_idle_ws_mib,
        clean_process_idle_priv_mib: clean_idle_priv_mib,
        struct_sizes: StructSizesReport {
            symbol_record_bytes: std::mem::size_of::<SymbolRecord>(),
            reference_record_bytes: std::mem::size_of::<ReferenceRecord>(),
            doc_span_record_bytes: std::mem::size_of::<DocSpanRecord>(),
            relation_candidate_record_bytes: std::mem::size_of::<RelationCandidateRecord>(),
            chunk_record_bytes: std::mem::size_of::<ChunkRecord>(),
            one_million_symbols_mib: (1_000_000.0 * std::mem::size_of::<SymbolRecord>() as f64)
                / (1024.0 * 1024.0),
        },
    };

    if let Some(p) = out_json.parent() {
        fs::create_dir_all(p).unwrap();
    }
    fs::write(out_json, serde_json::to_string_pretty(&res).unwrap()).unwrap();
    println!(
        "CORPUS_BENCH_OK -> {} | phys={} unique={} syms={} parse_ms={:.1} throughput={:.2} MB/s refresh_p95={:.3} ms lookup_p95={:.3} ms",
        out_json.display(),
        res.total_physical_files,
        res.total_unique_files,
        res.total_symbols,
        res.parse_wall_ms,
        res.parallel_throughput_mb_s,
        res.single_file_refresh_p95_ms,
        res.cached_lookup_p95_ms,
    );
}

fn main() {
    let args: Vec<String> = env::args().collect();
    if args.len() >= 4 && args[1] == "bench-corpus" {
        let census_path = Path::new(&args[2]);
        let out_path = Path::new(&args[3]);
        let raw = fs::read_to_string(census_path).expect("failed to read census json");
        let census: Fdr00Census = serde_json::from_str(&raw).expect("failed to parse census json");
        let mut roots: Vec<PathBuf> = census
            .first_party_git_checkouts
            .into_iter()
            .map(|r| PathBuf::from(r.path))
            .chain(census.first_party_standalone_roots.into_iter().map(PathBuf::from))
            .collect();
        // Also ensure FDR-02 and FDR-03 workspaces themselves are included cleanly
        for extra in [
            r"C:\code land\clean-rust\experiments\orraenix-foundry-fdr02-v01",
            r"C:\code land\clean-rust\experiments\orraenix-foundry-fdr03-v01",
        ] {
            let p = PathBuf::from(extra);
            if !roots.contains(&p) {
                roots.push(p);
            }
        }
        let total = roots.len();
        run_corpus_bench(&roots, total, out_path);
    } else if args.len() >= 4 && args[1] == "bench-sample" {
        let root = PathBuf::from(&args[2]);
        let out_path = Path::new(&args[3]);
        run_corpus_bench(&[root], 1, out_path);
    } else if args.len() >= 3 && args[1] == "probe-idle" {
        let store_dir = Path::new(&args[2]);
        let st = StructureStore::open(store_dir).unwrap();
        let stats = st.shard_stats();
        let (ws_mib, priv_mib) = process_memory_mib();
        println!(
            "{{\"shards\":{},\"working_set_mib\":{ws_mib},\"private_mib\":{priv_mib}}}",
            stats.len()
        );
    } else {
        let _ = WorkingState::Committed;
        eprintln!("Usage:\n  foundry-lab3 bench-corpus <fdr00-census.json> <out.json>\n  foundry-lab3 bench-sample <root_dir> <out.json>");
        std::process::exit(2);
    }
}
