use std::cell::RefCell;
use std::env;
use std::path::{Path, PathBuf};
use std::thread;

use ort::execution_providers::{CUDAExecutionProvider, DirectMLExecutionProvider};
use ort::memory::{AllocationDevice, AllocatorType, MemoryInfo, MemoryType};
use ort::session::builder::{GraphOptimizationLevel, SessionBuilder};
use ort::session::run_options::{HasSelectedOutputs, OutputSelector, RunOptions};
use ort::session::{Session, SessionInputValue};
use ort::value::TensorRefMut;
use thiserror::Error;
use tokenizers::{Encoding, Tokenizer, TruncationDirection, TruncationParams, TruncationStrategy};
use wide::f32x8;

mod config;
mod cuda_eurobert;
mod telemetry;

#[cfg(test)]
mod tests;

pub use config::{
    EmbeddingBatchOrder, OrtExecutionProviderPreference, OrtTextEmbedConfig,
    TextEmbeddingInputPrefix, TextEmbeddingPooling, TextEmbeddingProfile,
};
use telemetry::BatchTelemetry;
pub use telemetry::{EmbeddingRunTelemetry, OrtTextEmbedderInfo};

impl TextEmbeddingProfile {
    #[cfg(test)]
    fn project(self, values: &[f32]) -> Result<Vec<f32>, OrtTextEmbedError> {
        let mut out = Vec::with_capacity(self.target_dim());
        self.project_into(values, &mut out)?;
        Ok(out)
    }

    fn project_into(self, values: &[f32], out: &mut Vec<f32>) -> Result<(), OrtTextEmbedError> {
        let target_dim = self.target_dim();
        if matches!(
            self,
            Self::Truncate128 | Self::Truncate256 | Self::Truncate512
        ) {
            if values.len() < target_dim {
                return Err(OrtTextEmbedError::EmbeddingDimension {
                    expected: target_dim,
                    actual: values.len(),
                    profile: self.label(),
                });
            }
            normalize_embedding_into(&values[..target_dim], out);
            return Ok(());
        }

        if values.len() != target_dim {
            return Err(OrtTextEmbedError::EmbeddingDimension {
                expected: target_dim,
                actual: values.len(),
                profile: self.label(),
            });
        }
        normalize_embedding_into(values, out);
        Ok(())
    }
}

#[derive(Clone, Debug, PartialEq)]
pub struct TextEmbeddingBatch {
    values: Vec<f32>,
    rows: usize,
    dims: usize,
}

impl TextEmbeddingBatch {
    fn with_capacity(rows: usize, dims: usize) -> Self {
        Self {
            values: Vec::with_capacity(rows.saturating_mul(dims)),
            rows: 0,
            dims,
        }
    }

    fn zeroed(rows: usize, dims: usize) -> Self {
        Self {
            values: vec![0.0; rows.saturating_mul(dims)],
            rows,
            dims,
        }
    }

    fn clear(&mut self) {
        self.values.clear();
        self.rows = 0;
    }

    pub fn values(&self) -> &[f32] {
        &self.values
    }

    pub fn rows(&self) -> usize {
        self.rows
    }

    pub fn dims(&self) -> usize {
        self.dims
    }

    pub fn row(&self, index: usize) -> Option<&[f32]> {
        if index >= self.rows || self.dims == 0 {
            return None;
        }
        let start = index.checked_mul(self.dims)?;
        let end = start.checked_add(self.dims)?;
        self.values.get(start..end)
    }

    pub fn into_values(self) -> Vec<f32> {
        self.values
    }

    pub fn into_rows(self) -> Vec<Vec<f32>> {
        if self.dims == 0 {
            return Vec::new();
        }
        self.values
            .chunks_exact(self.dims)
            .take(self.rows)
            .map(|row| row.to_vec())
            .collect()
    }
}

#[derive(Debug, Error)]
pub enum OrtTextEmbedError {
    #[error("failed to load embedding model: {0}")]
    ModelLoad(String),
    #[error("embedding inference failed: {0}")]
    Inference(String),
    #[error(
        "embedding dimension mismatch for profile {profile}: expected {expected}, got {actual}"
    )]
    EmbeddingDimension {
        expected: usize,
        actual: usize,
        profile: &'static str,
    },
}

#[allow(clippy::large_enum_variant)] // one embedder backend instance per OrtTextEmbedder
enum ExecutionBackend {
    Ort {
        session: Session,
        cpu_memory_info: MemoryInfo,
        sentence_embedding_only: Option<RunOptions<HasSelectedOutputs>>,
        has_sentence_embedding_output: bool,
        need_token_type_ids: bool,
    },
    NativeCuda(Box<cuda_eurobert::CudaEuroBertEngine>),
}

pub struct OrtTextEmbedder {
    backend: ExecutionBackend,
    tokenizer: Tokenizer,
    batch_size: usize,
    max_length: usize,
    token_budget: usize,
    batch_order: EmbeddingBatchOrder,
    profile: TextEmbeddingProfile,
    input_prefix: TextEmbeddingInputPrefix,
    pooling: TextEmbeddingPooling,
    info: OrtTextEmbedderInfo,
}

