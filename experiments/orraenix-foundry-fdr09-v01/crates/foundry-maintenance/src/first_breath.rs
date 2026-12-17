use std::collections::{BTreeMap, VecDeque};

use foundry_contract::Digest;
use foundry_first_breath::{
    EmbeddingArm, EmbeddingUnitInput, FirstBreathError, PREPROC_VERSION, PlugClient, VectorCache,
    DEFAULT_PLUG_PIPE, build_representation, quantize_tq4, score_tq4_dot, vector_cache_key,
};
use hashbrown::HashMap;
use serde::{Deserialize, Serialize};

pub trait EmbedBackend {
    fn backend_name(&self) -> &'static str;
    fn dimension(&self) -> u32;
    fn config_sha256(&self) -> &str;
    fn space_id_hex(&self) -> &str;
    fn is_online(&self) -> bool;
    fn embed_batch(&mut self, texts: &[&str]) -> Result<Vec<Vec<f32>>, FirstBreathError>;
    fn embed_query(&mut self, query: &str) -> Result<Vec<f32>, FirstBreathError>;
}

/// Wrapper around the real `PlugClient` Windows named-pipe backend.
pub struct LivePlugBackend {
    pub client: PlugClient,
    pub online: bool,
}

impl LivePlugBackend {
    pub fn connect_default() -> Result<Self, FirstBreathError> {
        let client = PlugClient::connect(DEFAULT_PLUG_PIPE, 256, 2_000)?;
        Ok(Self {
            client,
            online: true,
        })
    }
}

impl EmbedBackend for LivePlugBackend {
    fn backend_name(&self) -> &'static str {
        "live_plug_named_pipe"
    }
    fn dimension(&self) -> u32 {
        self.client.passport.dimension
    }
    fn config_sha256(&self) -> &str {
        &self.client.passport.configuration_sha256
    }
    fn space_id_hex(&self) -> &str {
        &self.client.space_id_hex
    }
    fn is_online(&self) -> bool {
        self.online
    }
    fn embed_batch(&mut self, texts: &[&str]) -> Result<Vec<Vec<f32>>, FirstBreathError> {
        match self.client.embed_documents(texts) {
            Ok(v) => {
                self.online = true;
                Ok(v)
            }
            Err(e) => {
                self.online = false;
                Err(e)
            }
        }
    }
    fn embed_query(&mut self, query: &str) -> Result<Vec<f32>, FirstBreathError> {
        match self.client.embed_query(query) {
            Ok(v) => {
                self.online = true;
                Ok(v)
            }
            Err(e) => {
                self.online = false;
                Err(e)
            }
        }
    }
}

/// Deterministic offline/synthetic E1 backend used when the GPU daemon is unavailable or under fault-injection tests.
pub struct DeterministicEmbedBackend {
    pub dim: u32,
    pub config_sha: String,
    pub space_hex: String,
    pub online: bool,
    pub calls: u64,
    pub encoded_items: u64,
}

impl DeterministicEmbedBackend {
    pub fn new(dim: u32, online: bool) -> Self {
        Self {
            dim,
            config_sha: format!("synthetic-e1-cfg-d{dim}-v1"),
            space_hex: format!("synthetic-e1-space-d{dim}"),
            online,
            calls: 0,
            encoded_items: 0,
        }
    }

    fn deterministic_vector(&self, text: &str) -> Vec<f32> {
        let d = self.dim as usize;
        let mut vec = vec![0.0f32; d];
        for tok in text.split(|c: char| !c.is_alphanumeric() && c != '_').filter(|s| s.len() >= 2) {
            let low = tok.to_ascii_lowercase();
            let h = blake3::hash(low.as_bytes());
            let b = h.as_bytes();
            let idx = (u16::from_le_bytes([b[0], b[1]]) as usize) % d;
            let sign = if b[2] & 1 == 0 { 1.0f32 } else { -1.0f32 };
            vec[idx] += sign;
        }
        let norm: f32 = vec.iter().map(|v| v * v).sum::<f32>().sqrt();
        if norm > 1e-9 {
            for v in &mut vec {
                *v /= norm;
            }
        }
        vec
    }
}

