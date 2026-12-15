use std::env;
use std::path::PathBuf;
use std::time::Instant;

use phoenix_embed::{
    default_ort_dylib_path, workspace_root, EmbeddingBatchOrder, OrtExecutionProviderPreference,
    OrtTextEmbedConfig, OrtTextEmbedder, TextEmbeddingBatch, TextEmbeddingInputPrefix,
    TextEmbeddingPooling, TextEmbeddingProfile,
};

const DEFAULT_MODEL_ROOT: &str = "D:\\phoenix-models\\jina-embeddings-v5-text-nano-retrieval";

fn main() -> Result<(), Box<dyn std::error::Error>> {
    if env::var_os("ORT_DYLIB_PATH").is_none() {
        if let Some(path) = default_ort_dylib_path(&workspace_root()) {
            unsafe { env::set_var("ORT_DYLIB_PATH", &path) };
        }
    }

    let mut model_root = PathBuf::from(DEFAULT_MODEL_ROOT);
    let mut reps = 5usize;
    let mut batch_size = 8usize;
    let mut order = EmbeddingBatchOrder::LengthBucketed;
    let mut ep = OrtExecutionProviderPreference::from_env();
    let mut oracle_ep: Option<OrtExecutionProviderPreference> = None;

    let mut args = env::args().skip(1);
    while let Some(arg) = args.next() {
        match arg.as_str() {
            "--model-root" => {
                if let Some(v) = args.next() {
                    model_root = PathBuf::from(v);
                }
            }
            "--reps" => {
                if let Some(v) = args.next() {
                    reps = v.parse()?;
                }
            }
            "--batch-size" => {
                if let Some(v) = args.next() {
                    batch_size = v.parse()?;
                }
            }
            "--order" => {
                if let Some(v) = args.next() {
                    order = match v.as_str() {
                        "input" => EmbeddingBatchOrder::Input,
                        "length-bucketed" => EmbeddingBatchOrder::LengthBucketed,
                        "token-budgeted" => EmbeddingBatchOrder::TokenBudgeted,
                        other => return Err(format!("unknown order {other}").into()),
                    };
                }
            }
            "--ep" => {
                if let Some(v) = args.next() {
                    ep = OrtExecutionProviderPreference::parse(&v)
                        .ok_or_else(|| format!("unknown ep {v}"))?;
                }
            }
            "--oracle-ep" => {
                if let Some(v) = args.next() {
                    oracle_ep = Some(
                        OrtExecutionProviderPreference::parse(&v)
                            .ok_or_else(|| format!("unknown oracle ep {v}"))?,
                    );
                }
            }
            _ => {}
        }
    }

    let docs = build_doc_corpus(24);
    let queries = build_query_corpus(32);
    let single = vec![queries[0].clone()];

    let config = OrtTextEmbedConfig {
        model_root: model_root.clone(),
        batch_size,
        max_length: 1024,
        profile: TextEmbeddingProfile::Native768,
        prefix_passage: false,
        pooling: TextEmbeddingPooling::LastToken,
        input_prefix: TextEmbeddingInputPrefix::None,
        batch_order: order,
        execution_provider: ep,
    };

    let t_load = Instant::now();
    let embedder = OrtTextEmbedder::load(&config)?;
    let load_ms = t_load.elapsed().as_secs_f64() * 1000.0;

    // Warmup all shapes (1 query, 32 queries, 24 docs).
    let _ = embedder.embed_batched_flat_profiled(&single, 1, EmbeddingBatchOrder::Input)?;
    let _ = embedder.embed_batched_flat_profiled(&queries, batch_size, order)?;
    let _ = embedder.embed_batched_flat_profiled(&docs, batch_size, order)?;

    let (sq_med, sq_toks) = bench_regime(&embedder, &single, 1, EmbeddingBatchOrder::Input, reps)?;
    let (qb_med, qb_toks) = bench_regime(&embedder, &queries, batch_size, order, reps)?;
    let (dc_med, dc_toks) = bench_regime(&embedder, &docs, batch_size, order, reps)?;

    let (ref_q, _) =
        embedder.embed_batched_flat_profiled(&queries, batch_size, EmbeddingBatchOrder::Input)?;
    let (ord_q, tel_q) = embedder.embed_batched_flat_profiled(&queries, batch_size, order)?;
    let (ref_d, _) =
        embedder.embed_batched_flat_profiled(&docs, batch_size, EmbeddingBatchOrder::Input)?;
    let (ord_d, tel_d) = embedder.embed_batched_flat_profiled(&docs, batch_size, order)?;

    let (q_abs, q_cos) = compare_batches(&ref_q, &ord_q);
    let (d_abs, d_cos) = compare_batches(&ref_d, &ord_d);

    let retrieval_cos_hit = cosine(ord_q.row(0).unwrap(), ord_d.row(0).unwrap());
    let retrieval_cos_miss = cosine(ord_q.row(0).unwrap(), ord_d.row(2).unwrap());

    println!(
        "MODEL={} EP={} ORDER={} BATCH={} LOAD_MS={:.2}",
        embedder
            .info()
            .model_path
            .file_name()
            .unwrap_or_default()
            .to_string_lossy(),
        embedder.info().execution_provider.label(),
        order.label(),
        batch_size,
        load_ms,
    );
    println!(
        "SINGLE_QUERY med_ms={:.3} useful_toks={} tok_per_s={:.1}",
        sq_med,
        sq_toks,
        sq_toks as f64 / (sq_med / 1000.0)
    );
    println!(
        "QUERY_32     med_ms={:.3} ms_per_row={:.3} useful_toks={} pad_ratio={:.3} useful_tok_per_s={:.1}",
        qb_med,
        qb_med / 32.0,
        qb_toks,
        tel_q.token_padding_ratio(),
        qb_toks as f64 / (qb_med / 1000.0)
    );
    println!(
        "DOCS_24      med_ms={:.3} ms_per_row={:.3} useful_toks={} pad_ratio={:.3} useful_tok_per_s={:.1}",
        dc_med,
        dc_med / 24.0,
        dc_toks,
        tel_d.token_padding_ratio(),
        dc_toks as f64 / (dc_med / 1000.0)
    );
    println!(
        "PARITY       q_min_cos={:.7} q_max_abs={:.7} d_min_cos={:.7} d_max_abs={:.7} rel_hit={:.5} rel_miss={:.5}",
        q_cos, q_abs, d_cos, d_abs, retrieval_cos_hit, retrieval_cos_miss
    );

    if let Some(o_ep) = oracle_ep {
        let oracle_cfg = OrtTextEmbedConfig {
            model_root,
            execution_provider: o_ep,
            batch_order: EmbeddingBatchOrder::Input,
            ..config
        };
        let oracle = OrtTextEmbedder::load(&oracle_cfg)?;
        let (oq, _) =
            oracle.embed_batched_flat_profiled(&queries, 8, EmbeddingBatchOrder::Input)?;
        let (od, _) = oracle.embed_batched_flat_profiled(&docs, 8, EmbeddingBatchOrder::Input)?;
        let (oq_abs, oq_cos) = compare_batches(&oq, &ord_q);
        let (od_abs, od_cos) = compare_batches(&od, &ord_d);
        println!(
            "VS_ORACLE({}) q_min_cos={:.7} q_max_abs={:.7} d_min_cos={:.7} d_max_abs={:.7}",
            o_ep.label(),
            oq_cos,
            oq_abs,
            od_cos,
            od_abs
        );
    }

    Ok(())
}

