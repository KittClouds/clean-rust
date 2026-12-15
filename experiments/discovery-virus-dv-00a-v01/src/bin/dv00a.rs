use dv00a::alex::Lexicon;
use dv00a::fixtures;
use dv00a::harness::{self, Arm, BenchConfig, ChildRequest};
use dv00a::json::{self, Json};
use dv00a::population;
use dv00a::sha256;
use std::collections::BTreeMap;
use std::path::{Path, PathBuf};
use std::time::Instant;

fn main() -> Result<(), Box<dyn std::error::Error>> {
    let args = std::env::args().skip(1).collect::<Vec<_>>();
    let command = args.first().map(String::as_str).unwrap_or("help");
    match command {
        "doctor" => doctor(Path::new(arg(&args, 1)?), Path::new(arg(&args, 2)?)),
        "fixtures" => write_fixture_manifest(Path::new(arg(&args, 1)?)),
        "inventories" => write_inventories(Path::new(arg(&args, 1)?), Path::new(arg(&args, 2)?)),
        "parity" => {
            harness::run_parity(
                Path::new(arg(&args, 1)?),
                Path::new(arg(&args, 2)?),
                Path::new(arg(&args, 3)?),
            )?;
            Ok(())
        }
        "score" => {
            harness::run_score(Path::new(arg(&args, 1)?), Path::new(arg(&args, 2)?))?;
            Ok(())
        }
        "bench" => {
            let config = BenchConfig {
                out_dir: PathBuf::from(arg(&args, 3)?),
                ..BenchConfig::default()
            };
            harness::run_bench(
                Path::new(arg(&args, 1)?),
                Path::new(arg(&args, 2)?),
                &config,
            )?;
            Ok(())
        }
        "resource" => {
            resource(
                Path::new(arg(&args, 1)?),
                Path::new(arg(&args, 2)?),
                Path::new(arg(&args, 3)?),
                Path::new(arg(&args, 4)?),
            )?;
            Ok(())
        }
        "replay" => {
            harness::run_replay(
                Path::new(arg(&args, 1)?),
                Path::new(arg(&args, 2)?),
                Path::new(arg(&args, 3)?),
                Path::new(arg(&args, 4)?),
                Path::new(arg(&args, 5)?),
            )?;
            Ok(())
        }
        "receipts" => receipts(
            Path::new(arg(&args, 1)?),
            Path::new(arg(&args, 2)?),
            Path::new(arg(&args, 3)?),
        ),
        "atlas" => {
            dv00a::atlas::run(
                Path::new(arg(&args, 1)?),
                Path::new(arg(&args, 2)?),
                Path::new(arg(&args, 3)?),
            )?;
            Ok(())
        }
        "negctl" => {
            let all_pass = dv00a::negctl::write_receipt(
                Path::new(arg(&args, 1)?),
                Path::new(arg(&args, 2)?),
                Path::new(arg(&args, 3)?),
            )?;
            if !all_pass {
                return Err("a scored negative control failed; receipt preserved".into());
            }
            Ok(())
        }
        "offset-controls" => {
            let all_pass = dv00a::offset_controls::write_receipt(Path::new(arg(&args, 1)?))?;
            if !all_pass {
                return Err("an independent offset control failed; receipt preserved".into());
            }
            Ok(())
        }
        "debug-fixtures" => debug_fixtures(),
        "bench-child" => {
            let request = ChildRequest {
                arm: Arm::parse(arg(&args, 1)?).ok_or("unknown arm")?,
                inventory: arg(&args, 2)?.to_string(),
                workload: arg(&args, 3)?.to_string(),
                source: PathBuf::from(arg(&args, 4)?),
                registry: PathBuf::from(arg(&args, 5)?),
                output: PathBuf::from(arg(&args, 6)?),
                process_index: arg(&args, 7)?.parse().map_err(|_| "bad process index")?,
                warmups: harness::WARMUPS,
                measured: harness::MEASURED,
                alloc_only: args.iter().any(|a| a == "--alloc"),
            };
            harness::run_child(&request)?;
            Ok(())
        }
        _ => {
            eprintln!(
                "usage: dv00a <doctor|fixtures|inventories|parity|score|bench|resource|replay|receipts|negctl|atlas|bench-child> ..."
            );
            Ok(())
        }
    }
}