impl EmbedBackend for DeterministicEmbedBackend {
    fn backend_name(&self) -> &'static str {
        if self.online {
            "deterministic_fallback_online"
        } else {
            "deterministic_fallback_offline"
        }
    }
    fn dimension(&self) -> u32 {
        self.dim
    }
    fn config_sha256(&self) -> &str {
        &self.config_sha
    }
    fn space_id_hex(&self) -> &str {
        &self.space_hex
    }
    fn is_online(&self) -> bool {
        self.online
    }
    fn embed_batch(&mut self, texts: &[&str]) -> Result<Vec<Vec<f32>>, FirstBreathError> {
        if !self.online {
            return Err(FirstBreathError::Plug("daemon offline (injected or unreachable)".into()));
        }
        self.calls += 1;
        self.encoded_items += texts.len() as u64;
        Ok(texts.iter().map(|t| self.deterministic_vector(t)).collect())
    }
    fn embed_query(&mut self, query: &str) -> Result<Vec<f32>, FirstBreathError> {
        if !self.online {
            return Err(FirstBreathError::Plug("daemon offline (injected or unreachable)".into()));
        }
        self.calls += 1;
        Ok(self.deterministic_vector(query))
    }
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct CachedE1Entry {
    pub doc_id: u32,
    pub file_path: String,
    pub cache_key: Digest,
    pub tq4: Vec<u8>,
    pub tq4_scale: f32,
}

#[derive(Clone, Debug, Default, Serialize, Deserialize)]
pub struct FirstBreathMaintenanceStats {
    pub generation: u64,
    pub active_entries: usize,
    pub cache_hits: u64,
    pub new_embedding_calls: u64,
    pub newly_embedded_units: u64,
    pub pending_offline_queue: usize,
    pub degraded_semantic_coverage: bool,
    pub preproc_version: String,
}

#[derive(Clone, Debug)]
pub struct E1SearchHit {
    pub doc_id: u32,
    pub score: f64,
}

/// Content-addressed E1 representation cache and GPU daemon coordinator (Camp 09-05).
/// Guarantees ZERO new embedding calls for whitespace edits, body-only edits that preserve
/// signature + docstring (`E1SigAndDoc`), duplicate content copies, or restarts.
pub struct FirstBreathMaintainer {
    generation: u64,
    arm: EmbeddingArm,
    cache: VectorCache,
    active_by_file: BTreeMap<String, Vec<CachedE1Entry>>,
    in_memory_vectors: HashMap<Digest, (Vec<u8>, f32)>,
    pending_queue: VecDeque<(String, EmbeddingUnitInput, Digest, String)>,
    pending_dedup: HashMap<Digest, usize>,
    cache_hits: u64,
    new_embedding_calls: u64,
    newly_embedded_units: u64,
    degraded_semantic_coverage: bool,
}

impl FirstBreathMaintainer {
    pub fn open(cache_db_path: &std::path::Path) -> Result<Self, FirstBreathError> {
        let cache = VectorCache::open(cache_db_path)?;
        Ok(Self {
            generation: 0,
            arm: EmbeddingArm::E1SigAndDoc,
            cache,
            active_by_file: BTreeMap::new(),
            in_memory_vectors: HashMap::new(),
            pending_queue: VecDeque::new(),
            pending_dedup: HashMap::new(),
            cache_hits: 0,
            new_embedding_calls: 0,
            newly_embedded_units: 0,
            degraded_semantic_coverage: false,
        })
    }

