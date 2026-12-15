use std::collections::HashMap;
use std::fs::File;
use std::path::Path;

use anyhow::{Context, Result, bail};
use memmap2::Mmap;
use serde::{Deserialize, Serialize};

#[derive(Clone, Copy, Debug, Eq, PartialEq, Hash, Serialize, Deserialize)]
#[repr(u32)]
pub enum GgmlType {
    F32 = 0,
    F16 = 1,
    Q4_0 = 2,
    Q8_0 = 8,
    Ptq1_0 = 143,
    Unknown = 0xFFFF_FFFF,
}

impl From<u32> for GgmlType {
    fn from(v: u32) -> Self {
        match v {
            0 => Self::F32,
            1 => Self::F16,
            2 => Self::Q4_0,
            8 => Self::Q8_0,
            143 => Self::Ptq1_0,
            _ => Self::Unknown,
        }
    }
}

impl GgmlType {
    pub fn block_size_elems(self) -> usize {
        match self {
            Self::F32 | Self::F16 => 1,
            Self::Q4_0 | Self::Q8_0 => 32,
            Self::Ptq1_0 => 128,
            Self::Unknown => 1,
        }
    }

    pub fn block_size_bytes(self) -> usize {
        match self {
            Self::F32 => 4,
            Self::F16 => 2,
            Self::Q4_0 => 18,
            Self::Q8_0 => 34,
            Self::Ptq1_0 => 28,
            Self::Unknown => 0,
        }
    }

    pub fn tensor_bytes(self, n_elems: usize) -> usize {
        let bs = self.block_size_elems();
        let bb = self.block_size_bytes();
        if bs <= 1 {
            n_elems * bb
        } else {
            (n_elems / bs) * bb
        }
    }
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub enum GgufValue {
    U8(u8),
    I8(i8),
    U16(u16),
    I16(i16),
    U32(u32),
    I32(i32),
    F32(f32),
    Bool(bool),
    String(String),
    ArraySummary { elem_type: u32, len: usize },
    StringArray(Vec<String>),
    I32Array(Vec<i32>),
    U64(u64),
    I64(i64),
    F64(f64),
}

impl GgufValue {
    pub fn as_u32(&self) -> Option<u32> {
        match self {
            Self::U32(v) => Some(*v),
            Self::I32(v) if *v >= 0 => Some(*v as u32),
            Self::U64(v) => u32::try_from(*v).ok(),
            _ => None,
        }
    }
    pub fn as_f32(&self) -> Option<f32> {
        match self {
            Self::F32(v) => Some(*v),
            Self::F64(v) => Some(*v as f32),
            _ => None,
        }
    }
    pub fn as_bool(&self) -> Option<bool> {
        match self {
            Self::Bool(v) => Some(*v),
            _ => None,
        }
    }
    pub fn as_str(&self) -> Option<&str> {
        match self {
            Self::String(s) => Some(s.as_str()),
            _ => None,
        }
    }
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct GgufTensorInfo {
    pub name: String,
    pub dims: Vec<u64>,
    pub ggml_type: GgmlType,
    pub raw_type: u32,
    pub offset: u64,
    pub byte_len: usize,
}

impl GgufTensorInfo {
    pub fn n_elems(&self) -> usize {
        self.dims.iter().map(|&d| d as usize).product()
    }
}

#[derive(Clone, Debug, Default, Serialize, Deserialize)]
pub struct HadamardConfig {
    pub version: u32,
    pub block_size: usize,
    pub gdn_v_grouped: bool,
    pub weight_names: Vec<String>,
    pub inverse_weight_names: Vec<String>,
    pub sign_widths: Vec<u32>,
    pub sign_values_by_width: HashMap<u32, Vec<i32>>,
}

pub struct GgufFile {
    mmap: Mmap,
    pub version: u32,
    pub data_offset: usize,
    pub kv: HashMap<String, GgufValue>,
    pub tensors: Vec<GgufTensorInfo>,
    pub tensor_index: HashMap<String, usize>,
    pub hadamard: HadamardConfig,
    pub vocab_tokens: Vec<String>,
    pub vocab_merges: Vec<String>,
}

struct Cursor<'a> {
    buf: &'a [u8],
    pos: usize,
}

impl<'a> Cursor<'a> {
    fn read_bytes(&mut self, n: usize) -> Result<&'a [u8]> {
        if self.pos + n > self.buf.len() {
            bail!("unexpected EOF at pos {} need {n}", self.pos);
        }
        let s = &self.buf[self.pos..self.pos + n];
        self.pos += n;
        Ok(s)
    }
    fn read_u8(&mut self) -> Result<u8> {
        Ok(self.read_bytes(1)?[0])
    }
    fn read_u16(&mut self) -> Result<u16> {
        Ok(u16::from_le_bytes(self.read_bytes(2)?.try_into()?))
    }
    fn read_i16(&mut self) -> Result<i16> {
        Ok(i16::from_le_bytes(self.read_bytes(2)?.try_into()?))
    }
    fn read_u32(&mut self) -> Result<u32> {
        Ok(u32::from_le_bytes(self.read_bytes(4)?.try_into()?))
    }
    fn read_i32(&mut self) -> Result<i32> {
        Ok(i32::from_le_bytes(self.read_bytes(4)?.try_into()?))
    }
    fn read_u64(&mut self) -> Result<u64> {
        Ok(u64::from_le_bytes(self.read_bytes(8)?.try_into()?))
    }
    fn read_i64(&mut self) -> Result<i64> {
        Ok(i64::from_le_bytes(self.read_bytes(8)?.try_into()?))
    }
    fn read_f32(&mut self) -> Result<f32> {
        Ok(f32::from_le_bytes(self.read_bytes(4)?.try_into()?))
    }
    fn read_f64(&mut self) -> Result<f64> {
        Ok(f64::from_le_bytes(self.read_bytes(8)?.try_into()?))
    }
    fn read_str(&mut self) -> Result<String> {
        let len = self.read_u64()? as usize;
        let b = self.read_bytes(len)?;
        Ok(String::from_utf8_lossy(b).into_owned())
    }
}