#[derive(Default)]
struct TensorScratch {
    prefixed: Vec<String>,
    input_ids: Vec<i64>,
    attention_mask: Vec<i64>,
    token_type_ids: Vec<i64>,
    pooled: Vec<f32>,
}

impl TensorScratch {
    fn prepare(&mut self, len: usize, need_token_type_ids: bool) {
        self.input_ids.clear();
        self.input_ids.resize(len, 0);
        self.attention_mask.clear();
        self.attention_mask.resize(len, 0);
        if need_token_type_ids {
            self.token_type_ids.clear();
            self.token_type_ids.resize(len, 0);
        } else {
            self.token_type_ids.clear();
        }
    }

    fn fill_prefixed<'a, S: AsRef<str>>(
        &'a mut self,
        prefix: &str,
        texts: &'a [S],
    ) -> Vec<&'a str> {
        if self.prefixed.len() < texts.len() {
            self.prefixed.resize_with(texts.len(), String::new);
        }
        for (slot, text) in self.prefixed.iter_mut().zip(texts.iter()) {
            let text = text.as_ref();
            slot.clear();
            slot.reserve(prefix.len() + text.len());
            slot.push_str(prefix);
            slot.push_str(text);
        }
        self.prefixed[..texts.len()]
            .iter()
            .map(String::as_str)
            .collect()
    }
}

thread_local! {
    static THREAD_SCRATCH: RefCell<TensorScratch> = RefCell::new(TensorScratch::default());
}

impl OrtTextEmbedder {
    pub fn load(config: &OrtTextEmbedConfig) -> Result<Self, OrtTextEmbedError> {
        let tokenizer_path = find_existing_path(
            &config.model_root,
            &["tokenizer.json", "onnx\\tokenizer.json"],
        )?;
        let mut tokenizer = Tokenizer::from_file(&tokenizer_path)
            .map_err(|error| OrtTextEmbedError::ModelLoad(format!("tokenizer: {error}")))?;
        let max_length = config.max_length.max(16);
        configure_tokenizer(&mut tokenizer, max_length)
            .map_err(|error| OrtTextEmbedError::ModelLoad(format!("tokenizer config: {error}")))?;
        let batch_size = config.batch_size.max(1);
        let input_prefix = if config.prefix_passage {
            TextEmbeddingInputPrefix::Passage
        } else {
            config.input_prefix
        };
        let available_threads = env_usize("PHOENIX_EMBED_INTRA_THREADS").unwrap_or_else(|| {
            thread::available_parallelism()
                .map(|value| value.get().min(8))
                .unwrap_or(1)
        });

        // Tier-3 Sovereign CUDA Engine: when Cuda is selected and a compatible FP16 LastToken
        // EuroBERT graph exists (unless PHOENIX_EMBED_FORCE_ORT=1), load straight onto the GPU
        // with zero ORT overhead and 0%-padding varlen FlashAttention.
        if matches!(
            config.execution_provider,
            OrtExecutionProviderPreference::Cuda
        ) && matches!(config.pooling, TextEmbeddingPooling::LastToken)
            && !env_flag("PHOENIX_EMBED_FORCE_ORT", false)
        {
            if let Ok(fp16_paths) = find_existing_paths(
                &config.model_root,
                &["onnx\\model_fp16.onnx", "model_fp16.onnx"],
            ) {
                let fp16_path = fp16_paths[0].clone();
                match cuda_eurobert::CudaEuroBertEngine::load(&fp16_path) {
                    Ok(engine) => {
                        let token_budget = env_usize("PHOENIX_EMBED_TOKEN_BUDGET").unwrap_or(8192);
                        return Ok(Self {
                            backend: ExecutionBackend::NativeCuda(Box::new(engine)),
                            tokenizer,
                            batch_size,
                            max_length,
                            token_budget,
                            batch_order: config.batch_order,
                            profile: config.profile,
                            input_prefix,
                            pooling: config.pooling,
                            info: OrtTextEmbedderInfo {
                                model_path: fp16_path,
                                batch_size,
                                max_length,
                                intra_threads: available_threads,
                                inter_threads: 1,
                                parallel_execution: false,
                                batch_order: config.batch_order,
                                execution_provider: config.execution_provider,
                            },
                        });
                    }
                    Err(err) => {
                        if env_flag("PHOENIX_EMBED_ORT_EP_STRICT", true)
                            && env_flag("PHOENIX_EMBED_NATIVE_CUDA_ONLY", false)
                        {
                            return Err(err);
                        }
                    }
                }
            }
        }

        let model_paths =
            select_candidate_model_paths(&config.model_root, config.execution_provider)?;
        let mut session_error = String::new();
        let mut session = None;
        let mut selected_model_path = None;
        for model_path in model_paths {
            let loaded = build_session(&model_path, available_threads, config.execution_provider);
            match loaded {
                Ok(loaded) => {
                    session = Some(loaded);
                    selected_model_path = Some(model_path);
                    break;
                }
                Err(error) => {
                    session_error.push_str(&format!("{} -> {error}; ", model_path.display()));
                }
            }
        }
        let session = session
            .ok_or_else(|| OrtTextEmbedError::ModelLoad(format!("session: {session_error}")))?;
        let model_path = selected_model_path.ok_or_else(|| {
            OrtTextEmbedError::ModelLoad("session loaded without a selected model path".to_owned())
        })?;
        let need_token_type_ids = session
            .inputs
            .iter()
            .any(|input| input.name == "token_type_ids");
        let has_sentence_embedding_output = session
            .outputs
            .iter()
            .any(|output| output.name == "sentence_embedding");
        let sentence_embedding_only = if has_sentence_embedding_output
            && env_flag("PHOENIX_EMBED_OUTPUT_SENTENCE_ONLY", true)
        {
            let selector = OutputSelector::no_default().with("sentence_embedding");
            Some(
                RunOptions::new()
                    .map_err(|error| OrtTextEmbedError::ModelLoad(format!("run options: {error}")))?
                    .with_outputs(selector),
            )
        } else {
            None
        };
        let cpu_memory_info = MemoryInfo::new(
            AllocationDevice::CPU,
            0,
            AllocatorType::Arena,
            MemoryType::CPUInput,
        )
        .map_err(|error| OrtTextEmbedError::ModelLoad(format!("memory info: {error}")))?;
        let token_budget = env_usize("PHOENIX_EMBED_TOKEN_BUDGET")
            .unwrap_or_else(|| (batch_size * 256).clamp(512, 4096));
        Ok(Self {
            backend: ExecutionBackend::Ort {
                session,
                cpu_memory_info,
                sentence_embedding_only,
                has_sentence_embedding_output,
                need_token_type_ids,
            },
            tokenizer,
            batch_size,
            max_length,
            token_budget,
            batch_order: config.batch_order,
            profile: config.profile,
            input_prefix,
            pooling: config.pooling,
            info: OrtTextEmbedderInfo {
                model_path,
                batch_size,
                max_length,
                intra_threads: available_threads,
                inter_threads: 1,
                parallel_execution: false,
                batch_order: config.batch_order,
                execution_provider: config.execution_provider,
            },
        })
    }

