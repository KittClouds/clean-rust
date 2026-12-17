use std::env;
use std::fs;
use std::mem::size_of;
use std::path::{Path, PathBuf};
use std::process::Command;
use std::ptr;
use std::time::Instant;

use phoenix_embed::{
    EmbeddingBatchOrder, OrtExecutionProviderPreference, OrtTextEmbedConfig, OrtTextEmbedder,
    TextEmbeddingInputPrefix, TextEmbeddingProfile,
};
use phoenix_memory_embeddings::{
    write_embedding_pages_new, EmbeddingPageExpectation, EmbeddingPageWriteAuthority,
    EmbeddingRowV1, VerifiedEmbeddingPagesV1, ROW_FLAG_NORMALIZED,
};
use phoenix_turboquant_owned::{
    exact_rerank_candidates_into, exact_search_into, write_quantized_artifact_new,
    ArtifactAuthority, ExactSearchScratch, SearchHit, SearchKernel, SearchScratch,
    VerifiedQuantizedIndex,
};
use serde::{Deserialize, Serialize};
use windows_sys::Win32::Foundation::{CloseHandle, HANDLE};
use windows_sys::Win32::System::JobObjects::{
    AssignProcessToJobObject, CreateJobObjectW, JobObjectExtendedLimitInformation,
    QueryInformationJobObject, SetInformationJobObject, JOBOBJECT_EXTENDED_LIMIT_INFORMATION,
    JOB_OBJECT_LIMIT_JOB_MEMORY,
};
use windows_sys::Win32::System::ProcessStatus::{
    GetProcessMemoryInfo, PROCESS_MEMORY_COUNTERS_EX,
};
use windows_sys::Win32::System::Threading::GetCurrentProcess;

const DEFAULT_MODEL_ROOT: &str = r"D:\phoenix-models\jina-embeddings-v5-text-nano-retrieval";
const JOB_MEMORY_CEILING_BYTES: usize = 256 * 1024 * 1024;

#[derive(Debug, Serialize)]
struct MrlParityReport {
    profile: &'static str,
    dimension: usize,
    oracle_variant: &'static str,
    candidate_backend: String,
    q_min_cosine: f64,
    q_max_abs: f64,
    d_min_cosine: f64,
    d_max_abs: f64,
}

#[derive(Debug, Serialize, Deserialize)]
struct WorkerQueryBundle {
    dimension: usize,
    generation_hash_hex: String,
    source_set_hash_hex: String,
    model_identity_hash_hex: String,
    model_asset_hash_hex: String,
    config_hash_hex: String,
    queries_flat: Vec<f32>,
    expected_topic_ids: Vec<usize>,
    corpus_topics: Vec<usize>,
    phxe1_path: PathBuf,
    phxq1_4bit_path: PathBuf,
    phxq1_2bit_path: PathBuf,
}

#[derive(Debug, Serialize, Deserialize)]
struct JobWorkerReport {
    job_ceiling_mib: f64,
    peak_job_memory_mib: f64,
    working_set_mib: f64,
    peak_working_set_mib: f64,
    private_usage_mib: f64,
    phxe1_bytes: u64,
    phxq1_4bit_bytes: u64,
    phxq1_2bit_bytes: u64,
    exact_med_us: f64,
    tq4_search_med_us: f64,
    tq4_rerank_med_us: f64,
    tq4_recall_at_1_vs_exact: f64,
    tq4_recall_at_5_vs_exact: f64,
    tq4_topic_hit_at_1: f64,
    tq2_search_med_us: f64,
    tq2_rerank_med_us: f64,
    tq2_recall_at_1_vs_exact: f64,
    tq2_recall_at_5_vs_exact: f64,
    tq2_topic_hit_at_1: f64,
}

#[derive(Debug, Serialize)]
struct AppendageReport {
    model_root: String,
    docs_count: usize,
    queries_count: usize,
    dimension: usize,
    rerank_k: usize,
    top_k: usize,
    gpu_load_ms: f64,
    docs_embed_ms: f64,
    docs_useful_tokens: u64,
    docs_padded_tokens: u64,
    docs_pad_ratio: f64,
    docs_tok_per_s: f64,
    single_query_cold_ms: f64,
    single_query_warm_med_ms: f64,
    query_batch_med_ms: f64,
    phxe1_write_ms: f64,
    tq4_encode_write_ms: f64,
    tq2_encode_write_ms: f64,
    mrl_parity: Vec<MrlParityReport>,
    job_worker: JobWorkerReport,
}

