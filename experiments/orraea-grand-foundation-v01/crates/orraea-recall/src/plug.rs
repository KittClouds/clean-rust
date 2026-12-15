use std::fs::OpenOptions;
use std::io::{Read, Write};
use std::time::{Duration, Instant};

use phoenix_embed_wire::{
    Dim, HEADER_LEN, MAX_BATCH_ITEMS, MAX_TEXT_BYTES, PROTOCOL_VERSION, Reply, ReplyShape, Request,
    Role, SpaceId, decode_reply, encode_request,
};
use serde::{Deserialize, Serialize};

use crate::contract::RecallError;

pub const SPACE_DOMAIN: &[u8] = b"memory-ascent-vector/numerical-space/v1";

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct PlugPassport {
    pub producer_id: String,
    pub configuration_sha256: String,
    pub dimension: u32,
    pub metric: String,
    pub normalization: String,
    pub role: String,
}

#[derive(Clone, Debug)]
pub struct PlugConfig {
    pub pipe_name: String,
    pub dimension: u32,
    pub connect_timeout: Duration,
}

impl Default for PlugConfig {
    fn default() -> Self {
        Self {
            pipe_name: "phoenix-embedd-v1-d768".into(),
            dimension: 768,
            connect_timeout: Duration::from_millis(500),
        }
    }
}

pub struct PlugConnection {
    pipe_path: String,
    dim: Dim,
    pub space_id: SpaceId,
    pub space_id_hex: String,
    pub ep_kind: String,
    pub passport: PlugPassport,
    pub passport_json: String,
    next_id: u64,
}