fn skip_or_read_array(cur: &mut Cursor<'_>, key: &str) -> Result<GgufValue> {
    let elem_type = cur.read_u32()?;
    let len = cur.read_u64()? as usize;
    let keep_strings = key == "prism.hadamard.weight_names"
        || key == "prism.hadamard.inverse_weight_names"
        || key == "tokenizer.ggml.tokens"
        || key == "tokenizer.ggml.merges";
    let keep_i32 = key == "prism.hadamard.sign_widths"
        || key == "prism.hadamard.sign_values"
        || key == "qwen35.rope.dimension_sections";

    if keep_strings && elem_type == 8 {
        let mut out = Vec::with_capacity(len);
        for _ in 0..len {
            out.push(cur.read_str()?);
        }
        return Ok(GgufValue::StringArray(out));
    }
    if keep_i32 && (elem_type == 5 || elem_type == 4) {
        let mut out = Vec::with_capacity(len);
        for _ in 0..len {
            out.push(cur.read_i32()?);
        }
        return Ok(GgufValue::I32Array(out));
    }
    for _ in 0..len {
        let _ = read_value(cur, elem_type, "")?;
    }
    Ok(GgufValue::ArraySummary { elem_type, len })
}

fn read_value(cur: &mut Cursor<'_>, t: u32, key: &str) -> Result<GgufValue> {
    Ok(match t {
        0 => GgufValue::U8(cur.read_u8()?),
        1 => GgufValue::I8(cur.read_u8()? as i8),
        2 => GgufValue::U16(cur.read_u16()?),
        3 => GgufValue::I16(cur.read_i16()?),
        4 => GgufValue::U32(cur.read_u32()?),
        5 => GgufValue::I32(cur.read_i32()?),
        6 => GgufValue::F32(cur.read_f32()?),
        7 => GgufValue::Bool(cur.read_u8()? != 0),
        8 => GgufValue::String(cur.read_str()?),
        9 => skip_or_read_array(cur, key)?,
        10 => GgufValue::U64(cur.read_u64()?),
        11 => GgufValue::I64(cur.read_i64()?),
        12 => GgufValue::F64(cur.read_f64()?),
        _ => bail!("unsupported GGUF value type {t} for key {key}"),
    })
}