    pub fn profile(&self) -> TextEmbeddingProfile {
        self.profile
    }

    pub fn info(&self) -> &OrtTextEmbedderInfo {
        &self.info
    }

    pub fn embed_batched<S: AsRef<str>>(
        &self,
        texts: &[S],
        batch_size: usize,
    ) -> Result<Vec<Vec<f32>>, OrtTextEmbedError> {
        Ok(self.embed_batched_flat(texts, batch_size)?.into_rows())
    }

    pub fn embed_batched_flat<S: AsRef<str>>(
        &self,
        texts: &[S],
        batch_size: usize,
    ) -> Result<TextEmbeddingBatch, OrtTextEmbedError> {
        self.embed_batched_flat_profiled(texts, batch_size, self.batch_order)
            .map(|(rows, _)| rows)
    }

    pub fn embed_batched_flat_profiled<S: AsRef<str>>(
        &self,
        texts: &[S],
        batch_size: usize,
        order: EmbeddingBatchOrder,
    ) -> Result<(TextEmbeddingBatch, EmbeddingRunTelemetry), OrtTextEmbedError> {
        let batch_size = batch_size.max(1);
        if texts.is_empty() {
            return Ok((
                TextEmbeddingBatch::with_capacity(0, self.profile.target_dim()),
                EmbeddingRunTelemetry {
                    input_rows: 0,
                    order,
                    ..Default::default()
                },
            ));
        }
        if matches!(
            order,
            EmbeddingBatchOrder::LengthBucketed | EmbeddingBatchOrder::TokenBudgeted
        ) && (texts.len() > batch_size || matches!(order, EmbeddingBatchOrder::TokenBudgeted))
        {
            return self.embed_token_bucketed_flat(texts, batch_size, order);
        }
        let mut rows = TextEmbeddingBatch::with_capacity(texts.len(), self.profile.target_dim());
        let mut telemetry = EmbeddingRunTelemetry {
            input_rows: texts.len(),
            order,
            ..Default::default()
        };
        THREAD_SCRATCH.with(|cell| {
            let mut scratch = cell.borrow_mut();
            for chunk in texts.chunks(batch_size) {
                telemetry.include(self.embed_batch_into(chunk, &mut scratch, &mut rows)?);
            }
            Ok::<_, OrtTextEmbedError>(())
        })?;
        Ok((rows, telemetry))
    }