fn main() {
    if let Err(err) = run() {
        eprintln!("error: {err}");
        std::process::exit(1);
    }
}

fn run() -> Result<(), Box<dyn std::error::Error>> {
    let args: Vec<String> = env::args().skip(1).collect();
    if let Some(pos) = args.iter().position(|a| a == "--job-worker") {
        let bundle_path = args
            .get(pos + 1)
            .ok_or("--job-worker requires <bundle.json>")?;
        let top_k: usize = arg_val(&args, "--top-k").unwrap_or(10);
        let rerank_k: usize = arg_val(&args, "--rerank-k").unwrap_or(32);
        return run_job_worker(Path::new(bundle_path), top_k, rerank_k);
    }

    let model_root = PathBuf::from(
        args.windows(2)
            .find(|w| w[0] == "--model-root")
            .map(|w| w[1].as_str())
            .unwrap_or(DEFAULT_MODEL_ROOT),
    );
    let out_dir = PathBuf::from(
        args.windows(2)
            .find(|w| w[0] == "--out-dir")
            .map(|w| w[1].as_str())
            .unwrap_or(r"C:\majt\appendage_run"),
    );
    let receipt_path = args
        .windows(2)
        .find(|w| w[0] == "--receipt")
        .map(|w| PathBuf::from(&w[1]));
    let docs_count: usize = arg_val(&args, "--docs").unwrap_or(1024);
    let queries_count: usize = arg_val(&args, "--queries").unwrap_or(32);
    let top_k: usize = arg_val(&args, "--top-k").unwrap_or(10);
    let rerank_k: usize = arg_val(&args, "--rerank-k").unwrap_or(32);
    let mrl_dim: usize = arg_val(&args, "--dim").unwrap_or(768);
    if env::var_os("ORT_DYLIB_PATH").is_none() {
        if let Some(p) = phoenix_embed::default_ort_dylib_path(Path::new(r"C:\code land\clean-rust")) {
            unsafe { env::set_var("ORT_DYLIB_PATH", p) };
        }
    }
    let profile = match mrl_dim {
        768 => TextEmbeddingProfile::Native768,
        512 => TextEmbeddingProfile::Truncate512,
        256 => TextEmbeddingProfile::Truncate256,
        other => return Err(format!("unsupported --dim {other} (expected 768, 512, or 256)").into()),
    };

    fs::create_dir_all(&out_dir)?;

    // Step 1: Verify MRL parity across 768 / 512 / 256 against ORT CPU FP16 oracle.
    let (docs, corpus_topics, queries, expected_topics) =
        build_synthetic_corpus(docs_count, queries_count);
    let probe_q = &queries[..queries.len().min(8)];
    let probe_d = &docs[..docs.len().min(8)];

    let mut mrl_parity = Vec::new();
    // Force FP16 on CPU oracle so precision comparisons isolate execution differences cleanly.
    unsafe { env::set_var("PHOENIX_EMBED_MODEL_VARIANT", "fp16") };
    for &p in &[
        TextEmbeddingProfile::Native768,
        TextEmbeddingProfile::Truncate512,
        TextEmbeddingProfile::Truncate256,
    ] {
        let cpu_q = load_embedder(&model_root, p, TextEmbeddingInputPrefix::JinaQuery, OrtExecutionProviderPreference::Cpu, EmbeddingBatchOrder::LengthBucketed)?;
        let cpu_d = load_embedder(&model_root, p, TextEmbeddingInputPrefix::JinaDocument, OrtExecutionProviderPreference::Cpu, EmbeddingBatchOrder::LengthBucketed)?;
        let cuda_q = load_embedder(&model_root, p, TextEmbeddingInputPrefix::JinaQuery, OrtExecutionProviderPreference::Cuda, EmbeddingBatchOrder::TokenBudgeted)?;
        let cuda_d = load_embedder(&model_root, p, TextEmbeddingInputPrefix::JinaDocument, OrtExecutionProviderPreference::Cuda, EmbeddingBatchOrder::TokenBudgeted)?;

        let ref_q = cpu_q.embed_pad_free_flat(probe_q, 8)?.0;
        let ref_d = cpu_d.embed_pad_free_flat(probe_d, 8)?.0;
        let cand_q = cuda_q.embed_pad_free_flat(probe_q, 8)?.0;
        let cand_d = cuda_d.embed_pad_free_flat(probe_d, 8)?.0;

        let (q_min_cosine, q_max_abs) = compare_batches(ref_q.values(), cand_q.values(), p.target_dim());
        let (d_min_cosine, d_max_abs) = compare_batches(ref_d.values(), cand_d.values(), p.target_dim());
        assert!(
            q_min_cosine >= 0.9999 && d_min_cosine >= 0.9999,
            "MRL parity gate failed for {:?}: q_min={q_min_cosine}, d_min={d_min_cosine}",
            p
        );
        mrl_parity.push(MrlParityReport {
            profile: p.label(),
            dimension: p.target_dim(),
            oracle_variant: "model_fp16.onnx(cpu)",
            candidate_backend: format!("{:?}", cuda_q.info().execution_provider),
            q_min_cosine,
            q_max_abs,
            d_min_cosine,
            d_max_abs,
        });
    }

    // Step 2: Benchmark Sovereign CUDA Appendage corpus indexing + query encoding + .phxe1/.phxq1 export.
    let load_start = Instant::now();
    let gpu_doc = load_embedder(
        &model_root,
        profile,
        TextEmbeddingInputPrefix::JinaDocument,
        OrtExecutionProviderPreference::Cuda,
        EmbeddingBatchOrder::TokenBudgeted,
    )?;
    let gpu_query = load_embedder(
        &model_root,
        profile,
        TextEmbeddingInputPrefix::JinaQuery,
        OrtExecutionProviderPreference::Cuda,
        EmbeddingBatchOrder::TokenBudgeted,
    )?;
    let gpu_load_ms = load_start.elapsed().as_secs_f64() * 1e3;

    // Warm up query graph bucket for single-query latency vs cold capture.
    let cold_start = Instant::now();
    let _ = gpu_query.embed_pad_free_flat(&queries[..1], 1)?;
    let single_query_cold_ms = cold_start.elapsed().as_secs_f64() * 1e3;

    let mut single_times = Vec::with_capacity(7);
    for _ in 0..7 {
        let t0 = Instant::now();
        let _ = gpu_query.embed_pad_free_flat(&queries[..1], 1)?;
        single_times.push(t0.elapsed().as_secs_f64() * 1e3);
    }
    let single_query_warm_med_ms = median(&mut single_times);

    let mut batch_times = Vec::with_capacity(7);
    let mut query_batch = None;
    for _ in 0..7 {
        let t0 = Instant::now();
        let (qb, _) = gpu_query.embed_pad_free_flat(&queries, queries.len())?;
        batch_times.push(t0.elapsed().as_secs_f64() * 1e3);
        query_batch = Some(qb);
    }
    let query_batch_med_ms = median(&mut batch_times);
    let query_vectors = query_batch.expect("queries run").into_values();

    let docs_start = Instant::now();
    let (doc_batch, doc_tel) = gpu_doc.embed_pad_free_flat(&docs, 64)?;
    let docs_embed_ms = docs_start.elapsed().as_secs_f64() * 1e3;
    let doc_vectors = doc_batch.into_values();

    let dimension = profile.target_dim();
    let gen_hash = *blake3::hash(format!("appendage-gen:{docs_count}:{dimension}").as_bytes()).as_bytes();
    let src_hash = *blake3::hash(format!("appendage-src:{docs_count}").as_bytes()).as_bytes();
    let id_hash = *blake3::hash(format!("{:?}", gpu_doc.info().execution_provider).as_bytes()).as_bytes();
    let asset_hash = *blake3::hash(gpu_doc.info().model_path.to_string_lossy().as_bytes()).as_bytes();
    let cfg_hash = *blake3::hash(profile.label().as_bytes()).as_bytes();

    // Free GPU runners cleanly before artifact checks.
    drop(gpu_doc);
    drop(gpu_query);

    let rows: Vec<EmbeddingRowV1> = (0..docs_count)
        .map(|i| EmbeddingRowV1 {
            subject_id: (i + 1) as u64,
            source_id: 1,
            content_hash: *blake3::hash(docs[i].as_bytes()).as_bytes(),
            vector_start: (i * dimension) as u64,
            source_start: 0,
            source_end: docs[i].len() as u32,
            ordinal: i as u32,
            dimension: dimension as u32,
            source_kind: 1,
            content_kind: 1,
            flags: ROW_FLAG_NORMALIZED,
            reserved: [0; 2],
        })
        .collect();
    let subject_ids: Vec<u64> = rows.iter().map(|r| r.subject_id).collect();

    let phxe1_path = out_dir.join(format!("corpus_{dimension}.phxe1"));
    let phxq1_4bit_path = out_dir.join(format!("corpus_{dimension}_4bit.phxq1"));
    let phxq1_2bit_path = out_dir.join(format!("corpus_{dimension}_2bit.phxq1"));
    let bundle_path = out_dir.join(format!("worker_bundle_{dimension}.json"));
    for p in [&phxe1_path, &phxq1_4bit_path, &phxq1_2bit_path, &bundle_path] {
        let _ = fs::remove_file(p);
    }

    let authority = EmbeddingPageWriteAuthority {
        generation_hash: gen_hash,
        source_set_hash: src_hash,
        model_identity_hash: id_hash,
        model_asset_hash: asset_hash,
        config_hash: cfg_hash,
        dimension: dimension as u32,
    };

    let t_phxe1 = Instant::now();
    let pages = write_embedding_pages_new(&phxe1_path, authority, &rows, &doc_vectors)?;
    let phxe1_write_ms = t_phxe1.elapsed().as_secs_f64() * 1e3;
    let tq_auth = ArtifactAuthority::from_embedding_header(pages.header());
    drop(pages);

    let t_tq4 = Instant::now();
    let _tq4 = write_quantized_artifact_new(
        &phxq1_4bit_path,
        tq_auth,
        &subject_ids,
        &doc_vectors,
        dimension,
        4,
    )?;
    let tq4_encode_write_ms = t_tq4.elapsed().as_secs_f64() * 1e3;
    drop(_tq4);

    let t_tq2 = Instant::now();
    let _tq2 = write_quantized_artifact_new(
        &phxq1_2bit_path,
        tq_auth,
        &subject_ids,
        &doc_vectors,
        dimension,
        2,
    )?;
    let tq2_encode_write_ms = t_tq2.elapsed().as_secs_f64() * 1e3;
    drop(_tq2);

    let bundle = WorkerQueryBundle {
        dimension,
        generation_hash_hex: hex(gen_hash),
        source_set_hash_hex: hex(src_hash),
        model_identity_hash_hex: hex(id_hash),
        model_asset_hash_hex: hex(asset_hash),
        config_hash_hex: hex(cfg_hash),
        queries_flat: query_vectors,
        expected_topic_ids: expected_topics,
        corpus_topics,
        phxe1_path,
        phxq1_4bit_path,
        phxq1_2bit_path,
    };
    fs::write(&bundle_path, serde_json::to_vec(&bundle)?)?;

    // Step 3: Spawn isolated child worker inside a 256 MiB Win32 Job Object.
    let exe = env::current_exe()?;
    let output = Command::new(exe)
        .arg("--job-worker")
        .arg(&bundle_path)
        .arg("--top-k")
        .arg(top_k.to_string())
        .arg("--rerank-k")
        .arg(rerank_k.to_string())
        .output()?;
    if !output.status.success() {
        return Err(format!(
            "256 MiB job worker failed ({}): {}",
            output.status,
            String::from_utf8_lossy(&output.stderr)
        )
        .into());
    }
    let job_worker: JobWorkerReport = serde_json::from_slice(&output.stdout)?;

    let report = AppendageReport {
        model_root: model_root.display().to_string(),
        docs_count,
        queries_count,
        dimension,
        rerank_k,
        top_k,
        gpu_load_ms,
        docs_embed_ms,
        docs_useful_tokens: doc_tel.useful_tokens,
        docs_padded_tokens: doc_tel.padded_tokens,
        docs_pad_ratio: doc_tel.token_padding_ratio(),
        docs_tok_per_s: doc_tel.useful_tokens as f64 / (docs_embed_ms * 1e-3),
        single_query_cold_ms,
        single_query_warm_med_ms,
        query_batch_med_ms,
        phxe1_write_ms,
        tq4_encode_write_ms,
        tq2_encode_write_ms,
        mrl_parity,
        job_worker,
    };

    let json = serde_json::to_string_pretty(&report)?;
    println!("{json}");
    if let Some(path) = receipt_path {
        if let Some(parent) = path.parent() {
            fs::create_dir_all(parent)?;
        }
        fs::write(path, json.as_bytes())?;
    }
    Ok(())
}