fn arg(args: &[String], index: usize) -> Result<&str, String> {
    args.get(index)
        .map(String::as_str)
        .ok_or_else(|| format!("missing argument {index}"))
}

fn doctor(source: &Path, registry_path: &Path) -> Result<(), Box<dyn std::error::Error>> {
    let (bytes, text) = harness::load_source(source)?;
    let registry_bytes = std::fs::read(registry_path)?;
    let registry_sha = sha256::hex(&sha256::digest(&registry_bytes));
    let registry = harness::load_registry(registry_path)?;
    let source_sha = sha256::hex(&sha256::digest(&bytes));

    println!("source={}", source.display());
    println!("source_bytes={}", bytes.len());
    println!("source_words={}", text.split_whitespace().count());
    println!("source_sha256={source_sha}");
    println!(
        "source_pin_ok={}",
        source_sha == dv00a::SOURCE_SHA256
            && bytes.len() == dv00a::SOURCE_BYTES
            && text.split_whitespace().count() == dv00a::SOURCE_WORDS
    );
    println!("registry={}", registry_path.display());
    println!("registry_bytes={}", registry_bytes.len());
    println!("registry_sha256={registry_sha}");
    println!(
        "registry_pin_ok={}",
        registry_sha == dv00a::REGISTRY_SHA256 && registry_bytes.len() == dv00a::REGISTRY_BYTES
    );
    println!("registry_entities={}", registry.entity_count());

    let lexicon = Lexicon::build(&registry.entities)?;
    let mut build = Vec::new();
    for _ in 0..7 {
        let started = Instant::now();
        let _ = Lexicon::build(&registry.entities)?;
        build.push(started.elapsed().as_micros());
    }
    build.sort_unstable();
    let mut scans = Vec::new();
    let mut last = dv00a::alex::ScanStats::default();
    for _ in 0..21 {
        let started = Instant::now();
        let mut fresh = dv00a::alex::ScanStats::default();
        let hits = lexicon.scan_with_stats(&text, &mut fresh);
        std::hint::black_box(&hits);
        scans.push(started.elapsed().as_micros());
        last = fresh;
    }
    scans.sort_unstable();
    println!("alex_surface_count={}", lexicon.surface_count());
    println!("alex_automaton_nodes={}", lexicon.automaton_nodes());
    println!("alex_lexicon_build_median_micros={}", build[3]);
    println!("alex_scan_median_micros={}", scans[10]);
    println!("alex_scan_p95_micros={}", scans[19]);
    println!("alex_hits={}", last.hits);
    println!("alex_ambiguous_hits={}", last.ambiguous_hits);
    println!("alex_explicit_capitalized={}", last.explicit_capitalized);
    println!(
        "alex_explicit_capitalized_unique={}",
        last.explicit_capitalized_unique
    );
    println!("alex_distinct_entities={}", {
        let hits = lexicon.scan(&text);
        dv00a::alex::distinct_capitalized_unique(&text, &hits)
    });
    Ok(())
}

fn write_fixture_manifest(out: &Path) -> Result<(), Box<dyn std::error::Error>> {
    let set = fixtures::generate(6);
    let manifest = fixtures::manifest(&set);
    std::fs::write(out, manifest.pretty())?;
    println!("fixture_documents={}", set.docs.len());
    println!(
        "fixture_gold_spans={}",
        set.docs.iter().map(|d| d.gold.len()).sum::<usize>()
    );
    println!("fixture_entries={}", set.entries.len());
    println!("fixture_patterns={}", set.patterns.len());
    Ok(())
}

