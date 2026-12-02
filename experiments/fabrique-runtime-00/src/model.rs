//! Native Rust inference engine for Fabrique Runtime 00 (OrderedPredVoice + QueryAnchoredAntisym).

use std::collections::HashMap;
use std::fs::File;
use std::io::{BufReader, Read};
use std::path::Path;

use anyhow::{Context, Result, bail};
use serde::Serialize;

use crate::compiler::{
    build_prompt_with_sentence_spans, compile_negation_and_modality, contiguous_span_indices,
    span_text, word_spans,
};

pub const PREMISE_LABELS: [&str; 3] = ["SUPPORTED", "CONTRADICTED", "UNKNOWN"];
pub const ACTION_LABELS: [&str; 3] = ["APPLICABLE", "BLOCKED", "UNKNOWN"];

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum RuntimeMode {
    Voice,
    HybridFull,
    HybridChecked,
}

impl std::str::FromStr for RuntimeMode {
    type Err = anyhow::Error;

    fn from_str(s: &str) -> Result<Self> {
        match s {
            "voice" => Ok(Self::Voice),
            "hybrid_full" => Ok(Self::HybridFull),
            "hybrid_checked" => Ok(Self::HybridChecked),
            _ => bail!("Unknown runtime mode {:?}; expected voice|hybrid_full|hybrid_checked", s),
        }
    }
}

impl RuntimeMode {
    pub fn as_str(&self) -> &'static str {
        match self {
            Self::Voice => "voice",
            Self::HybridFull => "hybrid_full",
            Self::HybridChecked => "hybrid_checked",
        }
    }
}

#[derive(Debug, Clone)]
pub struct DualStats {
    pub c_m14: Vec<f32>,
    pub c_s14: Vec<f32>,
    pub c_m15: Vec<f32>,
    pub c_s15: Vec<f32>,
    pub q_m14: Vec<f32>,
    pub q_s14: Vec<f32>,
    pub q_m15: Vec<f32>,
    pub q_s15: Vec<f32>,
}

#[derive(Debug, Clone)]
pub struct SpanPointerHead {
    pub len_bias: Vec<f32>, // 4
    pub pos_scale: f32,
    pub w_start_w: Vec<f32>, // d2
    pub w_start_b: f32,
    pub w_end_w: Vec<f32>, // d2
    pub w_end_b: f32,
}

#[derive(Debug, Clone)]
pub struct LinearLayer {
    pub out_dim: usize,
    pub in_dim: usize,
    pub weight: Vec<f32>, // row-major out_dim x in_dim
    pub bias: Vec<f32>,   // out_dim
}

#[derive(Debug, Clone)]
pub struct VoiceModel {
    pub stats: DualStats,
    pub s_sup: [f32; 4],
    pub s_cmp: [f32; 4],
    pub c_p1: SpanPointerHead,
    pub c_p2: SpanPointerHead,
    pub q_p1: SpanPointerHead,
    pub q_p2: SpanPointerHead,
    pub proj_v: LinearLayer,      // d2 -> rank (32)
    pub voice_mlp_0: LinearLayer, // 3*rank -> 32
    pub voice_mlp_2: LinearLayer, // 32 -> 1
}

#[derive(Debug, Clone)]
pub struct AntisymModel {
    pub stats: DualStats,
    pub s_cmp: [f32; 4],
    pub q_p1: SpanPointerHead,
    pub q_p2: SpanPointerHead,
    pub proj_ent: LinearLayer,  // d2 -> rank (32)
    pub proj_ctx: LinearLayer,  // d2 -> rank (32)
    pub arg_head_0: LinearLayer, // 4*rank -> 32
    pub arg_head_2: LinearLayer, // 32 -> 1
    pub dir_head_0: LinearLayer, // 3*rank+1 -> 32
    pub dir_head_2: LinearLayer, // 32 -> 1
}

#[derive(Debug, Clone)]
pub struct WeightBundle {
    pub hidden: usize,
    pub dual_dim: usize,
    pub max_span_words: usize,
    pub rank: usize,
    pub tau_dir: f32,
    pub tau_q_ent: f32,
    pub mix_w3: f64,
    pub mix_wv: f64,
    pub voice: VoiceModel,
    pub antisym: AntisymModel,
}

#[derive(Debug, Clone)]
pub struct CandidatePacket {
    pub wc: usize,
    pub sc: usize,
    pub c14: Vec<f32>, // wc * hidden
    pub c15: Vec<f32>, // wc * hidden
    pub eq_mat: Vec<f32>, // sc * sq
}

#[derive(Debug, Clone)]
pub struct PremisePacket {
    pub premise_idx: usize,
    pub raw_question: String,
    pub sel_obs: String,
    pub wq: usize,
    pub sq: usize,
    pub q14: Vec<f32>,     // wq * hidden
    pub q15: Vec<f32>,     // wq * hidden
    pub inv_hits: Vec<f32>, // sq
    pub cands: Vec<CandidatePacket>,
}

#[derive(Debug, Clone)]
pub struct EpisodePacket {
    pub episode_id: String,
    pub premises: Vec<PremisePacket>,
}

#[derive(Debug, Clone)]
pub struct PacketDataset {
    pub hidden: usize,
    pub episodes: Vec<EpisodePacket>,
}

#[derive(Debug, Clone, Serialize)]
pub struct MatchedEvidence {
    pub cand_idx: usize,
    pub sentence: String,
    pub holder_span: String,
    pub held_span: String,
    pub exact_id_match: bool,
}

#[derive(Debug, Clone, Serialize)]
pub struct PremiseReceipt {
    pub premise_idx: usize,
    pub question_text: String,
    pub operator_id: String,
    pub state: String,
    pub state_id: usize,
    pub probs: [f64; 3],
    pub margin: f64,
    pub q_ptr_entropy: f64,
    pub c_ptr_entropy_max: f64,
    pub selected_q_subj: String,
    pub selected_q_obj: String,
    pub in_subj_inventory: bool,
    pub in_obj_inventory: bool,
    pub matched_evidence: Vec<MatchedEvidence>,
    pub envelope_warnings: Vec<String>,
    pub verification_status: String,
}