    pub fn upsert_file_units(
        &mut self,
        file_path: &str,
        units: &[EmbeddingUnitInput],
        backend: &mut dyn EmbedBackend,
    ) -> Result<usize, FirstBreathError> {
        if units.is_empty() {
            self.active_by_file.remove(file_path);
            self.generation += 1;
            return Ok(0);
        }

        let dim = backend.dimension();
        let cfg_sha = backend.config_sha256().to_owned();
        let space_hex = backend.space_id_hex().to_owned();

        let mut prepared = Vec::with_capacity(units.len());
        let mut misses: Vec<(usize, Digest, String, EmbeddingUnitInput)> = Vec::new();
        let mut resolved: Vec<Option<CachedE1Entry>> = vec![None; units.len()];

        for (idx, u) in units.iter().enumerate() {
            let (e1_text, _) = build_representation(self.arm, u);
            let key = vector_cache_key(&e1_text, &cfg_sha, &space_hex, dim, self.arm, "document");
            prepared.push((idx, key, e1_text));

            if let Some((tq4, scale)) = self.in_memory_vectors.get(&key) {
                self.cache_hits += 1;
                resolved[idx] = Some(CachedE1Entry {
                    doc_id: u.doc_id,
                    file_path: file_path.to_owned(),
                    cache_key: key,
                    tq4: tq4.clone(),
                    tq4_scale: *scale,
                });
            } else if let Some((tq4, scale, _fvec)) = self.cache.get(&key)? {
                self.cache_hits += 1;
                self.in_memory_vectors.insert(key, (tq4.clone(), scale));
                resolved[idx] = Some(CachedE1Entry {
                    doc_id: u.doc_id,
                    file_path: file_path.to_owned(),
                    cache_key: key,
                    tq4,
                    tq4_scale: scale,
                });
            } else {
                let text = prepared[idx].2.clone();
                misses.push((idx, key, text, u.clone()));
            }
        }

        // Deduplicate misses within the same batch
        let mut unique_misses: Vec<(Digest, String)> = Vec::new();
        let mut seen_miss = hashbrown::HashSet::new();
        for (_idx, key, text, _u) in &misses {
            if seen_miss.insert(*key) && !self.in_memory_vectors.contains_key(key) {
                unique_misses.push((*key, text.clone()));
            }
        }

        let mut embedded_now = 0usize;
        if !unique_misses.is_empty() {
            if backend.is_online() {
                let text_refs: Vec<&str> = unique_misses.iter().map(|(_, t)| t.as_str()).collect();
                match backend.embed_batch(&text_refs) {
                    Ok(vecs) => {
                        self.new_embedding_calls += 1;
                        self.newly_embedded_units += vecs.len() as u64;
                        self.degraded_semantic_coverage = false;
                        embedded_now = vecs.len();
                        for ((key, _), vec) in unique_misses.into_iter().zip(vecs.into_iter()) {
                            let (tq4, sc) = self.cache.put(&key, dim, &vec)?;
                            self.in_memory_vectors.insert(key, (tq4, sc));
                        }
                    }
                    Err(_) => {
                        self.degraded_semantic_coverage = true;
                        for (idx, key, text, u) in &misses {
                            if !self.pending_dedup.contains_key(key) {
                                self.pending_dedup.insert(*key, *idx);
                                self.pending_queue.push_back((
                                    file_path.to_owned(),
                                    u.clone(),
                                    *key,
                                    text.clone(),
                                ));
                            }
                        }
                    }
                }
            } else {
                self.degraded_semantic_coverage = true;
                for (idx, key, text, u) in &misses {
                    if !self.pending_dedup.contains_key(key) {
                        self.pending_dedup.insert(*key, *idx);
                        self.pending_queue.push_back((
                            file_path.to_owned(),
                            u.clone(),
                            *key,
                            text.clone(),
                        ));
                    }
                }
            }
        }

        let mut final_entries = Vec::new();
        for (idx, u) in units.iter().enumerate() {
            if let Some(entry) = resolved[idx].take() {
                final_entries.push(entry);
            } else {
                let key = prepared[idx].1;
                if let Some((tq4, scale)) = self.in_memory_vectors.get(&key) {
                    final_entries.push(CachedE1Entry {
                        doc_id: u.doc_id,
                        file_path: file_path.to_owned(),
                        cache_key: key,
                        tq4: tq4.clone(),
                        tq4_scale: *scale,
                    });
                }
            }
        }
        self.active_by_file.insert(file_path.to_owned(), final_entries);
        self.generation += 1;
        Ok(embedded_now)
    }

