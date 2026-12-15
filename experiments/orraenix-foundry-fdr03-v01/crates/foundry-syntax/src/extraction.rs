use serde::{Deserialize, Serialize};

pub const PARSER_CONFIG_VERSION: u32 = 1;

#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[repr(u8)]
pub enum LanguageId {
    Rust = 1,
    Python = 2,
}

impl LanguageId {
    pub fn as_str(self) -> &'static str {
        match self {
            Self::Rust => "rust",
            Self::Python => "python",
        }
    }

    pub fn from_path(path: &str) -> Option<Self> {
        let lower = path.rsplit('.').next()?.to_ascii_lowercase();
        match lower.as_str() {
            "rs" => Some(Self::Rust),
            "py" | "pyi" => Some(Self::Python),
            _ => None,
        }
    }

    pub fn from_u8(v: u8) -> Option<Self> {
        match v {
            1 => Some(Self::Rust),
            2 => Some(Self::Python),
            _ => None,
        }
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[repr(u16)]
pub enum SymbolKind {
    Module = 1,
    Struct = 2,
    Field = 3,
    Enum = 4,
    Variant = 5,
    Trait = 6,
    Impl = 7,
    Function = 8,
    Method = 9,
    AssocType = 10,
    Constant = 11,
    Static = 12,
    Class = 13,
    MacroDef = 14,
    MacroInvocation = 15,
    Import = 16,
    Variable = 17,
    BlockChunk = 18,
}

impl SymbolKind {
    pub fn from_u16(v: u16) -> Option<Self> {
        Some(match v {
            1 => Self::Module,
            2 => Self::Struct,
            3 => Self::Field,
            4 => Self::Enum,
            5 => Self::Variant,
            6 => Self::Trait,
            7 => Self::Impl,
            8 => Self::Function,
            9 => Self::Method,
            10 => Self::AssocType,
            11 => Self::Constant,
            12 => Self::Static,
            13 => Self::Class,
            14 => Self::MacroDef,
            15 => Self::MacroInvocation,
            16 => Self::Import,
            17 => Self::Variable,
            18 => Self::BlockChunk,
            _ => return None,
        })
    }

    pub fn as_str(self) -> &'static str {
        match self {
            Self::Module => "module",
            Self::Struct => "struct",
            Self::Field => "field",
            Self::Enum => "enum",
            Self::Variant => "variant",
            Self::Trait => "trait",
            Self::Impl => "impl",
            Self::Function => "function",
            Self::Method => "method",
            Self::AssocType => "assoc_type",
            Self::Constant => "constant",
            Self::Static => "static",
            Self::Class => "class",
            Self::MacroDef => "macro_def",
            Self::MacroInvocation => "macro_invocation",
            Self::Import => "import",
            Self::Variable => "variable",
            Self::BlockChunk => "block_chunk",
        }
    }
}