#[derive(Debug, Clone, Serialize)]
pub struct EpisodeResult {
    pub episode_id: String,
    pub decision: String,
    pub decision_id: usize,
    pub verification_status: String,
    pub deferred_premise_count: usize,
    pub effective_premise_states: Vec<String>,
    pub blocking_premises: Vec<usize>,
    pub unknown_premises: Vec<usize>,
    pub supporting_premises: Vec<usize>,
    pub premises: Vec<PremiseReceipt>,
}

#[derive(Debug, Clone, Serialize)]
pub struct OutputReport {
    pub abi_version: String,
    pub runtime_impl: String,
    pub mode: String,
    pub n_episodes: usize,
    pub n_premises: usize,
    pub inference_seconds: f64,
    pub episodes: Vec<EpisodeResult>,
}

fn read_u32<R: Read>(r: &mut R) -> Result<u32> {
    let mut b = [0u8; 4];
    r.read_exact(&mut b)?;
    Ok(u32::from_le_bytes(b))
}

fn read_f32<R: Read>(r: &mut R) -> Result<f32> {
    let mut b = [0u8; 4];
    r.read_exact(&mut b)?;
    Ok(f32::from_le_bytes(b))
}

fn read_f32_vec<R: Read>(r: &mut R, len: usize) -> Result<Vec<f32>> {
    let mut bytes = vec![0u8; len * 4];
    r.read_exact(&mut bytes)?;
    let mut out = Vec::with_capacity(len);
    for ch in bytes.chunks_exact(4) {
        out.push(f32::from_le_bytes([ch[0], ch[1], ch[2], ch[3]]));
    }
    Ok(out)
}

fn read_string<R: Read>(r: &mut R, n: usize) -> Result<String> {
    let mut b = vec![0u8; n];
    r.read_exact(&mut b)?;
    Ok(String::from_utf8(b)?)
}

impl WeightBundle {
    pub fn load(path: &Path) -> Result<Self> {
        let mut r = BufReader::new(File::open(path).with_context(|| format!("open weights {:?}", path))?);
        let mut magic = [0u8; 8];
        r.read_exact(&mut magic)?;
        if &magic != b"FBRT00W1" {
            bail!("Invalid weights magic header: {:?}", magic);
        }
        let hidden = read_u32(&mut r)? as usize;
        let dual_dim = read_u32(&mut r)? as usize;
        let max_span_words = read_u32(&mut r)? as usize;
        let rank = read_u32(&mut r)? as usize;
        let tau_dir = read_f32(&mut r)?;
        let tau_q_ent = read_f32(&mut r)?;
        let mix_w3 = read_f32(&mut r)? as f64;
        let mix_wv = read_f32(&mut r)? as f64;
        let n_tensors = read_u32(&mut r)? as usize;

        let mut map: HashMap<String, (Vec<usize>, Vec<f32>)> = HashMap::with_capacity(n_tensors);
        for _ in 0..n_tensors {
            let nlen = read_u32(&mut r)? as usize;
            let name = read_string(&mut r, nlen)?;
            let ndim = read_u32(&mut r)? as usize;
            let mut shape = Vec::with_capacity(ndim);
            let mut numel = 1usize;
            for _ in 0..ndim {
                let d = read_u32(&mut r)? as usize;
                shape.push(d);
                numel *= d;
            }
            let data = read_f32_vec(&mut r, numel)?;
            map.insert(name, (shape, data));
        }

        let take_vec = |m: &mut HashMap<String, (Vec<usize>, Vec<f32>)>, key: &str| -> Result<Vec<f32>> {
            m.remove(key).map(|x| x.1).with_context(|| format!("Missing tensor {}", key))
        };
        let take_linear = |m: &mut HashMap<String, (Vec<usize>, Vec<f32>)>, prefix: &str| -> Result<LinearLayer> {
            let (ws, w) = m.remove(&format!("{}.weight", prefix)).with_context(|| format!("Missing {}.weight", prefix))?;
            let (_, b) = m.remove(&format!("{}.bias", prefix)).with_context(|| format!("Missing {}.bias", prefix))?;
            Ok(LinearLayer { out_dim: ws[0], in_dim: ws[1], weight: w, bias: b })
        };
        let take_span = |m: &mut HashMap<String, (Vec<usize>, Vec<f32>)>, prefix: &str| -> Result<SpanPointerHead> {
            let len_bias = m.remove(&format!("{}.len_bias", prefix)).context("len_bias")?.1;
            let pos_scale = m.remove(&format!("{}.pos_scale", prefix)).context("pos_scale")?.1[0];
            let (_, w_start_w) = m.remove(&format!("{}.w_start.weight", prefix)).context("w_start.weight")?;
            let w_start_b = m.remove(&format!("{}.w_start.bias", prefix)).context("w_start.bias")?.1[0];
            let (_, w_end_w) = m.remove(&format!("{}.w_end.weight", prefix)).context("w_end.weight")?;
            let w_end_b = m.remove(&format!("{}.w_end.bias", prefix)).context("w_end.bias")?.1[0];
            Ok(SpanPointerHead { len_bias, pos_scale, w_start_w, w_start_b, w_end_w, w_end_b })
        };
        let take_stats = |m: &mut HashMap<String, (Vec<usize>, Vec<f32>)>, prefix: &str| -> Result<DualStats> {
            Ok(DualStats {
                c_m14: take_vec(m, &format!("{}.stats.c_m14", prefix))?,
                c_s14: take_vec(m, &format!("{}.stats.c_s14", prefix))?,
                c_m15: take_vec(m, &format!("{}.stats.c_m15", prefix))?,
                c_s15: take_vec(m, &format!("{}.stats.c_s15", prefix))?,
                q_m14: take_vec(m, &format!("{}.stats.q_m14", prefix))?,
                q_s14: take_vec(m, &format!("{}.stats.q_s14", prefix))?,
                q_m15: take_vec(m, &format!("{}.stats.q_m15", prefix))?,
                q_s15: take_vec(m, &format!("{}.stats.q_s15", prefix))?,
            })
        };

        let vs = take_stats(&mut map, "voice")?;
        let s_sup_v = take_vec(&mut map, "voice.s_sup")?;
        let s_cmp_v = take_vec(&mut map, "voice.s_cmp")?;
        let voice = VoiceModel {
            stats: vs,
            s_sup: [s_sup_v[0], s_sup_v[1], s_sup_v[2], s_sup_v[3]],
            s_cmp: [s_cmp_v[0], s_cmp_v[1], s_cmp_v[2], s_cmp_v[3]],
            c_p1: take_span(&mut map, "voice.c_p1")?,
            c_p2: take_span(&mut map, "voice.c_p2")?,
            q_p1: take_span(&mut map, "voice.q_p1")?,
            q_p2: take_span(&mut map, "voice.q_p2")?,
            proj_v: take_linear(&mut map, "voice.proj_v")?,
            voice_mlp_0: take_linear(&mut map, "voice.voice_mlp.0")?,
            voice_mlp_2: take_linear(&mut map, "voice.voice_mlp.2")?,
        };

        let a_s = take_stats(&mut map, "antisym")?;
        let s_cmp_a = take_vec(&mut map, "antisym.s_cmp")?;
        let antisym = AntisymModel {
            stats: a_s,
            s_cmp: [s_cmp_a[0], s_cmp_a[1], s_cmp_a[2], s_cmp_a[3]],
            q_p1: take_span(&mut map, "antisym.q_p1")?,
            q_p2: take_span(&mut map, "antisym.q_p2")?,
            proj_ent: take_linear(&mut map, "antisym.proj_ent")?,
            proj_ctx: take_linear(&mut map, "antisym.proj_ctx")?,
            arg_head_0: take_linear(&mut map, "antisym.arg_head.0")?,
            arg_head_2: take_linear(&mut map, "antisym.arg_head.2")?,
            dir_head_0: take_linear(&mut map, "antisym.dir_head.0")?,
            dir_head_2: take_linear(&mut map, "antisym.dir_head.2")?,
        };

        Ok(Self {
            hidden,
            dual_dim,
            max_span_words,
            rank,
            tau_dir,
            tau_q_ent,
            mix_w3,
            mix_wv,
            voice,
            antisym,
        })
    }
}