    /// Single-pass tokenization + exact padding-free batching by identical token count.
    /// Useful for quantization-sensitive models (`EmbeddingGemma`) without double-tokenizing.
    pub fn embed_pad_free_flat<S: AsRef<str>>(
        &self,
        texts: &[S],
        batch_size: usize,
    ) -> Result<(TextEmbeddingBatch, EmbeddingRunTelemetry), OrtTextEmbedError> {
        let batch_size = batch_size.max(1);
        let dims = self.profile.target_dim();
        let mut rows = TextEmbeddingBatch::zeroed(texts.len(), dims);
        let mut telemetry = EmbeddingRunTelemetry {
            input_rows: texts.len(),
            order: EmbeddingBatchOrder::LengthBucketed,
            ..Default::default()
        };
        if texts.is_empty() {
            return Ok((rows, telemetry));
        }
        THREAD_SCRATCH.with(|cell| {
            let mut scratch = cell.borrow_mut();
            let encodings = self.encode_texts(texts, &mut scratch)?;
            let mut order = (0..encodings.len()).collect::<Vec<_>>();
            order.sort_unstable_by_key(|&index| (encodings[index].len(), index));
            let mut batch_rows = TextEmbeddingBatch::with_capacity(batch_size, dims);
            let mut start_idx = 0;
            while start_idx < order.len() {
                let target_len = encodings[order[start_idx]].len();
                let mut end_idx = start_idx + 1;
                while end_idx < order.len()
                    && end_idx - start_idx < batch_size
                    && encodings[order[end_idx]].len() == target_len
                {
                    end_idx += 1;
                }
                let indexes = &order[start_idx..end_idx];
                batch_rows.clear();
                telemetry.include(self.embed_encoding_subset(
                    &encodings,
                    indexes,
                    &mut scratch,
                    &mut batch_rows,
                )?);
                for (batch_row, &output_row) in indexes.iter().enumerate() {
                    let source = batch_rows.row(batch_row).ok_or_else(|| {
                        OrtTextEmbedError::Inference(format!(
                            "missing pad-free embedding row {batch_row}"
                        ))
                    })?;
                    let offset = output_row * dims;
                    rows.values[offset..offset + dims].copy_from_slice(source);
                }
                start_idx = end_idx;
            }
            Ok::<_, OrtTextEmbedError>(())
        })?;
        Ok((rows, telemetry))
    }

    pub fn tokenizer(&self) -> &Tokenizer {
        &self.tokenizer
    }

    pub fn max_length(&self) -> usize {
        self.max_length
    }

    pub fn embed_texts<S: AsRef<str>>(
        &self,
        texts: &[S],
    ) -> Result<Vec<Vec<f32>>, OrtTextEmbedError> {
        self.embed_batched(texts, self.batch_size)
    }

    pub fn embed_texts_flat<S: AsRef<str>>(
        &self,
        texts: &[S],
    ) -> Result<TextEmbeddingBatch, OrtTextEmbedError> {
        self.embed_batched_flat(texts, self.batch_size)
    }

    pub fn embed_slices(&self, texts: &[&str]) -> Result<Vec<Vec<f32>>, OrtTextEmbedError> {
        self.embed_texts(texts)
    }

    pub fn embed_slices_flat(
        &self,
        texts: &[&str],
    ) -> Result<TextEmbeddingBatch, OrtTextEmbedError> {
        self.embed_texts_flat(texts)
    }

    fn encode_texts<S: AsRef<str>>(
        &self,
        texts: &[S],
        scratch: &mut TensorScratch,
    ) -> Result<Vec<Encoding>, OrtTextEmbedError> {
        let prefix = self.input_prefix.text();
        if prefix.is_empty() {
            let mut inputs = Vec::with_capacity(texts.len());
            for text in texts {
                inputs.push(text.as_ref());
            }
            self.tokenizer
                .encode_batch_fast(inputs, true)
                .map_err(|error| OrtTextEmbedError::Inference(format!("encode_batch: {error}")))
        } else {
            let inputs = scratch.fill_prefixed(prefix, texts);
            self.tokenizer
                .encode_batch_fast(inputs, true)
                .map_err(|error| OrtTextEmbedError::Inference(format!("encode_batch: {error}")))
        }
    }

