use std::collections::BTreeMap;
use std::path::{Path, PathBuf};
use std::time::Instant;

use anyhow::{Context, Result, anyhow, bail};
use gliner25_rs::overlap::{OverlapPolicy, Spanned, resolve_overlaps};
use gliner25_rs::processor::{ProcessedRecord, SchemaTask, SchemaTransformer};
use gliner25_rs::runtime::{IoDType, sigmoid, take_bool, take_float, take_i64};
use ort::ep;
use ort::memory::{AllocationDevice, AllocatorType, MemoryInfo, MemoryType};
use ort::session::Session;
use ort::session::builder::GraphOptimizationLevel;
use ort::value::{Tensor, TensorRef};
use rayon::prelude::*;
use serde::{Deserialize, Serialize};

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub enum FastPrecision {
    Fp32,
    Fp16Io,
    Fp16EncFp32Head,
}

impl FastPrecision {
    pub fn encoder_suffix(self) -> &'static str {
        match self {
            Self::Fp32 => "_fp32",
            Self::Fp16Io => "_fp16_io",
            Self::Fp16EncFp32Head => "_fp16",
        }
    }

    pub fn head_suffix(self) -> &'static str {
        match self {
            Self::Fp32 | Self::Fp16EncFp32Head => "_fp32",
            Self::Fp16Io => "_fp16_io",
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub enum DeviceKind {
    Cpu,
    Cuda,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct FastConfig {
    pub model_dir: PathBuf,
    pub device: DeviceKind,
    pub device_id: i32,
    pub precision: FastPrecision,
    pub tf32: bool,
    pub io_binding: bool,
    pub cuda_graph: bool,
    pub intra_threads: usize,
    pub batch_size: usize,
    pub threshold: f32,
    pub use_abstention: bool,
    pub profile_dir: Option<PathBuf>,
}

#[derive(Debug, Clone, Deserialize, Serialize)]
pub struct FastManifest {
    pub architecture: String,
    pub exporter: String,
    pub fused_gather_boundary: bool,
    pub dynamic_batch: bool,
    pub hidden_size: usize,
    pub num_hidden_layers: usize,
    pub num_attention_heads: usize,
    pub pool_size: usize,
    pub length_buckets: Vec<usize>,
    pub enable_abstention: bool,
    pub overlap_policy: String,
    pub source_safetensors_sha256: String,
    pub source_config_sha256: String,
    pub encoder_fp32_bytes: u64,
    pub encoder_fp16_io_bytes: u64,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct ExtractedMention {
    pub text: String,
    pub label: String,
    pub score: f32,
    pub byte_start: usize,
    pub byte_end: usize,
    pub word_start: usize,
    pub word_end: usize,
    pub provenance: String,
}

impl Spanned for ExtractedMention {
    fn start(&self) -> usize {
        self.word_start
    }
    fn end(&self) -> usize {
        self.word_end
    }
    fn score(&self) -> f32 {
        self.score
    }
}

#[derive(Debug, Clone, Default, Serialize)]
pub struct BatchStageTimings {
    pub tokenize_ms: f64,
    pub encoder_ms: f64,
    pub head_ms: f64,
    pub decode_ms: f64,
    pub total_ms: f64,
    pub batches_executed: usize,
    pub windows_executed: usize,
}

#[derive(Debug, Clone, Default, Serialize)]
pub struct ProviderPlacementSummary {
    pub profile_files: Vec<String>,
    pub op_counts_by_provider: BTreeMap<String, usize>,
    pub op_time_us_by_provider: BTreeMap<String, u64>,
}

struct PreparedWindow {
    orig_index: usize,
    caller_text_len: usize,
    caller_words: usize,
    bucket: usize,
    record: ProcessedRecord,
    word_idx: Vec<i64>,
    word_mask: Vec<i64>,
    query_idx: Vec<i64>,
    query_specs: Vec<(usize, usize)>,
}

pub struct FastBoundaryEngine {
    encoder: Session,
    heads: Vec<(usize, Option<Session>)>,
    transformer: SchemaTransformer,
    manifest: FastManifest,
    config: FastConfig,
    default_policy: OverlapPolicy,
    cuda_mem: Option<MemoryInfo<'static>>,
    cpu_mem: MemoryInfo<'static>,
    profile_files: Vec<String>,
}

impl FastBoundaryEngine {
    pub fn new(config: FastConfig) -> Result<Self> {
        let manifest_path = config.model_dir.join("fast_manifest.json");
        let manifest: FastManifest = serde_json::from_slice(
            &std::fs::read(&manifest_path)
                .with_context(|| format!("read {}", manifest_path.display()))?,
        )?;
        if manifest.architecture != "boundary" || !manifest.fused_gather_boundary {
            bail!(
                "manifest {} is not a fused fast boundary export",
                manifest_path.display()
            );
        }
        let default_policy = OverlapPolicy::parse(&manifest.overlap_policy)
            .ok_or_else(|| anyhow!("unknown overlap_policy {}", manifest.overlap_policy))?;
        let transformer =
            SchemaTransformer::from_tokenizer_file(&config.model_dir.join("tokenizer.json"))?;

        let encoder_path = config
            .model_dir
            .join(format!("encoder{}.onnx", config.precision.encoder_suffix()));
        let encoder = build_fast_session(&encoder_path, &config, "encoder")?;

        let mut buckets = manifest.length_buckets.clone();
        buckets.sort_unstable();
        let heads = buckets.into_iter().map(|b| (b, None)).collect();

        let cuda_mem = if config.device == DeviceKind::Cuda {
            Some(
                MemoryInfo::new(
                    AllocationDevice::CUDA,
                    config.device_id,
                    AllocatorType::Device,
                    MemoryType::Default,
                )?
                .to_owned(),
            )
        } else {
            None
        };
        let cpu_mem = MemoryInfo::new(
            AllocationDevice::CPU,
            0,
            AllocatorType::Device,
            MemoryType::Default,
        )?
        .to_owned();

        Ok(Self {
            encoder,
            heads,
            transformer,
            manifest,
            config,
            default_policy,
            cuda_mem,
            cpu_mem,
            profile_files: Vec::new(),
        })
    }

    pub fn manifest(&self) -> &FastManifest {
        &self.manifest
    }

    pub fn config(&self) -> &FastConfig {
        &self.config
    }

    fn head_for(&mut self, bucket: usize) -> Result<&mut Session> {
        let idx = self
            .heads
            .iter()
            .position(|(b, _)| *b == bucket)
            .ok_or_else(|| anyhow!("bucket L={bucket} missing"))?;
        if self.heads[idx].1.is_none() {
            let path = self.config.model_dir.join(format!(
                "gather_boundary_L{bucket}{}.onnx",
                self.config.precision.head_suffix()
            ));
            let tag = format!("gather_boundary_L{bucket}");
            self.heads[idx].1 = Some(build_fast_session(&path, &self.config, &tag)?);
        }
        Ok(self.heads[idx].1.as_mut().unwrap())
    }

    /// Pre-loads all bucket sessions used by a window batch so warm runs measure pure inference.
    pub fn warmup_buckets(&mut self, texts: &[&str], tasks: &[SchemaTask]) -> Result<()> {
        let prepared = self.prepare_windows(texts, tasks)?;
        let mut needed: Vec<usize> = prepared.iter().map(|w| w.bucket).collect();
        needed.sort_unstable();
        needed.dedup();
        for b in needed {
            let _ = self.head_for(b)?;
        }
        Ok(())
    }

    fn prepare_windows(&self, texts: &[&str], tasks: &[SchemaTask]) -> Result<Vec<PreparedWindow>> {
        let buckets: Vec<usize> = self.heads.iter().map(|(b, _)| *b).collect();
        let transformer = &self.transformer;
        let results: Vec<Result<Option<PreparedWindow>>> = texts
            .par_iter()
            .enumerate()
            .map(|(orig_index, &text)| {
                if text.trim().is_empty() {
                    return Ok(None);
                }
                // Pass text directly to SchemaTransformer to match gliner25_rs::BoundaryEngine 1:1
                // (no synthetic trailing punctuation injection).
                let record = transformer.transform(text, tasks)?;
                let model_words = record.num_words();
                let caller_words = model_words;
                if caller_words == 0 {
                    return Ok(None);
                }
                let bucket = buckets
                    .iter()
                    .copied()
                    .find(|&b| b >= model_words)
                    .ok_or_else(|| {
                        anyhow!(
                            "window {orig_index} has {model_words} words > max bucket {:?}",
                            buckets.last()
                        )
                    })?;

                let mut word_idx = record.word_first_positions();
                let mut word_mask = vec![1_i64; model_words];
                word_idx.resize(bucket, 0);
                word_mask.resize(bucket, 0);
                let (query_idx, query_specs) = record.query_markers();
                Ok(Some(PreparedWindow {
                    orig_index,
                    caller_text_len: text.len(),
                    caller_words,
                    bucket,
                    record,
                    word_idx,
                    word_mask,
                    query_idx,
                    query_specs,
                }))
            })
            .collect();

        let mut out = Vec::with_capacity(texts.len());
        for r in results {
            if let Some(w) = r? {
                out.push(w);
            }
        }
        Ok(out)
    }

    /// Runs entity extraction across a slice of windows with length-sorted bucketed batching
    /// and optional GPU-resident IoBinding. Returns mentions indexed identically to `texts`.
    pub fn extract_windows(
        &mut self,
        texts: &[&str],
        tasks: &[SchemaTask],
        provenance_tag: &str,
    ) -> Result<(Vec<Vec<ExtractedMention>>, BatchStageTimings)> {
        let t_total = Instant::now();
        let mut timings = BatchStageTimings::default();

        let t_tok = Instant::now();
        let mut prepared = self.prepare_windows(texts, tasks)?;
        timings.tokenize_ms = t_tok.elapsed().as_secs_f64() * 1000.0;
        timings.windows_executed = prepared.len();

        let mut all_outputs: Vec<Vec<ExtractedMention>> = vec![Vec::new(); texts.len()];
        if prepared.is_empty() {
            timings.total_ms = t_total.elapsed().as_secs_f64() * 1000.0;
            return Ok((all_outputs, timings));
        }

        // Group by (bucket, query_count) and sort by sequence length so batched padding is minimal.
        let batch_size = self.config.batch_size.max(1);
        if batch_size > 1 {
            prepared.sort_by_key(|w| (w.bucket, w.query_idx.len(), w.record.input_ids.len()));
        }

        // Partition into contiguous homogeneous batches of size <= batch_size.
        let mut batches: Vec<Vec<usize>> = Vec::new();
        let mut i = 0;
        while i < prepared.len() {
            let b_bucket = prepared[i].bucket;
            let b_q = prepared[i].query_idx.len();
            let mut end = (i + batch_size).min(prepared.len());
            while end > i + 1
                && (prepared[end - 1].bucket != b_bucket
                    || prepared[end - 1].query_idx.len() != b_q)
            {
                end -= 1;
            }
            batches.push((i..end).collect());
            i = end;
        }

        for batch_indices in batches {
            let b_len = batch_indices.len();
            let bucket = prepared[batch_indices[0]].bucket;
            let q_len = prepared[batch_indices[0]].query_idx.len();
            if q_len == 0 {
                continue;
            }
            let max_seq = batch_indices
                .iter()
                .map(|&idx| prepared[idx].record.input_ids.len())
                .max()
                .unwrap_or(1);

            // Pack contiguous [B, max_seq], [B, bucket], [B, q_len] buffers.
            let mut ids_buf = vec![0_i64; b_len * max_seq];
            let mut mask_buf = vec![0_i64; b_len * max_seq];
            let mut w_idx_buf = Vec::with_capacity(b_len * bucket);
            let mut w_mask_buf = Vec::with_capacity(b_len * bucket);
            let mut q_idx_buf = Vec::with_capacity(b_len * q_len);
            let q_mask_buf = vec![1_i64; b_len * q_len];

            for (bi, &wi) in batch_indices.iter().enumerate() {
                let w = &prepared[wi];
                let seq = w.record.input_ids.len();
                let base = bi * max_seq;
                ids_buf[base..base + seq].copy_from_slice(&w.record.input_ids);
                mask_buf[base..base + seq].copy_from_slice(&w.record.attention_mask);
                w_idx_buf.extend_from_slice(&w.word_idx);
                w_mask_buf.extend_from_slice(&w.word_mask);
                q_idx_buf.extend_from_slice(&w.query_idx);
            }

            let use_gpu_io = self.config.device == DeviceKind::Cuda && self.config.io_binding;
            let (cand_indices, pair_logits, cand_valid, null_logits) = if use_gpu_io {
                self.run_batch_gpu_iobinding(
                    b_len,
                    max_seq,
                    bucket,
                    q_len,
                    &ids_buf,
                    &mask_buf,
                    &w_idx_buf,
                    &w_mask_buf,
                    &q_idx_buf,
                    &q_mask_buf,
                    &mut timings,
                )?
            } else {
                self.run_batch_host_views(
                    b_len,
                    max_seq,
                    bucket,
                    q_len,
                    &ids_buf,
                    &mask_buf,
                    &w_idx_buf,
                    &w_mask_buf,
                    &q_idx_buf,
                    &q_mask_buf,
                    &mut timings,
                )?
            };
            timings.batches_executed += 1;

            // Decode each window in batch cleanly into original coordinates.
            let t_dec = Instant::now();
            let c_pool = self.manifest.pool_size;
            let threshold = self.config.threshold;
            let use_abst = self.config.use_abstention && self.manifest.enable_abstention;
            let policy = self.default_policy;

            for (bi, &wi) in batch_indices.iter().enumerate() {
                let w = &prepared[wi];
                let orig_text = texts[w.orig_index];
                let mut mentions = Vec::new();
                for (q, &(group, role)) in w.query_specs.iter().enumerate() {
                    let task = &w.record.tasks[group];
                    let q_flat = bi * q_len + q;
                    let base_qc = q_flat * c_pool;

                    if use_abst {
                        let best = (0..c_pool)
                            .filter(|&ci| cand_valid[base_qc + ci])
                            .map(|ci| pair_logits[base_qc + ci])
                            .fold(f32::NEG_INFINITY, f32::max);
                        if null_logits[q_flat] > best {
                            continue;
                        }
                    }

                    let mut candidates: Vec<ExtractedMention> = Vec::new();
                    for ci in 0..c_pool {
                        if !cand_valid[base_qc + ci] {
                            continue;
                        }
                        let score = sigmoid(pair_logits[base_qc + ci]);
                        if score < threshold {
                            continue;
                        }
                        let start_w = cand_indices[(base_qc + ci) * 2] as usize;
                        let end_w = cand_indices[(base_qc + ci) * 2 + 1] as usize;
                        if end_w <= start_w || end_w > w.caller_words {
                            continue;
                        }
                        let (byte_start, _) = w.record.word_to_char_maps[start_w];
                        let (_, byte_end) = w.record.word_to_char_maps[end_w - 1];
                        if byte_end > w.caller_text_len || byte_start >= byte_end {
                            continue;
                        }
                        let slice = &orig_text[byte_start..byte_end];
                        candidates.push(ExtractedMention {
                            text: slice.to_owned(),
                            label: task.labels[role].clone(),
                            score,
                            byte_start,
                            byte_end,
                            word_start: start_w,
                            word_end: end_w,
                            provenance: provenance_tag.to_owned(),
                        });
                    }
                    let kept = resolve_overlaps(&candidates, policy);
                    mentions.extend(kept);
                }
                all_outputs[w.orig_index] = mentions;
            }
            timings.decode_ms += t_dec.elapsed().as_secs_f64() * 1000.0;
        }

        timings.total_ms = t_total.elapsed().as_secs_f64() * 1000.0;
        Ok((all_outputs, timings))
    }

    #[allow(clippy::too_many_arguments)]
    fn run_batch_gpu_iobinding(
        &mut self,
        b_len: usize,
        max_seq: usize,
        bucket: usize,
        q_len: usize,
        ids_buf: &[i64],
        mask_buf: &[i64],
        w_idx_buf: &[i64],
        w_mask_buf: &[i64],
        q_idx_buf: &[i64],
        q_mask_buf: &[i64],
        timings: &mut BatchStageTimings,
    ) -> Result<(Vec<i64>, Vec<f32>, Vec<bool>, Vec<f32>)> {
        let cuda_mem = self
            .cuda_mem
            .as_ref()
            .ok_or_else(|| anyhow!("cuda_mem not initialized"))?
            .clone();
        let cpu_mem = self.cpu_mem.clone();
        // Ensure bucket head is loaded before borrowing encoder + head cleanly.
        let head_idx = {
            let _ = self.head_for(bucket)?;
            self.heads.iter().position(|(b, _)| *b == bucket).unwrap()
        };

        let t_enc = Instant::now();
        let ids_val = TensorRef::from_array_view(([b_len as i64, max_seq as i64], ids_buf))?;
        let mask_val = TensorRef::from_array_view(([b_len as i64, max_seq as i64], mask_buf))?;
        let mut enc_binding = self.encoder.create_binding()?;
        enc_binding.bind_input("input_ids", &ids_val)?;
        enc_binding.bind_input("attention_mask", &mask_val)?;
        enc_binding.bind_output_to_device("last_hidden_state", &cuda_mem)?;
        let enc_out = self.encoder.run_binding(&enc_binding)?;
        timings.encoder_ms += t_enc.elapsed().as_secs_f64() * 1000.0;

        // Pass device-resident CUDA tensor directly into fused gather_boundary_L{bucket} — ZERO D2H/H2D copy!
        let t_head = Instant::now();
        let hidden_gpu = &enc_out["last_hidden_state"];
        let head = self.heads[head_idx].1.as_mut().unwrap();
        let w_idx_val = TensorRef::from_array_view(([b_len as i64, bucket as i64], w_idx_buf))?;
        let w_mask_val = TensorRef::from_array_view(([b_len as i64, bucket as i64], w_mask_buf))?;
        let q_idx_val = TensorRef::from_array_view(([b_len as i64, q_len as i64], q_idx_buf))?;
        let q_mask_val = TensorRef::from_array_view(([b_len as i64, q_len as i64], q_mask_buf))?;

        let mut head_binding = head.create_binding()?;
        head_binding.bind_input("hidden_state", hidden_gpu)?;
        head_binding.bind_input("word_idx", &w_idx_val)?;
        head_binding.bind_input("word_mask", &w_mask_val)?;
        head_binding.bind_input("query_idx", &q_idx_val)?;
        head_binding.bind_input("query_mask", &q_mask_val)?;
        head_binding.bind_output_to_device("cand_indices", &cpu_mem)?;
        head_binding.bind_output_to_device("pair_logits", &cpu_mem)?;
        head_binding.bind_output_to_device("cand_valid", &cpu_mem)?;
        head_binding.bind_output_to_device("null_logits", &cpu_mem)?;
        let head_out = head.run_binding(&head_binding)?;
        let res = (
            take_i64(&head_out["cand_indices"])?.1,
            take_float(&head_out["pair_logits"], IoDType::F32)?.1,
            take_bool(&head_out["cand_valid"])?.1,
            take_float(&head_out["null_logits"], IoDType::F32)?.1,
        );
        timings.head_ms += t_head.elapsed().as_secs_f64() * 1000.0;
        Ok(res)
    }

    #[allow(clippy::too_many_arguments)]
    fn run_batch_host_views(
        &mut self,
        b_len: usize,
        max_seq: usize,
        bucket: usize,
        q_len: usize,
        ids_buf: &[i64],
        mask_buf: &[i64],
        w_idx_buf: &[i64],
        w_mask_buf: &[i64],
        q_idx_buf: &[i64],
        q_mask_buf: &[i64],
        timings: &mut BatchStageTimings,
    ) -> Result<(Vec<i64>, Vec<f32>, Vec<bool>, Vec<f32>)> {
        let head_idx = {
            let _ = self.head_for(bucket)?;
            self.heads.iter().position(|(b, _)| *b == bucket).unwrap()
        };
        let hidden_size = self.manifest.hidden_size;

        let t_enc = Instant::now();
        let ids_val = TensorRef::from_array_view(([b_len as i64, max_seq as i64], ids_buf))?;
        let mask_val = TensorRef::from_array_view(([b_len as i64, max_seq as i64], mask_buf))?;
        let enc_out = self.encoder.run(ort::inputs![ids_val, mask_val])?;
        let hidden_f32_or_f16 = match self.config.precision {
            FastPrecision::Fp32 | FastPrecision::Fp16EncFp32Head => {
                let (_, vals) = enc_out["last_hidden_state"].try_extract_tensor::<f32>()?;
                HiddenHost::F32(vals.to_vec())
            }
            FastPrecision::Fp16Io => {
                let (_, vals) = enc_out["last_hidden_state"].try_extract_tensor::<half::f16>()?;
                HiddenHost::F16(vals.to_vec())
            }
        };
        drop(enc_out);
        timings.encoder_ms += t_enc.elapsed().as_secs_f64() * 1000.0;

        let t_head = Instant::now();
        let head = self.heads[head_idx].1.as_mut().unwrap();
        let w_idx_val = TensorRef::from_array_view(([b_len as i64, bucket as i64], w_idx_buf))?;
        let w_mask_val = TensorRef::from_array_view(([b_len as i64, bucket as i64], w_mask_buf))?;
        let q_idx_val = TensorRef::from_array_view(([b_len as i64, q_len as i64], q_idx_buf))?;
        let q_mask_val = TensorRef::from_array_view(([b_len as i64, q_len as i64], q_mask_buf))?;
        let shape = vec![b_len as i64, max_seq as i64, hidden_size as i64];

        let head_out = match hidden_f32_or_f16 {
            HiddenHost::F32(v) => {
                let ht = Tensor::from_array((shape, v))?;
                head.run(ort::inputs![
                    ht, w_idx_val, w_mask_val, q_idx_val, q_mask_val
                ])?
            }
            HiddenHost::F16(v) => {
                let ht = Tensor::from_array((shape, v))?;
                head.run(ort::inputs![
                    ht, w_idx_val, w_mask_val, q_idx_val, q_mask_val
                ])?
            }
        };
        let res = (
            take_i64(&head_out["cand_indices"])?.1,
            take_float(&head_out["pair_logits"], IoDType::F32)?.1,
            take_bool(&head_out["cand_valid"])?.1,
            take_float(&head_out["null_logits"], IoDType::F32)?.1,
        );
        timings.head_ms += t_head.elapsed().as_secs_f64() * 1000.0;
        Ok(res)
    }

    /// Finalizes ORT profiling if enabled and aggregates actual operator placement by EP.
    pub fn collect_provider_placement(&mut self) -> Result<ProviderPlacementSummary> {
        let mut summary = ProviderPlacementSummary::default();
        if self.config.profile_dir.is_none() {
            return Ok(summary);
        }
        if let Ok(p) = self.encoder.end_profiling() {
            self.profile_files.push(p);
        }
        for (_, slot) in &mut self.heads {
            if let Some(sess) = slot.as_mut() {
                if let Ok(p) = sess.end_profiling() {
                    self.profile_files.push(p);
                }
            }
        }
        for file in &self.profile_files {
            summary.profile_files.push(file.clone());
            if let Ok(raw) = std::fs::read_to_string(file) {
                if let Ok(events) = serde_json::from_str::<Vec<serde_json::Value>>(&raw) {
                    for ev in events {
                        if ev.get("cat").and_then(|v| v.as_str()) == Some("Node") {
                            let provider = ev
                                .pointer("/args/provider")
                                .and_then(|v| v.as_str())
                                .unwrap_or("Unknown")
                                .to_owned();
                            let dur = ev.get("dur").and_then(|v| v.as_u64()).unwrap_or(0);
                            *summary
                                .op_counts_by_provider
                                .entry(provider.clone())
                                .or_insert(0) += 1;
                            *summary.op_time_us_by_provider.entry(provider).or_insert(0) += dur;
                        }
                    }
                }
            }
        }
        Ok(summary)
    }
}

enum HiddenHost {
    F32(Vec<f32>),
    F16(Vec<half::f16>),
}

fn build_fast_session(path: &Path, config: &FastConfig, tag: &str) -> Result<Session> {
    if !path.exists() {
        bail!("missing ONNX fragment: {}", path.display());
    }
    let mut builder = Session::builder()
        .map_err(ort::Error::<()>::from)?
        .with_optimization_level(GraphOptimizationLevel::Level3)
        .map_err(ort::Error::<()>::from)?
        .with_intra_threads(config.intra_threads)
        .map_err(ort::Error::<()>::from)?;

    if let Some(pdir) = &config.profile_dir {
        std::fs::create_dir_all(pdir)?;
        let prefix = pdir.join(format!("ort_profile_{tag}"));
        builder = builder
            .with_profiling(prefix)
            .map_err(ort::Error::<()>::from)?;
    }

    if config.device == DeviceKind::Cuda {
        let mut cuda = ep::CUDA::default()
            .with_device_id(config.device_id)
            .with_tf32(config.tf32);
        if config.cuda_graph {
            cuda = cuda.with_cuda_graph(true);
        }
        let dispatch = cuda.build().error_on_failure();
        builder = builder
            .with_execution_providers([dispatch])
            .map_err(ort::Error::<()>::from)?;
    }

    builder
        .commit_from_file(path)
        .map_err(ort::Error::<()>::from)
        .with_context(|| format!("load ONNX session {}", path.display()))
}