impl PlugConnection {
    pub fn connect(cfg: &PlugConfig) -> Result<Self, RecallError> {
        let dim = Dim::from_u32(cfg.dimension)
            .map_err(|_| RecallError::Plug(format!("unsupported embed dim {}", cfg.dimension)))?;
        let pipe_path = format!(r"\\.\pipe\{}", cfg.pipe_name);
        let mut conn = open_pipe_with_timeout(&pipe_path, cfg.connect_timeout)?;
        let req = Request::Handshake {
            protocol_version: PROTOCOL_VERSION,
        };
        let reply = call_pipe(
            &mut conn,
            1,
            &req,
            ReplyShape {
                dim,
                count: 1,
            },
        )?;
        let Reply::Handshake(hs) = reply else {
            return Err(RecallError::Plug("unexpected non-handshake reply".into()));
        };
        let verified_space = compute_space_id(&hs.passport);
        if verified_space != hs.space_id.0 {
            return Err(RecallError::Plug(
                "passport BLAKE3 space_id verification failed".into(),
            ));
        }
        let passport: PlugPassport = serde_json::from_str(&hs.passport)
            .map_err(|e| RecallError::Plug(format!("invalid passport JSON: {e}")))?;
        if passport.dimension != cfg.dimension {
            return Err(RecallError::Plug(format!(
                "dimension mismatch: passport={}, requested={}",
                passport.dimension, cfg.dimension
            )));
        }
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

    pub fn health(&mut self) -> Result<phoenix_embed_wire::HealthReply, RecallError> {
        let mut conn = open_pipe_with_timeout(&self.pipe_path, Duration::from_millis(500))?;
        let id = self.next_id;
        self.next_id += 1;
        let reply = call_pipe(
            &mut conn,
            id,
            &Request::Health,
            ReplyShape {
                dim: self.dim,
                count: 1,
            },
        )?;
        match reply {
            Reply::Health(h) => Ok(h),
            Reply::Refused(st) => Err(RecallError::Plug(format!("health refused: {st:?}"))),
            _ => Err(RecallError::Plug("unexpected health reply".into())),
        }
    }

    pub fn evict_vram(&mut self) -> Result<(), RecallError> {
        let mut conn = open_pipe_with_timeout(&self.pipe_path, Duration::from_millis(500))?;
        let id = self.next_id;
        self.next_id += 1;
        let reply = call_pipe(
            &mut conn,
            id,
            &Request::EvictVram,
            ReplyShape {
                dim: self.dim,
                count: 1,
            },
        )?;
        match reply {
            Reply::EvictVram => Ok(()),
            Reply::Refused(st) => Err(RecallError::Plug(format!("evict_vram refused: {st:?}"))),
            _ => Err(RecallError::Plug("unexpected evict_vram reply".into())),
        }
    }

    pub fn embed_query(&mut self, text: &str) -> Result<Vec<f32>, RecallError> {
        let mut conn = open_pipe_with_timeout(&self.pipe_path, Duration::from_millis(2_000))?;
        let id = self.next_id;
        self.next_id += 1;
        let bounded = truncate_utf8(text, MAX_TEXT_BYTES.saturating_sub(16));
        let reply = call_pipe(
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
        )?;
        match reply {
            Reply::EmbedQuery { vector } => Ok(vector),
            Reply::Refused(st) => Err(RecallError::Plug(format!("embed_query refused: {st:?}"))),
            _ => Err(RecallError::Plug("unexpected embed_query reply".into())),
        }
    }

    pub fn embed_documents(&mut self, texts: &[&str]) -> Result<Vec<Vec<f32>>, RecallError> {
        let d = self.dim.get() as usize;
        let mut out = Vec::with_capacity(texts.len());
        let batch_limit = MAX_BATCH_ITEMS.min(32);
        let mut i = 0;
        while i < texts.len() {
            let mut batch_items = Vec::new();
            let mut batch_bytes = 0usize;
            while i < texts.len() && batch_items.len() < batch_limit {
                let bounded = truncate_utf8(texts[i], MAX_TEXT_BYTES.saturating_sub(32));
                if !batch_items.is_empty() && batch_bytes + bounded.len() + 4 > 480_000 {
                    break;
                }
                batch_bytes += bounded.len() + 4;
                batch_items.push(bounded.to_owned());
                i += 1;
            }
            let count = batch_items.len();
            let mut conn = open_pipe_with_timeout(&self.pipe_path, Duration::from_millis(5_000))?;
            let id = self.next_id;
            self.next_id += 1;
            let reply = call_pipe(
                &mut conn,
                id,
                &Request::EmbedBatch {
                    space_id: self.space_id,
                    role: Role::Document,
                    dim: self.dim,
                    items: batch_items,
                },
                ReplyShape {
                    dim: self.dim,
                    count,
                },
            )?;
            match reply {
                Reply::EmbedBatch { values, .. } => {
                    if values.len() != count * d {
                        return Err(RecallError::Plug(format!(
                            "batch output length {} != {}",
                            values.len(),
                            count * d
                        )));
                    }
                    for chunk in values.chunks_exact(d) {
                        out.push(chunk.to_vec());
                    }
                }
                Reply::Refused(st) => {
                    return Err(RecallError::Plug(format!("embed_batch refused: {st:?}")));
                }
                _ => return Err(RecallError::Plug("unexpected embed_batch reply".into())),
            }
        }
        Ok(out)
    }
}

/// 4-bit symmetric quantization (`[-7, 7]` packed two signed nibbles per byte, L2-normalized input).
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

pub fn encode_f32_le(vec: &[f32]) -> Vec<u8> {
    let mut out = Vec::with_capacity(vec.len() * 4);
    for &v in vec {
        out.extend_from_slice(&v.to_le_bytes());
    }
    out
}

pub fn exact_dot_f32_le(query: &[f32], bytes: &[u8]) -> Option<f32> {
    if bytes.len() != query.len() * 4 {
        return None;
    }
    let mut sum = 0.0f32;
    for (&q, chunk) in query.iter().zip(bytes.chunks_exact(4)) {
        sum += q * f32::from_le_bytes([chunk[0], chunk[1], chunk[2], chunk[3]]);
    }
    Some(sum)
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

fn open_pipe_with_timeout(path: &str, timeout: Duration) -> Result<std::fs::File, RecallError> {
    let deadline = Instant::now() + timeout;
    loop {
        match OpenOptions::new().read(true).write(true).open(path) {
            Ok(f) => return Ok(f),
            Err(e) => {
                if Instant::now() >= deadline {
                    return Err(RecallError::Plug(format!("cannot open pipe {path}: {e}")));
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
) -> Result<Reply, RecallError> {
    let encoded = encode_request(request_id, request)
        .map_err(|e| RecallError::Plug(format!("encode request: {e:?}")))?;
    file.write_all(&encoded)
        .map_err(|e| RecallError::Plug(format!("write pipe: {e}")))?;
    let mut header = [0u8; HEADER_LEN];
    file.read_exact(&mut header)
        .map_err(|e| RecallError::Plug(format!("read pipe header: {e}")))?;
    let declared = u32::from_le_bytes(header[16..20].try_into().unwrap()) as usize;
    let mut frame = header.to_vec();
    frame.resize(HEADER_LEN + declared, 0);
    file.read_exact(&mut frame[HEADER_LEN..])
        .map_err(|e| RecallError::Plug(format!("read pipe payload: {e}")))?;
    let (echoed, reply) = decode_reply(request.opcode(), &frame, shape)
        .map_err(|e| RecallError::Plug(format!("decode reply: {e:?}")))?;
    if echoed != request_id {
        return Err(RecallError::Plug("mismatched reply request_id".into()));
    }
    Ok(reply)
}
