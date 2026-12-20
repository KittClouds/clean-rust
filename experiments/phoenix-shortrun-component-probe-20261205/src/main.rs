use phoenix_alex::{Entry, Lexicon, Resolution, SurfaceSource};
use phoenix_analysis_contract::open_structural_artifact;
use phoenix_app_core::{KernelCommand, NativeProducerRuntimeConfig, PhoenixKernel};
use phoenix_workspace::EntityRegistry;
use std::collections::BTreeSet;
use std::fs;
use std::hint::black_box;
use std::path::PathBuf;
use std::sync::Arc;
use std::time::Instant;

fn main() -> Result<(), Box<dyn std::error::Error>> {
    let args = std::env::args_os().skip(1).collect::<Vec<_>>();
    if args.len() == 2 && args[0] == "--inspect-structure" {
        return inspect_structure(PathBuf::from(&args[1]).as_path());
    }
    if args.len() != 7 {
        return Err("usage: probe <isolated-root> <source> <source-id> <producer> <ner-root> <nli-root> <registry>".into());
    }
    let root = PathBuf::from(&args[0]);
    let source_path = PathBuf::from(&args[1]);
    let source_id = args[2].to_string_lossy().into_owned();
    let producer = PathBuf::from(&args[3]);
    let ner_root = PathBuf::from(&args[4]);
    let nli_root = PathBuf::from(&args[5]);
    let source_registry = PathBuf::from(&args[6]);
    let workspace_path = root.join("workspace-v1.json");
    let publication_root = root.join("scene-publications-v1");

    if workspace_path.exists() || root.join("analysis-authority-v1").exists() {
        return Err(format!("probe root is not fresh: {}", root.display()).into());
    }
    fs::create_dir_all(&root)?;
    let text = fs::read_to_string(&source_path)?;

    // Initialize a disposable native workspace and pin the requested source.
    let first =
        PhoenixKernel::start_production_at_root(workspace_path.clone(), publication_root.clone())?;
    let lease = first
        .snapshot()?
        .active_document_lease
        .ok_or_else(|| std::io::Error::other("new workspace has no active document"))?;
    first.execute(KernelCommand::SaveDocument {
        lease: lease.token(),
        content: Arc::from(text.as_str()),
    })?;
    first.shutdown()?;
    drop(first);

    // Use the exact entity vocabulary of the running R05 workspace. The
    // copied registry is read-only input to this isolated probe.
    fs::copy(source_registry, root.join("entity-registry-v1.json"))?;

    let kernel = PhoenixKernel::start_production_at_root(workspace_path.clone(), publication_root)?;
    let before = kernel.snapshot()?;
    let lease = before
        .active_document_lease
        .as_ref()
        .ok_or_else(|| std::io::Error::other("probe workspace lost its active document"))?;
    if lease.content.as_ref() != text {
        return Err("workspace source differs from pinned shortrun input".into());
    }
    let registry = EntityRegistry::load_or_empty(&workspace_path)?;
    let alex = measure_alex(&registry, &text)?;
    let config = NativeProducerRuntimeConfig {
        producer_executable: producer,
        ner_model_root: ner_root,
        nli_model_root: nli_root,
        source_document_id: Some(source_id),
        max_nli_candidates: 65_536,
    };

    let warm_started = Instant::now();
    kernel.warm_analysis_models_with(&config)?;
    let warm_wall_micros = elapsed_micros(warm_started);

    let pipeline_started = Instant::now();
    let graph_command = kernel.run_active_document_pipeline_with(&config)?;
    let pipeline_wall_micros = elapsed_micros(pipeline_started);
    let graph = match graph_command.outcome {
        phoenix_app_core::KernelOutcome::GraphRebuilt(receipt) => receipt,
        other => return Err(format!("unexpected pipeline outcome: {other:?}").into()),
    };
    let control = kernel.atlas_control_snapshot()?;
    let receipt = control
        .last_run
        .ok_or_else(|| std::io::Error::other("pipeline did not persist its Atlas receipt"))?;
    let analysis = kernel
        .snapshot()?
        .analysis_publication
        .ok_or_else(|| std::io::Error::other("pipeline did not publish analysis"))?;

    println!("source_path={}", source_path.display());
    println!("source_bytes={}", text.len());
    println!("source_lines={}", text.lines().count());
    println!(
        "source_whitespace_words={}",
        text.split_whitespace().count()
    );
    println!(
        "document_blake3={}",
        receipt
            .authority
            .content_hash
            .iter()
            .map(|b| format!("{b:02x}"))
            .collect::<String>()
    );
    println!("registry_revision={}", registry.revision());
    println!("registry_entities={}", registry.entities().len());
    println!("alex_surface_count={}", alex.surface_count);
    println!(
        "alex_lexicon_build_median_micros={}",
        alex.build_median_micros
    );
    println!("alex_lexicon_build_p95_micros={}", alex.build_p95_micros);
    println!(
        "alex_scan_and_native_filter_median_micros={}",
        alex.scan_median_micros
    );
    println!(
        "alex_scan_and_native_filter_p95_micros={}",
        alex.scan_p95_micros
    );
    println!("alex_raw_hits={}", alex.raw_hits);
    println!(
        "alex_explicit_capitalized_hits={}",
        alex.explicit_capitalized_hits
    );
    println!("alex_unique_mentions={}", alex.unique_mentions);
    println!("alex_ambiguous_mentions={}", alex.ambiguous_mentions);
    println!("alex_unique_entities_hit={}", alex.unique_entities_hit);
    println!("model_warm_wall_micros={warm_wall_micros}");
    println!("analysis_entities={}", analysis.entity_count);
    println!("analysis_mentions={}", analysis.mention_count);
    println!("analysis_nli_candidates={}", analysis.nli_candidate_count);
    println!(
        "analysis_nli_adjudications={}",
        analysis.nli_adjudication_count
    );
    println!("analysis_promotions={}", analysis.promotion_count);
    println!("atlas_run_id={}", receipt.run_id);
    println!(
        "scene_generation={}",
        receipt.authority.published_generation
    );
    println!("scene_nodes={}", receipt.resources.graph_nodes);
    println!("scene_edges={}", receipt.resources.graph_edges);
    println!("scene_entities={}", receipt.resources.canonical_entities);
    println!(
        "analysis_chunks={:?}",
        receipt.resources.analysis_chunks.count
    );
    println!("sentences={:?}", receipt.resources.sentences.count);
    println!(
        "dynamic_ner_model={}",
        receipt
            .producers
            .dynamic_ner
            .as_ref()
            .map(|m| m.model_id.as_str())
            .unwrap_or("unavailable")
    );
    println!(
        "chunker_model={}",
        receipt
            .producers
            .chunker
            .as_ref()
            .map(|m| m.model_id.as_str())
            .unwrap_or("unavailable")
    );
    println!(
        "nli_model={}",
        receipt
            .producers
            .nli
            .as_ref()
            .map(|m| m.model_id.as_str())
            .unwrap_or("unavailable")
    );
    println!("pipeline_wall_micros={pipeline_wall_micros}");
    println!(
        "pipeline_receipt_total_micros={}",
        receipt.timings.total_micros
    );
    println!(
        "analysis_total={:?}",
        receipt.timings.analysis_total_micros.count
    );
    println!("chunker_micros={:?}", receipt.timings.chunker_micros.count);
    println!(
        "dynamic_ner_micros={:?}",
        receipt.timings.dynamic_ner_micros.count
    );
    println!(
        "nli_load_micros={:?}",
        receipt.timings.nli_load_micros.count
    );
    println!(
        "nli_adjudication_micros={:?}",
        receipt.timings.nli_adjudication_micros.count
    );
    println!("compiler_micros={}", receipt.timings.compiler_micros);
    println!("publisher_micros={}", receipt.timings.publisher_micros);
    println!("analysis_work={:?}", receipt.reuse.analysis);
    println!("scene_compile_micros={}", graph.compile.compile_micros);
    println!(
        "scene_compile_verified_mentions={}",
        graph.compile.verified_mentions
    );
    println!(
        "scene_compile_candidate_overlay_edges={}",
        graph.compile.candidate_overlay_edges
    );
    println!("receipt_spans={}", receipt.spans.len());
    kernel.shutdown()?;
    Ok(())
}