fn run_job_worker(
    bundle_path: &Path,
    top_k: usize,
    rerank_k: usize,
) -> Result<(), Box<dyn std::error::Error>> {
    // Enforce the 256 MiB aggregate Windows Job ceiling BEFORE opening mmap artifacts.
    let job = unsafe { assign_self_256mib_job()? };

    let bundle_bytes = fs::read(bundle_path)?;
    let bundle: WorkerQueryBundle = serde_json::from_slice(&bundle_bytes)?;
    let expectation = EmbeddingPageExpectation {
        generation_hash: Some(unhex(&bundle.generation_hash_hex)?),
        source_set_hash: Some(unhex(&bundle.source_set_hash_hex)?),
        model_identity_hash: Some(unhex(&bundle.model_identity_hash_hex)?),
        config_hash: Some(unhex(&bundle.config_hash_hex)?),
    };
    let pages = VerifiedEmbeddingPagesV1::open_expected(&bundle.phxe1_path, expectation)?;
    let auth = ArtifactAuthority::from_embedding_header(pages.header());
    let tq4 = VerifiedQuantizedIndex::open_expected(&bundle.phxq1_4bit_path, Some(auth))?;
    let tq2 = VerifiedQuantizedIndex::open_expected(&bundle.phxq1_2bit_path, Some(auth))?;

    let vectors = pages.vectors()?;
    let rows = pages.rows()?;
    let subject_ids: Vec<u64> = rows.iter().map(|r| r.subject_id).collect();
    let dim = bundle.dimension;
    let queries: Vec<&[f32]> = bundle.queries_flat.chunks_exact(dim).collect();
    let k_cand = rerank_k.max(top_k).min(rows.len());

    let mut exact_scratch = ExactSearchScratch::new(top_k);
    let mut tq_scratch = SearchScratch::new(dim, k_cand);
    let mut exact_hits = Vec::with_capacity(top_k);
    let mut cands = Vec::with_capacity(k_cand);
    let mut rerank_hits = Vec::with_capacity(top_k);

    let mut exact_refs: Vec<Vec<SearchHit>> = Vec::with_capacity(queries.len());
    for &q in &queries {
        exact_search_into(vectors, &subject_ids, dim, q, top_k, &mut exact_scratch, &mut exact_hits)?;
        exact_refs.push(exact_hits.clone());
    }

    // Measure exact scan median us/query
    let mut exact_us = Vec::with_capacity(7);
    for _ in 0..7 {
        let t0 = Instant::now();
        for &q in &queries {
            exact_search_into(vectors, &subject_ids, dim, q, top_k, &mut exact_scratch, &mut exact_hits)?;
        }
        exact_us.push(t0.elapsed().as_secs_f64() * 1e6 / queries.len() as f64);
    }

    struct TqEvalMetrics {
        search_us: f64,
        rerank_us: f64,
        recall1: f64,
        recall5: f64,
        topic1: f64,
    }

    let mut eval_tq = |idx: &VerifiedQuantizedIndex| -> Result<TqEvalMetrics, Box<dyn std::error::Error>> {
        let mut s_us = Vec::with_capacity(7);
        let mut r_us = Vec::with_capacity(7);
        for _ in 0..7 {
            let mut s_acc = 0.0;
            let mut r_acc = 0.0;
            for &q in &queries {
                let ts = Instant::now();
                idx.search_into(q, k_cand, SearchKernel::Auto, &mut tq_scratch, &mut cands)?;
                s_acc += ts.elapsed().as_secs_f64() * 1e6;
                let tr = Instant::now();
                exact_rerank_candidates_into(
                    vectors,
                    &subject_ids,
                    dim,
                    q,
                    &cands,
                    top_k,
                    &mut exact_scratch,
                    &mut rerank_hits,
                )?;
                r_acc += tr.elapsed().as_secs_f64() * 1e6;
            }
            s_us.push(s_acc / queries.len() as f64);
            r_us.push(r_acc / queries.len() as f64);
        }

        let mut top1_matches = 0usize;
        let mut top5_recall_sum = 0.0f64;
        let mut topic_hits = 0usize;
        for (qi, &q) in queries.iter().enumerate() {
            idx.search_into(q, k_cand, SearchKernel::Auto, &mut tq_scratch, &mut cands)?;
            exact_rerank_candidates_into(
                vectors,
                &subject_ids,
                dim,
                q,
                &cands,
                top_k,
                &mut exact_scratch,
                &mut rerank_hits,
            )?;
            let ref_q = &exact_refs[qi];
            if !rerank_hits.is_empty() && !ref_q.is_empty() && rerank_hits[0].subject_id == ref_q[0].subject_id {
                top1_matches += 1;
            }
            let r5 = top_k.min(5).min(ref_q.len());
            let hits5 = rerank_hits
                .iter()
                .take(r5)
                .filter(|h| ref_q.iter().take(r5).any(|r| r.subject_id == h.subject_id))
                .count();
            top5_recall_sum += hits5 as f64 / r5.max(1) as f64;
            if let Some(top) = rerank_hits.first() {
                if bundle.corpus_topics[top.row] == bundle.expected_topic_ids[qi] {
                    topic_hits += 1;
                }
            }
        }
        Ok(TqEvalMetrics {
            search_us: median(&mut s_us),
            rerank_us: median(&mut r_us),
            recall1: top1_matches as f64 / queries.len() as f64,
            recall5: top5_recall_sum / queries.len() as f64,
            topic1: topic_hits as f64 / queries.len() as f64,
        })
    };

    let tq4_m = eval_tq(&tq4)?;
    let tq2_m = eval_tq(&tq2)?;

    let (ws, peak_ws, private_use, peak_job) = unsafe { query_memory_stats(job)? };

    let report = JobWorkerReport {
        job_ceiling_mib: JOB_MEMORY_CEILING_BYTES as f64 / (1024.0 * 1024.0),
        peak_job_memory_mib: peak_job as f64 / (1024.0 * 1024.0),
        working_set_mib: ws as f64 / (1024.0 * 1024.0),
        peak_working_set_mib: peak_ws as f64 / (1024.0 * 1024.0),
        private_usage_mib: private_use as f64 / (1024.0 * 1024.0),
        phxe1_bytes: fs::metadata(&bundle.phxe1_path)?.len(),
        phxq1_4bit_bytes: fs::metadata(&bundle.phxq1_4bit_path)?.len(),
        phxq1_2bit_bytes: fs::metadata(&bundle.phxq1_2bit_path)?.len(),
        exact_med_us: median(&mut exact_us),
        tq4_search_med_us: tq4_m.search_us,
        tq4_rerank_med_us: tq4_m.rerank_us,
        tq4_recall_at_1_vs_exact: tq4_m.recall1,
        tq4_recall_at_5_vs_exact: tq4_m.recall5,
        tq4_topic_hit_at_1: tq4_m.topic1,
        tq2_search_med_us: tq2_m.search_us,
        tq2_rerank_med_us: tq2_m.rerank_us,
        tq2_recall_at_1_vs_exact: tq2_m.recall1,
        tq2_recall_at_5_vs_exact: tq2_m.recall5,
        tq2_topic_hit_at_1: tq2_m.topic1,
    };
    println!("{}", serde_json::to_string(&report)?);
    unsafe {
        let _ = CloseHandle(job);
    }
    Ok(())
}