fn write_inventories(source: &Path, out: &Path) -> Result<(), Box<dyn std::error::Error>> {
    let (_, text) = harness::load_source(source)?;
    let corpus = population::analyze_corpus(&text);
    let inventories = ["P16", "P64", "P256"]
        .iter()
        .map(|name| {
            let size = match *name {
                "P16" => 16,
                "P64" => 64,
                _ => 256,
            };
            harness::inventory_table(&corpus, size)
        })
        .collect::<Vec<_>>();
    let report = Json::obj()
        .put("source_sha256", dv00a::SOURCE_SHA256)
        .put("corpus_tokens", corpus.tokens.len() as u64)
        .put("corpus_vocabulary", corpus.vocab_len() as u64)
        .put("inventories", Json::Arr(inventories));
    std::fs::write(out, report.pretty())?;
    Ok(())
}

fn resource(
    source: &Path,
    registry: &Path,
    bench_summary: &Path,
    out: &Path,
) -> Result<(), Box<dyn std::error::Error>> {
    let exe = std::env::current_exe()?;
    let bench = json::parse(&std::fs::read_to_string(bench_summary)?)?;
    let raw_dir = out.parent().unwrap_or_else(|| Path::new(".")).join("raw");
    std::fs::create_dir_all(&raw_dir)?;
    let mut passes = Vec::new();
    for (arm, inventory) in [
        ("A0", "REG"),
        ("A1", "P16"),
        ("A1", "P64"),
        ("A1", "P256"),
        ("A1_COMBINED", "P16"),
        ("A1_COMBINED", "P64"),
        ("A1_COMBINED", "P256"),
    ] {
        let path = raw_dir.join(format!("alloc-{arm}-{inventory}.jsonl"));
        let status = std::process::Command::new(&exe)
            .arg("bench-child")
            .arg(arm)
            .arg(inventory)
            .arg("shortrun")
            .arg(source)
            .arg(registry)
            .arg(&path)
            .arg("0")
            .arg("--alloc")
            .status()?;
        if !status.success() {
            return Err(format!("allocation child failed for {arm}/{inventory}").into());
        }
        let content = std::fs::read_to_string(&path)?;
        let line = content
            .lines()
            .next()
            .ok_or("allocation child wrote no line")?;
        let value = json::parse(line)?;
        let memory = find_case(&bench, arm, inventory, "shortrun")
            .and_then(|c| c.get("memory").cloned())
            .unwrap_or(Json::Null);
        let stats = find_case(&bench, arm, inventory, "shortrun")
            .and_then(|c| c.get("stats").cloned())
            .unwrap_or(Json::Null);
        passes.push(
            value
                .put("peak_case_memory", memory)
                .put("case_stats", stats),
        );
    }
    let report = Json::obj()
        .put("contract", "dv00a.resource-frontier/v1")
        .put(
            "note",
            "single allocation pass per arm/inventory; timing passes do not count allocations",
        )
        .put("passes", Json::Arr(passes));
    std::fs::write(out, report.pretty())?;
    Ok(())
}

fn find_case<'a>(
    document: &'a Json,
    arm: &str,
    inventory: &str,
    workload: &str,
) -> Option<&'a Json> {
    document
        .get("cases")
        .and_then(Json::as_arr)?
        .iter()
        .find(|case| {
            case.get("arm").and_then(Json::as_str) == Some(arm)
                && case.get("inventory").and_then(Json::as_str) == Some(inventory)
                && case.get("workload").and_then(Json::as_str) == Some(workload)
        })
}