fn inspect_structure(path: &std::path::Path) -> Result<(), Box<dyn std::error::Error>> {
    let artifact = open_structural_artifact(path)?;
    let structural = artifact.structural();
    let mut chunk_bytes = Vec::with_capacity(structural.chunks.len());
    let mut chunk_sentences = Vec::with_capacity(structural.chunks.len());
    let mut chunk_tokens = Vec::with_capacity(structural.chunks.len());
    let mut cursor = 0_u32;
    let mut gap_bytes = 0_u64;
    let mut overlap_bytes = 0_u64;
    let mut sentence_memberships = 0_u64;
    for chunk in &structural.chunks {
        if chunk.start > cursor {
            gap_bytes += u64::from(chunk.start - cursor);
        } else if chunk.start < cursor {
            overlap_bytes += u64::from(cursor - chunk.start);
        }
        cursor = cursor.max(chunk.end);
        chunk_bytes.push(u64::from(chunk.end - chunk.start));
        let sentences = u64::from(chunk.sentence_end - chunk.sentence_start);
        sentence_memberships += sentences;
        chunk_sentences.push(sentences);
        chunk_tokens.push(u64::from(chunk.token_count));
    }
    if cursor < structural.source_len {
        gap_bytes += u64::from(structural.source_len - cursor);
    }
    println!("structural_source_bytes={}", structural.source_len);
    println!("structural_sentence_count={}", structural.sentences.len());
    println!("structural_chunk_count={}", structural.chunks.len());
    println!("chunk_sentence_memberships={sentence_memberships}");
    println!("chunk_covered_gap_bytes={gap_bytes}");
    println!("chunk_overlap_bytes={overlap_bytes}");
    print_distribution("chunk_bytes", &mut chunk_bytes);
    print_distribution("sentences_per_chunk", &mut chunk_sentences);
    print_distribution("tokens_per_chunk", &mut chunk_tokens);
    Ok(())
}

