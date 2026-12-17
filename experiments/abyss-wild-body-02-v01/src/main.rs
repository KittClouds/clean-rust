use std::{fs, path::PathBuf, time::Instant};

use abyss_wild_body_02::{
    query_slice, rank_rows, sha256_hex, Corpus, CsrGraph, Error, Query, ReadMap, TaskManifest,
};
use phoenix_turboquant::{
    exact_rerank_candidates_into, exact_search, ExactSearchScratch, SearchKernel,
    VerifiedQuantizedIndex,
};
use serde::Serialize;

#[derive(Serialize)]
struct RunReceipt {
    campaign: String,
    source_generation_id: String,
    space_id: String,
    task_manifest_sha256: String,
    first_breath_kernel: String,
    arithmetic_contract: String,
    output_contract: String,
    objects: usize,
    dimensions: usize,
    eligible_edges: usize,
    source_typed_relation_count: usize,
    frozen_task_count: usize,
    vector_bytes: usize,
    query_count: usize,
    f64_full_population_dot_products: u64,
    first_breath_full_population_dot_products: u64,
    tq4_candidate_score_rows: u64,
    first_breath_top64_rerank_dot_products: u64,
    w2_candidate_dot_products: u64,
    w2_direct_filter_dot_products: u64,
    numerical: Vec<abyss_wild_body_02::NumericalTaskResult>,
    cooperative: Vec<abyss_wild_body_02::CooperativeTaskResult>,
    compute_wall_ns: u128,
}
fn main() -> Result<(), Box<dyn std::error::Error>> {
    let root = PathBuf::from(env!("CARGO_MANIFEST_DIR"));
    let started = Instant::now();
    let corpus = Corpus::load(&root)?;
    let graph = CsrGraph::load(&root, &corpus)?;
    let data = root.join("data/admission-bundle-v01/vectors");
    let query_map = ReadMap::open(&data.join("w1_query_vectors_f32.bin"), 1 << 20)?;
    let query_rows: Vec<Query> =
        serde_json::from_slice(&fs::read(data.join("w1_query_vectors_manifest.json"))?)?;
    if query_rows.len() != 12 || query_map.bytes().len() != 12 * corpus.dimension * 4 {
        return Err(Box::new(Error::Mismatch(
            "query manifest/vector shape".into(),
        )));
    }
    let task_manifest_path = root.join("data/task-manifests/WBII-03-W2-TASK-PARTITION-V01.json");
    let task_manifest_bytes = fs::read(&task_manifest_path)?;
    let task_manifest_sha256 = sha256_hex(&task_manifest_bytes);
    let task_manifest: TaskManifest = serde_json::from_slice(&task_manifest_bytes)?;
    if task_manifest.task_count != task_manifest.tasks.len() {
        return Err(Box::new(Error::Mismatch("frozen task count".into())));
    }
    for (name, relative) in [
        ("objects.jsonl", "data/admission-bundle-v01/objects.jsonl"),
        (
            "relationships.jsonl",
            "data/admission-bundle-v01/relationships.jsonl",
        ),
        (
            "w1_query_vectors_manifest.json",
            "data/admission-bundle-v01/vectors/w1_query_vectors_manifest.json",
        ),
    ] {
        let bytes = fs::read(root.join(relative))?;
        if task_manifest.input_sha256.get(name).map(String::as_str)
            != Some(sha256_hex(&bytes).as_str())
        {
            return Err(Box::new(Error::Mismatch(format!(
                "frozen task input hash {name}"
            ))));
        }
    }
    let passport: serde_json::Value =
        serde_json::from_slice(&fs::read(data.join("generation_passport.json"))?)?;
    let source_generation_id = passport
        .get("generation_id")
        .and_then(serde_json::Value::as_str)
        .ok_or(Error::Layout("generation id"))?
        .to_owned();
    let space_id = passport
        .get("space_id")
        .and_then(serde_json::Value::as_str)
        .ok_or(Error::Layout("space id"))?
        .to_owned();
    let tq_path = data.join("vectors_tq4.bin");
    if fs::metadata(&tq_path)?.len() > 256 * 1024 * 1024 {
        return Err(Box::new(Error::Layout("TQ4 input exceeds 256 MiB ceiling")));
    }
    let tq = VerifiedQuantizedIndex::open(&tq_path).map_err(|e| Error::Turbo(e.to_string()))?;
    if tq.len() != corpus.objects.len() || tq.dimension() != corpus.dimension || tq.bits() != 4 {
        return Err(Box::new(Error::Mismatch("TQ4 header shape".into())));
    }
    let ids = tq.subject_ids().map_err(|e| Error::Turbo(e.to_string()))?;
    if ids.len() != corpus.objects.len()
        || ids.iter().enumerate().any(|(i, id)| *id as usize != i + 1)
    {
        return Err(Box::new(Error::Mismatch("TQ4 source row identity".into())));
    }
    let vectors_bytes = corpus.vector_count * 4;
    #[cfg(target_arch = "x86_64")]
    let first_breath_kernel = if std::arch::is_x86_feature_detected!("avx2") {
        "avx2"
    } else {
        "scalar"
    }
    .to_owned();
    #[cfg(not(target_arch = "x86_64"))]
    let first_breath_kernel = "scalar".to_owned();
    let all_rows: Vec<usize> = (0..corpus.objects.len()).collect();
    let mut numerical = Vec::with_capacity(query_rows.len());
    for qrow in &query_rows {
        let q = query_slice(query_map.bytes(), corpus.dimension, qrow.query_index)?;
        let exact_top10 = rank_rows(&corpus, q, &all_rows, 10)?;
        let first_breath_exact_top10 =
            exact_search(corpus.vectors()?, ids, corpus.dimension, q, 10)
                .map_err(|e| Error::Turbo(e.to_string()))?;
        let hits = tq
            .search(q, 64, SearchKernel::Auto)
            .map_err(|e| Error::Turbo(e.to_string()))?;
        let approximate_ids: std::collections::HashSet<usize> =
            hits.iter().map(|h| h.row).collect();
        let exact_set: std::collections::HashSet<usize> =
            exact_top10.iter().map(|h| h.row).collect();
        let recall = exact_set.intersection(&approximate_ids).count();
        let first_breath_set: std::collections::HashSet<usize> =
            first_breath_exact_top10.iter().map(|h| h.row).collect();
        let first_breath_recall = first_breath_set.intersection(&approximate_ids).count();
        let rerank_rows: Vec<usize> = hits.iter().map(|h| h.row).collect();
        let reranked = rank_rows(&corpus, q, &rerank_rows, 10)?;
        let mut first_breath_scratch = ExactSearchScratch::new(10);
        let mut first_breath_reranked = Vec::with_capacity(10);
        exact_rerank_candidates_into(
            corpus.vectors()?,
            ids,
            corpus.dimension,
            q,
            &hits,
            10,
            &mut first_breath_scratch,
            &mut first_breath_reranked,
        )
        .map_err(|e| Error::Turbo(e.to_string()))?;
        numerical.push(abyss_wild_body_02::NumericalTaskResult {
            task_id: qrow.task_id.clone(),
            exact_top10,
            first_breath_exact_top10,
            tq4_top64_recall_at10: recall,
            first_breath_tq4_top64_recall_at10: first_breath_recall,
            tq4_top64_rows: hits.iter().map(|h| h.row).collect(),
            tq4_top64_hits: hits,
            tq4_reranked_top10: reranked,
            first_breath_tq4_reranked_top10: first_breath_reranked,
        });
    }
    let mut cooperative = Vec::with_capacity(task_manifest.tasks.len());
    for task in &task_manifest.tasks {
        if query_rows.get(task.query_index).map(|q| q.task_id.as_str())
            != Some(task.query_task_id.as_str())
        {
            return Err(Box::new(Error::Mismatch(format!(
                "query/task binding {}",
                task.task_id
            ))));
        }
        let q = query_slice(query_map.bytes(), corpus.dimension, task.query_index)?;
        cooperative.push(abyss_wild_body_02::run_task(&corpus, &graph, task, q)?);
    }
    if cooperative.iter().any(|r| !r.parity) {
        return Err(Box::new(Error::Mismatch(
            "typed-path candidate parity".into(),
        )));
    }
    let receipt = RunReceipt {
        campaign: "abyss-wild-body-02-v01".into(),
        source_generation_id,
        space_id,
        task_manifest_sha256,
        first_breath_kernel,
        arithmetic_contract: "binary64 accumulation of stored binary32 products; score descending, then canonical UTF-8 resource_id ascending".into(),
        output_contract: "ordered top-10 diagnostics over the full cohort; exact top-1 over each frozen typed-path candidate set with two-edge witness; TQ4 top-64 recall and rerank are reported separately".into(),
        objects: corpus.objects.len(),
        dimensions: corpus.dimension,
        eligible_edges: graph.edge_count(),
        source_typed_relation_count: graph.source_relation_count(),
        frozen_task_count: task_manifest.task_count,
        vector_bytes: vectors_bytes,
        query_count: query_rows.len(),
        f64_full_population_dot_products: (query_rows.len() * corpus.objects.len()) as u64,
        first_breath_full_population_dot_products: (query_rows.len() * corpus.objects.len()) as u64,
        tq4_candidate_score_rows: numerical.iter().map(|n|n.tq4_top64_rows.len() as u64).sum(),
        first_breath_top64_rerank_dot_products: numerical.iter().map(|n|n.tq4_top64_rows.len() as u64).sum(),
        w2_candidate_dot_products: cooperative.iter().map(|t|t.exact_dot_ops as u64).sum(),
        w2_direct_filter_dot_products: cooperative.iter().map(|t|t.direct_filter_dot_ops as u64).sum(),
        numerical,
        cooperative,
        compute_wall_ns: started.elapsed().as_nanos(),
    };
    let out = root.join("results/WBII-RUST-EXECUTION-V01.json");
    let encoded = serde_json::to_vec_pretty(&receipt)?;
    if encoded.len() > abyss_wild_body_02::MAX_OUTPUT_BYTES {
        return Err(Box::new(Error::Layout("result exceeds 64 MiB ceiling")));
    }
    fs::write(&out, encoded)?;
    println!("{}", out.display());
    Ok(())
}
