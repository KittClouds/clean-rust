use foundry_contract::{Digest, WorktreeId};
use foundry_syntax::LanguageId;
use std::collections::HashMap;
use serde::{Deserialize, Serialize};

use crate::environment::StableSymbolId;

#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord, Hash, Serialize, Deserialize)]
#[repr(u16)]
pub enum CodeNodeKind {
    Repository = 1,
    Worktree = 2,
    Revision = 3,
    Workspace = 4,
    Package = 5,
    CrateTarget = 6,
    File = 7,
    Module = 8,
    Function = 9,
    Method = 10,
    Struct = 11,
    Enum = 12,
    Trait = 13,
    Impl = 14,
    Class = 15,
    Macro = 16,
    CallSite = 17,
    ExternalDep = 18,
    UnresolvedRef = 19,
    ProcessBinary = 20,
    DatabaseTable = 21,
}

impl CodeNodeKind {
    pub fn from_u16(v: u16) -> Option<Self> {
        Some(match v {
            1 => Self::Repository,
            2 => Self::Worktree,
            3 => Self::Revision,
            4 => Self::Workspace,
            5 => Self::Package,
            6 => Self::CrateTarget,
            7 => Self::File,
            8 => Self::Module,
            9 => Self::Function,
            10 => Self::Method,
            11 => Self::Struct,
            12 => Self::Enum,
            13 => Self::Trait,
            14 => Self::Impl,
            15 => Self::Class,
            16 => Self::Macro,
            17 => Self::CallSite,
            18 => Self::ExternalDep,
            19 => Self::UnresolvedRef,
            20 => Self::ProcessBinary,
            21 => Self::DatabaseTable,
            _ => return None,
        })
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord, Hash, Serialize, Deserialize)]
#[repr(u16)]
pub enum CodeEdgeKind {
    Contains = 1,
    Defines = 2,
    Calls = 3,
    MayCall = 4,
    Implements = 5,
    Inherits = 6,
    Imports = 7,
    Reexports = 8,
    References = 9,
    DependsOn = 10,
    UsesType = 11,
    ReturnsType = 12,
    HasField = 13,
    HasVariant = 14,
    InvokesMacro = 15,
    DecoratedBy = 16,
    TestedBy = 17,
    Launches = 18,
    AccessesStore = 19,
}

impl CodeEdgeKind {
    pub fn from_u16(v: u16) -> Option<Self> {
        Some(match v {
            1 => Self::Contains,
            2 => Self::Defines,
            3 => Self::Calls,
            4 => Self::MayCall,
            5 => Self::Implements,
            6 => Self::Inherits,
            7 => Self::Imports,
            8 => Self::Reexports,
            9 => Self::References,
            10 => Self::DependsOn,
            11 => Self::UsesType,
            12 => Self::ReturnsType,
            13 => Self::HasField,
            14 => Self::HasVariant,
            15 => Self::InvokesMacro,
            16 => Self::DecoratedBy,
            17 => Self::TestedBy,
            18 => Self::Launches,
            19 => Self::AccessesStore,
            _ => return None,
        })
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord, Hash, Serialize, Deserialize)]
#[repr(u8)]
pub enum EdgeCertainty {
    SyntaxObserved = 1,
    StructurallyResolved = 2,
    Candidate = 3,
    CompilerResolved = 4,
    RuntimeObserved = 5,
    AgentProposed = 6,
    Unresolved = 7,
}

impl EdgeCertainty {
    pub fn from_u8(v: u8) -> Option<Self> {
        Some(match v {
            1 => Self::SyntaxObserved,
            2 => Self::StructurallyResolved,
            3 => Self::Candidate,
            4 => Self::CompilerResolved,
            5 => Self::RuntimeObserved,
            6 => Self::AgentProposed,
            7 => Self::Unresolved,
            _ => return None,
        })
    }
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct ResolvedNodeSpec {
    pub local_idx: u32,
    pub parent_local_idx: Option<u32>,
    pub stable_id: StableSymbolId,
    pub kind: CodeNodeKind,
    pub name: String,
    pub qualified_name: String,
    pub signature: String,
    pub container_type: Option<String>,
    pub implemented_trait: Option<String>,
    pub base_classes: Vec<String>,
    pub start_byte: u32,
    pub end_byte: u32,
    pub is_public: bool,
    pub is_test: bool,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct RefIntent {
    pub src_local_idx: u32,
    pub edge_kind: CodeEdgeKind,
    pub target_name: String,
    pub receiver_expr: Option<String>,
    pub receiver_type_hint: Option<String>,
    pub enclosing_type: Option<String>,
    pub start_byte: u32,
    pub end_byte: u32,
    pub occurrence_ord: u32,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct CrossLangCue {
    pub src_local_idx: u32,
    pub cue_kind: CrossLangCueKind,
    pub target_name: String,
    pub subcommand: Option<String>,
    pub start_byte: u32,
    pub end_byte: u32,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub enum CrossLangCueKind {
    ProcessLaunch,
    CliDispatch,
    StoreTableAccess,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct ImportBinding {
    pub local_alias: String,
    pub full_path: String,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct ResolvedFileUnit {
    pub worktree_id: WorktreeId,
    pub repository_name: String,
    pub file_path: String,
    pub module_path: String,
    pub language: LanguageId,
    pub content_blake3: Digest,
    pub env_digest: Digest,
    pub structural_fingerprint: Digest,
    pub imports: HashMap<String, String>,
    pub nodes: Vec<ResolvedNodeSpec>,
    pub refs: Vec<RefIntent>,
    pub cross_lang_cues: Vec<CrossLangCue>,
}

pub fn derive_module_path(file_path: &str, lang: LanguageId) -> String {
    let norm = file_path.replace('\\', "/");
    let stripped = norm
        .strip_prefix("src/")
        .unwrap_or(&norm);
    let no_ext = stripped
        .rsplit_once('.')
        .map(|(a, _)| a)
        .unwrap_or(stripped);
    match lang {
        LanguageId::Rust => {
            if no_ext == "lib" || no_ext == "main" {
                "crate".into()
            } else if let Some(m) = no_ext.strip_suffix("/mod") {
                format!("crate::{}", m.replace('/', "::"))
            } else {
                format!("crate::{}", no_ext.replace('/', "::"))
            }
        }
        LanguageId::Python => {
            no_ext
                .strip_suffix("/__init__")
                .unwrap_or(no_ext)
                .replace('/', ".")
        }
    }
}