    fn embed_token_bucketed_flat<S: AsRef<str>>(
        &self,
        texts: &[S],
        batch_size: usize,
        batch_order: EmbeddingBatchOrder,
    ) -> Result<(TextEmbeddingBatch, EmbeddingRunTelemetry), OrtTextEmbedError> {
        let dims = self.profile.target_dim();
        let mut rows = TextEmbeddingBatch::zeroed(texts.len(), dims);
        let mut telemetry = EmbeddingRunTelemetry {
            input_rows: texts.len(),
            order: batch_order,
            ..Default::default()
        };

        THREAD_SCRATCH.with(|cell| {
            let mut scratch = cell.borrow_mut();
            let encodings = self.encode_texts(texts, &mut scratch)?;
            let mut order = (0..encodings.len()).collect::<Vec<_>>();
            order.sort_unstable_by_key(|&index| (encodings[index].len(), index));
            let mut batch_rows = TextEmbeddingBatch::with_capacity(batch_size, dims);

            let is_varlen = matches!(self.backend, ExecutionBackend::NativeCuda(_));
            let max_tokens_per_batch = if matches!(batch_order, EmbeddingBatchOrder::TokenBudgeted)
            {
                self.token_budget
            } else {
                usize::MAX
            };
            let max_rows_per_batch = if matches!(batch_order, EmbeddingBatchOrder::TokenBudgeted) {
                if is_varlen {
                    usize::MAX
                } else {
                    (batch_size * 4).max(16)
                }
            } else {
                batch_size
            };

            let mut start = 0usize;
            while start < order.len() {
                let mut end = start + 1;
                if matches!(batch_order, EmbeddingBatchOrder::TokenBudgeted) {
                    let mut running_tokens = encodings[order[start]].len().max(1);
                    while end < order.len() && end - start < max_rows_per_batch {
                        let seq_len = encodings[order[end]].len().max(1);
                        let next_cost = if is_varlen {
                            running_tokens + seq_len
                        } else {
                            (end - start + 1) * seq_len
                        };
                        if next_cost > max_tokens_per_batch {
                            break;
                        }
                        running_tokens += seq_len;
                        end += 1;
                    }
                } else {
                    end = (start + max_rows_per_batch).min(order.len());
                }
                let indexes = &order[start..end];
                batch_rows.clear();
                telemetry.include(self.embed_encoding_subset(
                    &encodings,
                    indexes,
                    &mut scratch,
                    &mut batch_rows,
                )?);
                for (batch_row, &output_row) in indexes.iter().enumerate() {
                    let source = batch_rows.row(batch_row).ok_or_else(|| {
                        OrtTextEmbedError::Inference(format!(
                            "missing length-bucketed embedding row {batch_row}"
                        ))
                    })?;
                    let offset = output_row * dims;
                    rows.values[offset..offset + dims].copy_from_slice(source);
                }
                start = end;
            }
            Ok::<_, OrtTextEmbedError>(())
        })?;
        Ok((rows, telemetry))
    }

    fn embed_batch_into<S: AsRef<str>>(
        &self,
        texts: &[S],
        scratch: &mut TensorScratch,
        rows: &mut TextEmbeddingBatch,
    ) -> Result<BatchTelemetry, OrtTextEmbedError> {
        if texts.is_empty() {
            return Ok(BatchTelemetry::default());
        }
        let encodings = self.encode_texts(texts, scratch)?;
        let indexes: Vec<usize> = (0..encodings.len()).collect();
        self.embed_encoding_subset(&encodings, &indexes, scratch, rows)
    }