impl GgufFile {
    pub fn open(path: &Path) -> Result<Self> {
        let file = File::open(path).with_context(|| format!("open {}", path.display()))?;
        // SAFETY: read-only immutable mapping of GGUF checkpoint file
        let mmap = unsafe { Mmap::map(&file)? };
        let mut cur = Cursor { buf: &mmap, pos: 0 };
        let magic = cur.read_bytes(4)?;
        if magic != b"GGUF" {
            bail!("invalid GGUF magic");
        }
        let version = cur.read_u32()?;
        let n_tensors = cur.read_u64()? as usize;
        let n_kv = cur.read_u64()? as usize;

        let mut kv = HashMap::with_capacity(n_kv);
        for _ in 0..n_kv {
            let key = cur.read_str()?;
            let vtype = cur.read_u32()?;
            let val = read_value(&mut cur, vtype, &key)?;
            kv.insert(key, val);
        }

        let mut tensors = Vec::with_capacity(n_tensors);
        let mut tensor_index = HashMap::with_capacity(n_tensors);
        for idx in 0..n_tensors {
            let name = cur.read_str()?;
            let nd = cur.read_u32()? as usize;
            let mut dims = Vec::with_capacity(nd);
            for _ in 0..nd {
                dims.push(cur.read_u64()?);
            }
            let raw_type = cur.read_u32()?;
            let offset = cur.read_u64()?;
            let ggml_type = GgmlType::from(raw_type);
            let n_elems: usize = dims.iter().map(|&d| d as usize).product();
            let byte_len = ggml_type.tensor_bytes(n_elems);
            tensor_index.insert(name.clone(), idx);
            tensors.push(GgufTensorInfo {
                name,
                dims,
                ggml_type,
                raw_type,
                offset,
                byte_len,
            });
        }

        let align = kv
            .get("general.alignment")
            .and_then(GgufValue::as_u32)
            .unwrap_or(32) as usize;
        let data_offset = (cur.pos + align - 1) & !(align - 1);

        let mut hadamard = HadamardConfig {
            version: kv
                .get("prism.hadamard.version")
                .and_then(GgufValue::as_u32)
                .unwrap_or(0),
            block_size: kv
                .get("prism.hadamard.block_size")
                .and_then(GgufValue::as_u32)
                .unwrap_or(1024) as usize,
            gdn_v_grouped: kv
                .get("prism.hadamard.gdn_v_grouped")
                .and_then(GgufValue::as_bool)
                .unwrap_or(false),
            ..Default::default()
        };
        if let Some(GgufValue::StringArray(arr)) = kv.get("prism.hadamard.weight_names") {
            hadamard.weight_names = arr.clone();
        }
        if let Some(GgufValue::StringArray(arr)) = kv.get("prism.hadamard.inverse_weight_names") {
            hadamard.inverse_weight_names = arr.clone();
        }
        if let Some(GgufValue::I32Array(widths)) = kv.get("prism.hadamard.sign_widths") {
            hadamard.sign_widths = widths.iter().map(|&x| x as u32).collect();
        }
        if let Some(GgufValue::I32Array(vals)) = kv.get("prism.hadamard.sign_values") {
            let mut cursor = 0usize;
            for &w in &hadamard.sign_widths {
                let end = (cursor + w as usize).min(vals.len());
                hadamard
                    .sign_values_by_width
                    .insert(w, vals[cursor..end].to_vec());
                cursor = end;
            }
        }

        let vocab_tokens = match kv.get("tokenizer.ggml.tokens") {
            Some(GgufValue::StringArray(v)) => v.clone(),
            _ => Vec::new(),
        };
        let vocab_merges = match kv.get("tokenizer.ggml.merges") {
            Some(GgufValue::StringArray(v)) => v.clone(),
            _ => Vec::new(),
        };

        Ok(Self {
            mmap,
            version,
            data_offset,
            kv,
            tensors,
            tensor_index,
            hadamard,
            vocab_tokens,
            vocab_merges,
        })
    }

    pub fn tensor(&self, name: &str) -> Result<&GgufTensorInfo> {
        let idx = *self
            .tensor_index
            .get(name)
            .with_context(|| format!("missing tensor {name}"))?;
        Ok(&self.tensors[idx])
    }

    pub fn tensor_bytes(&self, info: &GgufTensorInfo) -> &[u8] {
        let start = self.data_offset + info.offset as usize;
        &self.mmap[start..start + info.byte_len]
    }

    pub fn tensor_bytes_by_name(&self, name: &str) -> Result<&[u8]> {
        let info = self.tensor(name)?;
        Ok(self.tensor_bytes(info))
    }

    pub fn file_len(&self) -> usize {
        self.mmap.len()
    }
}