unsafe fn assign_self_256mib_job() -> Result<HANDLE, Box<dyn std::error::Error>> {
    let job = CreateJobObjectW(ptr::null(), ptr::null());
    if job.is_null() {
        return Err(std::io::Error::last_os_error().into());
    }
    let mut info: JOBOBJECT_EXTENDED_LIMIT_INFORMATION = std::mem::zeroed();
    info.BasicLimitInformation.LimitFlags = JOB_OBJECT_LIMIT_JOB_MEMORY;
    info.JobMemoryLimit = JOB_MEMORY_CEILING_BYTES;
    if SetInformationJobObject(
        job,
        JobObjectExtendedLimitInformation,
        (&info as *const JOBOBJECT_EXTENDED_LIMIT_INFORMATION).cast(),
        size_of::<JOBOBJECT_EXTENDED_LIMIT_INFORMATION>() as u32,
    ) == 0
    {
        let err = std::io::Error::last_os_error();
        let _ = CloseHandle(job);
        return Err(err.into());
    }
    if AssignProcessToJobObject(job, GetCurrentProcess()) == 0 {
        let err = std::io::Error::last_os_error();
        let _ = CloseHandle(job);
        return Err(err.into());
    }
    Ok(job)
}

unsafe fn query_memory_stats(job: HANDLE) -> Result<(usize, usize, usize, usize), Box<dyn std::error::Error>> {
    let mut pmc: PROCESS_MEMORY_COUNTERS_EX = std::mem::zeroed();
    pmc.cb = size_of::<PROCESS_MEMORY_COUNTERS_EX>() as u32;
    if GetProcessMemoryInfo(
        GetCurrentProcess(),
        (&mut pmc as *mut PROCESS_MEMORY_COUNTERS_EX).cast(),
        pmc.cb,
    ) == 0
    {
        return Err(std::io::Error::last_os_error().into());
    }
    let mut info: JOBOBJECT_EXTENDED_LIMIT_INFORMATION = std::mem::zeroed();
    if QueryInformationJobObject(
        job,
        JobObjectExtendedLimitInformation,
        (&mut info as *mut JOBOBJECT_EXTENDED_LIMIT_INFORMATION).cast(),
        size_of::<JOBOBJECT_EXTENDED_LIMIT_INFORMATION>() as u32,
        ptr::null_mut(),
    ) == 0
    {
        return Err(std::io::Error::last_os_error().into());
    }
    Ok((
        pmc.WorkingSetSize,
        pmc.PeakWorkingSetSize,
        pmc.PrivateUsage,
        info.PeakJobMemoryUsed,
    ))
}