    fn embed_encoding_subset(
        &self,
        encodings: &[Encoding],
        indexes: &[usize],
        scratch: &mut TensorScratch,
        rows: &mut TextEmbeddingBatch,
    ) -> Result<BatchTelemetry, OrtTextEmbedError> {
        if indexes.is_empty() {
            return Ok(BatchTelemetry::default());
        }
        let batch_len = indexes.len();
        let mut max_len = 1usize;
        let mut useful_tokens = 0u64;
        let mut useful_attention_cells = 0u64;
        let mut max_sequence_tokens = 0usize;
        for &index in indexes {
            let encoding = &encodings[index];
            let length = encoding.len();
            max_len = max_len.max(length);
            let len_u64 = length as u64;
            useful_tokens += len_u64;
            useful_attention_cells += len_u64.saturating_mul(len_u64);
            max_sequence_tokens = max_sequence_tokens.max(length);
        }
        let mut telemetry = BatchTelemetry {
            useful_tokens,
            padded_tokens: (batch_len * max_len) as u64,
            useful_attention_cells,
            padded_attention_cells: (batch_len as u64)
                .saturating_mul((max_len as u64).saturating_mul(max_len as u64)),
            max_sequence_tokens,
        };

        let (
            session,
            cpu_memory_info,
            sentence_embedding_only,
            has_sentence_embedding_output,
            need_token_type_ids,
        ) = match &self.backend {
            ExecutionBackend::NativeCuda(engine) => {
                // Varlen packed execution eliminates all padding tokens and padding attention cells.
                telemetry.padded_tokens = telemetry.useful_tokens;
                telemetry.padded_attention_cells = telemetry.useful_attention_cells;
                engine.run_packed_encodings(encodings, indexes, self.profile, &mut rows.values)?;
                rows.rows += batch_len;
                return Ok(telemetry);
            }
            ExecutionBackend::Ort {
                session,
                cpu_memory_info,
                sentence_embedding_only,
                has_sentence_embedding_output,
                need_token_type_ids,
            } => (
                session,
                cpu_memory_info,
                sentence_embedding_only,
                *has_sentence_embedding_output,
                *need_token_type_ids,
            ),
        };

        let flat_len = batch_len * max_len;
        scratch.prepare(flat_len, need_token_type_ids);
        for (row, &index) in indexes.iter().enumerate() {
            let encoding = &encodings[index];
            let offset = row * max_len;
            let row_len = encoding.len();
            copy_ids(
                &mut scratch.input_ids[offset..offset + row_len],
                encoding.get_ids(),
            );
            // Since the tokenizer runs unpadded, all returned tokens are real tokens (`1`),
            // and trailing elements up to `max_len` are already zeroed by `scratch.prepare`.
            scratch.attention_mask[offset..offset + row_len].fill(1);
            if need_token_type_ids {
                copy_ids(
                    &mut scratch.token_type_ids[offset..offset + row_len],
                    encoding.get_type_ids(),
                );
            }
        }

        let shape = [batch_len as i64, max_len as i64];
        let input_ids =
            tensor_ref_from_buffer(cpu_memory_info, &mut scratch.input_ids, shape, "input_ids")?;
        let attention_mask = tensor_ref_from_buffer(
            cpu_memory_info,
            &mut scratch.attention_mask,
            shape,
            "attention_mask",
        )?;
        let outputs = match (need_token_type_ids, sentence_embedding_only) {
            (true, Some(options)) => {
                let token_type_ids = tensor_ref_from_buffer(
                    cpu_memory_info,
                    &mut scratch.token_type_ids,
                    shape,
                    "token_type_ids",
                )?;
                session
                    .run_with_options(
                        [
                            SessionInputValue::from(input_ids),
                            SessionInputValue::from(attention_mask),
                            SessionInputValue::from(token_type_ids),
                        ],
                        options,
                    )
                    .map_err(|error| OrtTextEmbedError::Inference(format!("run: {error}")))?
            }
            (true, None) => {
                let token_type_ids = tensor_ref_from_buffer(
                    cpu_memory_info,
                    &mut scratch.token_type_ids,
                    shape,
                    "token_type_ids",
                )?;
                session
                    .run([
                        SessionInputValue::from(input_ids),
                        SessionInputValue::from(attention_mask),
                        SessionInputValue::from(token_type_ids),
                    ])
                    .map_err(|error| OrtTextEmbedError::Inference(format!("run: {error}")))?
            }
            (false, Some(options)) => session
                .run_with_options(
                    [
                        SessionInputValue::from(input_ids),
                        SessionInputValue::from(attention_mask),
                    ],
                    options,
                )
                .map_err(|error| OrtTextEmbedError::Inference(format!("run: {error}")))?,
            (false, None) => session
                .run([
                    SessionInputValue::from(input_ids),
                    SessionInputValue::from(attention_mask),
                ])
                .map_err(|error| OrtTextEmbedError::Inference(format!("run: {error}")))?,
        };

        if has_sentence_embedding_output {
            if let Some(sentence_embedding) = outputs.get("sentence_embedding") {
                let tensor = sentence_embedding
                    .try_extract_tensor::<f32>()
                    .map_err(|error| {
                        OrtTextEmbedError::Inference(format!("extract sentence_embedding: {error}"))
                    })?;
                let view = tensor.view();
                let shape = view.shape();
                if shape.len() != 2 || shape[0] != batch_len {
                    return Err(OrtTextEmbedError::Inference(format!(
                        "expected 2D sentence_embedding for {batch_len} rows, got shape {shape:?}"
                    )));
                }
                let hidden_dim = shape[1];
                let values = view.as_slice().ok_or_else(|| {
                    OrtTextEmbedError::Inference("sentence_embedding was non-contiguous".to_owned())
                })?;
                for row in 0..batch_len {
                    let start = row * hidden_dim;
                    self.profile
                        .project_into(&values[start..start + hidden_dim], &mut rows.values)?;
                    rows.rows += 1;
                }
                return Ok(telemetry);
            }
        }

        let hidden_output = outputs
            .get("last_hidden_state")
            .unwrap_or_else(|| &outputs[0]);
        let hidden = hidden_output
            .try_extract_tensor::<f32>()
            .map_err(|error| OrtTextEmbedError::Inference(format!("extract: {error}")))?;
        let view = hidden.view();
        let shape = view.shape();
        if shape.len() != 3 {
            return Err(OrtTextEmbedError::Inference(format!(
                "expected 3D hidden state, got shape {shape:?}"
            )));
        }
        let hidden_dim = shape[2];
        let values = view.as_slice().ok_or_else(|| {
            OrtTextEmbedError::Inference("hidden state was non-contiguous".to_owned())
        })?;

        for row in 0..batch_len {
            match self.pooling {
                TextEmbeddingPooling::Cls => {
                    let start = row * max_len * hidden_dim;
                    self.profile
                        .project_into(&values[start..start + hidden_dim], &mut rows.values)?;
                }
                TextEmbeddingPooling::Mean => {
                    let attention = &scratch.attention_mask[row * max_len..][..max_len];
                    mean_pool_row(
                        values,
                        row,
                        max_len,
                        hidden_dim,
                        attention,
                        &mut scratch.pooled,
                    );
                    self.profile
                        .project_into(&scratch.pooled, &mut rows.values)?;
                }
                TextEmbeddingPooling::LastToken => {
                    let token_index =
                        last_non_padding_index(&scratch.attention_mask[row * max_len..][..max_len]);
                    let start = (row * max_len + token_index) * hidden_dim;
                    self.profile
                        .project_into(&values[start..start + hidden_dim], &mut rows.values)?;
                }
            }
            rows.rows += 1;
        }
        Ok(telemetry)
    }
}