fn receipts(
    source: &Path,
    registry: &Path,
    out_dir: &Path,
) -> Result<(), Box<dyn std::error::Error>> {
    std::fs::create_dir_all(out_dir)?;
    let (bytes, text) = harness::load_source(source)?;
    let registry_bytes = std::fs::read(registry)?;
    let source_sha = sha256::hex(&sha256::digest(&bytes));
    let registry_sha = sha256::hex(&sha256::digest(&registry_bytes));
    let registry_data = harness::load_registry(registry)?;

    // SOURCE-FREEZE.json
    let crate_root = Path::new(env!("CARGO_MANIFEST_DIR"));
    let (src_file_count, src_tree_hash) = hash_tree(&crate_root.join("src"))?;
    let mut src_file_list = Vec::new();
    collect_files(
        &crate_root.join("src"),
        &crate_root.join("src"),
        &mut src_file_list,
    )?;
    src_file_list.sort();
    let src_file_hashes: Vec<Json> = src_file_list
        .iter()
        .map(|rel| {
            let full = crate_root.join("src").join(rel);
            let h = sha256::file_hex(&full).unwrap_or_default();
            let b = std::fs::metadata(&full).map(|m| m.len()).unwrap_or(0);
            Json::obj()
                .put("path", format!("src/{rel}"))
                .put("bytes", b)
                .put("sha256", h)
        })
        .collect();
    let cargo_toml_sha = sha256::file_hex(&crate_root.join("Cargo.toml")).unwrap_or_default();
    let cargo_lock_sha = sha256::file_hex(&crate_root.join("Cargo.lock")).unwrap_or_default();
    let exe_sha = std::env::current_exe()
        .ok()
        .and_then(|p| sha256::file_hex(&p).ok())
        .unwrap_or_default();
    let rustc_ver = std::process::Command::new("rustc")
        .arg("--version")
        .output()
        .ok()
        .map(|o| String::from_utf8_lossy(&o.stdout).trim().to_string())
        .unwrap_or_else(|| "unknown".to_string());
    let source_freeze = Json::obj()
        .put("contract", "dv00a.source-freeze/v2")
        .put("execution_contract_id", dv00a::CONTRACT_ID)
        .put("rustc_version", rustc_ver)
        .put(
            "cargo_profile",
            "release: opt-level=3, lto=thin, codegen-units=1, panic=abort",
        )
        .put("executable_sha256", exe_sha)
        .put("source_path", source.display().to_string())
        .put("source_bytes", bytes.len() as u64)
        .put(
            "source_whitespace_words",
            text.split_whitespace().count() as u64,
        )
        .put("source_sha256", source_sha.clone())
        .put(
            "source_blake3_reported_by_r05_not_recomputed",
            "d840ad2fde76a4985bb56eab9b38aefd696557e8e4eb8325355eaa77264dca38",
        )
        .put("registry_path", registry.display().to_string())
        .put("registry_bytes", registry_bytes.len() as u64)
        .put("registry_sha256", registry_sha.clone())
        .put("registry_entities", registry_data.entity_count() as u64)
        .put("instrument_src_files", src_file_count)
        .put("instrument_src_tree_sha256", src_tree_hash)
        .put("instrument_cargo_toml_sha256", cargo_toml_sha)
        .put("instrument_cargo_lock_sha256", cargo_lock_sha)
        .put("instrument_source_files", Json::Arr(src_file_hashes))
        .put(
            "retention",
            "metadata_only: identities and hashes, not content copies",
        )
        .put(
            "reference_integrity_ok",
            source_sha == dv00a::SOURCE_SHA256
                && registry_sha == dv00a::REGISTRY_SHA256
                && bytes.len() == dv00a::SOURCE_BYTES
                && text.split_whitespace().count() == dv00a::SOURCE_WORDS,
        );
    std::fs::write(out_dir.join("SOURCE-FREEZE.json"), source_freeze.pretty())?;

    // REFERENCE-INTEGRITY-RECEIPT.json
    let alex_sources = [
        (
            "r05_reference",
            "C:/code land/phoenix-library-shell-integrated-20261203/crates/phoenix-alex",
        ),
        (
            "canonical_rust_native",
            "C:/code land/clean-rust/rust-native/phoenix/crates/phoenix-alex",
        ),
        (
            "divergent_rust",
            "C:/code land/clean-rust/rust/phoenix/crates/phoenix-alex",
        ),
    ];
    let mut alex_json = Vec::new();
    for (label, path) in alex_sources {
        let dir = PathBuf::from(path);
        let (files, tree_hash) = hash_tree(&dir)?;
        alex_json.push(
            Json::obj()
                .put("label", label)
                .put("path", path)
                .put("exists", dir.exists())
                .put("files", files)
                .put("tree_sha256", tree_hash),
        );
    }
    let probe_dir =
        Path::new("C:/code land/clean-rust/experiments/phoenix-shortrun-component-probe-20261205");
    let probe_report = probe_dir.join("PHOENIX-SHORTRUN-COMPONENT-REPORT.md");
    let probe_results = probe_dir.join("run-results.json");
    let lexicon = Lexicon::build(&registry_data.entities)?;
    let mut stats = dv00a::alex::ScanStats::default();
    let _ = lexicon.scan_with_stats(&text, &mut stats);
    let reference = Json::obj()
        .put("contract", "dv00a.reference-integrity/v1")
        .put("selected_behavioral_reference", "r05_reference (read-only)")
        .put(
            "implementation_basis",
            "standalone clean-room reimplementation of r05_reference behavioral semantics (byte-class AC + LeftmostLongest + SHA-256 fingerprint); canonical_rust_native daachorse/fst/fuzzy architecture inspected and distinguished",
        )
        .put("alex_implementations", Json::Arr(alex_json))
        .put(
            "r05_report_sha256",
            sha256::file_hex(&probe_report).unwrap_or_default(),
        )
        .put(
            "r05_run_results_sha256",
            sha256::file_hex(&probe_results).unwrap_or_default(),
        )
        .put("reproduced_surface_count", lexicon.surface_count() as u64)
        .put("reproduced_hits", stats.hits)
        .put("reproduced_ambiguous_hits", stats.ambiguous_hits)
        .put("reproduced_explicit_capitalized", stats.explicit_capitalized)
        .put(
            "reproduced_explicit_capitalized_unique",
            stats.explicit_capitalized_unique,
        )
        .put(
            "reproduced_distinct_entities_hit",
            dv00a::alex::distinct_capitalized_unique(&text, &lexicon.scan(&text)) as u64,
        )
        .put(
            "r05_reported",
            Json::obj()
                .put("alex_surfaces", 100u64)
                .put("raw_hits", 1364u64)
                .put("ambiguous_hits", 136u64)
                .put("explicit_capitalized_hits", 1293u64)
                .put("unique_resolved_mentions", 1158u64)
                .put("distinct_entities_hit", 55u64),
        )
        .put(
            "exact_count_parity",
            lexicon.surface_count() == 100
                && stats.hits == 1364
                && stats.ambiguous_hits == 136
                && stats.explicit_capitalized == 1293
                && stats.explicit_capitalized_unique == 1158
                && dv00a::alex::distinct_capitalized_unique(&text, &lexicon.scan(&text)) == 55,
        )
        .put(
            "known_deviation",
            "lexicon fingerprint uses SHA-256 over an identical field stream; R05 uses BLAKE3, so fingerprint bytes are not comparable",
        );
    std::fs::write(
        out_dir.join("REFERENCE-INTEGRITY-RECEIPT.json"),
        reference.pretty(),
    )?;

    // SUPERVISION-LEDGER.json
    let supervision = Json::obj()
        .put("contract", "dv00a.supervision-ledger/v1")
        .put("pretrained_parameters", 0u64)
        .put("pretrained_embeddings", 0u64)
        .put("neural_inference", 0u64)
        .put("model_generated_supervision", 0u64)
        .put("shortrun_labels", "none: performance-only workload")
        .put(
            "registry_role",
            "performance-reproduction input only; not independent grounded supervision",
        )
        .put(
            "fixture_gold",
            "experimenter-specified synthetic spans recorded at generation time",
        )
        .put(
            "fixture_patterns",
            "experimenter-specified bounded grammar, not learned from text",
        )
        .put(
            "review",
            "ai_only exploratory evidence; not human-adjudicated",
        )
        .put("authority", "proposed_research_only");
    std::fs::write(
        out_dir.join("SUPERVISION-LEDGER.json"),
        supervision.pretty(),
    )?;

    // POPULATION-MANIFEST.json
    let corpus = population::analyze_corpus(&text);
    let fixtures_set = fixtures::generate(6);
    let population_report = Json::obj()
        .put("contract", "dv00a.population-manifest/v1")
        .put("fixtures", fixtures::manifest(&fixtures_set))
        .put(
            "benchmark_inventories",
            Json::Arr(vec![
                harness::inventory_table(&corpus, 16),
                harness::inventory_table(&corpus, 64),
                harness::inventory_table(&corpus, 256),
            ]),
        );
    std::fs::write(
        out_dir.join("POPULATION-MANIFEST.json"),
        population_report.pretty(),
    )?;

    let mut written = BTreeMap::new();
    written.insert("SOURCE-FREEZE.json", "source and registry identity");
    written.insert(
        "REFERENCE-INTEGRITY-RECEIPT.json",
        "three Alex copies and R05 parity",
    );
    written.insert("SUPERVISION-LEDGER.json", "zero model supervision");
    written.insert("POPULATION-MANIFEST.json", "fixtures + P16/P64/P256");
    for (name, purpose) in written {
        println!("{name}: {purpose}");
    }
    Ok(())
}