fn bench_regime(
    embedder: &OrtTextEmbedder,
    texts: &[String],
    batch_size: usize,
    order: EmbeddingBatchOrder,
    reps: usize,
) -> Result<(f64, u64), Box<dyn std::error::Error>> {
    let mut times = Vec::with_capacity(reps);
    let mut useful = 0u64;
    for _ in 0..reps {
        let t = Instant::now();
        let (_, tel) = embedder.embed_batched_flat_profiled(texts, batch_size, order)?;
        times.push(t.elapsed().as_secs_f64() * 1000.0);
        useful = tel.useful_tokens;
    }
    times.sort_by(|a, b| a.total_cmp(b));
    Ok((times[times.len() / 2], useful))
}

fn build_query_corpus(n: usize) -> Vec<String> {
    let templates = [
        "Query: how does the refuge tear open and threaten the characters?",
        "Query: which retention window governs lot intake after supersession verification?",
        "Query: what caused Kai and Aella to brace as the hidden structure began failing?",
        "Query: how are Matryoshka representations truncated and normalized cleanly?",
    ];
    (0..n)
        .map(|i| templates[i % templates.len()].to_owned())
        .collect()
}

fn build_doc_corpus(n: usize) -> Vec<String> {
    let short = "Document: The refuge tore open while the room lost its certainty.";
    let medium = "Document: Kai and Aella braced as the hidden structure began to fail. Evidence from the archive shows repeated structural stress across three conservation boundaries and delayed audit verification across linked revisions.";
    let irrelevant = "Document: A recipe note describes lemon bread, citrus zest, butter, flour, and quiet kitchen work on a Sunday afternoon.";
    let long_clause = " Verification protocols require that every durable source binding preserves exact UTF-8 byte intervals, SHA-256 content digests, and canonical identity resolution under bounded hop traversal without silent fallback.";
    (0..n)
        .map(|i| match i % 4 {
            0 => short.to_owned(),
            1 => format!("{medium}{}", long_clause.repeat(3)),
            2 => irrelevant.to_owned(),
            _ => format!("{medium}{}", long_clause.repeat(6)),
        })
        .collect()
}

fn compare_batches(left: &TextEmbeddingBatch, right: &TextEmbeddingBatch) -> (f32, f32) {
    let mut max_abs = 0.0f32;
    let mut min_cos = 1.0f32;
    for row in 0..left.rows() {
        let l = left.row(row).unwrap();
        let r = right.row(row).unwrap();
        for (&a, &b) in l.iter().zip(r) {
            max_abs = max_abs.max((a - b).abs());
        }
        min_cos = min_cos.min(cosine(l, r));
    }
    (max_abs, min_cos)
}

fn cosine(left: &[f32], right: &[f32]) -> f32 {
    left.iter().zip(right.iter()).map(|(a, b)| a * b).sum()
}