impl PacketDataset {
    pub fn load(path: &Path) -> Result<Self> {
        let mut r = BufReader::new(File::open(path).with_context(|| format!("open packets {:?}", path))?);
        let mut magic = [0u8; 8];
        r.read_exact(&mut magic)?;
        if &magic != b"FBRT00P1" {
            bail!("Invalid packet magic header: {:?}", magic);
        }
        let n_episodes = read_u32(&mut r)? as usize;
        let _n_premises_total = read_u32(&mut r)? as usize;
        let hidden = read_u32(&mut r)? as usize;

        let mut episodes = Vec::with_capacity(n_episodes);
        for _ in 0..n_episodes {
            let eid_len = read_u32(&mut r)? as usize;
            let n_prem = read_u32(&mut r)? as usize;
            let episode_id = read_string(&mut r, eid_len)?;
            let mut premises = Vec::with_capacity(n_prem);
            for _ in 0..n_prem {
                let premise_idx = read_u32(&mut r)? as usize;
                let q_len = read_u32(&mut r)? as usize;
                let sel_len = read_u32(&mut r)? as usize;
                let wq = read_u32(&mut r)? as usize;
                let sq = read_u32(&mut r)? as usize;
                let nc = read_u32(&mut r)? as usize;

                let raw_question = read_string(&mut r, q_len)?;
                let sel_obs = read_string(&mut r, sel_len)?;
                let q14 = read_f32_vec(&mut r, wq * hidden)?;
                let q15 = read_f32_vec(&mut r, wq * hidden)?;
                let inv_hits = read_f32_vec(&mut r, sq)?;

                let mut cands = Vec::with_capacity(nc);
                for _ in 0..nc {
                    let wc = read_u32(&mut r)? as usize;
                    let sc = read_u32(&mut r)? as usize;
                    let c14 = read_f32_vec(&mut r, wc * hidden)?;
                    let c15 = read_f32_vec(&mut r, wc * hidden)?;
                    let eq_mat = read_f32_vec(&mut r, sc * sq)?;
                    cands.push(CandidatePacket { wc, sc, c14, c15, eq_mat });
                }
                premises.push(PremisePacket {
                    premise_idx,
                    raw_question,
                    sel_obs,
                    wq,
                    sq,
                    q14,
                    q15,
                    inv_hits,
                    cands,
                });
            }
            episodes.push(EpisodePacket { episode_id, premises });
        }
        Ok(Self { hidden, episodes })
    }
}

#[inline]
fn dot_f32(a: &[f32], b: &[f32]) -> f32 {
    let mut s0 = 0.0f32;
    let mut s1 = 0.0f32;
    let mut s2 = 0.0f32;
    let mut s3 = 0.0f32;
    let mut i = 0;
    let n = a.len();
    while i + 4 <= n {
        s0 += a[i] * b[i];
        s1 += a[i + 1] * b[i + 1];
        s2 += a[i + 2] * b[i + 2];
        s3 += a[i + 3] * b[i + 3];
        i += 4;
    }
    let mut s = (s0 + s1) + (s2 + s3);
    while i < n {
        s += a[i] * b[i];
        i += 1;
    }
    s
}

