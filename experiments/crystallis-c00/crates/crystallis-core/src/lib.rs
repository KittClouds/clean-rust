use std::collections::HashMap;
use std::fs::{self, File};
use std::io::Read;
use std::mem::size_of;
use std::path::{Path, PathBuf};

use half::f16;
use memmap2::Mmap;
use serde::{Deserialize, Serialize};
use thiserror::Error;
use windows_sys::Win32::System::ProcessStatus::{
    GetProcessMemoryInfo, PROCESS_MEMORY_COUNTERS_EX,
};
use windows_sys::Win32::System::Threading::GetCurrentProcess;

pub const DEFAULT_JINA_ROOT: &str = r"D:\phoenix-models\jina-embeddings-v5-text-nano-retrieval";
pub const HIDDEN_SIZE: usize = 768;
pub const INTERMEDIATE_SIZE: usize = 3072;
pub const NUM_HEADS: usize = 12;
pub const HEAD_DIM: usize = 64;
pub const HALF_HEAD_DIM: usize = 32;
pub const NUM_LAYERS: usize = 12;
pub const VOCAB_SIZE: usize = 128_256;
pub const MAX_POSITIONS: usize = 8192;
pub const RMS_EPS: f32 = 1e-5;
pub const ATTN_SCALE: f32 = 0.125;