#[cfg(test)]
fn length_bucket_order<S: AsRef<str>>(texts: &[S]) -> Vec<usize> {
    let mut order = (0..texts.len()).collect::<Vec<_>>();
    order.sort_unstable_by_key(|&index| (texts[index].as_ref().len(), index));
    order
}

fn select_candidate_model_paths(
    root: &Path,
    provider: OrtExecutionProviderPreference,
) -> Result<Vec<PathBuf>, OrtTextEmbedError> {
    if let Ok(explicit) = env::var("PHOENIX_EMBED_MODEL_VARIANT") {
        let trimmed = explicit.trim();
        if !trimmed.is_empty() {
            let lower = trimmed.to_ascii_lowercase();
            let candidates: &[&str] = match lower.as_str() {
                "q4f16" => &["onnx\\model_q4f16.onnx", "model_q4f16.onnx"],
                "q4" => &["onnx\\model_q4.onnx", "model_q4.onnx"],
                "quantized" | "q8" | "int8" => {
                    &["onnx\\model_quantized.onnx", "model_quantized.onnx"]
                }
                "fp16" | "f16" => &["onnx\\model_fp16.onnx", "model_fp16.onnx"],
                "fp32" | "f32" | "model" => &["onnx\\model.onnx", "model.onnx"],
                _ => &[trimmed],
            };
            return find_existing_paths(root, candidates);
        }
    }
    let candidates = match provider {
        OrtExecutionProviderPreference::DirectMl | OrtExecutionProviderPreference::Cuda => &[
            "onnx\\model_fp16.onnx",
            "onnx\\model_q4f16.onnx",
            "onnx\\model_quantized.onnx",
            "onnx\\model_q4.onnx",
            "onnx\\model.onnx",
            "model.onnx",
        ][..],
        OrtExecutionProviderPreference::Cpu => &[
            "onnx\\model_q4f16.onnx",
            "onnx\\model_q4.onnx",
            "onnx\\model_quantized.onnx",
            "onnx\\model_fp16.onnx",
            "onnx\\model.onnx",
            "model.onnx",
        ][..],
    };
    find_existing_paths(root, candidates)
}

fn env_usize(name: &str) -> Option<usize> {
    env::var(name)
        .ok()
        .and_then(|v| v.trim().parse::<usize>().ok())
        .filter(|&n| n > 0)
}

fn build_session(
    model_path: &Path,
    available_threads: usize,
    provider: OrtExecutionProviderPreference,
) -> Result<Session, ort::Error> {
    let mut builder = Session::builder()?
        .with_optimization_level(GraphOptimizationLevel::Level3)?
        .with_parallel_execution(false)?
        .with_inter_threads(1)?
        .with_intra_threads(available_threads)?;
    if matches!(provider, OrtExecutionProviderPreference::DirectMl) {
        builder = builder.with_memory_pattern(false)?;
    }
    builder = apply_execution_provider_preference(builder, provider)?;
    builder.commit_from_file(model_path)
}

fn apply_execution_provider_preference(
    builder: SessionBuilder,
    provider: OrtExecutionProviderPreference,
) -> Result<SessionBuilder, ort::Error> {
    let strict = env_flag("PHOENIX_EMBED_ORT_EP_STRICT", true);
    let provider = match provider {
        OrtExecutionProviderPreference::Cpu => return Ok(builder),
        OrtExecutionProviderPreference::DirectMl => DirectMLExecutionProvider::default().build(),
        OrtExecutionProviderPreference::Cuda => CUDAExecutionProvider::default().build(),
    };
    let provider = if strict {
        provider.error_on_failure()
    } else {
        provider.fail_silently()
    };
    builder.with_execution_providers([provider])
}

fn env_flag(name: &str, default: bool) -> bool {
    env::var(name)
        .ok()
        .map(|value| {
            matches!(
                value.trim(),
                "1" | "true" | "TRUE" | "yes" | "YES" | "on" | "ON"
            )
        })
        .unwrap_or(default)
}

fn mean_pool_row(
    values: &[f32],
    row: usize,
    max_len: usize,
    hidden_dim: usize,
    attention: &[i64],
    out: &mut Vec<f32>,
) {
    out.clear();
    out.resize(hidden_dim, 0.0);
    let mut count = 0usize;
    for token_index in 0..max_len {
        if attention.get(token_index).copied().unwrap_or_default() == 0 {
            continue;
        }
        let start = (row * max_len + token_index) * hidden_dim;
        for dim in 0..hidden_dim {
            out[dim] += values[start + dim];
        }
        count += 1;
    }
    let denom = count.max(1) as f32;
    for value in out.iter_mut() {
        *value /= denom;
    }
}