#[inline]
fn linear_forward(layer: &LinearLayer, x: &[f32], out: &mut [f32]) {
    let in_d = layer.in_dim;
    for (r, out_val) in out.iter_mut().enumerate().take(layer.out_dim) {
        let row = &layer.weight[r * in_d..(r + 1) * in_d];
        *out_val = dot_f32(row, x) + layer.bias[r];
    }
}

/// Exact rational erf approximation (Abramowitz & Stegun 7.1.26, max err < 1.5e-7) matching PyTorch GELU.
#[inline]
fn erf_approx(x: f64) -> f64 {
    let sign = if x < 0.0 { -1.0 } else { 1.0 };
    let ax = x.abs();
    let t = 1.0 / (1.0 + 0.3275911 * ax);
    let poly = ((((1.061405429 * t - 1.453152027) * t + 1.421413741) * t - 0.284496736) * t
        + 0.254829592)
        * t;
    let y = 1.0 - poly * (-ax * ax).exp();
    sign * y
}

#[inline]
fn gelu_exact(x: f32) -> f32 {
    let xd = x as f64;
    let inv_s2 = std::f64::consts::FRAC_1_SQRT_2;
    (0.5 * xd * (1.0 + erf_approx(xd * inv_s2))) as f32
}

#[inline]
fn sigmoid_f64(x: f64) -> f64 {
    if x >= 0.0 {
        1.0 / (1.0 + (-x).exp())
    } else {
        let ex = x.exp();
        ex / (1.0 + ex)
    }
}

fn norm_concat_dual(
    x14: &[f32],
    x15: &[f32],
    stats: &DualStats,
    is_cand: bool,
    n_words: usize,
    hidden: usize,
) -> Vec<f32> {
    let (m14, s14, m15, s15) = if is_cand {
        (&stats.c_m14, &stats.c_s14, &stats.c_m15, &stats.c_s15)
    } else {
        (&stats.q_m14, &stats.q_s14, &stats.q_m15, &stats.q_s15)
    };
    let dual_dim = 2 * hidden;
    let inv_s2 = (1.0f64 / 2.0f64.sqrt()) as f32;
    let mut out = vec![0.0f32; n_words * dual_dim];
    for w in 0..n_words {
        let src = &x14[w * hidden..(w + 1) * hidden];
        let src15 = &x15[w * hidden..(w + 1) * hidden];
        let dst = &mut out[w * dual_dim..(w + 1) * dual_dim];
        let mut ss14 = 0.0f32;
        for k in 0..hidden {
            let v = (src[k] - m14[k]) / s14[k];
            dst[k] = v;
            ss14 += v * v;
        }
        let inv14 = inv_s2 / ss14.sqrt().max(1e-6);
        for v in &mut dst[..hidden] {
            *v *= inv14;
        }

        let mut ss15 = 0.0f32;
        for k in 0..hidden {
            let v = (src15[k] - m15[k]) / s15[k];
            dst[hidden + k] = v;
            ss15 += v * v;
        }
        let inv15 = inv_s2 / ss15.sqrt().max(1e-6);
        for v in &mut dst[hidden..2 * hidden] {
            *v *= inv15;
        }
    }
    out
}

fn make_pos(n_words: usize) -> Vec<f32> {
    if n_words <= 1 {
        return vec![-1.0f32; n_words];
    }
    let denom = (n_words - 1) as f32;
    (0..n_words).map(|i| -1.0f32 + 2.0f32 * (i as f32) / denom).collect()
}

fn span_scores(
    head: &SpanPointerHead,
    words_dual: &[f32],
    pos: &[f32],
    n_words: usize,
    dual_dim: usize,
    pairs: &[(usize, usize)],
) -> (usize, f64) {
    let mut s_log = vec![0.0f32; n_words];
    let mut e_log = vec![0.0f32; n_words];
    for w in 0..n_words {
        let vec_w = &words_dual[w * dual_dim..(w + 1) * dual_dim];
        s_log[w] = dot_f32(&head.w_start_w, vec_w) + head.w_start_b;
        e_log[w] = dot_f32(&head.w_end_w, vec_w) + head.w_end_b;
    }

    let n_spans = pairs.len();
    let mut logits = vec![0.0f32; n_spans];
    let mut max_l = f32::NEG_INFINITY;
    let mut best_idx = 0usize;
    for (s_i, &(i, j)) in pairs.iter().enumerate() {
        let mid_pos = 0.5f32 * (pos[i] + pos[j]);
        let l = s_log[i] + e_log[j] + head.len_bias[j - i] + head.pos_scale * mid_pos;
        logits[s_i] = l;
        if l > max_l {
            max_l = l;
            best_idx = s_i;
        }
    }

    let inv_t = 1.0f64 / 0.35f64;
    let mx64 = (max_l as f64) * inv_t;
    let mut sum_exp = 0.0f64;
    let mut probs = vec![0.0f64; n_spans];
    for s_i in 0..n_spans {
        let e = ((logits[s_i] as f64) * inv_t - mx64).exp();
        probs[s_i] = e;
        sum_exp += e;
    }
    let norm_ent = if n_spans <= 1 {
        0.0
    } else {
        let mut h = 0.0f64;
        for p in probs.iter() {
            let pv = (*p / sum_exp).max(1e-9);
            h -= pv * pv.ln();
        }
        h / (n_spans as f64).ln()
    };
    (best_idx, norm_ent)
}

#[inline]
fn add_span_mean(words_dual: &[f32], dual_dim: usize, s: usize, e: usize, dst: &mut [f32]) {
    dst.fill(0.0);
    let cnt = (e - s + 1) as f32;
    for w in s..=e {
        let src = &words_dual[w * dual_dim..(w + 1) * dual_dim];
        for k in 0..dual_dim {
            dst[k] += src[k];
        }
    }
    let inv = 1.0f32 / cnt;
    for v in dst.iter_mut().take(dual_dim) {
        *v *= inv;
    }
}