fn hash_tree(dir: &Path) -> Result<(u64, String), Box<dyn std::error::Error>> {
    if !dir.exists() {
        return Ok((0, String::new()));
    }
    let mut files = Vec::new();
    collect_files(dir, dir, &mut files)?;
    files.sort();
    let mut canonical = String::new();
    for relative in &files {
        let path = dir.join(relative);
        let digest = sha256::file_hex(&path)?;
        canonical.push_str(relative);
        canonical.push('\t');
        canonical.push_str(&digest);
        canonical.push('\n');
    }
    Ok((
        files.len() as u64,
        sha256::hex(&sha256::digest(canonical.as_bytes())),
    ))
}

fn collect_files(
    root: &Path,
    dir: &Path,
    out: &mut Vec<String>,
) -> Result<(), Box<dyn std::error::Error>> {
    for entry in std::fs::read_dir(dir)? {
        let entry = entry?;
        let path = entry.path();
        if path.is_dir() {
            if path.file_name().and_then(|n| n.to_str()) == Some("target") {
                continue;
            }
            collect_files(root, &path, out)?;
        } else if path.is_file() {
            let relative = path
                .strip_prefix(root)?
                .to_string_lossy()
                .replace('\\', "/");
            out.push(relative);
        }
    }
    Ok(())
}

