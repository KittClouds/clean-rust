use std::fs::{self, OpenOptions};
use std::io::{Read, Write};
use std::path::Path;
use std::sync::Mutex;
use std::time::{Duration, Instant};

use foundry_contract::Digest;
use foundry_genesis::tokenize_code;
use foundry_syntax::{LanguageId, SymbolKind};
use hashbrown::HashMap;
use phoenix_embed_wire::{
    Dim, HEADER_LEN, HealthReply, MAX_BATCH_ITEMS, MAX_TEXT_BYTES, PROTOCOL_VERSION, Reply,
    ReplyShape, Request, Role, SpaceId, decode_reply, encode_request,
};
use rayon::prelude::*;
use rusqlite::{Connection, OptionalExtension, params};
use serde::{Deserialize, Serialize};
use thiserror::Error;

pub const DEFAULT_PLUG_PIPE: &str = "orraenix-r03-first-breath-v01";
pub const SPACE_DOMAIN: &[u8] = b"memory-ascent-vector/numerical-space/v1";
pub const PREPROC_VERSION: &str = "foundry-struct-chunk-v1";

#[derive(Debug, Error)]
pub enum FirstBreathError {
    #[error("plug error: {0}")]
    Plug(String),
    #[error("storage error: {0}")]
    Storage(String),
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub enum EmbeddingArm {
    E0RawSource,
    E1SigAndDoc,
    E2SigDocAndSource,
    E3EnclosingContextAndSource,
    E4IdentifierExpandedContext,
    E5SplitDeclAndImpl,
}

impl EmbeddingArm {
    pub fn as_str(self) -> &'static str {
        match self {
            Self::E0RawSource => "E0_raw_source",
            Self::E1SigAndDoc => "E1_sig_and_doc",
            Self::E2SigDocAndSource => "E2_sig_doc_source",
            Self::E3EnclosingContextAndSource => "E3_context_source",
            Self::E4IdentifierExpandedContext => "E4_identifier_expanded",
            Self::E5SplitDeclAndImpl => "E5_split_decl_impl",
        }
    }
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct EmbeddingUnitInput {
    pub doc_id: u32,
    pub language: LanguageId,
    pub kind: SymbolKind,
    pub file_path: String,
    pub qualified_name: String,
    pub symbol_name: String,
    pub container: String,
    pub signature: String,
    pub documentation: String,
    pub source_body: String,
}

pub fn build_representation(arm: EmbeddingArm, unit: &EmbeddingUnitInput) -> (String, Option<String>) {
    match arm {
        EmbeddingArm::E0RawSource => (unit.source_body.clone(), None),
        EmbeddingArm::E1SigAndDoc => (
            format!(
                "{} {} :: {}\n{}\n{}",
                unit.language.as_str(),
                unit.kind.as_str(),
                unit.qualified_name,
                unit.signature,
                unit.documentation
            ),
            None,
        ),
        EmbeddingArm::E2SigDocAndSource => (
            format!(
                "{}\n{}\n{}",
                unit.signature, unit.documentation, unit.source_body
            ),
            None,
        ),
        EmbeddingArm::E3EnclosingContextAndSource => (
            format!(
                "Language: {}\nFile: {}\nContainer: {}\nSymbol: {} ({})\nDocumentation:\n{}\nSignature:\n{}\nSource:\n{}",
                unit.language.as_str(),
                unit.file_path,
                unit.container,
                unit.qualified_name,
                unit.kind.as_str(),
                unit.documentation,
                unit.signature,
                unit.source_body
            ),
            None,
        ),
        EmbeddingArm::E4IdentifierExpandedContext => {
            let expanded = tokenize_code(&format!(
                "{} {} {}",
                unit.qualified_name, unit.signature, unit.file_path
            ))
            .join(" ");
            (
                format!(
                    "Language: {}\nConcepts: {}\nFile: {}\nContainer: {}\nSymbol: {}\nDocumentation:\n{}\nSignature:\n{}\nSource:\n{}",
                    unit.language.as_str(),
                    expanded,
                    unit.file_path,
                    unit.container,
                    unit.qualified_name,
                    unit.documentation,
                    unit.signature,
                    unit.source_body
                ),
                None,
            )
        }
        EmbeddingArm::E5SplitDeclAndImpl => {
            let decl = format!(
                "Language: {} | File: {} | Container: {} | Symbol: {}\n{}\n{}",
                unit.language.as_str(),
                unit.file_path,
                unit.container,
                unit.qualified_name,
                unit.signature,
                unit.documentation
            );
            (decl, Some(unit.source_body.clone()))
        }
    }
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct PlugPassport {
    pub producer_id: String,
    pub configuration_sha256: String,
    pub dimension: u32,
    pub metric: String,
    pub normalization: String,
    pub role: String,
}

pub struct PlugClient {
    pipe_path: String,
    dim: Dim,
    pub space_id: SpaceId,
    pub space_id_hex: String,
    pub ep_kind: String,
    pub passport: PlugPassport,
    pub passport_json: String,
    next_id: u64,
}

impl PlugClient {
    pub fn connect(pipe_name: &str, dim_num: u32, timeout_ms: u64) -> Result<Self, FirstBreathError> {
        let dim = Dim::from_u32(dim_num)
            .map_err(|_| FirstBreathError::Plug(format!("unsupported dim {dim_num}")))?;
        let pipe_path = format!(r"\\.\pipe\{pipe_name}");
        let mut conn = open_pipe_with_timeout(&pipe_path, Duration::from_millis(timeout_ms))?;
        let reply = call_pipe(
            &mut conn,
            1,
            &Request::Handshake {
                protocol_version: PROTOCOL_VERSION,
            },
            ReplyShape { dim, count: 1 },
        )?;
        let Reply::Handshake(hs) = reply else {
            return Err(FirstBreathError::Plug("unexpected non-handshake reply".into()));
        };
        if compute_space_id(&hs.passport) != hs.space_id.0 {
            return Err(FirstBreathError::Plug("space_id passport verification failed".into()));
        }
        let passport: PlugPassport = serde_json::from_str(&hs.passport)
            .map_err(|e| FirstBreathError::Plug(format!("invalid passport JSON: {e}")))?;
        Ok(Self {
            pipe_path,
            dim,
            space_id: hs.space_id,
            space_id_hex: to_hex(&hs.space_id.0),
            ep_kind: hs.ep_kind,
            passport,
            passport_json: hs.passport,
            next_id: 2,
        })
    }

    pub fn health(&mut self) -> Result<HealthReply, FirstBreathError> {
        let mut conn = open_pipe_with_timeout(&self.pipe_path, Duration::from_millis(500))?;
        let id = self.next_id;
        self.next_id += 1;
        match call_pipe(
            &mut conn,
            id,
            &Request::Health,
            ReplyShape {
                dim: self.dim,
                count: 1,
            },
        )? {
            Reply::Health(h) => Ok(h),
            Reply::Refused(st) => Err(FirstBreathError::Plug(format!("health refused: {st:?}"))),
            _ => Err(FirstBreathError::Plug("unexpected health reply".into())),
        }
    }

    pub fn embed_query(&mut self, text: &str) -> Result<Vec<f32>, FirstBreathError> {
        let mut conn = open_pipe_with_timeout(&self.pipe_path, Duration::from_millis(2000))?;
        let id = self.next_id;
        self.next_id += 1;
        let bounded = truncate_utf8(text, MAX_TEXT_BYTES.saturating_sub(16));
        match call_pipe(
            &mut conn,
            id,
            &Request::EmbedQuery {
                space_id: self.space_id,
                dim: self.dim,
                text: bounded.to_owned(),
            },
            ReplyShape {
                dim: self.dim,
                count: 1,
            },
        )? {
            Reply::EmbedQuery { vector } => Ok(vector),
            Reply::Refused(st) => Err(FirstBreathError::Plug(format!("embed_query refused: {st:?}"))),
            _ => Err(FirstBreathError::Plug("unexpected embed_query reply".into())),
        }
    }

    pub fn embed_documents(&mut self, texts: &[&str]) -> Result<Vec<Vec<f32>>, FirstBreathError> {
        let d = self.dim.get() as usize;
        let mut out = Vec::with_capacity(texts.len());
        let batch_limit = MAX_BATCH_ITEMS.min(32);
        let mut i = 0;
        while i < texts.len() {
            let mut items = Vec::new();
            let mut bytes = 0usize;
            while i < texts.len() && items.len() < batch_limit {
                let bounded = truncate_utf8(texts[i], MAX_TEXT_BYTES.saturating_sub(32));
                if !items.is_empty() && bytes + bounded.len() + 4 > 480_000 {
                    break;
                }
                bytes += bounded.len() + 4;
                items.push(bounded.to_owned());
                i += 1;
            }
            let count = items.len();
            let mut conn = open_pipe_with_timeout(&self.pipe_path, Duration::from_millis(5000))?;
            let id = self.next_id;
            self.next_id += 1;
            match call_pipe(
                &mut conn,
                id,
                &Request::EmbedBatch {
                    space_id: self.space_id,
                    role: Role::Document,
                    dim: self.dim,
                    items,
                },
                ReplyShape {
                    dim: self.dim,
                    count,
                },
            )? {
                Reply::EmbedBatch { values, .. } => {
                    if values.len() != count * d {
                        return Err(FirstBreathError::Plug("length mismatch".into()));
                    }
                    for chunk in values.chunks_exact(d) {
                        out.push(chunk.to_vec());
                    }
                }
                Reply::Refused(st) => {
                    return Err(FirstBreathError::Plug(format!("embed_batch refused: {st:?}")));
                }
                _ => return Err(FirstBreathError::Plug("unexpected embed_batch reply".into())),
            }
        }
        Ok(out)
    }
}

pub fn quantize_tq4(vec: &[f32]) -> (Vec<u8>, f32) {
    let max_abs = vec.iter().fold(0.0f32, |m, &v| m.max(v.abs()));
    let scale = if max_abs > 1e-12 { max_abs / 7.0 } else { 1.0 };
    let inv = 1.0 / scale;
    let mut packed = Vec::with_capacity(vec.len().div_ceil(2));
    for pair in vec.chunks(2) {
        let q0 = ((pair[0] * inv).round().clamp(-7.0, 7.0) as i8 + 8) as u8;
        let q1 = if pair.len() > 1 {
            ((pair[1] * inv).round().clamp(-7.0, 7.0) as i8 + 8) as u8
        } else {
            8u8
        };
        packed.push((q0 & 0x0f) | ((q1 & 0x0f) << 4));
    }
    (packed, scale)
}

#[inline]
pub fn score_tq4_dot(query: &[f32], packed: &[u8], doc_scale: f32) -> f32 {
    let mut acc = 0.0f32;
    let mut j = 0usize;
    for &byte in packed {
        if j >= query.len() {
            break;
        }
        let q0 = ((byte & 0x0f) as i8 - 8) as f32;
        acc += query[j] * q0;
        j += 1;
        if j < query.len() {
            let q1 = (((byte >> 4) & 0x0f) as i8 - 8) as f32;
            acc += query[j] * q1;
            j += 1;
        }
    }
    acc * doc_scale
}

pub fn vector_cache_key(
    input_text: &str,
    config_sha256: &str,
    space_id_hex: &str,
    dim: u32,
    arm: EmbeddingArm,
    role: &str,
) -> Digest {
    let mut h = blake3::Hasher::new();
    h.update(blake3::hash(input_text.as_bytes()).as_bytes());
    h.update(b"\0");
    h.update(config_sha256.as_bytes());
    h.update(b"\0");
    h.update(space_id_hex.as_bytes());
    h.update(b"\0");
    h.update(&dim.to_le_bytes());
    h.update(b"\0");
    h.update(PREPROC_VERSION.as_bytes());
    h.update(b"\0");
    h.update(arm.as_str().as_bytes());
    h.update(b"\0");
    h.update(role.as_bytes());
    Digest(*h.finalize().as_bytes())
}

pub struct VectorCache {
    conn: Mutex<Connection>,
}

const VEC_SCHEMA: &str = r#"
PRAGMA journal_mode = WAL;
PRAGMA synchronous = NORMAL;
CREATE TABLE IF NOT EXISTS vector_cache (
    cache_key BLOB PRIMARY KEY NOT NULL,
    dim INTEGER NOT NULL,
    tq4_bytes BLOB NOT NULL,
    tq4_scale REAL NOT NULL,
    f32_bytes BLOB NOT NULL
);
"#;

impl VectorCache {
    pub fn open(db_path: impl AsRef<Path>) -> Result<Self, FirstBreathError> {
        if let Some(p) = db_path.as_ref().parent() {
            fs::create_dir_all(p).map_err(|e| FirstBreathError::Storage(e.to_string()))?;
        }
        let conn = Connection::open(db_path).map_err(|e| FirstBreathError::Storage(e.to_string()))?;
        conn.execute_batch(VEC_SCHEMA)
            .map_err(|e| FirstBreathError::Storage(e.to_string()))?;
        Ok(Self {
            conn: Mutex::new(conn),
        })
    }

    pub fn get(&self, key: &Digest) -> Result<Option<(Vec<u8>, f32, Vec<f32>)>, FirstBreathError> {
        let conn = self.conn.lock().expect("poisoned vector cache");
        conn.query_row(
            "SELECT tq4_bytes, tq4_scale, f32_bytes FROM vector_cache WHERE cache_key = ?1",
            params![key.0.as_slice()],
            |r| {
                let tq4: Vec<u8> = r.get(0)?;
                let scale: f64 = r.get(1)?;
                let f32b: Vec<u8> = r.get(2)?;
                let mut fvec = Vec::with_capacity(f32b.len() / 4);
                for ch in f32b.chunks_exact(4) {
                    fvec.push(f32::from_le_bytes([ch[0], ch[1], ch[2], ch[3]]));
                }
                Ok((tq4, scale as f32, fvec))
            },
        )
        .optional()
        .map_err(|e| FirstBreathError::Storage(e.to_string()))
    }

    pub fn put(&self, key: &Digest, dim: u32, vec: &[f32]) -> Result<(Vec<u8>, f32), FirstBreathError> {
        let (tq4, scale) = quantize_tq4(vec);
        let mut f32b = Vec::with_capacity(vec.len() * 4);
        for &v in vec {
            f32b.extend_from_slice(&v.to_le_bytes());
        }
        let conn = self.conn.lock().expect("poisoned vector cache");
        conn.execute(
            "INSERT OR REPLACE INTO vector_cache(cache_key, dim, tq4_bytes, tq4_scale, f32_bytes)
             VALUES (?1, ?2, ?3, ?4, ?5)",
            params![key.0.as_slice(), dim as i64, &tq4, scale as f64, &f32b],
        )
        .map_err(|e| FirstBreathError::Storage(e.to_string()))?;
        Ok((tq4, scale))
    }
}

#[derive(Clone, Debug)]
pub struct SemanticEntry {
    pub doc_id: u32,
    pub cache_key: Digest,
    pub tq4: Vec<u8>,
    pub tq4_scale: f32,
    pub f32_vec: Option<Vec<f32>>,
    pub secondary_tq4: Option<(Vec<u8>, f32)>,
}

#[derive(Clone, Debug)]
pub struct SemanticHit {
    pub doc_id: u32,
    pub score: f64,
}

#[derive(Clone, Debug, Default)]
pub struct SemanticBuildStats {
    pub total_units: usize,
    pub cache_hits: usize,
    pub newly_encoded: usize,
    pub encode_ms: f64,
}

pub struct SemanticCodeIndex {
    pub arm: EmbeddingArm,
    pub dim: u32,
    pub passport: PlugPassport,
    pub space_id_hex: String,
    entries: Vec<SemanticEntry>,
}

impl SemanticCodeIndex {
    /// Builds a semantic index using content-addressed cache reuse before calling the live Plug daemon.
    pub fn build(
        arm: EmbeddingArm,
        units: &[EmbeddingUnitInput],
        plug: &mut PlugClient,
        cache: &VectorCache,
    ) -> Result<(Self, SemanticBuildStats), FirstBreathError> {
        let t0 = Instant::now();
        let dim = plug.passport.dimension;
        let cfg_sha = plug.passport.configuration_sha256.clone();
        let space_hex = plug.space_id_hex.clone();

        let mut prepared_primary: Vec<(usize, Digest, String)> = Vec::with_capacity(units.len());
        let mut prepared_secondary: Vec<(usize, Digest, String)> = Vec::new();
        let mut results_primary: Vec<Option<(Vec<u8>, f32, Vec<f32>)>> = vec![None; units.len()];
        let mut results_secondary: Vec<Option<(Vec<u8>, f32)>> = vec![None; units.len()];
        let mut primary_keys = Vec::with_capacity(units.len());

        let mut hits = 0usize;
        let mut misses: Vec<(usize, Digest, String)> = Vec::new();
        let mut in_flight_map: HashMap<Digest, usize> = HashMap::new();

        for (i, u) in units.iter().enumerate() {
            let (p_text, s_opt) = build_representation(arm, u);
            let p_key = vector_cache_key(&p_text, &cfg_sha, &space_hex, dim, arm, "document");
            primary_keys.push(p_key);

            if let Some(cached) = cache.get(&p_key)? {
                hits += 1;
                results_primary[i] = Some(cached);
            } else if !in_flight_map.contains_key(&p_key) {
                in_flight_map.insert(p_key, i);
                misses.push((i, p_key, p_text));
            } else {
                // Dedup identical embedding inputs even within the same initial build!
                hits += 1;
                prepared_primary.push((i, p_key, p_text));
            }

            if let Some(s_text) = s_opt {
                let s_key = vector_cache_key(&s_text, &cfg_sha, &space_hex, dim, arm, "document_impl");
                if let Some((tq4, sc, _)) = cache.get(&s_key)? {
                    results_secondary[i] = Some((tq4, sc));
                } else {
                    prepared_secondary.push((i, s_key, s_text));
                }
            }
        }

        let mut newly_encoded = 0usize;
        if !misses.is_empty() {
            let texts: Vec<&str> = misses.iter().map(|(_, _, t)| t.as_str()).collect();
            let vecs = plug.embed_documents(&texts)?;
            newly_encoded += vecs.len();
            for ((idx, key, _), vec) in misses.into_iter().zip(vecs.into_iter()) {
                let (tq4, sc) = cache.put(&key, dim, &vec)?;
                results_primary[idx] = Some((tq4, sc, vec));
            }
        }

        // Fill in-flight intra-batch duplicates from cache/encoded results
        for (i, key, _) in prepared_primary {
            if results_primary[i].is_none()
                && let Some(&first_i) = in_flight_map.get(&key)
            {
                results_primary[i] = results_primary[first_i].clone();
            }
        }

        if !prepared_secondary.is_empty() {
            let texts: Vec<&str> = prepared_secondary.iter().map(|(_, _, t)| t.as_str()).collect();
            let vecs = plug.embed_documents(&texts)?;
            newly_encoded += vecs.len();
            for ((idx, key, _), vec) in prepared_secondary.into_iter().zip(vecs.into_iter()) {
                let (tq4, sc) = cache.put(&key, dim, &vec)?;
                results_secondary[idx] = Some((tq4, sc));
            }
        }

        let mut entries = Vec::with_capacity(units.len());
        for (i, u) in units.iter().enumerate() {
            let (tq4, scale, f32_v) = results_primary[i]
                .take()
                .ok_or_else(|| FirstBreathError::Plug("missing embedded vector".into()))?;
            entries.push(SemanticEntry {
                doc_id: u.doc_id,
                cache_key: primary_keys[i],
                tq4,
                tq4_scale: scale,
                f32_vec: Some(f32_v),
                secondary_tq4: results_secondary[i].take(),
            });
        }

        Ok((
            Self {
                arm,
                dim,
                passport: plug.passport.clone(),
                space_id_hex: space_hex,
                entries,
            },
            SemanticBuildStats {
                total_units: units.len(),
                cache_hits: hits,
                newly_encoded,
                encode_ms: t0.elapsed().as_secs_f64() * 1000.0,
            },
        ))
    }

    pub fn entry_count(&self) -> usize {
        self.entries.len()
    }

    pub fn tq4_bytes_total(&self) -> usize {
        self.entries.iter().map(|e| e.tq4.len() + 4).sum()
    }

    pub fn search_with_query_vec(&self, query_vec: &[f32], use_tq4: bool, limit: usize) -> Vec<SemanticHit> {
        let mut hits: Vec<SemanticHit> = self
            .entries
            .par_iter()
            .map(|e| {
                let primary_sc = if use_tq4 {
                    score_tq4_dot(query_vec, &e.tq4, e.tq4_scale)
                } else if let Some(fv) = &e.f32_vec {
                    dot_f32(query_vec, fv)
                } else {
                    score_tq4_dot(query_vec, &e.tq4, e.tq4_scale)
                };
                let sc = if let Some((stq4, ssc)) = &e.secondary_tq4 {
                    let s2 = score_tq4_dot(query_vec, stq4, *ssc);
                    (0.55 * primary_sc + 0.45 * s2) as f64
                } else {
                    primary_sc as f64
                };
                SemanticHit {
                    doc_id: e.doc_id,
                    score: sc,
                }
            })
            .collect();
        hits.sort_by(|a, b| b.score.total_cmp(&a.score).then_with(|| a.doc_id.cmp(&b.doc_id)));
        hits.truncate(limit.max(1));
        hits
    }
}

#[inline]
fn dot_f32(a: &[f32], b: &[f32]) -> f32 {
    a.iter().zip(b.iter()).map(|(&x, &y)| x * y).sum()
}

pub fn compute_space_id(passport_json: &str) -> [u8; 32] {
    let mut h = blake3::Hasher::new();
    h.update(SPACE_DOMAIN);
    h.update(&(passport_json.len() as u64).to_le_bytes());
    h.update(passport_json.as_bytes());
    *h.finalize().as_bytes()
}

pub fn to_hex(bytes: &[u8]) -> String {
    let mut out = String::with_capacity(bytes.len() * 2);
    for b in bytes {
        use std::fmt::Write;
        let _ = write!(out, "{b:02x}");
    }
    out
}

fn truncate_utf8(s: &str, max_bytes: usize) -> &str {
    if s.len() <= max_bytes {
        return s;
    }
    let mut end = max_bytes;
    while end > 0 && !s.is_char_boundary(end) {
        end -= 1;
    }
    &s[..end]
}

fn open_pipe_with_timeout(path: &str, timeout: Duration) -> Result<std::fs::File, FirstBreathError> {
    let deadline = Instant::now() + timeout;
    loop {
        match OpenOptions::new().read(true).write(true).open(path) {
            Ok(f) => return Ok(f),
            Err(e) => {
                if Instant::now() >= deadline {
                    return Err(FirstBreathError::Plug(format!("cannot open pipe {path}: {e}")));
                }
                std::thread::sleep(Duration::from_millis(15));
            }
        }
    }
}

fn call_pipe(
    file: &mut std::fs::File,
    request_id: u64,
    request: &Request,
    shape: ReplyShape,
) -> Result<Reply, FirstBreathError> {
    let encoded = encode_request(request_id, request)
        .map_err(|e| FirstBreathError::Plug(format!("encode request: {e:?}")))?;
    file.write_all(&encoded)
        .map_err(|e| FirstBreathError::Plug(format!("write pipe: {e}")))?;
    let mut header = [0u8; HEADER_LEN];
    file.read_exact(&mut header)
        .map_err(|e| FirstBreathError::Plug(format!("read pipe header: {e}")))?;
    let declared = u32::from_le_bytes(header[16..20].try_into().unwrap()) as usize;
    let mut frame = header.to_vec();
    frame.resize(HEADER_LEN + declared, 0);
    file.read_exact(&mut frame[HEADER_LEN..])
        .map_err(|e| FirstBreathError::Plug(format!("read pipe payload: {e}")))?;
    let (echoed, reply) = decode_reply(request.opcode(), &frame, shape)
        .map_err(|e| FirstBreathError::Plug(format!("decode reply: {e:?}")))?;
    if echoed != request_id {
        return Err(FirstBreathError::Plug("mismatched reply request_id".into()));
    }
    Ok(reply)
}
