pub mod state;
pub mod tokenizer;
pub mod weights;

use std::ffi::c_void;
use std::path::Path;
use std::ptr;
use std::sync::Arc;
use std::time::Instant;

use anyhow::{Result, bail};
use memorphosis_core::{GgufFile, apply_inverse_hadamard_signs_1024};
use memorphosis_cpu::{CpuKvFormat, HEAD_DIM, N_Q_HEADS};
use memorphosis_cuda::{CudaApi, CudaContext, CudaGraphExec, DevMem, PinnedHostMem};
use serde::{Deserialize, Serialize};

use crate::state::InferenceState;
use crate::tokenizer::BpeTokenizer;
use crate::weights::{BonsaiWeights, DeltaNetLayerWeights, FullAttnLayerWeights, LayerWeights};

pub const HIDDEN_SIZE: usize = 5120;
pub const FFN_SIZE: usize = 17408;
pub const VOCAB_SIZE: usize = 248_320;
pub const GDN_QKV_SIZE: usize = 10240;
pub const GDN_OUT_SIZE: usize = 6144;
pub const FULL_Q_PROJ_SIZE: usize = 12288;
pub const FULL_KV_PROJ_SIZE: usize = 1024;
pub const FULL_ATTN_OUT_SIZE: usize = 6144;
pub const RMS_EPS: f32 = 1e-6;
pub const ROPE_FREQ_BASE: f32 = 10_000_000.0;
pub const ROPE_DIM: i32 = 64;

pub const MONOID_BUCKETS: [usize; 6] = [256, 512, 1024, 2048, 4096, 8192];
pub const MAX_MONOID_PARTS: usize = 128;

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Serialize, Deserialize)]
pub enum AttentionBackend {
    M00BaselineA0,
    MonoidFixed { r_group: usize, tile_c: usize },
    #[default]
    MonoidEmpiricalA5,
}

pub fn monoid_a5_policy(t_end: usize) -> (usize, usize) {
    if t_end <= 512 {
        (3, 64)
    } else if t_end <= 4096 {
        (6, 64)
    } else {
        (6, 128)
    }
}

pub fn monoid_bucket_for_len(t_end: usize) -> usize {
    let t = t_end.max(1);
    MONOID_BUCKETS
        .iter()
        .copied()
        .find(|&b| b >= t)
        .unwrap_or_else(|| t.next_power_of_two())
}

#[derive(Clone, Debug, Default, Serialize, Deserialize)]
pub struct DecodeAttribution {
    pub backend: String,
    pub context_len: usize,
    pub reps: usize,
    pub bucket_cap: usize,
    pub eager_total_p50_ms: f64,
    pub eager_total_p95_ms: f64,
    pub attn_16layers_p50_ms: f64,
    pub attn_16layers_p95_ms: f64,
    pub rest_64layers_p50_ms: f64,
    pub graph_total_p50_ms: f64,
    pub graph_total_p95_ms: f64,
    pub graph_tok_per_sec_p50: f64,
}