    /// Drains deferred offline E1 embedding items in bounded coalesced batches when daemon recovers.
    pub fn flush_pending_queue(
        &mut self,
        backend: &mut dyn EmbedBackend,
        max_batch: usize,
    ) -> Result<usize, FirstBreathError> {
        if self.pending_queue.is_empty() || !backend.is_online() {
            return Ok(0);
        }
        let dim = backend.dimension();
        let mut batch = Vec::with_capacity(max_batch.min(self.pending_queue.len()));
        while batch.len() < max_batch {
            if let Some(item) = self.pending_queue.pop_front() {
                self.pending_dedup.remove(&item.2);
                if !self.in_memory_vectors.contains_key(&item.2) {
                    batch.push(item);
                }
            } else {
                break;
            }
        }
        if batch.is_empty() {
            self.degraded_semantic_coverage = !self.pending_queue.is_empty();
            return Ok(0);
        }
        let text_refs: Vec<&str> = batch.iter().map(|x| x.3.as_str()).collect();
        match backend.embed_batch(&text_refs) {
            Ok(vecs) => {
                self.new_embedding_calls += 1;
                self.newly_embedded_units += vecs.len() as u64;
                let count = vecs.len();
                for ((fpath, u, key, _), vec) in batch.into_iter().zip(vecs.into_iter()) {
                    let (tq4, scale) = self.cache.put(&key, dim, &vec)?;
                    self.in_memory_vectors.insert(key, (tq4.clone(), scale));
                    self.active_by_file.entry(fpath.clone()).or_default().push(CachedE1Entry {
                        doc_id: u.doc_id,
                        file_path: fpath,
                        cache_key: key,
                        tq4,
                        tq4_scale: scale,
                    });
                }
                self.degraded_semantic_coverage = !self.pending_queue.is_empty();
                self.generation += 1;
                Ok(count)
            }
            Err(e) => {
                self.degraded_semantic_coverage = true;
                for item in batch.into_iter().rev() {
                    self.pending_dedup.insert(item.2, 1);
                    self.pending_queue.push_front(item);
                }
                Err(e)
            }
        }
    }

    pub fn search_with_query_vec(&self, q_vec: &[f32], limit: usize) -> Vec<E1SearchHit> {
        let _ = quantize_tq4(q_vec);
        let mut scored: Vec<E1SearchHit> = Vec::new();
        for list in self.active_by_file.values() {
            for entry in list {
                let sc = score_tq4_dot(q_vec, &entry.tq4, entry.tq4_scale) as f64;
                scored.push(E1SearchHit {
                    doc_id: entry.doc_id,
                    score: sc,
                });
            }
        }
        scored.sort_by(|a, b| b.score.total_cmp(&a.score).then_with(|| a.doc_id.cmp(&b.doc_id)));
        scored.truncate(limit.max(1));
        scored
    }

    pub fn active_cache_keys(&self) -> Vec<(String, u32, Digest)> {
        let mut out = Vec::new();
        for (fp, list) in &self.active_by_file {
            for e in list {
                out.push((fp.clone(), e.doc_id, e.cache_key));
            }
        }
        out
    }

    pub fn generation(&self) -> u64 {
        self.generation
    }

    pub fn stats(&self) -> FirstBreathMaintenanceStats {
        let active_entries: usize = self.active_by_file.values().map(Vec::len).sum();
        FirstBreathMaintenanceStats {
            generation: self.generation,
            active_entries,
            cache_hits: self.cache_hits,
            new_embedding_calls: self.new_embedding_calls,
            newly_embedded_units: self.newly_embedded_units,
            pending_offline_queue: self.pending_queue.len(),
            degraded_semantic_coverage: self.degraded_semantic_coverage,
            preproc_version: PREPROC_VERSION.to_owned(),
        }
    }
}