struct ModelEvalOut {
    p_adj: [f64; 3],
    state_id: usize,
    margin: f64,
    q_ent: f64,
    q1_str: String,
    q2_str: String,
    in_subj_inv: bool,
    in_obj_inv: bool,
    matched_evidence: Vec<MatchedEvidence>,
    has_both_any: bool,
    arg_gate_max: f64,
    dir_margin_min: f64,
}

fn eval_voice_premise(
    bundle: &WeightBundle,
    pkt: &PremisePacket,
    norm_q: &str,
    operator_id: &str,
) -> Result<ModelEvalOut> {
    let m = &bundle.voice;
    let d2 = bundle.dual_dim;
    let h = bundle.hidden;
    let bp = build_prompt_with_sentence_spans(&pkt.sel_obs, norm_q)?;

    let q_dual = norm_concat_dual(&pkt.q14, &pkt.q15, &m.stats, false, pkt.wq, h);
    let q_pos = make_pos(pkt.wq);
    let q_pairs = contiguous_span_indices(pkt.wq, bundle.max_span_words);
    let q_ws = word_spans(&bp.text, bp.q_span.0, bp.q_span.1);
    if q_pairs.len() != pkt.sq || q_ws.len() != pkt.wq {
        bail!("Question span count mismatch: wq={} vs {} sq={} vs {}", pkt.wq, q_ws.len(), pkt.sq, q_pairs.len());
    }

    let (q1_idx, ent1) = span_scores(&m.q_p1, &q_dual, &q_pos, pkt.wq, d2, &q_pairs);
    let (q2_idx, ent2) = span_scores(&m.q_p2, &q_dual, &q_pos, pkt.wq, d2, &q_pairs);
    let q_ent = 0.5 * (ent1 + ent2);

    let m1 = pkt.inv_hits[q1_idx] as f64;
    let m2 = pkt.inv_hits[q2_idx] as f64;
    let cmp_logit = m.s_cmp[0] as f64 * m1 + m.s_cmp[1] as f64 * m2 + m.s_cmp[2] as f64 * m1 * m2 + m.s_cmp[3] as f64;
    let pc = sigmoid_f64(cmp_logit);

    let mut matched_evidence = Vec::new();
    let mut max_cl = f64::NEG_INFINITY;
    let mut h_a1 = vec![0.0f32; d2];
    let mut h_a2 = vec![0.0f32; d2];
    let mut h_mid = vec![0.0f32; d2];
    let rank = bundle.rank;
    let mut cat96 = vec![0.0f32; 3 * rank];
    let mut hidden32 = vec![0.0f32; m.voice_mlp_0.out_dim];
    let mut logit1 = [0.0f32; 1];

    for (j, cpkt) in pkt.cands.iter().enumerate() {
        let c_dual = norm_concat_dual(&cpkt.c14, &cpkt.c15, &m.stats, true, cpkt.wc, h);
        let c_pos = make_pos(cpkt.wc);
        let c_pairs = contiguous_span_indices(cpkt.wc, bundle.max_span_words);
        let (a1_idx, _) = span_scores(&m.c_p1, &c_dual, &c_pos, cpkt.wc, d2, &c_pairs);
        let (a2_idx, _) = span_scores(&m.c_p2, &c_dual, &c_pos, cpkt.wc, d2, &c_pairs);
        let (s1_a, e1_a) = c_pairs[a1_idx];
        let (s2_a, e2_a) = c_pairs[a2_idx];

        add_span_mean(&c_dual, d2, s1_a, e1_a, &mut h_a1);
        add_span_mean(&c_dual, d2, s2_a, e2_a, &mut h_a2);

        let e1 = e1_a as f32;
        let s2p = s2_a as f32;
        let lo_p = e1.min(s2p);
        let hi_p = (s1_a as f32).max(s2p);
        h_mid.fill(0.0);
        let mut mid_cnt = 0usize;
        for w in 0..cpkt.wc {
            let wf = w as f32;
            if wf > lo_p + 0.1 && wf < hi_p - 0.1 {
                let src = &c_dual[w * d2..(w + 1) * d2];
                for k in 0..d2 {
                    h_mid[k] += src[k];
                }
                mid_cnt += 1;
            }
        }
        if mid_cnt > 0 {
            let inv = 1.0f32 / (mid_cnt as f32);
            for v in h_mid.iter_mut().take(d2) {
                *v *= inv;
            }
        }

        linear_forward(&m.proj_v, &h_a1, &mut cat96[0..rank]);
        linear_forward(&m.proj_v, &h_a2, &mut cat96[rank..2 * rank]);
        linear_forward(&m.proj_v, &h_mid, &mut cat96[2 * rank..3 * rank]);
        linear_forward(&m.voice_mlp_0, &cat96, &mut hidden32);
        for v in hidden32.iter_mut() {
            *v = gelu_exact(*v);
        }
        linear_forward(&m.voice_mlp_2, &hidden32, &mut logit1);
        let is_pas = sigmoid_f64(logit1[0] as f64) >= 0.5;
        let (h_idx, o_idx) = if is_pas { (a2_idx, a1_idx) } else { (a1_idx, a2_idx) };

        let s1 = cpkt.eq_mat[h_idx * pkt.sq + q1_idx] as f64;
        let s2 = cpkt.eq_mat[o_idx * pkt.sq + q2_idx] as f64;
        let cl = m.s_sup[0] as f64 * s1 + m.s_sup[1] as f64 * s2 + m.s_sup[2] as f64 * s1 * s2 + m.s_sup[3] as f64;
        if cl > max_cl {
            max_cl = cl;
        }
        if s1 > 0.5 && s2 > 0.5 {
            let (cs, ce) = bp.cand_spans[j];
            let cws = word_spans(&bp.text, cs, ce);
            matched_evidence.push(MatchedEvidence {
                cand_idx: j,
                sentence: bp.cand_sentences[j].clone(),
                holder_span: span_text(&bp.text, &cws, c_pairs[h_idx]),
                held_span: span_text(&bp.text, &cws, c_pairs[o_idx]),
                exact_id_match: true,
            });
        }
    }

    let ps = if pkt.cands.is_empty() { 0.0 } else { sigmoid_f64(max_cl) };
    let p_raw = [ps, (1.0 - ps) * pc, (1.0 - ps) * (1.0 - pc)];
    let p_adj = if operator_id == "NOT" { [p_raw[1], p_raw[0], p_raw[2]] } else { p_raw };
    let (st_id, margin) = state_and_margin(&p_adj);

    Ok(ModelEvalOut {
        p_adj,
        state_id: st_id,
        margin,
        q_ent,
        q1_str: span_text(&bp.text, &q_ws, q_pairs[q1_idx]),
        q2_str: span_text(&bp.text, &q_ws, q_pairs[q2_idx]),
        in_subj_inv: pkt.inv_hits[q1_idx] > 0.5,
        in_obj_inv: pkt.inv_hits[q2_idx] > 0.5,
        matched_evidence,
        has_both_any: false,
        arg_gate_max: 0.0,
        dir_margin_min: 99.0,
    })
}