pub fn default_embedding_model_root() -> PathBuf {
    workspace_root()
        .join("rust-native")
        .join("phoenix-hnsw-smoke")
        .join("models")
        .join("snowflake-arctic-embed-xs")
}

pub fn workspace_root() -> PathBuf {
    Path::new(env!("CARGO_MANIFEST_DIR"))
        .ancestors()
        .nth(4)
        .expect("workspace root")
        .to_path_buf()
}

pub fn default_ort_dylib_path(workspace_root: &Path) -> Option<PathBuf> {
    [
        workspace_root
            .join("node_modules")
            .join("@huggingface")
            .join("transformers")
            .join("node_modules")
            .join("onnxruntime-node")
            .join("bin")
            .join("napi-v6")
            .join("win32")
            .join("x64")
            .join("onnxruntime.dll"),
        workspace_root
            .join("node_modules")
            .join("onnxruntime-node")
            .join("bin")
            .join("napi-v3")
            .join("win32")
            .join("x64")
            .join("onnxruntime.dll"),
    ]
    .into_iter()
    .find(|path| path.exists())
}

fn find_existing_path(root: &Path, candidates: &[&str]) -> Result<PathBuf, OrtTextEmbedError> {
    find_existing_paths(root, candidates)?
        .into_iter()
        .next()
        .ok_or_else(|| {
            OrtTextEmbedError::ModelLoad(format!("missing required asset under {}", root.display()))
        })
}

fn find_existing_paths(
    root: &Path,
    candidates: &[&str],
) -> Result<Vec<PathBuf>, OrtTextEmbedError> {
    let mut paths = Vec::new();
    for candidate in candidates {
        let path = root.join(candidate);
        if path.exists() {
            paths.push(path);
        }
    }
    if paths.is_empty() {
        Err(OrtTextEmbedError::ModelLoad(format!(
            "missing required asset under {}",
            root.display()
        )))
    } else {
        Ok(paths)
    }
}

fn normalize_embedding_into(values: &[f32], out: &mut Vec<f32>) {
    let mut acc = f32x8::ZERO;
    let chunks = values.chunks_exact(8);
    let rem = chunks.remainder();
    for chunk in chunks {
        let v = f32x8::new([
            chunk[0], chunk[1], chunk[2], chunk[3], chunk[4], chunk[5], chunk[6], chunk[7],
        ]);
        acc += v * v;
    }
    let arr = acc.to_array();
    let mut sum_sq = arr.iter().sum::<f32>();
    for &value in rem {
        sum_sq += value * value;
    }
    let inv_norm = 1.0f32 / sum_sq.sqrt().max(1e-12);
    let old_len = out.len();
    out.resize(old_len + values.len(), 0.0);
    let dst = &mut out[old_len..];
    let inv_vec = f32x8::splat(inv_norm);
    let mut i = 0usize;
    while i + 8 <= values.len() {
        let v = f32x8::new([
            values[i],
            values[i + 1],
            values[i + 2],
            values[i + 3],
            values[i + 4],
            values[i + 5],
            values[i + 6],
            values[i + 7],
        ]);
        let scaled = (v * inv_vec).to_array();
        dst[i..i + 8].copy_from_slice(&scaled);
        i += 8;
    }
    while i < values.len() {
        dst[i] = values[i] * inv_norm;
        i += 1;
    }
}

fn configure_tokenizer(
    tokenizer: &mut Tokenizer,
    max_length: usize,
) -> Result<(), tokenizers::Error> {
    tokenizer.with_padding(None);
    tokenizer.with_truncation(Some(TruncationParams {
        max_length,
        strategy: TruncationStrategy::LongestFirst,
        stride: 0,
        direction: TruncationDirection::Right,
    }))?;
    Ok(())
}

fn copy_ids(target: &mut [i64], values: &[u32]) {
    for (slot, value) in target.iter_mut().zip(values.iter()) {
        *slot = i64::from(*value);
    }
}

fn last_non_padding_index(attention_mask: &[i64]) -> usize {
    attention_mask
        .iter()
        .rposition(|value| *value != 0)
        .unwrap_or(0)
}

fn tensor_ref_from_buffer<'a>(
    memory_info: &MemoryInfo,
    buffer: &'a mut Vec<i64>,
    shape: [i64; 2],
    label: &str,
) -> Result<TensorRefMut<'a, i64>, OrtTextEmbedError> {
    unsafe {
        TensorRefMut::from_raw(
            memory_info.clone(),
            buffer.as_mut_ptr().cast(),
            Vec::from(shape),
        )
        .map_err(|error| OrtTextEmbedError::Inference(format!("{label}: {error}")))
    }
}