#[derive(Debug, Error)]
pub enum CrystallisCoreError {
    #[error("I/O error: {0}")]
    Io(#[from] std::io::Error),
    #[error("ONNX parse error: {0}")]
    Onnx(String),
    #[error("tokenizer error: {0}")]
    Tokenizer(String),
    #[error("shape/contract error: {0}")]
    Contract(String),
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct FileCustodyEntry {
    pub rel_path: String,
    pub bytes: u64,
    pub blake3: String,
    pub sha256: String,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct OnnxTensorMeta {
    pub name: String,
    pub dims: Vec<usize>,
    pub data_type: u64,
    pub dtype_label: String,
    pub location: Option<String>,
    pub offset: u64,
    pub length: usize,
    pub param_count: usize,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct ParameterAnatomy {
    pub vocab_size: usize,
    pub hidden_size: usize,
    pub intermediate_size: usize,
    pub num_layers: usize,
    pub num_heads: usize,
    pub head_dim: usize,
    pub embed_tokens_params: usize,
    pub attn_proj_params: usize,
    pub mlp_proj_params: usize,
    pub norm_params: usize,
    pub total_learned_params: usize,
    pub dense_hot_proj_params: usize,
    pub dense_hot_total_params: usize,
    pub rope_cache_elems: usize,
    pub fp16_embed_bytes: usize,
    pub fp16_hot_trunk_bytes: usize,
    pub fp16_rope_bytes: usize,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct ProcessMemorySnapshot {
    pub working_set_bytes: usize,
    pub peak_working_set_bytes: usize,
    pub private_usage_bytes: usize,
}

pub fn current_process_memory() -> Result<ProcessMemorySnapshot, CrystallisCoreError> {
    let mut pmc: PROCESS_MEMORY_COUNTERS_EX = unsafe { std::mem::zeroed() };
    pmc.cb = size_of::<PROCESS_MEMORY_COUNTERS_EX>() as u32;
    let ok = unsafe {
        GetProcessMemoryInfo(
            GetCurrentProcess(),
            (&mut pmc as *mut PROCESS_MEMORY_COUNTERS_EX).cast(),
            pmc.cb,
        )
    };
    if ok == 0 {
        return Err(CrystallisCoreError::Io(std::io::Error::last_os_error()));
    }
    Ok(ProcessMemorySnapshot {
        working_set_bytes: pmc.WorkingSetSize,
        peak_working_set_bytes: pmc.PeakWorkingSetSize,
        private_usage_bytes: pmc.PrivateUsage,
    })
}

pub fn file_blake3_and_size(path: &Path) -> Result<(u64, String), CrystallisCoreError> {
    let mut file = File::open(path)?;
    let mut hasher = blake3::Hasher::new();
    let mut buf = vec![0u8; 1 << 20];
    let mut total = 0u64;
    loop {
        let n = file.read(&mut buf)?;
        if n == 0 {
            break;
        }
        hasher.update(&buf[..n]);
        total += n as u64;
    }
    Ok((total, hasher.finalize().to_hex().to_string()))
}

pub fn dtype_name(dt: u64) -> &'static str {
    match dt {
        1 => "F32",
        2 => "U8",
        3 => "I8",
        4 => "U16",
        5 => "I16",
        6 => "I32",
        7 => "I64",
        10 => "F16",
        11 => "F64",
        16 => "BF16",
        _ => "UNKNOWN",
    }
}

fn read_varint(buf: &[u8], i: &mut usize) -> Result<u64, CrystallisCoreError> {
    let mut shift = 0u32;
    let mut val = 0u64;
    loop {
        if *i >= buf.len() {
            return Err(CrystallisCoreError::Onnx("truncated varint".into()));
        }
        let b = buf[*i];
        *i += 1;
        val |= u64::from(b & 0x7f) << shift;
        if (b & 0x80) == 0 {
            return Ok(val);
        }
        shift += 7;
        if shift >= 64 {
            return Err(CrystallisCoreError::Onnx("varint overflow".into()));
        }
    }
}

fn next_field<'a>(
    buf: &'a [u8],
    i: &mut usize,
) -> Result<Option<(u64, u8, &'a [u8], u64)>, CrystallisCoreError> {
    if *i >= buf.len() {
        return Ok(None);
    }
    let tag = read_varint(buf, i)?;
    let fn_num = tag >> 3;
    let wt = (tag & 7) as u8;
    match wt {
        0 => Ok(Some((fn_num, wt, &[], read_varint(buf, i)?))),
        1 => {
            if *i + 8 > buf.len() {
                return Err(CrystallisCoreError::Onnx("truncated fixed64".into()));
            }
            let s = &buf[*i..*i + 8];
            *i += 8;
            Ok(Some((fn_num, wt, s, 0)))
        }
        2 => {
            let ln = read_varint(buf, i)? as usize;
            if *i + ln > buf.len() {
                return Err(CrystallisCoreError::Onnx("truncated bytes".into()));
            }
            let s = &buf[*i..*i + ln];
            *i += ln;
            Ok(Some((fn_num, wt, s, 0)))
        }
        5 => {
            if *i + 4 > buf.len() {
                return Err(CrystallisCoreError::Onnx("truncated fixed32".into()));
            }
            let s = &buf[*i..*i + 4];
            *i += 4;
            Ok(Some((fn_num, wt, s, 0)))
        }
        _ => Err(CrystallisCoreError::Onnx(format!("bad wire type {wt}"))),
    }
}

fn decode_tensor_proto(buf: &[u8]) -> Result<OnnxTensorMeta, CrystallisCoreError> {
    let mut name = String::new();
    let mut dims = Vec::new();
    let mut data_type = 0u64;
    let mut location = None;
    let mut offset = 0u64;
    let mut length = 0usize;
    let mut raw_len = 0usize;

    let mut i = 0;
    while let Some((fn_num, wt, bytes, val)) = next_field(buf, &mut i)? {
        match (fn_num, wt) {
            (1, 0) => dims.push(val as usize),
            (1, 2) => {
                let mut pi = 0;
                while pi < bytes.len() {
                    dims.push(read_varint(bytes, &mut pi)? as usize);
                }
            }
            (2, 0) => data_type = val,
            (8, 2) => name = String::from_utf8_lossy(bytes).into_owned(),
            (9, 2) => raw_len = bytes.len(),
            (13, 2) => {
                let mut si = 0;
                let mut k = String::new();
                let mut v = String::new();
                while let Some((sfn, swt, sb, _)) = next_field(bytes, &mut si)? {
                    if swt == 2 {
                        if sfn == 1 {
                            k = String::from_utf8_lossy(sb).into_owned();
                        } else if sfn == 2 {
                            v = String::from_utf8_lossy(sb).into_owned();
                        }
                    }
                }
                match k.as_str() {
                    "location" => location = Some(v),
                    "offset" => offset = v.parse().unwrap_or(0),
                    "length" => length = v.parse().unwrap_or(0),
                    _ => {}
                }
            }
            _ => {}
        }
    }
    let param_count = if dims.is_empty() { 1 } else { dims.iter().product() };
    if location.is_none() && length == 0 {
        length = raw_len;
    }
    Ok(OnnxTensorMeta {
        name,
        dims,
        data_type,
        dtype_label: dtype_name(data_type).to_owned(),
        location,
        offset,
        length,
        param_count,
    })
}

pub fn parse_onnx_initializers(onnx_path: &Path) -> Result<Vec<OnnxTensorMeta>, CrystallisCoreError> {
    let data = fs::read(onnx_path)?;
    let mut out = Vec::new();
    let mut i = 0;
    while let Some((fn_num, wt, graph_bytes, _)) = next_field(&data, &mut i)? {
        if fn_num == 7 && wt == 2 {
            let mut gi = 0;
            while let Some((gfn, gwt, t_bytes, _)) = next_field(graph_bytes, &mut gi)? {
                if gfn == 5 && gwt == 2 {
                    let meta = decode_tensor_proto(t_bytes)?;
                    if !meta.name.is_empty() {
                        out.push(meta);
                    }
                }
            }
        }
    }
    Ok(out)
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub enum ProjKind {
    Q,
    K,
    V,
    O,
    Gate,
    Up,
    Down,
}

impl ProjKind {
    pub const ALL: [ProjKind; 7] = [
        ProjKind::Q,
        ProjKind::K,
        ProjKind::V,
        ProjKind::O,
        ProjKind::Gate,
        ProjKind::Up,
        ProjKind::Down,
    ];

    pub fn label(self) -> &'static str {
        match self {
            ProjKind::Q => "q_proj",
            ProjKind::K => "k_proj",
            ProjKind::V => "v_proj",
            ProjKind::O => "o_proj",
            ProjKind::Gate => "gate_proj",
            ProjKind::Up => "up_proj",
            ProjKind::Down => "down_proj",
        }
    }

    pub fn onnx_suffix(self) -> &'static str {
        match self {
            ProjKind::Q => "attn.q_proj.MatMul.weight",
            ProjKind::K => "attn.k_proj.MatMul.weight",
            ProjKind::V => "attn.v_proj.MatMul.weight",
            ProjKind::O => "attn.o_proj.MatMul.weight",
            ProjKind::Gate => "mlp.gate_proj.MatMul.weight",
            ProjKind::Up => "mlp.up_proj.MatMul.weight",
            ProjKind::Down => "mlp.down_proj.MatMul.weight",
        }
    }

    pub fn dims(self) -> (usize, usize) {
        // Returns (out_dim N, in_dim K) for row-major y = W x
        match self {
            ProjKind::Q | ProjKind::K | ProjKind::V | ProjKind::O => (HIDDEN_SIZE, HIDDEN_SIZE),
            ProjKind::Gate | ProjKind::Up => (INTERMEDIATE_SIZE, HIDDEN_SIZE),
            ProjKind::Down => (HIDDEN_SIZE, INTERMEDIATE_SIZE),
        }
    }

    pub fn is_attn(self) -> bool {
        matches!(self, ProjKind::Q | ProjKind::K | ProjKind::V | ProjKind::O)
    }
}

/// Row-major `y[n] = sum_k W[n, k] * x[k]` (`[out_dim, in_dim]`).
#[derive(Clone, Debug)]
pub struct F32LinearWeight {
    pub out_dim: usize,
    pub in_dim: usize,
    pub data: Vec<f32>,
}

#[derive(Clone, Debug)]
pub struct F32LayerWeights {
    pub in_norm: Vec<f32>,
    pub q: F32LinearWeight,
    pub k: F32LinearWeight,
    pub v: F32LinearWeight,
    pub o: F32LinearWeight,
    pub post_norm: Vec<f32>,
    pub gate: F32LinearWeight,
    pub up: F32LinearWeight,
    pub down: F32LinearWeight,
}

impl F32LayerWeights {
    pub fn proj(&self, kind: ProjKind) -> &F32LinearWeight {
        match kind {
            ProjKind::Q => &self.q,
            ProjKind::K => &self.k,
            ProjKind::V => &self.v,
            ProjKind::O => &self.o,
            ProjKind::Gate => &self.gate,
            ProjKind::Up => &self.up,
            ProjKind::Down => &self.down,
        }
    }

    pub fn proj_mut(&mut self, kind: ProjKind) -> &mut F32LinearWeight {
        match kind {
            ProjKind::Q => &mut self.q,
            ProjKind::K => &mut self.k,
            ProjKind::V => &mut self.v,
            ProjKind::O => &mut self.o,
            ProjKind::Gate => &mut self.gate,
            ProjKind::Up => &mut self.up,
            ProjKind::Down => &mut self.down,
        }
    }
}

/// Memory-mapped FP16 checkpoint with pre-verified offsets for both raw FP16 lookups
/// (especially `embed_tokens` in RAM!) and FP32 extraction for mathematical / fidelity inspection.
pub struct JinaFp16Checkpoint {
    pub model_root: PathBuf,
    pub onnx_path: PathBuf,
    pub data_path: PathBuf,
    pub mmap: Mmap,
    pub tensors: HashMap<String, OnnxTensorMeta>,
    pub anatomy: ParameterAnatomy,
}

impl JinaFp16Checkpoint {
    pub fn open(model_root: &Path) -> Result<Self, CrystallisCoreError> {
        let onnx_path = model_root.join("onnx").join("model_fp16.onnx");
        let list = parse_onnx_initializers(&onnx_path)?;
        let mut tensors = HashMap::with_capacity(list.len());
        let mut data_file_name = None;
        for t in list {
            if data_file_name.is_none() {
                data_file_name = t.location.clone();
            }
            tensors.insert(t.name.clone(), t);
        }
        let loc = data_file_name.ok_or_else(|| {
            CrystallisCoreError::Onnx("model_fp16.onnx missing external data location".into())
        })?;
        let data_path = onnx_path
            .parent()
            .ok_or_else(|| CrystallisCoreError::Contract("no onnx parent".into()))?
            .join(loc);
        let file = File::open(&data_path)?;
        let mmap = unsafe { Mmap::map(&file)? };

        let mut embed_p = 0usize;
        let mut attn_p = 0usize;
        let mut mlp_p = 0usize;
        let mut norm_p = 0usize;
        let mut rope_p = 0usize;
        for (name, t) in &tensors {
            if name == "model.embed_tokens.weight" {
                embed_p += t.param_count;
            } else if name.contains(".attn.") {
                attn_p += t.param_count;
            } else if name.contains(".mlp.") {
                mlp_p += t.param_count;
            } else if name.contains("layernorm") {
                norm_p += t.param_count;
            } else if name == "cos_cache" || name == "sin_cache" {
                rope_p += t.param_count;
            }
        }
        let anatomy = ParameterAnatomy {
            vocab_size: VOCAB_SIZE,
            hidden_size: HIDDEN_SIZE,
            intermediate_size: INTERMEDIATE_SIZE,
            num_layers: NUM_LAYERS,
            num_heads: NUM_HEADS,
            head_dim: HEAD_DIM,
            embed_tokens_params: embed_p,
            attn_proj_params: attn_p,
            mlp_proj_params: mlp_p,
            norm_params: norm_p,
            total_learned_params: embed_p + attn_p + mlp_p + norm_p,
            dense_hot_proj_params: attn_p + mlp_p,
            dense_hot_total_params: attn_p + mlp_p + norm_p,
            rope_cache_elems: rope_p,
            fp16_embed_bytes: embed_p * 2,
            fp16_hot_trunk_bytes: (attn_p + mlp_p + norm_p) * 2,
            fp16_rope_bytes: rope_p * 2,
        };
        Ok(Self {
            model_root: model_root.to_path_buf(),
            onnx_path,
            data_path,
            mmap,
            tensors,
            anatomy,
        })
    }

    pub fn tensor_bytes(&self, name: &str) -> Result<&[u8], CrystallisCoreError> {
        let meta = self
            .tensors
            .get(name)
            .ok_or_else(|| CrystallisCoreError::Contract(format!("missing tensor {name}")))?;
        let start = meta.offset as usize;
        let end = start
            .checked_add(meta.length)
            .ok_or_else(|| CrystallisCoreError::Contract("offset overflow".into()))?;
        self.mmap
            .get(start..end)
            .ok_or_else(|| CrystallisCoreError::Contract(format!("out of bounds tensor {name}")))
    }

    pub fn read_f16_as_f32(&self, name: &str) -> Result<Vec<f32>, CrystallisCoreError> {
        let bytes = self.tensor_bytes(name)?;
        if bytes.len() % 2 != 0 {
            return Err(CrystallisCoreError::Contract(format!("{name} odd byte len")));
        }
        let mut out = Vec::with_capacity(bytes.len() / 2);
        for chunk in bytes.chunks_exact(2) {
            out.push(f16::from_le_bytes([chunk[0], chunk[1]]).to_f32());
        }
        Ok(out)
    }

    /// Reads an ONNX `[in_dim (K), out_dim (N)]` FP16 weight tensor and transposes it
    /// to row-major `[out_dim (N), in_dim (K)]` in FP32 so `K` is contiguous.
    pub fn read_linear_nk_f32(
        &self,
        layer: usize,
        kind: ProjKind,
    ) -> Result<F32LinearWeight, CrystallisCoreError> {
        let name = format!("model.layers.{layer}.{}", kind.onnx_suffix());
        let meta = self
            .tensors
            .get(&name)
            .ok_or_else(|| CrystallisCoreError::Contract(format!("missing tensor {name}")))?;
        let (out_dim, in_dim) = kind.dims();
        if meta.dims != [in_dim, out_dim] {
            return Err(CrystallisCoreError::Contract(format!(
                "{name} dims {:?} != [{in_dim}, {out_dim}]",
                meta.dims
            )));
        }
        let bytes = self.tensor_bytes(&name)?;
        let mut data = vec![0.0f32; out_dim * in_dim];
        // ONNX stores row-major [K, N]: elem(k, n) = (k * N + n) * 2
        for k in 0..in_dim {
            let src_row = &bytes[k * out_dim * 2..(k + 1) * out_dim * 2];
            for n in 0..out_dim {
                let bits = u16::from_le_bytes([src_row[n * 2], src_row[n * 2 + 1]]);
                data[n * in_dim + k] = f16::from_bits(bits).to_f32();
            }
        }
        Ok(F32LinearWeight {
            out_dim,
            in_dim,
            data,
        })
    }

    pub fn load_embed_table_f16(&self) -> Result<Vec<u16>, CrystallisCoreError> {
        let bytes = self.tensor_bytes("model.embed_tokens.weight")?;
        let mut table = vec![0u16; bytes.len() / 2];
        for (i, chunk) in bytes.chunks_exact(2).enumerate() {
            table[i] = u16::from_le_bytes([chunk[0], chunk[1]]);
        }
        Ok(table)
    }

    pub fn load_all_layers_f32(&self) -> Result<(Vec<f32>, Vec<f32>, Vec<f32>, Vec<F32LayerWeights>), CrystallisCoreError> {
        let cos_cache = self.read_f16_as_f32("cos_cache")?;
        let sin_cache = self.read_f16_as_f32("sin_cache")?;
        let final_norm = self.read_f16_as_f32("model.layers.12.final_norm_layernorm.weight")?;
        let mut layers = Vec::with_capacity(NUM_LAYERS);
        for l in 0..NUM_LAYERS {
            layers.push(F32LayerWeights {
                in_norm: self.read_f16_as_f32(&format!("model.layers.{l}.input_layernorm.weight"))?,
                q: self.read_linear_nk_f32(l, ProjKind::Q)?,
                k: self.read_linear_nk_f32(l, ProjKind::K)?,
                v: self.read_linear_nk_f32(l, ProjKind::V)?,
                o: self.read_linear_nk_f32(l, ProjKind::O)?,
                post_norm: self.read_f16_as_f32(&format!("model.layers.{l}.post_attention_layernorm.weight"))?,
                gate: self.read_linear_nk_f32(l, ProjKind::Gate)?,
                up: self.read_linear_nk_f32(l, ProjKind::Up)?,
                down: self.read_linear_nk_f32(l, ProjKind::Down)?,
            });
        }
        Ok((cos_cache, sin_cache, final_norm, layers))
    }
}