fn eval_antisym_premise(
    bundle: &WeightBundle,
    pkt: &PremisePacket,
    norm_q: &str,
    operator_id: &str,
) -> Result<ModelEvalOut> {
    let m = &bundle.antisym;
    let d2 = bundle.dual_dim;
    let h = bundle.hidden;
    let rank = bundle.rank;
    let bp = build_prompt_with_sentence_spans(&pkt.sel_obs, norm_q)?;

    let q_dual = norm_concat_dual(&pkt.q14, &pkt.q15, &m.stats, false, pkt.wq, h);
    let q_pos = make_pos(pkt.wq);
    let q_pairs = contiguous_span_indices(pkt.wq, bundle.max_span_words);
    let q_ws = word_spans(&bp.text, bp.q_span.0, bp.q_span.1);

    let (q1_idx, ent1) = span_scores(&m.q_p1, &q_dual, &q_pos, pkt.wq, d2, &q_pairs);
    let (q2_idx, ent2) = span_scores(&m.q_p2, &q_dual, &q_pos, pkt.wq, d2, &q_pairs);
    let q_ent = 0.5 * (ent1 + ent2);

    let m1 = pkt.inv_hits[q1_idx] as f64;
    let m2 = pkt.inv_hits[q2_idx] as f64;
    let cmp_logit = m.s_cmp[0] as f64 * m1 + m.s_cmp[1] as f64 * m2 + m.s_cmp[2] as f64 * m1 * m2 + m.s_cmp[3] as f64;
    let pc = sigmoid_f64(cmp_logit);

    let mut matched_evidence = Vec::new();
    let mut max_cl = f64::NEG_INFINITY;
    let mut has_both_any = false;
    let mut arg_gate_max = 0.0f64;
    let mut dir_margin_min = 99.0f64;

    let mut h_s = vec![0.0f32; d2];
    let mut h_o = vec![0.0f32; d2];
    let mut h_mid = vec![0.0f32; d2];
    let mut h_left = vec![0.0f32; d2];
    let mut z_s = vec![0.0f32; rank];
    let mut z_o = vec![0.0f32; rank];
    let mut z_mid = vec![0.0f32; rank];
    let mut z_left = vec![0.0f32; rank];
    let mut arg_in = vec![0.0f32; 4 * rank];
    let mut dir_fwd_in = vec![0.0f32; 3 * rank + 1];
    let mut dir_rev_in = vec![0.0f32; 3 * rank + 1];
    let mut h32 = vec![0.0f32; 32];
    let mut out1 = [0.0f32; 1];

    for (j, cpkt) in pkt.cands.iter().enumerate() {
        let sc = cpkt.sc;
        let sq = pkt.sq;
        let mut best_s = 0usize;
        let mut max_ms = f32::NEG_INFINITY;
        let mut best_o = 0usize;
        let mut max_mo = f32::NEG_INFINITY;
        for c_i in 0..sc {
            let ms = cpkt.eq_mat[c_i * sq + q1_idx];
            if ms > max_ms {
                max_ms = ms;
                best_s = c_i;
            }
            let mo = cpkt.eq_mat[c_i * sq + q2_idx];
            if mo > max_mo {
                max_mo = mo;
                best_o = c_i;
            }
        }

        let c_pairs = contiguous_span_indices(cpkt.wc, bundle.max_span_words);
        let (s_s, e_s) = c_pairs[best_s];
        let (s_o, e_o) = c_pairs[best_o];
        let overlap = s_s <= e_o && s_o <= e_s;
        let has_both = max_ms > 0.5 && max_mo > 0.5 && !overlap;

        let cl = if !has_both {
            -20.0f64
        } else {
            let c_dual = norm_concat_dual(&cpkt.c14, &cpkt.c15, &m.stats, true, cpkt.wc, h);
            add_span_mean(&c_dual, d2, s_s, e_s, &mut h_s);
            add_span_mean(&c_dual, d2, s_o, e_o, &mut h_o);

            let s_first_is_s = s_s < s_o;
            let end_left = if s_first_is_s { e_s } else { e_o };
            let start_right = if s_first_is_s { s_o } else { s_s };
            let start_left = if s_first_is_s { s_s } else { s_o };
            let ord_sign = if s_first_is_s { 1.0f32 } else { -1.0f32 };

            h_mid.fill(0.0);
            let mut mid_cnt = 0usize;
            for w in (end_left + 1)..start_right {
                let src = &c_dual[w * d2..(w + 1) * d2];
                for k in 0..d2 {
                    h_mid[k] += src[k];
                }
                mid_cnt += 1;
            }
            if mid_cnt > 0 {
                let inv = 1.0f32 / (mid_cnt as f32);
                for v in h_mid.iter_mut().take(d2) {
                    *v *= inv;
                }
            }

            h_left.fill(0.0);
            if start_left > 0 {
                for w in 0..start_left {
                    let src = &c_dual[w * d2..(w + 1) * d2];
                    for k in 0..d2 {
                        h_left[k] += src[k];
                    }
                }
                let inv = 1.0f32 / (start_left as f32);
                for v in h_left.iter_mut().take(d2) {
                    *v *= inv;
                }
            }

            linear_forward(&m.proj_ent, &h_s, &mut z_s);
            linear_forward(&m.proj_ent, &h_o, &mut z_o);
            linear_forward(&m.proj_ctx, &h_mid, &mut z_mid);
            linear_forward(&m.proj_ctx, &h_left, &mut z_left);

            let (z_la, z_ra) = if s_first_is_s { (&z_s, &z_o) } else { (&z_o, &z_s) };
            arg_in[0..rank].copy_from_slice(z_la);
            arg_in[rank..2 * rank].copy_from_slice(z_ra);
            arg_in[2 * rank..3 * rank].copy_from_slice(&z_mid);
            arg_in[3 * rank..4 * rank].copy_from_slice(&z_left);
            linear_forward(&m.arg_head_0, &arg_in, &mut h32);
            for v in h32.iter_mut() {
                *v = gelu_exact(*v);
            }
            linear_forward(&m.arg_head_2, &h32, &mut out1);
            let arg_logit = out1[0] as f64;

            dir_fwd_in[0..rank].copy_from_slice(&z_s);
            dir_fwd_in[rank..2 * rank].copy_from_slice(&z_o);
            dir_fwd_in[2 * rank..3 * rank].copy_from_slice(&z_mid);
            dir_fwd_in[3 * rank] = ord_sign;
            linear_forward(&m.dir_head_0, &dir_fwd_in, &mut h32);
            for v in h32.iter_mut() {
                *v = gelu_exact(*v);
            }
            linear_forward(&m.dir_head_2, &h32, &mut out1);
            let d_fwd = out1[0] as f64;

            dir_rev_in[0..rank].copy_from_slice(&z_o);
            dir_rev_in[rank..2 * rank].copy_from_slice(&z_s);
            dir_rev_in[2 * rank..3 * rank].copy_from_slice(&z_mid);
            dir_rev_in[3 * rank] = -ord_sign;
            linear_forward(&m.dir_head_0, &dir_rev_in, &mut h32);
            for v in h32.iter_mut() {
                *v = gelu_exact(*v);
            }
            linear_forward(&m.dir_head_2, &h32, &mut out1);
            let d_rev = out1[0] as f64;

            let dir_logit = d_fwd - d_rev;
            let p_arg = sigmoid_f64(arg_logit);
            has_both_any = true;
            if p_arg > arg_gate_max {
                arg_gate_max = p_arg;
            }
            let dm = dir_logit.abs();
            if dm < dir_margin_min {
                dir_margin_min = dm;
            }

            let p_sup_c = (p_arg * sigmoid_f64(dir_logit)).clamp(1e-5, 1.0 - 1e-5);
            (p_sup_c / (1.0 - p_sup_c)).ln()
        };

        if cl > max_cl {
            max_cl = cl;
        }
        if cl > 0.0 {
            let (cs, ce) = bp.cand_spans[j];
            let cws = word_spans(&bp.text, cs, ce);
            matched_evidence.push(MatchedEvidence {
                cand_idx: j,
                sentence: bp.cand_sentences[j].clone(),
                holder_span: span_text(&bp.text, &cws, c_pairs[best_s]),
                held_span: span_text(&bp.text, &cws, c_pairs[best_o]),
                exact_id_match: true,
            });
        }
    }

    let ps = if pkt.cands.is_empty() { 0.0 } else { sigmoid_f64(max_cl) };
    let p_raw = [ps, (1.0 - ps) * pc, (1.0 - ps) * (1.0 - pc)];
    let p_adj = if operator_id == "NOT" { [p_raw[1], p_raw[0], p_raw[2]] } else { p_raw };
    let (st_id, margin) = state_and_margin(&p_adj);

    Ok(ModelEvalOut {
        p_adj,
        state_id: st_id,
        margin,
        q_ent,
        q1_str: span_text(&bp.text, &q_ws, q_pairs[q1_idx]),
        q2_str: span_text(&bp.text, &q_ws, q_pairs[q2_idx]),
        in_subj_inv: pkt.inv_hits[q1_idx] > 0.5,
        in_obj_inv: pkt.inv_hits[q2_idx] > 0.5,
        matched_evidence,
        has_both_any,
        arg_gate_max,
        dir_margin_min,
    })
}