fn debug_fixtures() -> Result<(), Box<dyn std::error::Error>> {
    use dv00a::pattern::Item;
    let set = fixtures::generate(6);
    let base = harness::fixture_vocab(&set);
    let freq = harness::fixture_freq(&set);
    let pset = dv00a::pattern::PatternSet::compile(set.patterns.clone(), &freq, base.base_len());
    println!("base_len={} patterns={}", base.base_len(), pset.len());
    for family in [
        "F01_unicode_decoding",
        "F03_normalization_collisions",
        "F10_concentrated_anchor",
        "F11_common_anchor",
        "F12_rare_anchor",
    ] {
        let doc = set.docs.iter().find(|d| d.family == family).unwrap();
        println!("\n== {family} ==\n{}", doc.text);
        let mut vocab = base.fork();
        let (tokens, _) = dv00a::token::tokenize(&doc.text, &mut vocab);
        let ids: Vec<String> = tokens
            .iter()
            .map(|t| format!("{}:{}", t.norm_id, vocab.token(t.norm_id).unwrap_or("?")))
            .collect();
        println!("tokens: {}", ids.join(" "));
        for pattern in &pset.patterns {
            let anchor = match pattern.items[pattern.anchor_item as usize] {
                Item::Literal(id) => id,
                _ => continue,
            };
            if !tokens.iter().any(|t| t.norm_id == anchor) {
                continue;
            }
            let row = pset.row(anchor).len();
            println!(
                "pattern {:>3} spec={:?} anchor={}:{} row={} items={:?}",
                pattern.id,
                pattern.spec,
                anchor,
                base.token(anchor).unwrap_or("?"),
                row,
                pattern.items
            );
        }
        let output = dv00a::matcher_a1::scan_text(&pset, &base, &doc.text)?;
        println!(
            "candidates={} triggered={} anchors={} slots={} raw={}",
            output.candidates.len(),
            output.stats.triggered_checks,
            output.stats.anchor_occurrences,
            output.stats.slot_alternatives,
            output.stats.raw_candidates
        );
        for candidate in output.candidates.iter().take(3) {
            println!(
                "  span {:?} pattern {}",
                &doc.text[candidate.start_byte as usize..candidate.end_byte as usize],
                candidate.pattern_id
            );
        }
    }
    Ok(())
}
