use std::collections::{BTreeMap, HashMap, HashSet};
use std::path::Path;
use std::time::Instant;

use anyhow::{Context, Result};
use phoenix_hyperbolic::sphere::{SphereDistance, SphereMetric};
use phoenix_hyperbolic::{
    FilterMode, HnswBuildOptions, HyperbolicDiskHnsw, HyperbolicHnswBuilder, NoFilter,
    NodeMetadata, SearchParams, SearchScratch as AnnSearchScratch, StableVectorId, TagFilter,
};
use phoenix_memory_embeddings::compute_artifact_hash;
use phoenix_turboquant::{
    exact_rerank_candidates_into, exact_search_into, write_quantized_artifact_new,
    ArtifactAuthority, ExactSearchScratch, SearchHit as TqSearchHit, SearchKernel,
    SearchScratch as TqSearchScratch, VerifiedQuantizedIndex,
};
use serde::{Deserialize, Serialize};

use crate::corpus::{AuthorizedSpan, DevQuery};
use crate::embed::LoadedModelVectors;
use crate::eval::{
    evaluate_method, summarize_latencies, LatencyStatsMs, PerQueryEvalRow, RankedSpanItem,
    RetrievalMetricsSummary,
};

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct DiskAnnReadinessRecord {
    pub page_aligned_sections: bool,
    pub full_precision_vectors: bool,
    pub stable_external_ids: bool,
    pub base_graph_csr: bool,
    pub filter_tags: bool,
    pub tombstones: bool,
    pub vamana_built: bool,
    pub pq_codes: bool,
    pub asynchronous_beam_io: bool,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct IndexBuildStorageRecord {
    pub index_id: String,
    pub model_id: String,
    pub format: String,
    pub build_ms: f64,
    pub index_file_bytes: u64,
    pub backing_phxe1_bytes: u64,
    pub combined_bytes: u64,
    pub bytes_per_vector: f64,
    pub estimated_ram_bytes: usize,
    pub path: String,
    pub diskann_readiness: Option<DiskAnnReadinessRecord>,
    pub tag_filter_smoke_passed: Option<bool>,
    pub honesty_note: String,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct WgpuBlockerRecord {
    pub crate_path: String,
    pub status: String,
    pub exact_blocker: String,
    pub cpu_fallback_executed: String,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct WorkstreamCReport {
    pub index_builds: Vec<IndexBuildStorageRecord>,
    pub method_summaries: Vec<RetrievalMetricsSummary>,
    pub wgpu_blocker: WgpuBlockerRecord,
}

pub struct SemanticChannelsOutput {
    pub report: WorkstreamCReport,
    pub channel_rankings: HashMap<String, HashMap<String, Vec<RankedSpanItem>>>,
    pub per_query_evals: HashMap<String, Vec<PerQueryEvalRow>>,
}

struct CpuLshIndex {
    dim: usize,
    bands: usize,
    bits_per_band: usize,
    planes: Vec<f32>,
    buckets: Vec<HashMap<u16, Vec<usize>>>,
}

impl CpuLshIndex {
    fn build(vectors_flat: &[f32], row_count: usize, dim: usize, bands: usize, bits_per_band: usize) -> Self {
        let mut seed: u64 = 0x5048_5856_4944_5832; // "PHXVIDX2"
        let total_planes = bands * bits_per_band;
        let mut planes = Vec::with_capacity(total_planes * dim);
        for _ in 0..(total_planes * dim) {
            seed = seed.wrapping_mul(6364136223846793005).wrapping_add(1442695040888963407);
            let bits = ((seed >> 33) as u32) as i32 - (i32::MAX / 2);
            planes.push(bits as f32 / (i32::MAX as f32));
        }

        let mut buckets: Vec<HashMap<u16, Vec<usize>>> = vec![HashMap::new(); bands];
        for row in 0..row_count {
            let v = &vectors_flat[row * dim..(row + 1) * dim];
            for b in 0..bands {
                let sig = Self::band_sig(v, &planes, b, bits_per_band, dim);
                buckets[b].entry(sig).or_default().push(row);
            }
        }
        Self {
            dim,
            bands,
            bits_per_band,
            planes,
            buckets,
        }
    }

    fn band_sig(v: &[f32], planes: &[f32], band: usize, bits: usize, dim: usize) -> u16 {
        let mut code = 0_u16;
        let base_plane = band * bits;
        for bit in 0..bits {
            let p = &planes[(base_plane + bit) * dim..(base_plane + bit + 1) * dim];
            let dot: f32 = v.iter().zip(p).map(|(a, b)| a * b).sum();
            if dot >= 0.0 {
                code |= 1_u16 << bit;
            }
        }
        code
    }

    fn search_exact_f64_shortlist(
        &self,
        vectors_flat: &[f32],
        subject_ids: &[u64],
        query: &[f32],
        top_k: usize,
        min_candidates: usize,
    ) -> (Vec<(u64, f64)>, usize) {
        let mut cand_set = HashSet::new();
        for b in 0..self.bands {
            let sig = Self::band_sig(query, &self.planes, b, self.bits_per_band, self.dim);
            if let Some(list) = self.buckets[b].get(&sig) {
                for &r in list {
                    cand_set.insert(r);
                }
            }
        }
        // Deterministic multi-probe fallback by 1-bit flip if shortlist is smaller than min_candidates
        if cand_set.len() < min_candidates {
            'outer: for b in 0..self.bands {
                let sig = Self::band_sig(query, &self.planes, b, self.bits_per_band, self.dim);
                for bit in 0..self.bits_per_band {
                    if let Some(list) = self.buckets[b].get(&(sig ^ (1_u16 << bit))) {
                        for &r in list {
                            cand_set.insert(r);
                            if cand_set.len() >= min_candidates * 2 {
                                break 'outer;
                            }
                        }
                    }
                }
            }
        }
        let evaluated = cand_set.len();
        let mut scored: Vec<(u64, f64)> = cand_set
            .into_iter()
            .map(|row| {
                let v = &vectors_flat[row * self.dim..(row + 1) * self.dim];
                let dot: f64 = v
                    .iter()
                    .zip(query)
                    .map(|(&a, &b)| (a as f64) * (b as f64))
                    .sum();
                (subject_ids[row], dot)
            })
            .collect();
        scored.sort_by(|a, b| b.1.total_cmp(&a.1).then_with(|| a.0.cmp(&b.0)));
        scored.truncate(top_k);
        (scored, evaluated)
    }

    fn estimated_bytes(&self) -> usize {
        self.planes.len() * std::mem::size_of::<f32>()
            + self
                .buckets
                .iter()
                .map(|m| m.len() * 32 + m.values().map(|v| v.len() * 8).sum::<usize>())
                .sum::<usize>()
    }
}

fn category_tag_mask(cat: &str) -> u64 {
    match cat {
        "open_research" => 1 << 0,
        "kammi_library_spec" => 1 << 1,
        "kammi_v3_graph" => 1 << 2,
        "lib_narrative_md_txt" => 1 << 3,
        "lib_structured_summary" => 1 << 4,
        _ => 1 << 5,
    }
}

fn hit_to_ranked_item(
    num_id: u64,
    score: f64,
    channel_source: &str,
    by_num: &HashMap<u64, &AuthorizedSpan>,
) -> Option<RankedSpanItem> {
    let sp = by_num.get(&num_id)?;
    Some(RankedSpanItem {
        numeric_id: num_id,
        span_id: sp.span_id.clone(),
        doc_id: sp.doc_id.clone(),
        score,
        channel_source: channel_source.to_string(),
        authoritative_provenance: sp.category == "kammi_v3_graph",
        inferred_provenance: false,
    })
}

fn benchmark_queries<F>(
    queries: &[DevQuery],
    query_vecs: &BTreeMap<String, Vec<f32>>,
    by_num: &HashMap<u64, &AuthorizedSpan>,
    channel_id: &str,
    mut search_fn: F,
) -> (HashMap<String, Vec<RankedSpanItem>>, LatencyStatsMs)
where
    F: FnMut(&[f32]) -> Result<Vec<(u64, f64)>>,
{
    let mut cold_ms = 0.0;
    let mut warm_ms = Vec::new();
    let mut out_map = HashMap::new();

    for sweep in 0..5 {
        for (qi, q) in queries.iter().enumerate() {
            let qv = &query_vecs[&q.id];
            let t0 = Instant::now();
            let raw = search_fn(qv).unwrap_or_default();
            let dt = t0.elapsed().as_secs_f64() * 1000.0;
            if sweep == 0 && qi == 0 {
                cold_ms = dt;
            } else if sweep > 0 {
                warm_ms.push(dt);
            }
            if sweep == 0 {
                let items = raw
                    .into_iter()
                    .filter_map(|(id, sc)| hit_to_ranked_item(id, sc, channel_id, by_num))
                    .collect();
                out_map.insert(q.id.clone(), items);
            }
        }
    }
    (out_map, summarize_latencies(cold_ms, &warm_ms))
}

pub fn run_workstream_c(
    exp_dir: &Path,
    models: &BTreeMap<String, LoadedModelVectors>,
    queries: &[DevQuery],
    by_num: &HashMap<u64, &AuthorizedSpan>,
) -> Result<SemanticChannelsOutput> {
    let phxq1_dir = exp_dir.join("indexes").join("phxq1");
    let phxann2_dir = exp_dir.join("indexes").join("phxann2");
    run_workstream_c_with_dirs(&phxq1_dir, &phxann2_dir, models, queries, by_num, false)
}

pub fn run_workstream_c_with_dirs(
    phxq1_dir: &Path,
    phxann2_dir: &Path,
    models: &BTreeMap<String, LoadedModelVectors>,
    queries: &[DevQuery],
    by_num: &HashMap<u64, &AuthorizedSpan>,
    is_scale: bool,
) -> Result<SemanticChannelsOutput> {
    let mut index_builds = Vec::new();
    let mut method_summaries = Vec::new();
    let mut channel_rankings: HashMap<String, HashMap<String, Vec<RankedSpanItem>>> =
        HashMap::new();
    let mut per_query_evals = HashMap::new();

    std::fs::create_dir_all(phxq1_dir)?;
    std::fs::create_dir_all(phxann2_dir)?;

    for (model_id, mv) in models {
        let dim = mv.report.dims;
        let vectors_flat = mv.spans_page.vectors().unwrap_or(&mv.span_vectors_flat);
        let subj_ids = &mv.span_subject_ids;
        let phxe1_bytes = mv.report.spans_phxe1_bytes;

        // 1. Exact .phxe1 scan baseline
        let exact_id = format!("exact_{model_id}");
        let mut exact_scratch = ExactSearchScratch::new(24);
        let mut exact_hits = Vec::with_capacity(24);
        let (exact_map, exact_lat) =
            benchmark_queries(queries, &mv.query_vectors, by_num, &exact_id, |qv| {
                exact_search_into(vectors_flat, subj_ids, dim, qv, 24, &mut exact_scratch, &mut exact_hits)?;
                Ok(exact_hits
                    .iter()
                    .map(|h| (h.subject_id, h.score as f64))
                    .collect())
            });
        index_builds.push(IndexBuildStorageRecord {
            index_id: exact_id.clone(),
            model_id: model_id.clone(),
            format: "PHXE1 exact f32".into(),
            build_ms: 0.0,
            index_file_bytes: phxe1_bytes,
            backing_phxe1_bytes: phxe1_bytes,
            combined_bytes: phxe1_bytes,
            bytes_per_vector: phxe1_bytes as f64 / subj_ids.len().max(1) as f64,
            estimated_ram_bytes: vectors_flat.len() * 4,
            path: mv.report.spans_phxe1_path.clone(),
            diskann_readiness: None,
            tag_filter_smoke_passed: None,
            honesty_note: "Exact uncompressed f32 page ground truth for ANNS fidelity and semantic comparison.".into(),
        });
        let (exact_sum, exact_rows) = evaluate_method(
            &exact_id,
            "semantic_exact",
            queries,
            &exact_map,
            None,
            by_num,
            exact_lat,
            "Exact unit-cosine over verified .phxe1 pages (507 spans).",
        );
        method_summaries.push(exact_sum);
        per_query_evals.insert(exact_id.clone(), exact_rows);
        channel_rankings.insert(exact_id.clone(), exact_map.clone());

        // 2. Phoenix TurboQuant (2-bit & 4-bit .phxq1 + exact .phxe1 rerank)
        let source_hash = compute_artifact_hash(mv.spans_page.header());
        let tq_auth = ArtifactAuthority {
            source_artifact_hash: source_hash,
            generation_hash: mv.span_authority.generation_hash,
            source_set_hash: mv.span_authority.source_set_hash,
            model_identity_hash: mv.span_authority.model_identity_hash,
            model_asset_hash: mv.span_authority.model_asset_hash,
            embedding_config_hash: mv.span_authority.config_hash,
        };

        for bits in [2_u8, 4_u8] {
            let tq_path = phxq1_dir.join(format!("{model_id}.b{bits}.phxq1"));
            if tq_path.exists() {
                std::fs::remove_file(&tq_path)?;
            }
            let tb = Instant::now();
            write_quantized_artifact_new(
                &tq_path,
                tq_auth,
                subj_ids,
                vectors_flat,
                dim,
                bits,
            )?;
            let build_ms = tb.elapsed().as_secs_f64() * 1000.0;
            let file_bytes = std::fs::metadata(&tq_path)?.len();
            let tq_idx = VerifiedQuantizedIndex::open_expected(&tq_path, Some(tq_auth))
                .with_context(|| format!("open {}", tq_path.display()))?;

            index_builds.push(IndexBuildStorageRecord {
                index_id: format!("tq{bits}_{model_id}"),
                model_id: model_id.clone(),
                format: format!("PHXTQ001 ({bits}-bit Walsh-Hadamard)"),
                build_ms,
                index_file_bytes: file_bytes,
                backing_phxe1_bytes: phxe1_bytes,
                combined_bytes: file_bytes + phxe1_bytes,
                bytes_per_vector: file_bytes as f64 / subj_ids.len().max(1) as f64,
                estimated_ram_bytes: file_bytes as usize,
                path: tq_path.display().to_string(),
                diskann_readiness: None,
                tag_filter_smoke_passed: None,
                honesty_note: "Compressed .phxq1 index; reranked runs require backing .phxe1 exact vector slab.".into(),
            });

            // 2a. Raw TurboQuant (quantized scores only)
            let raw_id = format!("tq{bits}_raw_{model_id}");
            let mut tq_scratch = TqSearchScratch::new(dim, 32);
            let mut tq_hits: Vec<TqSearchHit> = Vec::with_capacity(32);
            let (raw_map, raw_lat) =
                benchmark_queries(queries, &mv.query_vectors, by_num, &raw_id, |qv| {
                    tq_idx.search_into(qv, 24, SearchKernel::Auto, &mut tq_scratch, &mut tq_hits)?;
                    Ok(tq_hits
                        .iter()
                        .map(|h| (h.subject_id, h.score as f64))
                        .collect())
                });
            let (raw_sum, raw_rows) = evaluate_method(
                &raw_id,
                "semantic_turboquant_raw",
                queries,
                &raw_map,
                Some((&exact_id, &exact_map)),
                by_num,
                raw_lat,
                "Quantized-only TurboQuant scoring without exact .phxe1 reranking.",
            );
            method_summaries.push(raw_sum);
            per_query_evals.insert(raw_id.clone(), raw_rows);
            channel_rankings.insert(raw_id, raw_map);

            // 2b/2c. TurboQuant top-32 & (in H0-SCALE) top-64 shortlist + exact .phxe1 rerank
            let rerank_shortlists: &[usize] = if is_scale { &[32, 64] } else { &[32] };
            for &short_k in rerank_shortlists {
                let rr_id = format!("tq{bits}_rerank{short_k}_{model_id}");
                let mut tq_rr_scratch = TqSearchScratch::new(dim, short_k);
                let mut tq_rr_hits: Vec<TqSearchHit> = Vec::with_capacity(short_k);
                let mut rr_scratch = ExactSearchScratch::new(short_k);
                let mut rr_hits = Vec::with_capacity(24);
                let (rr_map, rr_lat) =
                    benchmark_queries(queries, &mv.query_vectors, by_num, &rr_id, |qv| {
                        tq_idx.search_into(qv, short_k, SearchKernel::Auto, &mut tq_rr_scratch, &mut tq_rr_hits)?;
                        exact_rerank_candidates_into(
                            vectors_flat,
                            subj_ids,
                            dim,
                            qv,
                            &tq_rr_hits,
                            24,
                            &mut rr_scratch,
                            &mut rr_hits,
                        )?;
                        Ok(rr_hits
                            .iter()
                            .map(|h| (h.subject_id, h.score as f64))
                            .collect())
                    });
                let (rr_sum, rr_rows) = evaluate_method(
                    &rr_id,
                    "semantic_turboquant_rerank",
                    queries,
                    &rr_map,
                    Some((&exact_id, &exact_map)),
                    by_num,
                    rr_lat,
                    &format!("TurboQuant top-{short_k} candidate shortlist rescored on exact .phxe1 vectors."),
                );
                method_summaries.push(rr_sum);
                per_query_evals.insert(rr_id.clone(), rr_rows);
                channel_rankings.insert(rr_id, rr_map);
            }
        }

        // 3. PHXANN2 mmap HNSW (SphereCosine) with honest DiskAnnReadiness inspection
        let sphere_metric = SphereMetric {
            distance: SphereDistance::Cosine,
        };
        let phxann2_path = phxann2_dir.join(format!("{model_id}.sphere.phxann2"));
        if phxann2_path.exists() {
            std::fs::remove_file(&phxann2_path)?;
        }
        let t_ann = Instant::now();
        let mut hnsw_builder =
            HyperbolicHnswBuilder::try_new(dim, sphere_metric, HnswBuildOptions::default())
                .with_context(|| format!("init PHXANN2 builder for {model_id}"))?;
        let rows_vec: Vec<(StableVectorId, Vec<f32>, NodeMetadata)> = subj_ids
            .iter()
            .enumerate()
            .filter_map(|(row_idx, &id)| {
                let sp = by_num.get(&id)?;
                let sid = StableVectorId::new(id).ok()?;
                let v = vectors_flat[row_idx * dim..(row_idx + 1) * dim].to_vec();
                Some((
                    sid,
                    v,
                    NodeMetadata {
                        tag_mask: category_tag_mask(&sp.category),
                    },
                ))
            })
            .collect();
        hnsw_builder.insert_batch_deterministic(rows_vec)?;
        let frozen_hnsw = hnsw_builder.freeze();
        let readiness = frozen_hnsw.diskann_readiness();
        let receipt = frozen_hnsw.write_new(&phxann2_path)?;
        let ann_build_ms = t_ann.elapsed().as_secs_f64() * 1000.0;

        let disk_hnsw = HyperbolicDiskHnsw::open(&phxann2_path, sphere_metric)?;
        let mut ann_scratch = AnnSearchScratch::new();
        // Verify TagFilter strict bitmask filtering ("open_research" = bit 0)
        let filter_research = TagFilter {
            require_any: 1 << 0,
            exclude_any: 0,
        };
        let first_qv = mv.query_vectors.values().next().map(Vec::as_slice).unwrap_or(&[]);
        let filtered_hits = disk_hnsw.search_with_scratch(
            first_qv,
            SearchParams {
                k: 5,
                ef_search: 32,
                filter_mode: FilterMode::Strict,
            },
            &filter_research,
            &mut ann_scratch,
        )?;
        let tag_filter_ok = !filtered_hits.is_empty()
            && filtered_hits.iter().all(|h| {
                by_num
                    .get(&h.id.get())
                    .is_some_and(|sp| (category_tag_mask(&sp.category) & 1) != 0)
            });

        index_builds.push(IndexBuildStorageRecord {
            index_id: format!("phxann2_sphere_{model_id}"),
            model_id: model_id.clone(),
            format: "PHXANN2 mmap HNSW (SphereCosine)".into(),
            build_ms: ann_build_ms,
            index_file_bytes: receipt.bytes,
            backing_phxe1_bytes: phxe1_bytes,
            combined_bytes: receipt.bytes,
            bytes_per_vector: receipt.bytes as f64 / subj_ids.len().max(1) as f64,
            estimated_ram_bytes: receipt.bytes as usize,
            path: phxann2_path.display().to_string(),
            diskann_readiness: Some(DiskAnnReadinessRecord {
                page_aligned_sections: readiness.page_aligned_sections,
                full_precision_vectors: readiness.full_precision_vectors,
                stable_external_ids: readiness.stable_external_ids,
                base_graph_csr: readiness.base_graph_csr,
                filter_tags: readiness.filter_tags,
                tombstones: readiness.tombstones,
                vamana_built: readiness.vamana_built,
                pq_codes: readiness.pq_codes,
                asynchronous_beam_io: readiness.asynchronous_beam_io,
            }),
            tag_filter_smoke_passed: Some(tag_filter_ok),
            honesty_note: "PHXANN2 is a DiskANN-ready mmap HNSW archive (vamana_built=false, pq_codes=false, async_beam_io=false); NOT completed Vamana/DiskANN.".into(),
        });

        let ef_list: &[usize] = if is_scale { &[64, 128] } else { &[64] };
        for &ef in ef_list {
            let ann_id = if ef == 64 {
                format!("phxann2_sphere_{model_id}")
            } else {
                format!("phxann2_sphere_{model_id}_ef{ef}")
            };
            let (ann_map, ann_lat) =
                benchmark_queries(queries, &mv.query_vectors, by_num, &ann_id, |qv| {
                    let hits = disk_hnsw.search_with_scratch(
                        qv,
                        SearchParams::new(24, ef),
                        &NoFilter,
                        &mut ann_scratch,
                    )?;
                    Ok(hits
                        .iter()
                        .map(|h| (h.id.get(), 1.0 - (h.distance as f64)))
                        .collect())
                });
            let (ann_sum, ann_rows) = evaluate_method(
                &ann_id,
                "semantic_phxann2_hnsw",
                queries,
                &ann_map,
                Some((&exact_id, &exact_map)),
                by_num,
                ann_lat,
                &format!("PHXANN2 mmap HNSW (SphereCosine, ef_search={ef}); DiskANN Vamana/PQ/beam-IO remain unbuilt."),
            );
            method_summaries.push(ann_sum);
            per_query_evals.insert(ann_id.clone(), ann_rows);
            channel_rankings.insert(ann_id, ann_map);
        }

        // 4. CPU Multi-Band LSH + Exact f64 Shortlist (PHXVIDX2 fallback)
        let lsh_configs: &[(&str, usize, usize, usize)] = if is_scale {
            &[("f64", 16, 8, 64), ("24x8_f64", 24, 8, 96)]
        } else {
            &[("f64", 16, 8, 64)]
        };
        for &(tag, bands, bits_per_band, short_cap) in lsh_configs {
            let tlsh = Instant::now();
            let lsh = CpuLshIndex::build(vectors_flat, subj_ids.len(), dim, bands, bits_per_band);
            let lsh_build_ms = tlsh.elapsed().as_secs_f64() * 1000.0;
            let lsh_ram = lsh.estimated_bytes();
            let lsh_build_id = if bands == 16 {
                format!("lsh_cpu_{model_id}")
            } else {
                format!("lsh_cpu_{bands}x{bits_per_band}_{model_id}")
            };
            index_builds.push(IndexBuildStorageRecord {
                index_id: lsh_build_id,
                model_id: model_id.clone(),
                format: format!("CPU {bands}x{bits_per_band} hyperplane LSH + f64 exact rescore"),
                build_ms: lsh_build_ms,
                index_file_bytes: 0,
                backing_phxe1_bytes: phxe1_bytes,
                combined_bytes: phxe1_bytes,
                bytes_per_vector: lsh_ram as f64 / subj_ids.len().max(1) as f64,
                estimated_ram_bytes: lsh_ram + (vectors_flat.len() * 4),
                path: "in-memory (derived from .phxe1)".into(),
                diskann_readiness: None,
                tag_filter_smoke_passed: None,
                honesty_note: "CPU PHXVIDX2-equivalent shortlist + f64 exact rescore while vector-wgpu-kernel offline dependency bit-set v0.10.0 is blocked.".into(),
            });

            let lsh_id = format!("lsh_cpu_{tag}_{model_id}");
            let (lsh_map, lsh_lat) =
                benchmark_queries(queries, &mv.query_vectors, by_num, &lsh_id, |qv| {
                    let (hits, _) = lsh.search_exact_f64_shortlist(vectors_flat, subj_ids, qv, 24, short_cap);
                    Ok(hits)
                });
            let (lsh_sum, lsh_rows) = evaluate_method(
                &lsh_id,
                "semantic_lsh_cpu",
                queries,
                &lsh_map,
                Some((&exact_id, &exact_map)),
                by_num,
                lsh_lat,
                &format!("CPU {bands}-band x {bits_per_band}-bit hyperplane LSH shortlist (cap={short_cap}) rescored in f64."),
            );
            method_summaries.push(lsh_sum);
            per_query_evals.insert(lsh_id.clone(), lsh_rows);
            channel_rankings.insert(lsh_id, lsh_map);
        }
    }

    Ok(SemanticChannelsOutput {
        report: WorkstreamCReport {
            index_builds,
            method_summaries,
            wgpu_blocker: WgpuBlockerRecord {
                crate_path: "rust-native/phoenix-spikes/vector-wgpu-kernel".into(),
                status: "blocked_offline_dependency".into(),
                exact_blocker: "cargo check --offline --locked fails: bit-set v0.10.0 (used by wgpu 30.0.0) absent from offline Cargo cache (cache has bit-set 0.8.0 and wgpu 24.0.5).".into(),
                cpu_fallback_executed: "CPU 16x8 multi-band hyperplane LSH + exact f64 cosine rescoring executed on verified .phxe1 vectors.".into(),
            },
        },
        channel_rankings,
        per_query_evals,
    })
}