fn load_embedder(
    model_root: &Path,
    profile: TextEmbeddingProfile,
    input_prefix: TextEmbeddingInputPrefix,
    ep: OrtExecutionProviderPreference,
    batch_order: EmbeddingBatchOrder,
) -> Result<OrtTextEmbedder, Box<dyn std::error::Error>> {
    let cfg = OrtTextEmbedConfig {
        profile,
        input_prefix,
        execution_provider: ep,
        batch_order,
        batch_size: 16,
        ..OrtTextEmbedConfig::jina_v5_retrieval_query(model_root.to_path_buf())
    };
    Ok(OrtTextEmbedder::load(&cfg)?)
}

fn compare_batches(a: &[f32], b: &[f32], dim: usize) -> (f64, f64) {
    let mut min_cos = 1.0f64;
    let mut max_abs = 0.0f64;
    for (va, vb) in a.chunks_exact(dim).zip(b.chunks_exact(dim)) {
        let mut dot = 0.0f64;
        let mut na = 0.0f64;
        let mut nb = 0.0f64;
        for (&x, &y) in va.iter().zip(vb) {
            let xf = x as f64;
            let yf = y as f64;
            dot += xf * yf;
            na += xf * xf;
            nb += yf * yf;
            max_abs = max_abs.max((xf - yf).abs());
        }
        let cos = dot / (na.sqrt() * nb.sqrt()).max(1e-12);
        min_cos = min_cos.min(cos);
    }
    (min_cos, max_abs)
}