fn print_distribution(prefix: &str, values: &mut [u64]) {
    values.sort_unstable();
    let pick =
        |percentile: usize| values[(values.len() * percentile).div_ceil(100).saturating_sub(1)];
    println!("{prefix}_min={}", values[0]);
    println!("{prefix}_p50={}", pick(50));
    println!("{prefix}_p95={}", pick(95));
    println!("{prefix}_max={}", values[values.len() - 1]);
}

struct AlexMetrics {
    surface_count: usize,
    build_median_micros: u128,
    build_p95_micros: u128,
    scan_median_micros: u128,
    scan_p95_micros: u128,
    raw_hits: usize,
    explicit_capitalized_hits: usize,
    unique_mentions: usize,
    ambiguous_mentions: usize,
    unique_entities_hit: usize,
}

fn measure_alex(
    registry: &EntityRegistry,
    text: &str,
) -> Result<AlexMetrics, Box<dyn std::error::Error>> {
    let entries = registry
        .entities()
        .iter()
        .map(|entity| Entry {
            id: entity.id,
            label: entity.label.clone(),
            aliases: entity.aliases.clone(),
            kind: entity.kind,
        })
        .collect::<Vec<_>>();
    let mut build_samples = Vec::with_capacity(7);
    let mut lexicon = None;
    for _ in 0..7 {
        let started = Instant::now();
        let built = Lexicon::build(&entries)?;
        build_samples.push(elapsed_micros(started));
        lexicon = Some(built);
    }
    let lexicon = lexicon.ok_or_else(|| std::io::Error::other("Alex build did not run"))?;
    let mut scan_samples = Vec::with_capacity(21);
    let mut raw_hits = 0;
    let mut explicit_capitalized_hits = 0;
    let mut unique_mentions = 0;
    let mut ambiguous_mentions = 0;
    let mut ids = BTreeSet::new();
    for _ in 0..21 {
        let started = Instant::now();
        let hits = lexicon.scan(text);
        let mut accepted = Vec::with_capacity(hits.len());
        for hit in &hits {
            if matches!(hit.source, SurfaceSource::Label | SurfaceSource::Alias)
                && text
                    .get(hit.start as usize..hit.end as usize)
                    .and_then(|surface| surface.chars().next())
                    .is_some_and(char::is_uppercase)
            {
                if let Resolution::Unique(id) = hit.resolution {
                    accepted.push((id, hit.start, hit.end));
                }
            }
        }
        black_box(&accepted);
        scan_samples.push(elapsed_micros(started));
        raw_hits = hits.len();
        explicit_capitalized_hits = hits
            .iter()
            .filter(|hit| {
                matches!(hit.source, SurfaceSource::Label | SurfaceSource::Alias)
                    && text
                        .get(hit.start as usize..hit.end as usize)
                        .and_then(|surface| surface.chars().next())
                        .is_some_and(char::is_uppercase)
            })
            .count();
        ambiguous_mentions = hits
            .iter()
            .filter(|hit| matches!(hit.resolution, Resolution::Ambiguous(_)))
            .count();
        unique_mentions = accepted.len();
        ids.clear();
        ids.extend(accepted.iter().map(|(id, _, _)| *id));
    }
    Ok(AlexMetrics {
        surface_count: lexicon.surface_count(),
        build_median_micros: percentile(&mut build_samples, 50),
        build_p95_micros: percentile(&mut build_samples, 95),
        scan_median_micros: percentile(&mut scan_samples, 50),
        scan_p95_micros: percentile(&mut scan_samples, 95),
        raw_hits,
        explicit_capitalized_hits,
        unique_mentions,
        ambiguous_mentions,
        unique_entities_hit: ids.len(),
    })
}

fn percentile(values: &mut [u128], percentile: usize) -> u128 {
    values.sort_unstable();
    values[((values.len() * percentile).div_ceil(100)).saturating_sub(1)]
}

fn elapsed_micros(started: Instant) -> u128 {
    started.elapsed().as_micros()
}