fn state_and_margin(p: &[f64; 3]) -> (usize, f64) {
    let mut best = 0usize;
    if p[1] > p[best] {
        best = 1;
    }
    if p[2] > p[best] {
        best = 2;
    }
    let mut s = *p;
    s.sort_by(|a, b| a.partial_cmp(b).unwrap());
    (best, s[2] - s[1])
}

pub fn evaluate_premise(bundle: &WeightBundle, pkt: &PremisePacket, mode: RuntimeMode) -> Result<PremiseReceipt> {
    let cm = compile_negation_and_modality(&pkt.raw_question);
    let op = cm.operator_id.as_str();
    let norm_q = cm.normalized_question.as_str();

    match mode {
        RuntimeMode::Voice => {
            let rv = eval_voice_premise(bundle, pkt, norm_q, op)?;
            Ok(PremiseReceipt {
                premise_idx: pkt.premise_idx,
                question_text: pkt.raw_question.clone(),
                operator_id: cm.operator_id,
                state: PREMISE_LABELS[rv.state_id].to_string(),
                state_id: rv.state_id,
                probs: rv.p_adj,
                margin: rv.margin,
                q_ptr_entropy: rv.q_ent,
                c_ptr_entropy_max: 0.0,
                selected_q_subj: rv.q1_str,
                selected_q_obj: rv.q2_str,
                in_subj_inventory: rv.in_subj_inv,
                in_obj_inventory: rv.in_obj_inv,
                matched_evidence: rv.matched_evidence,
                envelope_warnings: Vec::new(),
                verification_status: "SINGLE_PASS".to_string(),
            })
        }
        RuntimeMode::HybridFull | RuntimeMode::HybridChecked => {
            let rv = eval_voice_premise(bundle, pkt, norm_q, op)?;
            let r3 = eval_antisym_premise(bundle, pkt, norm_q, op)?;

            let mut p_mix = [0.0f64; 3];
            let mut sum_m = 0.0f64;
            for (k, slot) in p_mix.iter_mut().enumerate() {
                let p3k = r3.p_adj[k].clamp(1e-6, 1.0 - 1e-6);
                let pvk = rv.p_adj[k].clamp(1e-6, 1.0 - 1e-6);
                let m = (bundle.mix_w3 * p3k.ln() + bundle.mix_wv * pvk.ln()).exp();
                *slot = m;
                sum_m += m;
            }
            for slot in &mut p_mix {
                *slot /= sum_m;
            }
            let (mut st_id, margin) = state_and_margin(&p_mix);
            let mut warnings = Vec::new();
            let v_status;

            if mode == RuntimeMode::HybridChecked {
                if r3.q1_str == r3.q2_str {
                    warnings.push("degenerate_same_arg".to_string());
                }
                if r3.q_ent > (bundle.tau_q_ent as f64) || rv.q_ent > (bundle.tau_q_ent as f64) {
                    warnings.push("high_query_entropy".to_string());
                }
                if r3.q1_str != rv.q1_str || r3.q2_str != rv.q2_str {
                    warnings.push("query_span_disagreement".to_string());
                }
                if r3.has_both_any
                    && r3.arg_gate_max > 0.5
                    && st_id != 2
                    && ((r3.state_id != rv.state_id && r3.state_id != 2 && rv.state_id != 2)
                        || r3.dir_margin_min < (bundle.tau_dir as f64))
                {
                    warnings.push("unresolved_direction_conflict".to_string());
                }
                if !warnings.is_empty() {
                    st_id = 2;
                    v_status = "DEFERRED_REVIEW".to_string();
                } else if st_id == 2 {
                    v_status = "CHECKED_UNKNOWN".to_string();
                } else {
                    v_status = "CONSENSUS".to_string();
                }
            } else {
                v_status = "UNCHECKED_HYBRID".to_string();
            }

            let matched = if !rv.matched_evidence.is_empty() {
                rv.matched_evidence
            } else {
                r3.matched_evidence
            };

            Ok(PremiseReceipt {
                premise_idx: pkt.premise_idx,
                question_text: pkt.raw_question.clone(),
                operator_id: cm.operator_id,
                state: PREMISE_LABELS[st_id].to_string(),
                state_id: st_id,
                probs: p_mix,
                margin,
                q_ptr_entropy: r3.q_ent,
                c_ptr_entropy_max: rv.q_ent,
                selected_q_subj: r3.q1_str,
                selected_q_obj: r3.q2_str,
                in_subj_inventory: r3.in_subj_inv,
                in_obj_inventory: r3.in_obj_inv,
                matched_evidence: matched,
                envelope_warnings: warnings,
                verification_status: v_status,
            })
        }
    }
}