fn median(values: &mut [f64]) -> f64 {
    values.sort_by(|a, b| a.total_cmp(b));
    values[values.len() / 2]
}

fn build_synthetic_corpus(
    docs_count: usize,
    queries_count: usize,
) -> (Vec<String>, Vec<usize>, Vec<String>, Vec<usize>) {
    const TOPICS: [(&str, &str, &str); 16] = [
        ("orbital mechanics", "Keplerian ellipse apogee inclination delta-v transfer", "How do Hohmann transfer orbits compute delta-v from perigee and apogee?"),
        ("cryptographic merkle tree", "BLAKE3 domain separation leaf hash proof inclusion", "How does BLAKE3 verify inclusion proofs in a Merkle tree?"),
        ("cuda graph capture", "stream begin capture instantiate graph launch tensor core", "Why does CUDA Graph capture reduce kernel launch overhead for single queries?"),
        ("glacier hydrology", "firn meltwater basal sliding subglacial channel", "How does basal meltwater pressure accelerate glacier sliding speeds?"),
        ("rust mmap alignment", "cache line 64-byte aligned zero-copy page verification", "Why must zero-copy mmap artifact sections be aligned to cache lines?"),
        ("sourdough fermentation", "wild yeast lactobacilli hydration autolyse oven spring", "How do lactobacilli and wild yeast drive crumb fermentation in sourdough?"),
        ("coral reef bleaching", "zooxanthellae thermal stress photosystem symbiosis", "Why does sea surface warming expel symbiotic zooxanthellae from corals?"),
        ("llvm loop vectorization", "SIMD avx2 lane width induction alias analysis", "How does AVX2 loop vectorization check pointer aliasing before lane packing?"),
        ("baroque counterpoint", "fugue subject countersubject stretto voice leading", "How does a baroque fugue introduce a subject in stretto across voices?"),
        ("flashattention tiling", "online softmax sram register tile qkv streaming", "How does online softmax avoid materializing the full attention matrix in FlashAttention?"),
        ("titanium metallurgy", "alpha beta microstructure annealing fatigue strength", "How does heat annealing alter alpha-beta grain boundaries in titanium alloys?"),
        ("mycorrhizal networks", "hyphae phosphorus sugar symbiosis rhizosphere soil", "How do mycorrhizal fungal hyphae exchange soil phosphorus for plant sugars?"),
        ("maritime sextant navigation", "celestial altitude horizon dip solar declination", "How do navigators convert sextant solar altitude into latitude at local noon?"),
        ("seismic wave tomography", "p-wave s-wave mantle plume shadow zone refraction", "Why do liquid planetary outer cores block S-waves and form seismic shadow zones?"),
        ("monsoon atmospheric circulation", "latent heat trade wind itcz pressure gradient", "What reverses tropical wind direction between summer and winter monsoon seasons?"),
        ("beekeeping hive thermoregulation", "brood nest fanning honey capping propolis winter cluster", "How do honeybees regulate brood nest temperature during freezing winters?"),
    ];

    let mut docs = Vec::with_capacity(docs_count);
    let mut doc_topics = Vec::with_capacity(docs_count);
    for i in 0..docs_count {
        let tid = i % TOPICS.len();
        let (title, kw, _) = TOPICS[tid];
        // Varied sequence lengths (roughly 20..220 words) to exercise varlen zero-padding.
        let reps = 1 + (i % 7) * 3;
        let mut s = format!("Document #{i} covering {title}. Core concepts: {kw}.");
        for r in 0..reps {
            s.push_str(&format!(
                " Section {r} analyzes {title} properties including {kw} under controlled conditions."
            ));
        }
        docs.push(s);
        doc_topics.push(tid);
    }

    let mut queries = Vec::with_capacity(queries_count);
    let mut q_topics = Vec::with_capacity(queries_count);
    for i in 0..queries_count {
        let tid = i % TOPICS.len();
        let (_, _, q) = TOPICS[tid];
        queries.push(if i < TOPICS.len() {
            q.to_owned()
        } else {
            format!("Detailed question regarding {}: {q}", TOPICS[tid].0)
        });
        q_topics.push(tid);
    }

    (docs, doc_topics, queries, q_topics)
}

fn arg_val<T: std::str::FromStr>(args: &[String], flag: &str) -> Option<T> {
    args.windows(2)
        .find(|w| w[0] == flag)
        .and_then(|w| w[1].parse::<T>().ok())
}

fn hex(bytes: [u8; 32]) -> String {
    const TABLE: &[u8; 16] = b"0123456789abcdef";
    let mut s = String::with_capacity(64);
    for b in bytes {
        s.push(TABLE[(b >> 4) as usize] as char);
        s.push(TABLE[(b & 0x0f) as usize] as char);
    }
    s
}

fn unhex(s: &str) -> Result<[u8; 32], Box<dyn std::error::Error>> {
    if s.len() != 64 {
        return Err("invalid 64-hex string".into());
    }
    let mut out = [0u8; 32];
    for (i, chunk) in s.as_bytes().chunks_exact(2).enumerate() {
        let hi = u8::from_str_radix(std::str::from_utf8(&chunk[..1])?, 16)?;
        let lo = u8::from_str_radix(std::str::from_utf8(&chunk[1..2])?, 16)?;
        out[i] = (hi << 4) | lo;
    }
    Ok(out)
}