pub mod symbol_flags {
    pub const PUBLIC: u16 = 1 << 0;
    pub const ASYNC: u16 = 1 << 1;
    pub const UNSAFE: u16 = 1 << 2;
    pub const CONST: u16 = 1 << 3;
    pub const TEST: u16 = 1 << 4;
    pub const HAS_GENERICS: u16 = 1 << 5;
    pub const HAS_UNSAFE_BLOCK: u16 = 1 << 6;
    pub const EXTERN: u16 = 1 << 7;
    pub const SYNTAX_ERROR: u16 = 1 << 8;
    pub const DECORATED: u16 = 1 << 9;
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[repr(u8)]
pub enum ReferenceKind {
    Call = 1,
    MethodCall = 2,
    TypeRef = 3,
    ImportRef = 4,
    MacroCall = 5,
    Inherit = 6,
    ImplTrait = 7,
    Attribute = 8,
}

impl ReferenceKind {
    pub fn from_u8(v: u8) -> Option<Self> {
        Some(match v {
            1 => Self::Call,
            2 => Self::MethodCall,
            3 => Self::TypeRef,
            4 => Self::ImportRef,
            5 => Self::MacroCall,
            6 => Self::Inherit,
            7 => Self::ImplTrait,
            8 => Self::Attribute,
            _ => return None,
        })
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[repr(u16)]
pub enum RelationKind {
    Contains = 1,
    Calls = 2,
    Implements = 3,
    Inherits = 4,
    Imports = 5,
    Defines = 6,
    HasField = 7,
    HasVariant = 8,
    InvokesMacro = 9,
    DecoratedBy = 10,
}

impl RelationKind {
    pub fn from_u16(v: u16) -> Option<Self> {
        Some(match v {
            1 => Self::Contains,
            2 => Self::Calls,
            3 => Self::Implements,
            4 => Self::Inherits,
            5 => Self::Imports,
            6 => Self::Defines,
            7 => Self::HasField,
            8 => Self::HasVariant,
            9 => Self::InvokesMacro,
            10 => Self::DecoratedBy,
            _ => return None,
        })
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[repr(u8)]
pub enum ResolutionLevel {
    SyntaxObserved = 1,
    StructurallyResolved = 2,
    Candidate = 3,
    CompilerResolved = 4,
    RuntimeObserved = 5,
    Unresolved = 6,
}

impl ResolutionLevel {
    pub fn from_u8(v: u8) -> Option<Self> {
        Some(match v {
            1 => Self::SyntaxObserved,
            2 => Self::StructurallyResolved,
            3 => Self::Candidate,
            4 => Self::CompilerResolved,
            5 => Self::RuntimeObserved,
            6 => Self::Unresolved,
            _ => return None,
        })
    }

    pub fn is_syntax_honest(self) -> bool {
        !matches!(self, Self::CompilerResolved | Self::RuntimeObserved)
    }
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct ExtractedSymbol {
    pub local_idx: u32,
    pub parent_idx: Option<u32>,
    pub name: String,
    pub qualified_name: String,
    pub signature: String,
    pub kind: SymbolKind,
    pub flags: u16,
    pub start_byte: u32,
    pub end_byte: u32,
    pub signature_end: u32,
    pub doc_span: Option<(u32, u32)>,
    pub attributes: Vec<String>,
    pub generic_params: Vec<String>,
    pub param_types: Vec<String>,
    pub receiver: Option<String>,
    pub return_type: Option<String>,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct ExtractedReference {
    pub enclosing_symbol_idx: Option<u32>,
    pub name: String,
    pub qualifier: Option<String>,
    pub kind: ReferenceKind,
    pub resolution: ResolutionLevel,
    pub start_byte: u32,
    pub end_byte: u32,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct ExtractedRelation {
    pub src_symbol_idx: Option<u32>,
    pub target_name: String,
    pub qualifier: Option<String>,
    pub kind: RelationKind,
    pub resolution: ResolutionLevel,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct ExtractedFile {
    pub language: LanguageId,
    pub parser_version: u32,
    pub byte_len: u32,
    pub has_syntax_errors: bool,
    pub error_spans: Vec<(u32, u32)>,
    pub line_offsets: Vec<u32>,
    pub symbols: Vec<ExtractedSymbol>,
    pub references: Vec<ExtractedReference>,
    pub relations: Vec<ExtractedRelation>,
}

pub fn compute_line_offsets(bytes: &[u8]) -> Vec<u32> {
    let mut offsets = Vec::with_capacity((bytes.len() / 32).max(1) + 1);
    offsets.push(0);
    for (idx, &b) in bytes.iter().enumerate() {
        if b == b'\n' && idx + 1 <= bytes.len() {
            offsets.push((idx + 1) as u32);
        }
    }
    offsets
}

pub fn byte_to_line_one_based(line_offsets: &[u32], byte_pos: u32) -> u32 {
    match line_offsets.binary_search(&byte_pos) {
        Ok(i) => (i + 1) as u32,
        Err(i) => i.max(1) as u32,
    }
}

/// Validates that [start, end] fits inside `bytes` and sits strictly on UTF-8 char boundaries.
pub fn is_valid_utf8_span(bytes: &[u8], start: u32, end: u32) -> bool {
    let s = start as usize;
    let e = end as usize;
    if s > e || e > bytes.len() {
        return false;
    }
    if let Ok(text) = std::str::from_utf8(bytes) {
        text.is_char_boundary(s) && text.is_char_boundary(e)
    } else {
        // Non-UTF8 file still maintains byte-range order cleanly.
        true
    }
}

pub fn slice_text(bytes: &[u8], start: usize, end: usize) -> String {
    let s = start.min(bytes.len());
    let e = end.clamp(s, bytes.len());
    String::from_utf8_lossy(&bytes[s..e]).into_owned()
}

pub fn collapse_whitespace(s: &str, max_len: usize) -> String {
    let mut out = String::with_capacity(s.len().min(max_len));
    let mut prev_ws = false;
    for ch in s.chars() {
        if ch.is_whitespace() {
            if !prev_ws && !out.is_empty() {
                out.push(' ');
            }
            prev_ws = true;
        } else {
            out.push(ch);
            prev_ws = false;
        }
        if out.len() >= max_len {
            break;
        }
    }
    while out.ends_with(' ') {
        out.pop();
    }
    out
}