pub fn evaluate_episode(bundle: &WeightBundle, ep: &EpisodePacket, mode: RuntimeMode) -> Result<EpisodeResult> {
    let mut receipts = Vec::with_capacity(ep.premises.len());
    let mut blocking = Vec::new();
    let mut unknown = Vec::new();
    let mut supporting = Vec::new();
    let mut effective_states = Vec::with_capacity(ep.premises.len());
    let mut deferred_premise_count = 0usize;

    for pkt in &ep.premises {
        let r = evaluate_premise(bundle, pkt, mode)?;
        if !r.envelope_warnings.is_empty() {
            deferred_premise_count += 1;
        }
        effective_states.push(r.state.clone());
        match r.state_id {
            1 => blocking.push(r.premise_idx),
            2 => unknown.push(r.premise_idx),
            _ => supporting.push(r.premise_idx),
        }
        receipts.push(r);
    }

    let (dec_id, dec_str) = if !blocking.is_empty() {
        (1, "BLOCKED")
    } else if !unknown.is_empty() {
        (2, "UNKNOWN")
    } else {
        (0, "APPLICABLE")
    };

    let ep_status = match mode {
        RuntimeMode::Voice => "SINGLE_PASS",
        RuntimeMode::HybridFull => "UNCHECKED_HYBRID",
        RuntimeMode::HybridChecked => {
            if deferred_premise_count > 0 {
                "DEFERRED_REVIEW"
            } else if dec_id == 2 {
                "CHECKED_UNKNOWN"
            } else {
                "CONSENSUS"
            }
        }
    };

    Ok(EpisodeResult {
        episode_id: ep.episode_id.clone(),
        decision: dec_str.to_string(),
        decision_id: dec_id,
        verification_status: ep_status.to_string(),
        deferred_premise_count,
        effective_premise_states: effective_states,
        blocking_premises: blocking,
        unknown_premises: unknown,
        supporting_premises: supporting,
        premises: receipts,
    })
}