#[derive(Clone, Debug, Default)]
pub struct TensorCapture {
    pub attn_out_raw_blk3: Vec<f32>,
    pub attn_proj_blk3: Vec<f32>,
    pub l_out_blk3: Vec<f32>,
    pub l_out_63: Vec<f32>,
    pub logits: Vec<f32>,
    pub top1_token: u32,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct EngineConfig {
    pub max_gpu_kv_cells: usize,
    pub enable_mtp: bool,
    pub enable_gpu_stage: bool,
    pub cpu_prefix_format: Option<CpuKvFormat>,
    pub attention_backend: AttentionBackend,
}

impl Default for EngineConfig {
    fn default() -> Self {
        Self {
            max_gpu_kv_cells: 4096,
            enable_mtp: true,
            enable_gpu_stage: true,
            cpu_prefix_format: None,
            attention_backend: AttentionBackend::MonoidEmpiricalA5,
        }
    }
}

#[derive(Clone, Debug, Default, Serialize, Deserialize)]
pub struct TraceCheckpoints {
    pub node_0_emb_sum: f64,
    pub input_embed_sum: f64,
    pub attn_norm_0_sum: f64,
    pub qkv_0_sum: f64,
    pub conv_silu_0_sum: f64,
    pub new_state_0_sum: f64,
    pub gdn_out_0_sum: f64,
    pub l_out_0_sum: f64,
    pub attn_norm_3_sum: f64,
    pub qcur_full_3_sum: f64,
    pub kcur_3_sum: f64,
    pub attn_out_3_sum: f64,
    pub l_out_3_sum: f64,
    pub l_out_63_sum: f64,
    pub result_norm_sum: f64,
    pub result_output_sum: f64,
    pub top1_token: u32,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct VerifyOutcome {
    pub accepted_drafts: usize,
    pub committed_tokens: Vec<u32>,
    pub total_step_tokens: usize,
    pub used_rollback: bool,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct GenerationStats {
    pub prompt_tokens: usize,
    pub generated_tokens: Vec<u32>,
    pub text: String,
    pub prefill_ms: f64,
    pub decode_ms: f64,
    pub tok_per_sec: f64,
    pub mtp_accepted_total: usize,
    pub mtp_drafted_total: usize,
}

struct ScratchBuffers {
    hidden: DevMem,        // [5120] f32
    norm_raw: DevMem,      // [5120] f32
    norm_fwht: DevMem,     // [5120] f32
    qkv_cur: DevMem,       // [10240] f32 (also holds eh_proj concat [10240] for MTP!)
    qkv_silu: DevMem,      // [10240] f32
    z_gate: DevMem,        // [6144] f32
    alpha_raw: DevMem,     // [48] f32
    beta_raw: DevMem,      // [48] f32
    gdn_raw: DevMem,       // [6144] f32
    gdn_perm: DevMem,      // [6144] f32
    gdn_fwht: DevMem,      // [6144] f32
    attn_q_full: DevMem,   // [12288] f32
    attn_k: DevMem,        // [1024] f32
    attn_v: DevMem,        // [1024] f32
    attn_q: DevMem,        // [6144] f32
    attn_gate: DevMem,     // [6144] f32
    attn_out_raw: DevMem,  // [6144] f32
    attn_out_fwht: DevMem, // [6144] f32
    attn_m: DevMem,        // [24] f32
    attn_l: DevMem,        // [24] f32
    monoid_pm: DevMem,     // [24 * MAX_MONOID_PARTS] f32 (12 KiB)
    monoid_pl: DevMem,     // [24 * MAX_MONOID_PARTS] f32 (12 KiB)
    monoid_pu: DevMem,     // [24 * MAX_MONOID_PARTS * 256] f32 (3.00 MiB arena; A5 uses <= 1.50 MiB)
    cpu_out: DevMem,       // [6144] f32
    cpu_m: DevMem,         // [24] f32
    cpu_l: DevMem,         // [24] f32
    proj_5120: DevMem,     // [5120] f32
    ffn_gate: DevMem,      // [17408] f32
    ffn_up: DevMem,        // [17408] f32
    ffn_swiglu: DevMem,    // [17408] f32
    ffn_fwht: DevMem,      // [17408] f32
    blk_max_val: DevMem,   // [1940] f32
    blk_max_idx: DevMem,   // [1940] i32
    out_token_idx: DevMem, // [1] i32
    step_pos: DevMem,      // [2] i32 ([pos, pos+1])
    logits: Option<DevMem>,// [248320] f32 (lazy allocated only if full logits requested!)
    mtp_hidden: DevMem,    // [5120] f32
    pinned_emb: PinnedHostMem, // [5120 * 4] bytes
    pinned_pos: PinnedHostMem, // [2 * 4] bytes
    pinned_tok: PinnedHostMem, // [4] bytes
}

impl ScratchBuffers {
    fn alloc(api: &Arc<CudaApi>) -> Result<Self> {
        let lm_blocks = VOCAB_SIZE.div_ceil(128);
        Ok(Self {
            hidden: DevMem::alloc(Arc::clone(api), HIDDEN_SIZE * 4)?,
            norm_raw: DevMem::alloc(Arc::clone(api), HIDDEN_SIZE * 4)?,
            norm_fwht: DevMem::alloc(Arc::clone(api), HIDDEN_SIZE * 4)?,
            qkv_cur: DevMem::alloc(Arc::clone(api), GDN_QKV_SIZE * 4)?,
            qkv_silu: DevMem::alloc(Arc::clone(api), GDN_QKV_SIZE * 4)?,
            z_gate: DevMem::alloc(Arc::clone(api), GDN_OUT_SIZE * 4)?,
            alpha_raw: DevMem::alloc(Arc::clone(api), 48 * 4)?,
            beta_raw: DevMem::alloc(Arc::clone(api), 48 * 4)?,
            gdn_raw: DevMem::alloc(Arc::clone(api), GDN_OUT_SIZE * 4)?,
            gdn_perm: DevMem::alloc(Arc::clone(api), GDN_OUT_SIZE * 4)?,
            gdn_fwht: DevMem::alloc(Arc::clone(api), GDN_OUT_SIZE * 4)?,
            attn_q_full: DevMem::alloc(Arc::clone(api), FULL_Q_PROJ_SIZE * 4)?,
            attn_k: DevMem::alloc(Arc::clone(api), FULL_KV_PROJ_SIZE * 4)?,
            attn_v: DevMem::alloc(Arc::clone(api), FULL_KV_PROJ_SIZE * 4)?,
            attn_q: DevMem::alloc(Arc::clone(api), FULL_ATTN_OUT_SIZE * 4)?,
            attn_gate: DevMem::alloc(Arc::clone(api), FULL_ATTN_OUT_SIZE * 4)?,
            attn_out_raw: DevMem::alloc(Arc::clone(api), FULL_ATTN_OUT_SIZE * 4)?,
            attn_out_fwht: DevMem::alloc(Arc::clone(api), FULL_ATTN_OUT_SIZE * 4)?,
            attn_m: DevMem::alloc(Arc::clone(api), N_Q_HEADS * 4)?,
            attn_l: DevMem::alloc(Arc::clone(api), N_Q_HEADS * 4)?,
            monoid_pm: DevMem::alloc(Arc::clone(api), N_Q_HEADS * MAX_MONOID_PARTS * 4)?,
            monoid_pl: DevMem::alloc(Arc::clone(api), N_Q_HEADS * MAX_MONOID_PARTS * 4)?,
            monoid_pu: DevMem::alloc(Arc::clone(api), N_Q_HEADS * MAX_MONOID_PARTS * HEAD_DIM * 4)?,
            cpu_out: DevMem::alloc(Arc::clone(api), FULL_ATTN_OUT_SIZE * 4)?,
            cpu_m: DevMem::alloc(Arc::clone(api), N_Q_HEADS * 4)?,
            cpu_l: DevMem::alloc(Arc::clone(api), N_Q_HEADS * 4)?,
            proj_5120: DevMem::alloc(Arc::clone(api), HIDDEN_SIZE * 4)?,
            ffn_gate: DevMem::alloc(Arc::clone(api), FFN_SIZE * 4)?,
            ffn_up: DevMem::alloc(Arc::clone(api), FFN_SIZE * 4)?,
            ffn_swiglu: DevMem::alloc(Arc::clone(api), FFN_SIZE * 4)?,
            ffn_fwht: DevMem::alloc(Arc::clone(api), FFN_SIZE * 4)?,
            blk_max_val: DevMem::alloc(Arc::clone(api), lm_blocks * 4)?,
            blk_max_idx: DevMem::alloc(Arc::clone(api), lm_blocks * 4)?,
            out_token_idx: DevMem::alloc(Arc::clone(api), 4)?,
            step_pos: DevMem::alloc(Arc::clone(api), 8)?,
            logits: None,
            mtp_hidden: DevMem::alloc(Arc::clone(api), HIDDEN_SIZE * 4)?,
            pinned_emb: PinnedHostMem::alloc_mapped(Arc::clone(api), HIDDEN_SIZE * 4)?,
            pinned_pos: PinnedHostMem::alloc_mapped(Arc::clone(api), 8)?,
            pinned_tok: PinnedHostMem::alloc_mapped(Arc::clone(api), 4)?,
        })
    }
}

pub struct BonsaiEngine {
    pub ctx: CudaContext,
    pub weights: BonsaiWeights,
    pub tokenizer: BpeTokenizer,
    pub state: InferenceState,
    scratch: ScratchBuffers,
    attention_backend: AttentionBackend,
    decode_graph: Option<CudaGraphExec>,
    monoid_bucket_graphs: std::collections::HashMap<usize, CudaGraphExec>,
    pub load_ms: f64,
    pub vram_free_after_load_bytes: usize,
    pub vram_total_bytes: usize,
}

fn sum_dev_f32(mem: &DevMem, n: usize) -> Result<f64> {
    let mut host = vec![0.0f32; n];
    mem.copy_d2h(unsafe { std::slice::from_raw_parts_mut(host.as_mut_ptr() as *mut u8, n * 4) })?;
    Ok(host.iter().map(|&v| v as f64).sum())
}

fn read_dev_f32(mem: &DevMem, n: usize) -> Result<Vec<f32>> {
    let mut host = vec![0.0f32; n];
    mem.copy_d2h(unsafe { std::slice::from_raw_parts_mut(host.as_mut_ptr() as *mut u8, n * 4) })?;
    Ok(host)
}

fn p50_p95_ms(vals: &[f64]) -> (f64, f64) {
    let mut s = vals.to_vec();
    s.sort_by(|a, b| a.total_cmp(b));
    let n = s.len();
    if n == 0 {
        return (0.0, 0.0);
    }
    (s[n / 2], s[(((n as f64) * 0.95) as usize).min(n - 1)])
}

impl BonsaiEngine {
    pub fn load(model_path: &Path, cfg: EngineConfig) -> Result<Self> {
        let t0 = Instant::now();
        let gguf = GgufFile::open(model_path)?;
        let tokenizer = BpeTokenizer::from_gguf(&gguf);
        let ctx = CudaContext::new()?;
        let weights = BonsaiWeights::load(&ctx, &gguf, cfg.enable_mtp)?;
        let state = InferenceState::alloc(
            Arc::clone(&ctx.api),
            cfg.max_gpu_kv_cells,
            weights.mtp.is_some(),
            cfg.enable_gpu_stage,
            cfg.cpu_prefix_format,
        )?;
        let scratch = ScratchBuffers::alloc(&ctx.api)?;
        let (free_b, total_b) = ctx.api.mem_info()?;
        let mut engine = Self {
            ctx,
            weights,
            tokenizer,
            state,
            scratch,
            attention_backend: cfg.attention_backend,
            decode_graph: None,
            monoid_bucket_graphs: std::collections::HashMap::new(),
            load_ms: t0.elapsed().as_secs_f64() * 1e3,
            vram_free_after_load_bytes: free_b,
            vram_total_bytes: total_b,
        };
        engine.state.reset(&engine.ctx.stream)?;
        Ok(engine)
    }

    pub fn attention_backend(&self) -> AttentionBackend {
        self.attention_backend
    }

    pub fn set_attention_backend(&mut self, backend: AttentionBackend) {
        if self.attention_backend != backend {
            self.attention_backend = backend;
            self.decode_graph = None;
            self.monoid_bucket_graphs.clear();
        }
    }

    pub fn cached_monoid_buckets(&self) -> Vec<usize> {
        let mut keys: Vec<usize> = self.monoid_bucket_graphs.keys().copied().collect();
        keys.sort_unstable();
        keys
    }

    pub fn reset_session(&mut self) -> Result<()> {
        self.state.reset(&self.ctx.stream)
    }

    fn prepare_token_embedding(&mut self, token_id: u32, raw_sum: Option<&mut f64>, emb_sum: Option<&mut f64>) -> Result<()> {
        let host_slice = unsafe {
            std::slice::from_raw_parts_mut(self.scratch.pinned_emb.ptr as *mut f32, HIDDEN_SIZE)
        };
        self.weights.cpu_token_embd.lookup_row(token_id as usize, host_slice)?;
        if let Some(rs) = raw_sum {
            *rs += host_slice.iter().map(|&v| v as f64).sum::<f64>();
        }
        apply_inverse_hadamard_signs_1024(host_slice, &self.weights.signs_5120_i32)?;
        if let Some(es) = emb_sum {
            *es += host_slice.iter().map(|&v| v as f64).sum::<f64>();
        }
        self.scratch
            .hidden
            .copy_h2d_async(self.scratch.pinned_emb.ptr, HIDDEN_SIZE * 4, self.ctx.stream.raw)
    }

    fn launch_rmsnorm(&self, x: *mut c_void, w: *mut c_void, out: *mut c_void, dim: i32) -> Result<()> {
        let f = self.ctx.fn_ptr("rmsnorm_f32")?;
        let mut px = x;
        let mut pw = w;
        let mut po = out;
        let mut d = dim;
        let mut mask = 0i32;
        let mut eps = RMS_EPS;
        let mut args: [*mut c_void; 6] = [
            (&mut px as *mut *mut c_void) as *mut c_void,
            (&mut pw as *mut *mut c_void) as *mut c_void,
            (&mut po as *mut *mut c_void) as *mut c_void,
            (&mut d as *mut i32) as *mut c_void,
            (&mut mask as *mut i32) as *mut c_void,
            (&mut eps as *mut f32) as *mut c_void,
        ];
        unsafe { self.ctx.module.launch(f, (1, 1, 1), (256, 1, 1), 0, self.ctx.stream.raw, &mut args) }
    }

    fn launch_fused_norm_fwht_5120(
        &self,
        x: *mut c_void,
        w: *mut c_void,
        norm_out: *mut c_void,
        fwht_out: *mut c_void,
    ) -> Result<()> {
        let f = self.ctx.fn_ptr("fused_rmsnorm_signs_fwht_5120")?;
        let mut px = x;
        let mut pw = w;
        let mut ps = self.weights.d_signs_5120.ptr;
        let mut pn = norm_out;
        let mut po = fwht_out;
        let mut eps = RMS_EPS;
        let mut args: [*mut c_void; 6] = [
            (&mut px as *mut *mut c_void) as *mut c_void,
            (&mut pw as *mut *mut c_void) as *mut c_void,
            (&mut ps as *mut *mut c_void) as *mut c_void,
            (&mut pn as *mut *mut c_void) as *mut c_void,
            (&mut po as *mut *mut c_void) as *mut c_void,
            (&mut eps as *mut f32) as *mut c_void,
        ];
        unsafe { self.ctx.module.launch(f, (1, 1, 1), (512, 1, 1), 0, self.ctx.stream.raw, &mut args) }
    }

    fn launch_fwht_signs(&self, x: *mut c_void, signs: *mut c_void, out: *mut c_void, dim: i32) -> Result<()> {
        let f = self.ctx.fn_ptr("fwht1024_signs_f32")?;
        let mut px = x;
        let mut ps = signs;
        let mut po = out;
        let mut d = dim;
        let mut mode = 0i32;
        let mut args: [*mut c_void; 5] = [
            (&mut px as *mut *mut c_void) as *mut c_void,
            (&mut ps as *mut *mut c_void) as *mut c_void,
            (&mut po as *mut *mut c_void) as *mut c_void,
            (&mut d as *mut i32) as *mut c_void,
            (&mut mode as *mut i32) as *mut c_void,
        ];
        unsafe {
            self.ctx
                .module
                .launch(f, (1, (dim / 1024) as u32, 1), (512, 1, 1), 0, self.ctx.stream.raw, &mut args)
        }
    }

    fn launch_soa_gemv(&self, mat: &crate::weights::GpuSoaMatrix, x: *mut c_void, y: *mut c_void) -> Result<()> {
        let f = self.ctx.fn_ptr("ptq1_soa_k_major_4warp_f32")?;
        let mut pw = mat.ptr();
        let mut px = x;
        let mut py = y;
        let mut nr = mat.n_rows as i32;
        let mut kc = mat.k_cols as i32;
        let mut args: [*mut c_void; 5] = [
            (&mut pw as *mut *mut c_void) as *mut c_void,
            (&mut px as *mut *mut c_void) as *mut c_void,
            (&mut py as *mut *mut c_void) as *mut c_void,
            (&mut nr as *mut i32) as *mut c_void,
            (&mut kc as *mut i32) as *mut c_void,
        ];
        unsafe {
            self.ctx.module.launch(
                f,
                (mat.n_rows.div_ceil(32) as u32, 1, 1),
                (128, 1, 1),
                0,
                self.ctx.stream.raw,
                &mut args,
            )
        }
    }

    fn launch_f32_gemv(&self, w: *mut c_void, x: *mut c_void, y: *mut c_void, n_rows: i32, k_cols: i32) -> Result<()> {
        let f = self.ctx.fn_ptr("f32_gemv_f32")?;
        let mut pw = w;
        let mut px = x;
        let mut py = y;
        let mut nr = n_rows;
        let mut kc = k_cols;
        let mut args: [*mut c_void; 5] = [
            (&mut pw as *mut *mut c_void) as *mut c_void,
            (&mut px as *mut *mut c_void) as *mut c_void,
            (&mut py as *mut *mut c_void) as *mut c_void,
            (&mut nr as *mut i32) as *mut c_void,
            (&mut kc as *mut i32) as *mut c_void,
        ];
        unsafe {
            self.ctx
                .module
                .launch(f, ((n_rows as usize).div_ceil(4) as u32, 1, 1), (128, 1, 1), 0, self.ctx.stream.raw, &mut args)
        }
    }

    fn launch_q4_gemv(&self, w: *mut c_void, x: *mut c_void, y: *mut c_void, n_rows: i32, k_cols: i32) -> Result<()> {
        let f = self.ctx.fn_ptr("q4_0_gemv_f32")?;
        let mut pw = w;
        let mut px = x;
        let mut py = y;
        let mut nr = n_rows;
        let mut kc = k_cols;
        let mut args: [*mut c_void; 5] = [
            (&mut pw as *mut *mut c_void) as *mut c_void,
            (&mut px as *mut *mut c_void) as *mut c_void,
            (&mut py as *mut *mut c_void) as *mut c_void,
            (&mut nr as *mut i32) as *mut c_void,
            (&mut kc as *mut i32) as *mut c_void,
        ];
        unsafe {
            self.ctx
                .module
                .launch(f, ((n_rows as usize).div_ceil(4) as u32, 1, 1), (128, 1, 1), 0, self.ctx.stream.raw, &mut args)
        }
    }

    fn launch_ffn(&self, gate: &crate::weights::GpuSoaMatrix, up: &crate::weights::GpuSoaMatrix, down: &crate::weights::GpuSoaMatrix, post_norm: &DevMem) -> Result<()> {
        self.launch_fused_norm_fwht_5120(
            self.scratch.hidden.ptr,
            post_norm.ptr,
            ptr::null_mut(),
            self.scratch.norm_fwht.ptr,
        )?;
        self.launch_soa_gemv(gate, self.scratch.norm_fwht.ptr, self.scratch.ffn_gate.ptr)?;
        self.launch_soa_gemv(up, self.scratch.norm_fwht.ptr, self.scratch.ffn_up.ptr)?;

        let f_swi = self.ctx.fn_ptr("swiglu_f32")?;
        let mut pg = self.scratch.ffn_gate.ptr;
        let mut pu = self.scratch.ffn_up.ptr;
        let mut po = self.scratch.ffn_swiglu.ptr;
        let mut n = FFN_SIZE as i32;
        let mut args: [*mut c_void; 4] = [
            (&mut pg as *mut *mut c_void) as *mut c_void,
            (&mut pu as *mut *mut c_void) as *mut c_void,
            (&mut po as *mut *mut c_void) as *mut c_void,
            (&mut n as *mut i32) as *mut c_void,
        ];
        unsafe {
            self.ctx
                .module
                .launch(f_swi, ((FFN_SIZE / 256) as u32, 1, 1), (256, 1, 1), 0, self.ctx.stream.raw, &mut args)?;
        }

        self.launch_fwht_signs(
            self.scratch.ffn_swiglu.ptr,
            self.weights.d_signs_17408.ptr,
            self.scratch.ffn_fwht.ptr,
            FFN_SIZE as i32,
        )?;
        self.launch_soa_gemv(down, self.scratch.ffn_fwht.ptr, self.scratch.proj_5120.ptr)?;

        let f_add = self.ctx.fn_ptr("add_inplace_f32")?;
        let mut pa = self.scratch.hidden.ptr;
        let mut pb = self.scratch.proj_5120.ptr;
        let mut nh = HIDDEN_SIZE as i32;
        let mut a_args: [*mut c_void; 3] = [
            (&mut pa as *mut *mut c_void) as *mut c_void,
            (&mut pb as *mut *mut c_void) as *mut c_void,
            (&mut nh as *mut i32) as *mut c_void,
        ];
        unsafe {
            self.ctx
                .module
                .launch(f_add, ((HIDDEN_SIZE / 256) as u32, 1, 1), (256, 1, 1), 0, self.ctx.stream.raw, &mut a_args)
        }
    }

    fn launch_deltanet_layer(
        &self,
        lw: &DeltaNetLayerWeights,
        delta_idx: usize,
        mut trace: Option<&mut TraceCheckpoints>,
    ) -> Result<()> {
        let ds = &self.state.deltas[delta_idx];
        self.launch_fused_norm_fwht_5120(
            self.scratch.hidden.ptr,
            lw.attn_norm.ptr,
            self.scratch.norm_raw.ptr,
            self.scratch.norm_fwht.ptr,
        )?;
        if let Some(t) = trace.as_deref_mut().filter(|_| delta_idx == 0) {
            self.ctx.stream.sync()?;
            t.attn_norm_0_sum += sum_dev_f32(&self.scratch.norm_raw, HIDDEN_SIZE)?;
        }

        self.launch_soa_gemv(&lw.attn_qkv, self.scratch.norm_fwht.ptr, self.scratch.qkv_cur.ptr)?;
        if let Some(t) = trace.as_deref_mut().filter(|_| delta_idx == 0) {
            self.ctx.stream.sync()?;
            t.qkv_0_sum += sum_dev_f32(&self.scratch.qkv_cur, GDN_QKV_SIZE)?;
        }

        self.launch_soa_gemv(&lw.attn_gate, self.scratch.norm_fwht.ptr, self.scratch.z_gate.ptr)?;
        self.launch_f32_gemv(
            lw.ssm_alpha.ptr,
            self.scratch.norm_raw.ptr,
            self.scratch.alpha_raw.ptr,
            48,
            HIDDEN_SIZE as i32,
        )?;
        self.launch_f32_gemv(
            lw.ssm_beta.ptr,
            self.scratch.norm_raw.ptr,
            self.scratch.beta_raw.ptr,
            48,
            HIDDEN_SIZE as i32,
        )?;

        // Conv1D + SiLU
        let f_conv = self.ctx.fn_ptr("fused_conv1d_silu_step")?;
        let mut pq = self.scratch.qkv_cur.ptr;
        let mut pc = ds.conv.ptr;
        let mut pw = lw.ssm_conv1d.ptr;
        let mut po = self.scratch.qkv_silu.ptr;
        let mut rm = 1i32;
        let mut cm = 1i32;
        let mut c_args: [*mut c_void; 6] = [
            (&mut pq as *mut *mut c_void) as *mut c_void,
            (&mut pc as *mut *mut c_void) as *mut c_void,
            (&mut pw as *mut *mut c_void) as *mut c_void,
            (&mut po as *mut *mut c_void) as *mut c_void,
            (&mut rm as *mut i32) as *mut c_void,
            (&mut cm as *mut i32) as *mut c_void,
        ];
        unsafe {
            self.ctx
                .module
                .launch(f_conv, ((GDN_QKV_SIZE / 256) as u32, 1, 1), (256, 1, 1), 0, self.ctx.stream.raw, &mut c_args)?;
        }
        if let Some(t) = trace.as_deref_mut().filter(|_| delta_idx == 0) {
            self.ctx.stream.sync()?;
            t.conv_silu_0_sum += sum_dev_f32(&self.scratch.qkv_silu, GDN_QKV_SIZE)?;
        }

        // L2 norm Q/K
        let f_l2 = self.ctx.fn_ptr("l2_norm_qk_gdn_inplace")?;
        let mut ps = self.scratch.qkv_silu.ptr;
        let mut eps = RMS_EPS;
        let mut l2_args: [*mut c_void; 2] = [
            (&mut ps as *mut *mut c_void) as *mut c_void,
            (&mut eps as *mut f32) as *mut c_void,
        ];
        unsafe {
            self.ctx
                .module
                .launch(f_l2, (32, 1, 1), (128, 1, 1), 0, self.ctx.stream.raw, &mut l2_args)?;
        }

        // DeltaNet state step
        let f_gdn = self.ctx.fn_ptr("gdn_recurrent_step_tiles_f32")?;
        let mut pqk = self.scratch.qkv_silu.ptr;
        let mut pal = self.scratch.alpha_raw.ptr;
        let mut pbe = self.scratch.beta_raw.ptr;
        let mut pdt = lw.ssm_dt_bias.ptr;
        let mut pa = lw.ssm_a.ptr;
        let mut pst_in = ds.ssm.ptr;
        let mut pst_out = ds.ssm.ptr;
        let mut par = self.scratch.gdn_raw.ptr;
        let mut g_cm = 1i32;
        let mut g_args: [*mut c_void; 9] = [
            (&mut pqk as *mut *mut c_void) as *mut c_void,
            (&mut pal as *mut *mut c_void) as *mut c_void,
            (&mut pbe as *mut *mut c_void) as *mut c_void,
            (&mut pdt as *mut *mut c_void) as *mut c_void,
            (&mut pa as *mut *mut c_void) as *mut c_void,
            (&mut pst_in as *mut *mut c_void) as *mut c_void,
            (&mut pst_out as *mut *mut c_void) as *mut c_void,
            (&mut par as *mut *mut c_void) as *mut c_void,
            (&mut g_cm as *mut i32) as *mut c_void,
        ];
        unsafe {
            self.ctx
                .module
                .launch(f_gdn, (48, 16, 1), (256, 1, 1), 0, self.ctx.stream.raw, &mut g_args)?;
        }
        if let Some(t) = trace.as_deref_mut().filter(|_| delta_idx == 0) {
            self.ctx.stream.sync()?;
            t.new_state_0_sum = sum_dev_f32(&ds.ssm, 48 * 128 * 128)?;
        }

        // RMSNorm + ssm_norm + SwiGLU(z) + GDN V perm + signs.6144
        let f_perm = self.ctx.fn_ptr("fused_gdn_norm_swiglu_perm_signs")?;
        let mut praw = self.scratch.gdn_raw.ptr;
        let mut pz = self.scratch.z_gate.ptr;
        let mut psn = lw.ssm_norm.ptr;
        let mut psig = self.weights.d_signs_6144.ptr;
        let mut pout = self.scratch.gdn_perm.ptr;
        let mut feps = RMS_EPS;
        let mut p_args: [*mut c_void; 6] = [
            (&mut praw as *mut *mut c_void) as *mut c_void,
            (&mut pz as *mut *mut c_void) as *mut c_void,
            (&mut psn as *mut *mut c_void) as *mut c_void,
            (&mut psig as *mut *mut c_void) as *mut c_void,
            (&mut pout as *mut *mut c_void) as *mut c_void,
            (&mut feps as *mut f32) as *mut c_void,
        ];
        unsafe {
            self.ctx
                .module
                .launch(f_perm, (48, 1, 1), (128, 1, 1), 0, self.ctx.stream.raw, &mut p_args)?;
        }
        if let Some(t) = trace.as_deref_mut().filter(|_| delta_idx == 0) {
            self.ctx.stream.sync()?;
            // final_output-0 before signs has sum=15.266025; check permutation/norm sum
            let mut host = vec![0.0f32; GDN_OUT_SIZE];
            self.scratch
                .gdn_perm
                .copy_d2h(unsafe { std::slice::from_raw_parts_mut(host.as_mut_ptr() as *mut u8, GDN_OUT_SIZE * 4) })?;
            let mut s6144 = vec![0.0f32; GDN_OUT_SIZE];
            self.weights
                .d_signs_6144
                .copy_d2h(unsafe { std::slice::from_raw_parts_mut(s6144.as_mut_ptr() as *mut u8, GDN_OUT_SIZE * 4) })?;
            t.gdn_out_0_sum += host.iter().zip(s6144.iter()).map(|(&a, &b)| (a * b) as f64).sum::<f64>();
        }

        // FWHT-1024 on 6144 dims (signs already applied in fused_gdn_norm_swiglu_perm_signs!)
        let f_fw = self.ctx.fn_ptr("fwht1024_signs_f32")?;
        let mut px = self.scratch.gdn_perm.ptr;
        let mut ps_null: *mut c_void = ptr::null_mut();
        let mut po_fw = self.scratch.gdn_fwht.ptr;
        let mut d6 = GDN_OUT_SIZE as i32;
        let mut mode2 = 2i32;
        let mut fw_args: [*mut c_void; 5] = [
            (&mut px as *mut *mut c_void) as *mut c_void,
            (&mut ps_null as *mut *mut c_void) as *mut c_void,
            (&mut po_fw as *mut *mut c_void) as *mut c_void,
            (&mut d6 as *mut i32) as *mut c_void,
            (&mut mode2 as *mut i32) as *mut c_void,
        ];
        unsafe {
            self.ctx
                .module
                .launch(f_fw, (1, 6, 1), (512, 1, 1), 0, self.ctx.stream.raw, &mut fw_args)?;
        }
        self.launch_soa_gemv(&lw.ssm_out, self.scratch.gdn_fwht.ptr, self.scratch.proj_5120.ptr)?;

        let f_add = self.ctx.fn_ptr("add_inplace_f32")?;
        let mut pa = self.scratch.hidden.ptr;
        let mut pb = self.scratch.proj_5120.ptr;
        let mut nh = HIDDEN_SIZE as i32;
        let mut a_args: [*mut c_void; 3] = [
            (&mut pa as *mut *mut c_void) as *mut c_void,
            (&mut pb as *mut *mut c_void) as *mut c_void,
            (&mut nh as *mut i32) as *mut c_void,
        ];
        unsafe {
            self.ctx
                .module
                .launch(f_add, ((HIDDEN_SIZE / 256) as u32, 1, 1), (256, 1, 1), 0, self.ctx.stream.raw, &mut a_args)?;
        }

        self.launch_ffn(&lw.ffn_gate, &lw.ffn_up, &lw.ffn_down, &lw.post_attention_norm)?;
        if let Some(t) = trace.filter(|_| delta_idx == 0) {
            self.ctx.stream.sync()?;
            t.l_out_0_sum += sum_dev_f32(&self.scratch.hidden, HIDDEN_SIZE)?;
        }
        Ok(())
    }

    fn resolve_monoid_params(&self, len_hint: usize) -> Option<(usize, usize)> {
        match self.attention_backend {
            AttentionBackend::M00BaselineA0 => None,
            AttentionBackend::MonoidEmpiricalA5 => Some(monoid_a5_policy(len_hint)),
            AttentionBackend::MonoidFixed { r_group, tile_c } => Some((r_group, tile_c)),
        }
    }

    fn launch_monoid_attention(
        &self,
        kv: &crate::state::LayerKvCache,
        use_dyn_pos: bool,
        t_end_scalar: usize,
        r_group: usize,
        tile_c: usize,
        p_stride: usize,
    ) -> Result<()> {
        if p_stride == 0 || p_stride > MAX_MONOID_PARTS {
            bail!(
                "monoid p_stride {} out of bounds [1..={}] (tile_c={})",
                p_stride,
                MAX_MONOID_PARTS,
                tile_c
            );
        }
        let mut pq = self.scratch.attn_q.ptr;
        let mut pkc = kv.k_f16.ptr;
        let mut pvc = kv.v_f16.ptr;
        let mut ppm = self.scratch.monoid_pm.ptr;
        let mut ppl = self.scratch.monoid_pl.ptr;
        let mut ppu = self.scratch.monoid_pu.ptr;
        let mut pte_dev = if use_dyn_pos {
            unsafe { self.scratch.step_pos.ptr.add(4) }
        } else {
            ptr::null_mut()
        };
        let mut te_scalar = t_end_scalar as i32;
        let mut tc = tile_c as i32;
        let mut ps = p_stride as i32;
        let mut rg = r_group as i32;
        let mut sc = 1.0f32 / (HEAD_DIM as f32).sqrt();

        if r_group == 1 {
            let f_a = self.ctx.fn_ptr("monoid_attn_stage_a_r1_fp16")?;
            let mut a_args: [*mut c_void; 11] = [
                (&mut pq as *mut *mut c_void) as *mut c_void,
                (&mut pkc as *mut *mut c_void) as *mut c_void,
                (&mut pvc as *mut *mut c_void) as *mut c_void,
                (&mut ppm as *mut *mut c_void) as *mut c_void,
                (&mut ppl as *mut *mut c_void) as *mut c_void,
                (&mut ppu as *mut *mut c_void) as *mut c_void,
                (&mut pte_dev as *mut *mut c_void) as *mut c_void,
                (&mut te_scalar as *mut i32) as *mut c_void,
                (&mut tc as *mut i32) as *mut c_void,
                (&mut ps as *mut i32) as *mut c_void,
                (&mut sc as *mut f32) as *mut c_void,
            ];
            unsafe {
                self.ctx.module.launch(
                    f_a,
                    (4, p_stride as u32, 6),
                    (32, 1, 1),
                    0,
                    self.ctx.stream.raw,
                    &mut a_args,
                )?;
            }
        } else {
            if !matches!(r_group, 2 | 3 | 6) {
                bail!("unsupported monoid r_group {r_group}; expected 1, 2, 3, or 6");
            }
            let f_a = self.ctx.fn_ptr("monoid_attn_stage_a_grouped_fp16")?;
            let mut a_args: [*mut c_void; 12] = [
                (&mut pq as *mut *mut c_void) as *mut c_void,
                (&mut pkc as *mut *mut c_void) as *mut c_void,
                (&mut pvc as *mut *mut c_void) as *mut c_void,
                (&mut ppm as *mut *mut c_void) as *mut c_void,
                (&mut ppl as *mut *mut c_void) as *mut c_void,
                (&mut ppu as *mut *mut c_void) as *mut c_void,
                (&mut pte_dev as *mut *mut c_void) as *mut c_void,
                (&mut te_scalar as *mut i32) as *mut c_void,
                (&mut tc as *mut i32) as *mut c_void,
                (&mut ps as *mut i32) as *mut c_void,
                (&mut rg as *mut i32) as *mut c_void,
                (&mut sc as *mut f32) as *mut c_void,
            ];
            unsafe {
                self.ctx.module.launch(
                    f_a,
                    (4, p_stride as u32, (6 / r_group) as u32),
                    ((32 * r_group) as u32, 1, 1),
                    0,
                    self.ctx.stream.raw,
                    &mut a_args,
                )?;
            }
        }

        let f_b = self.ctx.fn_ptr("monoid_attn_stage_b_merge_gate_fp16")?;
        let mut ppm_b = self.scratch.monoid_pm.ptr;
        let mut ppl_b = self.scratch.monoid_pl.ptr;
        let mut ppu_b = self.scratch.monoid_pu.ptr;
        let mut pga = self.scratch.attn_gate.ptr;
        let mut pout = self.scratch.attn_out_raw.ptr;
        let mut pte_b = pte_dev;
        let mut te_b = t_end_scalar as i32;
        let mut tc_b = tile_c as i32;
        let mut ps_b = p_stride as i32;
        let mut b_args: [*mut c_void; 9] = [
            (&mut ppm_b as *mut *mut c_void) as *mut c_void,
            (&mut ppl_b as *mut *mut c_void) as *mut c_void,
            (&mut ppu_b as *mut *mut c_void) as *mut c_void,
            (&mut pga as *mut *mut c_void) as *mut c_void,
            (&mut pout as *mut *mut c_void) as *mut c_void,
            (&mut pte_b as *mut *mut c_void) as *mut c_void,
            (&mut te_b as *mut i32) as *mut c_void,
            (&mut tc_b as *mut i32) as *mut c_void,
            (&mut ps_b as *mut i32) as *mut c_void,
        ];
        unsafe {
            self.ctx
                .module
                .launch(f_b, (24, 1, 1), (256, 1, 1), 0, self.ctx.stream.raw, &mut b_args)
        }
    }

    #[allow(clippy::too_many_arguments)]
    fn launch_full_attn_layer_gpu(
        &self,
        lw: &FullAttnLayerWeights,
        full_idx: usize,
        use_dyn_pos: bool,
        pos_or_bucket: usize,
        mut trace: Option<&mut TraceCheckpoints>,
        mut tap: Option<&mut TensorCapture>,
        attn_time_ms: Option<&mut f64>,
    ) -> Result<()> {
        let kv = &self.state.kvs[full_idx];
        self.launch_fused_norm_fwht_5120(
            self.scratch.hidden.ptr,
            lw.attn_norm.ptr,
            self.scratch.norm_raw.ptr,
            self.scratch.norm_fwht.ptr,
        )?;
        if let Some(t) = trace.as_deref_mut().filter(|_| full_idx == 0) {
            self.ctx.stream.sync()?;
            t.attn_norm_3_sum += sum_dev_f32(&self.scratch.norm_raw, HIDDEN_SIZE)?;
        }

        self.launch_soa_gemv(&lw.attn_q, self.scratch.norm_fwht.ptr, self.scratch.attn_q_full.ptr)?;
        self.launch_soa_gemv(&lw.attn_k, self.scratch.norm_fwht.ptr, self.scratch.attn_k.ptr)?;
        self.launch_soa_gemv(&lw.attn_v, self.scratch.norm_fwht.ptr, self.scratch.attn_v.ptr)?;
        if let Some(t) = trace.as_deref_mut().filter(|_| full_idx == 0) {
            self.ctx.stream.sync()?;
            t.qcur_full_3_sum += sum_dev_f32(&self.scratch.attn_q_full, FULL_Q_PROJ_SIZE)?;
            t.kcur_3_sum += sum_dev_f32(&self.scratch.attn_k, FULL_KV_PROJ_SIZE)?;
        }

        if use_dyn_pos {
            let f_prep = self.ctx.fn_ptr("full_attn_qkv_prep_dyn_f32")?;
            let mut pqf = self.scratch.attn_q_full.ptr;
            let mut pki = self.scratch.attn_k.ptr;
            let mut pvi = self.scratch.attn_v.ptr;
            let mut pqn = lw.attn_q_norm.ptr;
            let mut pkn = lw.attn_k_norm.ptr;
            let mut pqo = self.scratch.attn_q.ptr;
            let mut pgo = self.scratch.attn_gate.ptr;
            let mut pkc = kv.k_f16.ptr;
            let mut pvc = kv.v_f16.ptr;
            let mut ppos = self.scratch.step_pos.ptr;
            let mut nrot = ROPE_DIM;
            let mut rfb = ROPE_FREQ_BASE;
            let mut eps = RMS_EPS;
            let mut args: [*mut c_void; 13] = [
                (&mut pqf as *mut *mut c_void) as *mut c_void,
                (&mut pki as *mut *mut c_void) as *mut c_void,
                (&mut pvi as *mut *mut c_void) as *mut c_void,
                (&mut pqn as *mut *mut c_void) as *mut c_void,
                (&mut pkn as *mut *mut c_void) as *mut c_void,
                (&mut pqo as *mut *mut c_void) as *mut c_void,
                (&mut pgo as *mut *mut c_void) as *mut c_void,
                (&mut pkc as *mut *mut c_void) as *mut c_void,
                (&mut pvc as *mut *mut c_void) as *mut c_void,
                (&mut ppos as *mut *mut c_void) as *mut c_void,
                (&mut nrot as *mut i32) as *mut c_void,
                (&mut rfb as *mut f32) as *mut c_void,
                (&mut eps as *mut f32) as *mut c_void,
            ];
            unsafe {
                self.ctx
                    .module
                    .launch(f_prep, (28, 1, 1), (256, 1, 1), 0, self.ctx.stream.raw, &mut args)?;
            }

            let monoid_cfg = self.resolve_monoid_params(pos_or_bucket.max(1));
            if let Some((r_group, tile_c)) = monoid_cfg {
                let p_stride = pos_or_bucket.max(1).div_ceil(tile_c);
                self.launch_monoid_attention(kv, true, pos_or_bucket, r_group, tile_c, p_stride)?;
            } else {
                let f_gqa = self.ctx.fn_ptr("gqa_flash_decode_dyn_fp16_f32")?;
                let mut pq = self.scratch.attn_q.ptr;
                let mut pga = self.scratch.attn_gate.ptr;
                let mut pkc2 = kv.k_f16.ptr;
                let mut pvc2 = kv.v_f16.ptr;
                let mut pout = self.scratch.attn_out_raw.ptr;
                let mut pte = unsafe { self.scratch.step_pos.ptr.add(4) };
                let mut ts = 0i32;
                let mut sc = 1.0f32 / (HEAD_DIM as f32).sqrt();
                let mut g_args: [*mut c_void; 8] = [
                    (&mut pq as *mut *mut c_void) as *mut c_void,
                    (&mut pga as *mut *mut c_void) as *mut c_void,
                    (&mut pkc2 as *mut *mut c_void) as *mut c_void,
                    (&mut pvc2 as *mut *mut c_void) as *mut c_void,
                    (&mut pout as *mut *mut c_void) as *mut c_void,
                    (&mut pte as *mut *mut c_void) as *mut c_void,
                    (&mut ts as *mut i32) as *mut c_void,
                    (&mut sc as *mut f32) as *mut c_void,
                ];
                unsafe {
                    self.ctx
                        .module
                        .launch(f_gqa, (24, 1, 1), (256, 1, 1), 0, self.ctx.stream.raw, &mut g_args)?;
                }
            }
        } else {
            let f_prep = self.ctx.fn_ptr("full_attn_qkv_prep_f32")?;
            let mut pqf = self.scratch.attn_q_full.ptr;
            let mut pki = self.scratch.attn_k.ptr;
            let mut pvi = self.scratch.attn_v.ptr;
            let mut pqn = lw.attn_q_norm.ptr;
            let mut pkn = lw.attn_k_norm.ptr;
            let mut pqo = self.scratch.attn_q.ptr;
            let mut pgo = self.scratch.attn_gate.ptr;
            let mut pkc = kv.k_f16.ptr;
            let mut pvc = kv.v_f16.ptr;
            let mut pos_i = pos_or_bucket as i32;
            let mut nrot = ROPE_DIM;
            let mut rfb = ROPE_FREQ_BASE;
            let mut eps = RMS_EPS;
            let mut args: [*mut c_void; 13] = [
                (&mut pqf as *mut *mut c_void) as *mut c_void,
                (&mut pki as *mut *mut c_void) as *mut c_void,
                (&mut pvi as *mut *mut c_void) as *mut c_void,
                (&mut pqn as *mut *mut c_void) as *mut c_void,
                (&mut pkn as *mut *mut c_void) as *mut c_void,
                (&mut pqo as *mut *mut c_void) as *mut c_void,
                (&mut pgo as *mut *mut c_void) as *mut c_void,
                (&mut pkc as *mut *mut c_void) as *mut c_void,
                (&mut pvc as *mut *mut c_void) as *mut c_void,
                (&mut pos_i as *mut i32) as *mut c_void,
                (&mut nrot as *mut i32) as *mut c_void,
                (&mut rfb as *mut f32) as *mut c_void,
                (&mut eps as *mut f32) as *mut c_void,
            ];
            unsafe {
                self.ctx
                    .module
                    .launch(f_prep, (28, 1, 1), (256, 1, 1), 0, self.ctx.stream.raw, &mut args)?;
            }

            let t_end = pos_or_bucket + 1;
            let monoid_cfg = self.resolve_monoid_params(t_end);
            let run_attn = || -> Result<()> {
                if let Some((r_group, tile_c)) = monoid_cfg {
                    let p_stride = t_end.div_ceil(tile_c);
                    self.launch_monoid_attention(kv, false, t_end, r_group, tile_c, p_stride)
                } else {
                    let f_gqa = self.ctx.fn_ptr("gqa_flash_decode_fp16_f32")?;
                    let mut pq = self.scratch.attn_q.ptr;
                    let mut pga = self.scratch.attn_gate.ptr;
                    let mut pkc2 = kv.k_f16.ptr;
                    let mut pvc2 = kv.v_f16.ptr;
                    let mut pout = self.scratch.attn_out_raw.ptr;
                    let mut pnull: *mut c_void = ptr::null_mut();
                    let mut pnull2: *mut c_void = ptr::null_mut();
                    let mut ts = 0i32;
                    let mut te = t_end as i32;
                    let mut sc = 1.0f32 / (HEAD_DIM as f32).sqrt();
                    let mut finalize = 1i32;
                    let mut g_args: [*mut c_void; 11] = [
                        (&mut pq as *mut *mut c_void) as *mut c_void,
                        (&mut pga as *mut *mut c_void) as *mut c_void,
                        (&mut pkc2 as *mut *mut c_void) as *mut c_void,
                        (&mut pvc2 as *mut *mut c_void) as *mut c_void,
                        (&mut pout as *mut *mut c_void) as *mut c_void,
                        (&mut pnull as *mut *mut c_void) as *mut c_void,
                        (&mut pnull2 as *mut *mut c_void) as *mut c_void,
                        (&mut ts as *mut i32) as *mut c_void,
                        (&mut te as *mut i32) as *mut c_void,
                        (&mut sc as *mut f32) as *mut c_void,
                        (&mut finalize as *mut i32) as *mut c_void,
                    ];
                    unsafe {
                        self.ctx
                            .module
                            .launch(f_gqa, (24, 1, 1), (256, 1, 1), 0, self.ctx.stream.raw, &mut g_args)
                    }
                }
            };
            if let Some(acc) = attn_time_ms {
                *acc += self.ctx.timed_ms(run_attn)?;
            } else {
                run_attn()?;
            }
        }

        if let Some(t) = tap.as_deref_mut().filter(|_| full_idx == 0) {
            self.ctx.stream.sync()?;
            t.attn_out_raw_blk3 = read_dev_f32(&self.scratch.attn_out_raw, FULL_ATTN_OUT_SIZE)?;
        }

        self.launch_fwht_signs(
            self.scratch.attn_out_raw.ptr,
            self.weights.d_signs_6144.ptr,
            self.scratch.attn_out_fwht.ptr,
            FULL_ATTN_OUT_SIZE as i32,
        )?;
        self.launch_soa_gemv(
            &lw.attn_output,
            self.scratch.attn_out_fwht.ptr,
            self.scratch.proj_5120.ptr,
        )?;
        if let Some(t) = trace.as_deref_mut().filter(|_| full_idx == 0) {
            self.ctx.stream.sync()?;
            t.attn_out_3_sum += sum_dev_f32(&self.scratch.proj_5120, HIDDEN_SIZE)?;
        }
        if let Some(t) = tap.as_deref_mut().filter(|_| full_idx == 0) {
            self.ctx.stream.sync()?;
            t.attn_proj_blk3 = read_dev_f32(&self.scratch.proj_5120, HIDDEN_SIZE)?;
        }

        let f_add = self.ctx.fn_ptr("add_inplace_f32")?;
        let mut pa = self.scratch.hidden.ptr;
        let mut pb = self.scratch.proj_5120.ptr;
        let mut nh = HIDDEN_SIZE as i32;
        let mut a_args: [*mut c_void; 3] = [
            (&mut pa as *mut *mut c_void) as *mut c_void,
            (&mut pb as *mut *mut c_void) as *mut c_void,
            (&mut nh as *mut i32) as *mut c_void,
        ];
        unsafe {
            self.ctx
                .module
                .launch(f_add, ((HIDDEN_SIZE / 256) as u32, 1, 1), (256, 1, 1), 0, self.ctx.stream.raw, &mut a_args)?;
        }

        self.launch_ffn(&lw.ffn_gate, &lw.ffn_up, &lw.ffn_down, &lw.post_attention_norm)?;
        if let Some(t) = trace.filter(|_| full_idx == 0) {
            self.ctx.stream.sync()?;
            t.l_out_3_sum += sum_dev_f32(&self.scratch.hidden, HIDDEN_SIZE)?;
        }
        if let Some(t) = tap.filter(|_| full_idx == 0) {
            self.ctx.stream.sync()?;
            t.l_out_blk3 = read_dev_f32(&self.scratch.hidden, HIDDEN_SIZE)?;
        }
        Ok(())
    }

    fn launch_lm_head_fused_argmax(&self) -> Result<()> {
        self.launch_fused_norm_fwht_5120(
            self.scratch.hidden.ptr,
            self.weights.output_norm.ptr,
            self.scratch.norm_raw.ptr,
            self.scratch.norm_fwht.ptr,
        )?;
        let f_lm = self.ctx.fn_ptr("ptq1_soa_lm_head_fused_argmax")?;
        let grid_lm = VOCAB_SIZE.div_ceil(128);
        let mut pw = self.weights.output_weight.ptr();
        let mut px = self.scratch.norm_fwht.ptr;
        let mut pbv = self.scratch.blk_max_val.ptr;
        let mut pbi = self.scratch.blk_max_idx.ptr;
        let mut nv = VOCAB_SIZE as i32;
        let mut kc = HIDDEN_SIZE as i32;
        let mut args: [*mut c_void; 6] = [
            (&mut pw as *mut *mut c_void) as *mut c_void,
            (&mut px as *mut *mut c_void) as *mut c_void,
            (&mut pbv as *mut *mut c_void) as *mut c_void,
            (&mut pbi as *mut *mut c_void) as *mut c_void,
            (&mut nv as *mut i32) as *mut c_void,
            (&mut kc as *mut i32) as *mut c_void,
        ];
        unsafe {
            self.ctx
                .module
                .launch(f_lm, (grid_lm as u32, 1, 1), (128, 1, 1), 0, self.ctx.stream.raw, &mut args)?;
        }

        let f_red = self.ctx.fn_ptr("reduce_block_argmax_f32")?;
        let mut pbv2 = self.scratch.blk_max_val.ptr;
        let mut pbi2 = self.scratch.blk_max_idx.ptr;
        let mut po = self.scratch.out_token_idx.ptr;
        let mut nb = grid_lm as i32;
        let mut r_args: [*mut c_void; 4] = [
            (&mut pbv2 as *mut *mut c_void) as *mut c_void,
            (&mut pbi2 as *mut *mut c_void) as *mut c_void,
            (&mut po as *mut *mut c_void) as *mut c_void,
            (&mut nb as *mut i32) as *mut c_void,
        ];
        unsafe {
            self.ctx
                .module
                .launch(f_red, (1, 1, 1), (256, 1, 1), 0, self.ctx.stream.raw, &mut r_args)
        }
    }

    fn emit_full_64_layers_for_graph(&self, graph_bucket_cap: usize) -> Result<()> {
        let mut d_idx = 0usize;
        let mut f_idx = 0usize;
        for layer in &self.weights.layers {
            match layer {
                LayerWeights::DeltaNet(lw) => {
                    self.launch_deltanet_layer(lw, d_idx, None)?;
                    d_idx += 1;
                }
                LayerWeights::FullAttn(lw) => {
                    self.launch_full_attn_layer_gpu(lw, f_idx, true, graph_bucket_cap, None, None, None)?;
                    f_idx += 1;
                }
            }
        }
        self.launch_lm_head_fused_argmax()
    }

    pub fn ensure_decode_graph(&mut self) -> Result<()> {
        if matches!(self.attention_backend, AttentionBackend::M00BaselineA0) {
            if self.decode_graph.is_some() {
                return Ok(());
            }
            let pos_slice = unsafe { std::slice::from_raw_parts_mut(self.scratch.pinned_pos.ptr as *mut i32, 2) };
            pos_slice[0] = 0;
            pos_slice[1] = 1;
            self.scratch
                .step_pos
                .copy_h2d_async(self.scratch.pinned_pos.ptr, 8, self.ctx.stream.raw)?;
            self.ctx.stream.sync()?;

            let graph = CudaGraphExec::capture(Arc::clone(&self.ctx.api), &self.ctx.stream, || {
                self.emit_full_64_layers_for_graph(0)
            })?;
            self.decode_graph = Some(graph);
            Ok(())
        } else {
            let t_end = self.state.pos + 1;
            self.ensure_monoid_bucket_graph(t_end).map(|_| ())
        }
    }

    pub fn ensure_monoid_bucket_graph(&mut self, t_end: usize) -> Result<usize> {
        let bucket_cap = monoid_bucket_for_len(t_end);
        if self.monoid_bucket_graphs.contains_key(&bucket_cap) {
            return Ok(bucket_cap);
        }
        let pos_slice = unsafe { std::slice::from_raw_parts_mut(self.scratch.pinned_pos.ptr as *mut i32, 2) };
        pos_slice[0] = 0;
        pos_slice[1] = 1;
        self.scratch
            .step_pos
            .copy_h2d_async(self.scratch.pinned_pos.ptr, 8, self.ctx.stream.raw)?;
        self.ctx.stream.sync()?;

        let graph = CudaGraphExec::capture(Arc::clone(&self.ctx.api), &self.ctx.stream, || {
            self.emit_full_64_layers_for_graph(bucket_cap)
        })?;
        self.monoid_bucket_graphs.insert(bucket_cap, graph);
        Ok(bucket_cap)
    }

    /// Evaluates one token forward with optional `TraceCheckpoints` and optional full-logit sum.
    pub fn forward_token(&mut self, token_id: u32, compute_full_logit_sum: bool, trace: Option<&mut TraceCheckpoints>) -> Result<u32> {
        self.forward_token_impl(token_id, compute_full_logit_sum, trace, None, None)
    }

    fn forward_token_impl(
        &mut self,
        token_id: u32,
        compute_full_logit_sum: bool,
        mut trace: Option<&mut TraceCheckpoints>,
        mut tap: Option<&mut TensorCapture>,
        mut attn_time_ms: Option<&mut f64>,
    ) -> Result<u32> {
        let pos = self.state.pos;
        if pos >= self.state.max_gpu_kv {
            bail!("context position {pos} exceeds max_gpu_kv {}", self.state.max_gpu_kv);
        }
        if let Some(t) = trace.as_deref_mut() {
            let mut r = t.node_0_emb_sum;
            let mut e = t.input_embed_sum;
            self.prepare_token_embedding(token_id, Some(&mut r), Some(&mut e))?;
            t.node_0_emb_sum = r;
            t.input_embed_sum = e;
        } else {
            self.prepare_token_embedding(token_id, None, None)?;
        }

        let pos_slice = unsafe { std::slice::from_raw_parts_mut(self.scratch.pinned_pos.ptr as *mut i32, 2) };
        pos_slice[0] = pos as i32;
        pos_slice[1] = (pos + 1) as i32;
        self.scratch
            .step_pos
            .copy_h2d_async(self.scratch.pinned_pos.ptr, 8, self.ctx.stream.raw)?;

        let mut d_idx = 0usize;
        let mut f_idx = 0usize;
        for (il, layer) in self.weights.layers.iter().enumerate() {
            match layer {
                LayerWeights::DeltaNet(lw) => {
                    self.launch_deltanet_layer(lw, d_idx, trace.as_deref_mut())?;
                    d_idx += 1;
                }
                LayerWeights::FullAttn(lw) => {
                    self.launch_full_attn_layer_gpu(
                        lw,
                        f_idx,
                        false,
                        pos,
                        trace.as_deref_mut(),
                        tap.as_deref_mut(),
                        attn_time_ms.as_deref_mut(),
                    )?;
                    f_idx += 1;
                }
            }
            if il == 63 {
                if let Some(t) = trace.as_deref_mut() {
                    self.ctx.stream.sync()?;
                    t.l_out_63_sum = sum_dev_f32(&self.scratch.hidden, HIDDEN_SIZE)?;
                }
                if let Some(t) = tap.as_deref_mut() {
                    self.ctx.stream.sync()?;
                    t.l_out_63 = read_dev_f32(&self.scratch.hidden, HIDDEN_SIZE)?;
                }
            }
        }

        if compute_full_logit_sum || tap.is_some() {
            self.launch_fused_norm_fwht_5120(
                self.scratch.hidden.ptr,
                self.weights.output_norm.ptr,
                self.scratch.norm_raw.ptr,
                self.scratch.norm_fwht.ptr,
            )?;
            if let Some(t) = &mut trace {
                self.ctx.stream.sync()?;
                t.result_norm_sum = sum_dev_f32(&self.scratch.norm_raw, HIDDEN_SIZE)?;
            }
            if self.scratch.logits.is_none() {
                self.scratch.logits = Some(DevMem::alloc(Arc::clone(&self.ctx.api), VOCAB_SIZE * 4)?);
            }
            let d_logits = self.scratch.logits.as_ref().unwrap();
            self.launch_soa_gemv(&self.weights.output_weight, self.scratch.norm_fwht.ptr, d_logits.ptr)?;
            self.ctx.stream.sync()?;
            let mut host_logits = vec![0.0f32; VOCAB_SIZE];
            d_logits.copy_d2h(unsafe {
                std::slice::from_raw_parts_mut(host_logits.as_mut_ptr() as *mut u8, VOCAB_SIZE * 4)
            })?;
            let (best_i, _) = host_logits
                .iter()
                .enumerate()
                .max_by(|a, b| a.1.total_cmp(b.1))
                .unwrap();
            if let Some(t) = trace {
                t.result_output_sum = host_logits.iter().map(|&v| v as f64).sum();
                t.top1_token = best_i as u32;
            }
            if let Some(t) = tap {
                t.logits = host_logits;
                t.top1_token = best_i as u32;
            }
            self.state.pos += 1;
            self.state.gpu_kv_len += 1;
            return Ok(best_i as u32);
        }

        self.launch_lm_head_fused_argmax()?;
        self.scratch
            .out_token_idx
            .copy_d2h_async(self.scratch.pinned_tok.ptr, 4, self.ctx.stream.raw)?;
        self.ctx.stream.sync()?;
        let best_tok = unsafe { *(self.scratch.pinned_tok.ptr as *const i32) } as u32;
        if let Some(t) = trace {
            t.top1_token = best_tok;
        }
        self.state.pos += 1;
        self.state.gpu_kv_len += 1;
        Ok(best_tok)
    }

    /// Resets session, replays `tokens` (stopping on eager final step with full tensor tap).
    pub fn prefill_and_capture_tensors(&mut self, tokens: &[u32]) -> Result<TensorCapture> {
        self.reset_session()?;
        let mut cap = TensorCapture::default();
        for (idx, &tok) in tokens.iter().enumerate() {
            let is_last = idx + 1 == tokens.len();
            if is_last {
                let _ = self.forward_token_impl(tok, true, None, Some(&mut cap), None)?;
            } else {
                let _ = self.forward_token(tok, false, None)?;
            }
        }
        Ok(cap)
    }

    /// Captures tensors on the token right after `tokens` have been prefilled via graph/eager.
    pub fn capture_next_step_tensors(&mut self, tok: u32) -> Result<TensorCapture> {
        let mut cap = TensorCapture::default();
        let _ = self.forward_token_impl(tok, true, None, Some(&mut cap), None)?;
        Ok(cap)
    }

    /// Fast single-token autoregressive decode using the captured immutable CUDA Graph.
    pub fn step_decode_graph(&mut self, token_id: u32) -> Result<u32> {
        let pos = self.state.pos;
        if pos >= self.state.max_gpu_kv {
            bail!("context position {pos} exceeds max_gpu_kv {}", self.state.max_gpu_kv);
        }
        let bucket_cap = if matches!(self.attention_backend, AttentionBackend::M00BaselineA0) {
            self.ensure_decode_graph()?;
            0usize
        } else {
            self.ensure_monoid_bucket_graph(pos + 1)?
        };
        self.prepare_token_embedding(token_id, None, None)?;
        let pos_slice = unsafe { std::slice::from_raw_parts_mut(self.scratch.pinned_pos.ptr as *mut i32, 2) };
        pos_slice[0] = pos as i32;
        pos_slice[1] = (pos + 1) as i32;
        self.scratch
            .step_pos
            .copy_h2d_async(self.scratch.pinned_pos.ptr, 8, self.ctx.stream.raw)?;
        if bucket_cap == 0 {
            self.decode_graph.as_ref().unwrap().launch(&self.ctx.stream)?;
        } else {
            self.monoid_bucket_graphs.get(&bucket_cap).unwrap().launch(&self.ctx.stream)?;
        }
        self.scratch
            .out_token_idx
            .copy_d2h_async(self.scratch.pinned_tok.ptr, 4, self.ctx.stream.raw)?;
        self.ctx.stream.sync()?;
        let best_tok = unsafe { *(self.scratch.pinned_tok.ptr as *const i32) } as u32;
        self.state.pos += 1;
        self.state.gpu_kv_len += 1;
        Ok(best_tok)
    }

    /// Profiles isolated 16-layer attention time + eager total + CUDA-graph decode at `context_len`.
    pub fn profile_decode_attribution(&mut self, context_len: usize, reps: usize) -> Result<DecodeAttribution> {
        if context_len + reps + 4 > self.state.max_gpu_kv {
            bail!(
                "context_len ({context_len}) + reps ({reps}) + 4 exceeds max_gpu_kv {}",
                self.state.max_gpu_kv
            );
        }
        self.reset_session()?;
        let mut next_tok = 100u32;
        for step in 0..context_len {
            let tok = 100 + ((step % 97) as u32);
            next_tok = if step > 0 {
                self.step_decode_graph(tok)?
            } else {
                self.forward_token(tok, false, None)?
            };
        }

        // Snapshot state before timed eager vs graph probes so both measure at the same context_len!
        let snap = self.state.export_host_snapshot(&self.ctx.stream)?;

        // Warmup 2 eager steps
        for _ in 0..2 {
            next_tok = self.forward_token(next_tok, false, None)?;
        }
        self.state.import_host_snapshot(&snap, &self.ctx.stream)?;

        let mut eager_ms = Vec::with_capacity(reps);
        let mut attn_ms = Vec::with_capacity(reps);
        for _ in 0..reps {
            let t0 = Instant::now();
            let mut attn_acc = 0.0f64;
            next_tok = self.forward_token_impl(next_tok, false, None, None, Some(&mut attn_acc))?;
            eager_ms.push(t0.elapsed().as_secs_f64() * 1e3);
            attn_ms.push(attn_acc);
        }

        self.state.import_host_snapshot(&snap, &self.ctx.stream)?;
        let _ = self.step_decode_graph(next_tok)?;
        self.state.import_host_snapshot(&snap, &self.ctx.stream)?;
        // Warmup 3 graph steps
        for _ in 0..3 {
            next_tok = self.step_decode_graph(next_tok)?;
        }
        self.state.import_host_snapshot(&snap, &self.ctx.stream)?;

        let mut graph_ms = Vec::with_capacity(reps);
        for _ in 0..reps {
            let t0 = Instant::now();
            next_tok = self.step_decode_graph(next_tok)?;
            graph_ms.push(t0.elapsed().as_secs_f64() * 1e3);
        }

        let (eager_p50, eager_p95) = p50_p95_ms(&eager_ms);
        let (attn_p50, attn_p95) = p50_p95_ms(&attn_ms);
        let (graph_p50, graph_p95) = p50_p95_ms(&graph_ms);
        let bucket_cap = if matches!(self.attention_backend, AttentionBackend::M00BaselineA0) {
            0
        } else {
            monoid_bucket_for_len(context_len + 1)
        };
        Ok(DecodeAttribution {
            backend: format!("{:?}", self.attention_backend),
            context_len,
            reps,
            bucket_cap,
            eager_total_p50_ms: eager_p50,
            eager_total_p95_ms: eager_p95,
            attn_16layers_p50_ms: attn_p50,
            attn_16layers_p95_ms: attn_p95,
            rest_64layers_p50_ms: (eager_p50 - attn_p50).max(0.0),
            graph_total_p50_ms: graph_p50,
            graph_total_p95_ms: graph_p95,
            graph_tok_per_sec_p50: if graph_p50 > 0.0 { 1000.0 / graph_p50 } else { 0.0 },
        })
    }

    /// Migrates prefix KV tokens `[0..prefix_tokens)` from GPU VRAM to `state.cpu_prefix`.
    pub fn offload_prefix_to_cpu(&mut self, prefix_tokens: usize) -> Result<()> {
        if self.state.cpu_prefix.is_none() {
            bail!("cpu_prefix not configured");
        }
        if prefix_tokens > self.state.gpu_kv_len {
            bail!("prefix_tokens {} exceeds gpu_kv_len {}", prefix_tokens, self.state.gpu_kv_len);
        }
        self.ctx.stream.sync()?;
        let row_elems = 4 * HEAD_DIM; // 1024 u16 per layer per token
        let bytes = prefix_tokens * row_elems * 2;
        let mut k_buf = vec![0u16; prefix_tokens * row_elems];
        let mut v_buf = vec![0u16; prefix_tokens * row_elems];
        let cpu = self.state.cpu_prefix.as_mut().unwrap();
        cpu.truncate(0);
        for l in 0..16 {
            unsafe {
                memorphosis_cuda::driver::check_cuda(
                    (self.ctx.api.cuda_memcpy)(
                        k_buf.as_mut_ptr() as *mut c_void,
                        self.state.kvs[l].k_f16.ptr,
                        bytes,
                        memorphosis_cuda::driver::CUDA_MEMCPY_DEVICE_TO_HOST,
                    ),
                    "offload k",
                )?;
                memorphosis_cuda::driver::check_cuda(
                    (self.ctx.api.cuda_memcpy)(
                        v_buf.as_mut_ptr() as *mut c_void,
                        self.state.kvs[l].v_f16.ptr,
                        bytes,
                        memorphosis_cuda::driver::CUDA_MEMCPY_DEVICE_TO_HOST,
                    ),
                    "offload v",
                )?;
            }
            for t in 0..prefix_tokens {
                cpu.append_token_layer(
                    l,
                    &k_buf[t * row_elems..(t + 1) * row_elems],
                    &v_buf[t * row_elems..(t + 1) * row_elems],
                )?;
            }
        }
        cpu.set_n_tokens(prefix_tokens);
        Ok(())
    }

    /// Hybrid GPU-Suffix + CPU-L3-Prefix decode step (validates exact logsumexp composition boundary!).
    pub fn step_decode_hybrid_cpu_prefix(&mut self, token_id: u32) -> Result<u32> {
        let prefix_len = self.state.cpu_prefix.as_ref().map(|c| c.n_tokens).unwrap_or(0);
        if prefix_len == 0 || self.state.cpu_prefix.is_none() {
            return self.forward_token(token_id, false, None);
        }
        let pos = self.state.pos;
        if pos >= self.state.max_gpu_kv {
            bail!("pos {pos} exceeds max_gpu_kv");
        }
        self.prepare_token_embedding(token_id, None, None)?;
        let mut d_idx = 0usize;
        let mut f_idx = 0usize;
        for layer in &self.weights.layers {
            match layer {
                LayerWeights::DeltaNet(lw) => {
                    self.launch_deltanet_layer(lw, d_idx, None)?;
                    d_idx += 1;
                }
                LayerWeights::FullAttn(lw) => {
                    let kv = &self.state.kvs[f_idx];
                    self.launch_fused_norm_fwht_5120(
                        self.scratch.hidden.ptr,
                        lw.attn_norm.ptr,
                        self.scratch.norm_raw.ptr,
                        self.scratch.norm_fwht.ptr,
                    )?;
                    self.launch_soa_gemv(&lw.attn_q, self.scratch.norm_fwht.ptr, self.scratch.attn_q_full.ptr)?;
                    self.launch_soa_gemv(&lw.attn_k, self.scratch.norm_fwht.ptr, self.scratch.attn_k.ptr)?;
                    self.launch_soa_gemv(&lw.attn_v, self.scratch.norm_fwht.ptr, self.scratch.attn_v.ptr)?;

                    let f_prep = self.ctx.fn_ptr("full_attn_qkv_prep_f32")?;
                    let mut pqf = self.scratch.attn_q_full.ptr;
                    let mut pki = self.scratch.attn_k.ptr;
                    let mut pvi = self.scratch.attn_v.ptr;
                    let mut pqn = lw.attn_q_norm.ptr;
                    let mut pkn = lw.attn_k_norm.ptr;
                    let mut pqo = self.scratch.attn_q.ptr;
                    let mut pgo = self.scratch.attn_gate.ptr;
                    let mut pkc = kv.k_f16.ptr;
                    let mut pvc = kv.v_f16.ptr;
                    let mut pos_i = pos as i32;
                    let mut nrot = ROPE_DIM;
                    let mut rfb = ROPE_FREQ_BASE;
                    let mut eps = RMS_EPS;
                    let mut args: [*mut c_void; 13] = [
                        (&mut pqf as *mut *mut c_void) as *mut c_void,
                        (&mut pki as *mut *mut c_void) as *mut c_void,
                        (&mut pvi as *mut *mut c_void) as *mut c_void,
                        (&mut pqn as *mut *mut c_void) as *mut c_void,
                        (&mut pkn as *mut *mut c_void) as *mut c_void,
                        (&mut pqo as *mut *mut c_void) as *mut c_void,
                        (&mut pgo as *mut *mut c_void) as *mut c_void,
                        (&mut pkc as *mut *mut c_void) as *mut c_void,
                        (&mut pvc as *mut *mut c_void) as *mut c_void,
                        (&mut pos_i as *mut i32) as *mut c_void,
                        (&mut nrot as *mut i32) as *mut c_void,
                        (&mut rfb as *mut f32) as *mut c_void,
                        (&mut eps as *mut f32) as *mut c_void,
                    ];
                    unsafe {
                        self.ctx
                            .module
                            .launch(f_prep, (28, 1, 1), (256, 1, 1), 0, self.ctx.stream.raw, &mut args)?;
                    }

                    // Launch GPU partial LSE over suffix [prefix_len..pos+1)
                    let f_gqa = self.ctx.fn_ptr("gqa_flash_decode_fp16_f32")?;
                    let mut pq = self.scratch.attn_q.ptr;
                    let mut pga = self.scratch.attn_gate.ptr;
                    let mut pkc2 = kv.k_f16.ptr;
                    let mut pvc2 = kv.v_f16.ptr;
                    let mut pout = self.scratch.attn_out_raw.ptr;
                    let mut pm = self.scratch.attn_m.ptr;
                    let mut pl = self.scratch.attn_l.ptr;
                    let mut ts = prefix_len as i32;
                    let mut te = (pos + 1) as i32;
                    let mut sc = 1.0f32 / (HEAD_DIM as f32).sqrt();
                    let mut fin = 0i32;
                    let mut g_args: [*mut c_void; 11] = [
                        (&mut pq as *mut *mut c_void) as *mut c_void,
                        (&mut pga as *mut *mut c_void) as *mut c_void,
                        (&mut pkc2 as *mut *mut c_void) as *mut c_void,
                        (&mut pvc2 as *mut *mut c_void) as *mut c_void,
                        (&mut pout as *mut *mut c_void) as *mut c_void,
                        (&mut pm as *mut *mut c_void) as *mut c_void,
                        (&mut pl as *mut *mut c_void) as *mut c_void,
                        (&mut ts as *mut i32) as *mut c_void,
                        (&mut te as *mut i32) as *mut c_void,
                        (&mut sc as *mut f32) as *mut c_void,
                        (&mut fin as *mut i32) as *mut c_void,
                    ];
                    unsafe {
                        self.ctx
                            .module
                            .launch(f_gqa, (24, 1, 1), (256, 1, 1), 0, self.ctx.stream.raw, &mut g_args)?;
                    }

                    // Copy Q to host & evaluate CPU prefix partial, then merge LSE on GPU
                    self.ctx.stream.sync()?;
                    let mut q_host = vec![0.0f32; N_Q_HEADS * HEAD_DIM];
                    self.scratch.attn_q.copy_d2h(unsafe {
                        std::slice::from_raw_parts_mut(q_host.as_mut_ptr() as *mut u8, q_host.len() * 4)
                    })?;
                    let cpu_cache = self.state.cpu_prefix.as_ref().unwrap();
                    let (co, clse) = cpu_cache.prefix_attention_partial(f_idx, &q_host, sc)?;
                    let cm: Vec<f32> = clse.to_vec();
                    let cl: Vec<f32> = clse.iter().map(|&v| if v.is_finite() { 1.0f32 } else { 0.0f32 }).collect();
                    self.scratch.cpu_out.copy_h2d(unsafe {
                        std::slice::from_raw_parts(co.as_ptr() as *const u8, co.len() * 4)
                    })?;
                    self.scratch.cpu_m.copy_h2d(unsafe {
                        std::slice::from_raw_parts(cm.as_ptr() as *const u8, cm.len() * 4)
                    })?;
                    self.scratch.cpu_l.copy_h2d(unsafe {
                        std::slice::from_raw_parts(cl.as_ptr() as *const u8, cl.len() * 4)
                    })?;

                    let f_mrg = self.ctx.fn_ptr("merge_partial_lse_gated_f32")?;
                    let mut oa = self.scratch.attn_out_raw.ptr;
                    let mut ma = self.scratch.attn_m.ptr;
                    let mut la = self.scratch.attn_l.ptr;
                    let mut ob = self.scratch.cpu_out.ptr;
                    let mut mb = self.scratch.cpu_m.ptr;
                    let mut lb = self.scratch.cpu_l.ptr;
                    let mut pg = self.scratch.attn_gate.ptr;
                    let mut ofin = self.scratch.attn_out_raw.ptr;
                    let mut m_args: [*mut c_void; 8] = [
                        (&mut oa as *mut *mut c_void) as *mut c_void,
                        (&mut ma as *mut *mut c_void) as *mut c_void,
                        (&mut la as *mut *mut c_void) as *mut c_void,
                        (&mut ob as *mut *mut c_void) as *mut c_void,
                        (&mut mb as *mut *mut c_void) as *mut c_void,
                        (&mut lb as *mut *mut c_void) as *mut c_void,
                        (&mut pg as *mut *mut c_void) as *mut c_void,
                        (&mut ofin as *mut *mut c_void) as *mut c_void,
                    ];
                    unsafe {
                        self.ctx
                            .module
                            .launch(f_mrg, (24, 1, 1), (256, 1, 1), 0, self.ctx.stream.raw, &mut m_args)?;
                    }

                    self.launch_fwht_signs(
                        self.scratch.attn_out_raw.ptr,
                        self.weights.d_signs_6144.ptr,
                        self.scratch.attn_out_fwht.ptr,
                        FULL_ATTN_OUT_SIZE as i32,
                    )?;
                    self.launch_soa_gemv(
                        &lw.attn_output,
                        self.scratch.attn_out_fwht.ptr,
                        self.scratch.proj_5120.ptr,
                    )?;
                    let f_add = self.ctx.fn_ptr("add_inplace_f32")?;
                    let mut pa = self.scratch.hidden.ptr;
                    let mut pb = self.scratch.proj_5120.ptr;
                    let mut nh = HIDDEN_SIZE as i32;
                    let mut a_args: [*mut c_void; 3] = [
                        (&mut pa as *mut *mut c_void) as *mut c_void,
                        (&mut pb as *mut *mut c_void) as *mut c_void,
                        (&mut nh as *mut i32) as *mut c_void,
                    ];
                    unsafe {
                        self.ctx
                            .module
                            .launch(f_add, ((HIDDEN_SIZE / 256) as u32, 1, 1), (256, 1, 1), 0, self.ctx.stream.raw, &mut a_args)?;
                    }
                    self.launch_ffn(&lw.ffn_gate, &lw.ffn_up, &lw.ffn_down, &lw.post_attention_norm)?;
                    f_idx += 1;
                }
            }
        }
        self.launch_lm_head_fused_argmax()?;
        self.scratch
            .out_token_idx
            .copy_d2h_async(self.scratch.pinned_tok.ptr, 4, self.ctx.stream.raw)?;
        self.ctx.stream.sync()?;
        let best_tok = unsafe { *(self.scratch.pinned_tok.ptr as *const i32) } as u32;
        self.state.pos += 1;
        self.state.gpu_kv_len += 1;
        Ok(best_tok)
    }

    /// Evaluates `blk.64` NextN MTP draft token from current `d_hidden` and candidate `token_id`.
    pub fn mtp_draft_next_token(&mut self, sampled_tok: u32, mtp_pos: usize) -> Result<u32> {
        if self.weights.mtp.is_none() {
            bail!("MTP layer not loaded");
        }
        if self.state.mtp_kv.is_none() {
            bail!("MTP KV cache not allocated");
        }
        // Save base hidden into mtp_hidden
        self.scratch
            .mtp_hidden
            .copy_d2d_async(self.scratch.hidden.ptr, HIDDEN_SIZE * 4, self.ctx.stream.raw)?;

        // Prepare token embedding of sampled_tok (inverse Hadamard) into scratch.hidden temporarily
        self.prepare_token_embedding(sampled_tok, None, None)?;

        let mtp = self.weights.mtp.as_ref().unwrap();
        let mk = self.state.mtp_kv.as_ref().unwrap();

        // qkv_cur[0..5120] = enorm(tok_emb), qkv_cur[5120..10240] = hnorm(mtp_hidden)
        self.launch_rmsnorm(self.scratch.hidden.ptr, mtp.enorm.ptr, self.scratch.qkv_cur.ptr, HIDDEN_SIZE as i32)?;
        self.launch_rmsnorm(
            self.scratch.mtp_hidden.ptr,
            mtp.hnorm.ptr,
            unsafe { self.scratch.qkv_cur.ptr.add(HIDDEN_SIZE * 4) },
            HIDDEN_SIZE as i32,
        )?;
        self.launch_q4_gemv(
            mtp.eh_proj.ptr,
            self.scratch.qkv_cur.ptr,
            self.scratch.hidden.ptr,
            HIDDEN_SIZE as i32,
            10240,
        )?;

        // One Q4_0 full-attention + FFN block
        self.launch_rmsnorm(self.scratch.hidden.ptr, mtp.attn_norm.ptr, self.scratch.norm_raw.ptr, HIDDEN_SIZE as i32)?;
        self.launch_q4_gemv(mtp.attn_q.ptr, self.scratch.norm_raw.ptr, self.scratch.attn_q_full.ptr, FULL_Q_PROJ_SIZE as i32, HIDDEN_SIZE as i32)?;
        self.launch_q4_gemv(mtp.attn_k.ptr, self.scratch.norm_raw.ptr, self.scratch.attn_k.ptr, FULL_KV_PROJ_SIZE as i32, HIDDEN_SIZE as i32)?;
        self.launch_q4_gemv(mtp.attn_v.ptr, self.scratch.norm_raw.ptr, self.scratch.attn_v.ptr, FULL_KV_PROJ_SIZE as i32, HIDDEN_SIZE as i32)?;

        let f_prep = self.ctx.fn_ptr("full_attn_qkv_prep_f32")?;
        let mut pqf = self.scratch.attn_q_full.ptr;
        let mut pki = self.scratch.attn_k.ptr;
        let mut pvi = self.scratch.attn_v.ptr;
        let mut pqn = mtp.attn_q_norm.ptr;
        let mut pkn = mtp.attn_k_norm.ptr;
        let mut pqo = self.scratch.attn_q.ptr;
        let mut pgo = self.scratch.attn_gate.ptr;
        let mut pkc = mk.k_f16.ptr;
        let mut pvc = mk.v_f16.ptr;
        let mut pos_i = (mtp_pos % self.state.max_gpu_kv) as i32;
        let mut nrot = ROPE_DIM;
        let mut rfb = ROPE_FREQ_BASE;
        let mut eps = RMS_EPS;
        let mut args: [*mut c_void; 13] = [
            (&mut pqf as *mut *mut c_void) as *mut c_void,
            (&mut pki as *mut *mut c_void) as *mut c_void,
            (&mut pvi as *mut *mut c_void) as *mut c_void,
            (&mut pqn as *mut *mut c_void) as *mut c_void,
            (&mut pkn as *mut *mut c_void) as *mut c_void,
            (&mut pqo as *mut *mut c_void) as *mut c_void,
            (&mut pgo as *mut *mut c_void) as *mut c_void,
            (&mut pkc as *mut *mut c_void) as *mut c_void,
            (&mut pvc as *mut *mut c_void) as *mut c_void,
            (&mut pos_i as *mut i32) as *mut c_void,
            (&mut nrot as *mut i32) as *mut c_void,
            (&mut rfb as *mut f32) as *mut c_void,
            (&mut eps as *mut f32) as *mut c_void,
        ];
        unsafe {
            self.ctx
                .module
                .launch(f_prep, (28, 1, 1), (256, 1, 1), 0, self.ctx.stream.raw, &mut args)?;
        }

        let f_gqa = self.ctx.fn_ptr("gqa_flash_decode_fp16_f32")?;
        let mut pq = self.scratch.attn_q.ptr;
        let mut pga = self.scratch.attn_gate.ptr;
        let mut pkc2 = mk.k_f16.ptr;
        let mut pvc2 = mk.v_f16.ptr;
        let mut pout = self.scratch.attn_out_raw.ptr;
        let mut pn1: *mut c_void = ptr::null_mut();
        let mut pn2: *mut c_void = ptr::null_mut();
        let mut ts = 0i32;
        let mut te = pos_i + 1;
        let mut sc = 1.0f32 / (HEAD_DIM as f32).sqrt();
        let mut fin = 1i32;
        let mut g_args: [*mut c_void; 11] = [
            (&mut pq as *mut *mut c_void) as *mut c_void,
            (&mut pga as *mut *mut c_void) as *mut c_void,
            (&mut pkc2 as *mut *mut c_void) as *mut c_void,
            (&mut pvc2 as *mut *mut c_void) as *mut c_void,
            (&mut pout as *mut *mut c_void) as *mut c_void,
            (&mut pn1 as *mut *mut c_void) as *mut c_void,
            (&mut pn2 as *mut *mut c_void) as *mut c_void,
            (&mut ts as *mut i32) as *mut c_void,
            (&mut te as *mut i32) as *mut c_void,
            (&mut sc as *mut f32) as *mut c_void,
            (&mut fin as *mut i32) as *mut c_void,
        ];
        unsafe {
            self.ctx
                .module
                .launch(f_gqa, (24, 1, 1), (256, 1, 1), 0, self.ctx.stream.raw, &mut g_args)?;
        }

        self.launch_q4_gemv(
            mtp.attn_output.ptr,
            self.scratch.attn_out_raw.ptr,
            self.scratch.proj_5120.ptr,
            HIDDEN_SIZE as i32,
            FULL_ATTN_OUT_SIZE as i32,
        )?;
        let f_add = self.ctx.fn_ptr("add_inplace_f32")?;
        let mut pa = self.scratch.hidden.ptr;
        let mut pb = self.scratch.proj_5120.ptr;
        let mut nh = HIDDEN_SIZE as i32;
        let mut a_args: [*mut c_void; 3] = [
            (&mut pa as *mut *mut c_void) as *mut c_void,
            (&mut pb as *mut *mut c_void) as *mut c_void,
            (&mut nh as *mut i32) as *mut c_void,
        ];
        unsafe {
            self.ctx
                .module
                .launch(f_add, ((HIDDEN_SIZE / 256) as u32, 1, 1), (256, 1, 1), 0, self.ctx.stream.raw, &mut a_args)?;
        }

        self.launch_rmsnorm(self.scratch.hidden.ptr, mtp.post_attention_norm.ptr, self.scratch.norm_raw.ptr, HIDDEN_SIZE as i32)?;
        self.launch_q4_gemv(mtp.ffn_gate.ptr, self.scratch.norm_raw.ptr, self.scratch.ffn_gate.ptr, FFN_SIZE as i32, HIDDEN_SIZE as i32)?;
        self.launch_q4_gemv(mtp.ffn_up.ptr, self.scratch.norm_raw.ptr, self.scratch.ffn_up.ptr, FFN_SIZE as i32, HIDDEN_SIZE as i32)?;
        let f_swi = self.ctx.fn_ptr("swiglu_f32")?;
        let mut pg = self.scratch.ffn_gate.ptr;
        let mut pu = self.scratch.ffn_up.ptr;
        let mut po = self.scratch.ffn_swiglu.ptr;
        let mut nf = FFN_SIZE as i32;
        let mut s_args: [*mut c_void; 4] = [
            (&mut pg as *mut *mut c_void) as *mut c_void,
            (&mut pu as *mut *mut c_void) as *mut c_void,
            (&mut po as *mut *mut c_void) as *mut c_void,
            (&mut nf as *mut i32) as *mut c_void,
        ];
        unsafe {
            self.ctx
                .module
                .launch(f_swi, ((FFN_SIZE / 256) as u32, 1, 1), (256, 1, 1), 0, self.ctx.stream.raw, &mut s_args)?;
        }
        self.launch_q4_gemv(mtp.ffn_down.ptr, self.scratch.ffn_swiglu.ptr, self.scratch.proj_5120.ptr, HIDDEN_SIZE as i32, FFN_SIZE as i32)?;
        unsafe {
            self.ctx
                .module
                .launch(f_add, ((HIDDEN_SIZE / 256) as u32, 1, 1), (256, 1, 1), 0, self.ctx.stream.raw, &mut a_args)?;
        }

        // shared_head_norm + signs.5120 + FWHT + output.weight fused argmax!
        self.launch_fused_norm_fwht_5120(
            self.scratch.hidden.ptr,
            mtp.shared_head_norm.ptr,
            self.scratch.norm_raw.ptr,
            self.scratch.norm_fwht.ptr,
        )?;
        let f_lm = self.ctx.fn_ptr("ptq1_soa_lm_head_fused_argmax")?;
        let grid_lm = VOCAB_SIZE.div_ceil(128);
        let mut pw = self.weights.output_weight.ptr();
        let mut px = self.scratch.norm_fwht.ptr;
        let mut pbv = self.scratch.blk_max_val.ptr;
        let mut pbi = self.scratch.blk_max_idx.ptr;
        let mut nv = VOCAB_SIZE as i32;
        let mut kc = HIDDEN_SIZE as i32;
        let mut l_args: [*mut c_void; 6] = [
            (&mut pw as *mut *mut c_void) as *mut c_void,
            (&mut px as *mut *mut c_void) as *mut c_void,
            (&mut pbv as *mut *mut c_void) as *mut c_void,
            (&mut pbi as *mut *mut c_void) as *mut c_void,
            (&mut nv as *mut i32) as *mut c_void,
            (&mut kc as *mut i32) as *mut c_void,
        ];
        unsafe {
            self.ctx
                .module
                .launch(f_lm, (grid_lm as u32, 1, 1), (128, 1, 1), 0, self.ctx.stream.raw, &mut l_args)?;
        }
        let f_red = self.ctx.fn_ptr("reduce_block_argmax_f32")?;
        let mut pbv2 = self.scratch.blk_max_val.ptr;
        let mut pbi2 = self.scratch.blk_max_idx.ptr;
        let mut po2 = self.scratch.out_token_idx.ptr;
        let mut nb = grid_lm as i32;
        let mut r_args: [*mut c_void; 4] = [
            (&mut pbv2 as *mut *mut c_void) as *mut c_void,
            (&mut pbi2 as *mut *mut c_void) as *mut c_void,
            (&mut po2 as *mut *mut c_void) as *mut c_void,
            (&mut nb as *mut i32) as *mut c_void,
        ];
        unsafe {
            self.ctx
                .module
                .launch(f_red, (1, 1, 1), (256, 1, 1), 0, self.ctx.stream.raw, &mut r_args)?;
        }
        self.scratch
            .out_token_idx
            .copy_d2h_async(self.scratch.pinned_tok.ptr, 4, self.ctx.stream.raw)?;
        self.ctx.stream.sync()?;
        Ok(unsafe { *(self.scratch.pinned_tok.ptr as *const i32) } as u32)
    }

    /// Transactional speculative verification + exact DeltaNet/Conv/KV rollback on mismatch.
    pub fn speculative_verify_step(&mut self, current_tok: u32, draft_tokens: &[u32]) -> Result<VerifyOutcome> {
        self.state.snapshot_to_stage(&self.ctx.stream)?;

        let mut preds = Vec::with_capacity(1 + draft_tokens.len());
        let p0 = self.step_decode_graph(current_tok)?;
        preds.push(p0);
        let mut accepted = 0usize;
        for &d in draft_tokens {
            if preds[accepted] == d {
                let p_next = self.step_decode_graph(d)?;
                preds.push(p_next);
                accepted += 1;
            } else {
                break;
            }
        }
        // Notice if accepted == draft_tokens.len(), zero rollback needed!
        // If accepted < draft_tokens.len(), we only ran up to the first mismatch `preds[accepted] != draft_tokens[accepted]`,
        // AND notice: for `d` at `accepted`, we DID NOT even advance state on the mismatched token!
        // Even better: to verify transactional rollback directly when caller passes synthetic speculative sequence
        // that speculatively advanced all K tokens before checking, provide `speculative_verify_eager_rollback`!
        let mut committed = Vec::with_capacity(1 + accepted);
        committed.extend_from_slice(&draft_tokens[..accepted]);
        let next_tok = preds[accepted];
        committed.push(next_tok);

        Ok(VerifyOutcome {
            accepted_drafts: accepted,
            committed_tokens: committed,
            total_step_tokens: 1 + accepted,
            used_rollback: false,
        })
    }

    /// Evaluates `current_tok + draft_tokens[0..K]` eagerly into DeltaNet/Conv state,
    /// then rolls back on mismatch `accepted < K` and replays cleanly to guarantee bit-exactness.
    pub fn speculative_verify_eager_with_rollback(&mut self, current_tok: u32, draft_tokens: &[u32]) -> Result<VerifyOutcome> {
        self.state.snapshot_to_stage(&self.ctx.stream)?;
        let mut preds = Vec::with_capacity(1 + draft_tokens.len());
        preds.push(self.step_decode_graph(current_tok)?);
        for &d in draft_tokens {
            preds.push(self.step_decode_graph(d)?);
        }
        let mut accepted = 0usize;
        while accepted < draft_tokens.len() && preds[accepted] == draft_tokens[accepted] {
            accepted += 1;
        }
        let used_rollback = accepted < draft_tokens.len();
        if used_rollback {
            self.state.restore_from_stage(&self.ctx.stream)?;
            let _ = self.step_decode_graph(current_tok)?;
            for &dtok in draft_tokens.iter().take(accepted) {
                let _ = self.step_decode_graph(dtok)?;
            }
        }
        let mut committed = Vec::with_capacity(1 + accepted);
        committed.extend_from_slice(&draft_tokens[..accepted]);
        committed.push(preds[accepted]);
        Ok(VerifyOutcome {
            accepted_drafts: accepted,
            committed_tokens: committed,
            total_step_tokens: 1 + accepted,
            used_rollback,
        })
    }

    pub fn prefill_and_trace(&mut self, tokens: &[u32], capture_traces: bool) -> Result<(u32, Option<TraceCheckpoints>)> {
        self.reset_session()?;
        let mut tr = if capture_traces { Some(TraceCheckpoints::default()) } else { None };
        let mut last_tok = 0u32;
        for (idx, &tok) in tokens.iter().enumerate() {
            let is_last = idx + 1 == tokens.len();
            last_tok = self.forward_token(tok, is_last && capture_traces, tr.as_mut())?;
        }
        Ok((last_tok, tr))
    }

    pub fn generate_greedy(&mut self, prompt: &str, max_new_tokens: usize, use_graph: bool, use_mtp: bool) -> Result<GenerationStats> {
        self.reset_session()?;
        let prompt_ids = self.tokenizer.encode(prompt);
        let t_pre = Instant::now();
        let mut next_tok = 0u32;
        for &tok in &prompt_ids {
            next_tok = if use_graph && self.state.pos > 0 {
                self.step_decode_graph(tok)?
            } else {
                self.forward_token(tok, false, None)?
            };
        }
        let prefill_ms = t_pre.elapsed().as_secs_f64() * 1e3;

        let t_dec = Instant::now();
        let mut out_ids = Vec::with_capacity(max_new_tokens);
        let mut mtp_drafted = 0usize;
        let mut mtp_accepted = 0usize;

        while out_ids.len() < max_new_tokens {
            out_ids.push(next_tok);
            if next_tok == self.tokenizer.eos_id || out_ids.len() >= max_new_tokens {
                break;
            }
            if use_mtp && self.weights.mtp.is_some() {
                let d0 = self.mtp_draft_next_token(next_tok, self.state.pos)?;
                mtp_drafted += 1;
                let v = self.speculative_verify_eager_with_rollback(next_tok, &[d0])?;
                mtp_accepted += v.accepted_drafts;
                for &ct in &v.committed_tokens[..v.accepted_drafts] {
                    if out_ids.len() < max_new_tokens {
                        out_ids.push(ct);
                    }
                }
                next_tok = *v.committed_tokens.last().unwrap();
            } else {
                next_tok = if use_graph {
                    self.step_decode_graph(next_tok)?
                } else {
                    self.forward_token(next_tok, false, None)?
                };
            }
        }
        let decode_ms = t_dec.elapsed().as_secs_f64() * 1e3;
        let tok_per_sec = if decode_ms > 0.0 {
            (out_ids.len().saturating_sub(1) as f64) / (decode_ms / 1000.0)
        } else {
            0.0
        };
        let text = self.tokenizer.decode(&out_ids);
        Ok(GenerationStats {
            prompt_tokens: prompt_ids.len(),
            generated_tokens: out_ids,
            text,
            prefill_ms,
            decode_ms,
            tok_per_sec,
            mtp_accepted_total: mtp_accepted,
            mtp_drafted_total: mtp_drafted,
        })
    }
}
