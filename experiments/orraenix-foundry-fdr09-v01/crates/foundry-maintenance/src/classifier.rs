use std::collections::BTreeMap;

use foundry_contract::Digest;
use foundry_syntax::{ExtractedFile, ExtractedSymbol, LanguageId, ParserConfig, SymbolKind, parse_and_extract};
use serde::{Deserialize, Serialize};

/// Section 5 Change-Economy Contract: all 11 fine-grained change classes.
#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord, Hash, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum ChangeClass {
    WhitespaceOrFormattingOnly,
    CommentOnly,
    DocCommentOnly,
    PrivateBodyOnly,
    SignatureChange,
    SymbolRename,
    ImportOrModuleChange,
    NewOrDeletedFile,
    BranchOrWorktreeSwitch,
    PermissionOrAclChange,
    IdenticalCopyOrReplay,
}

impl ChangeClass {
    pub fn as_str(self) -> &'static str {
        match self {
            Self::WhitespaceOrFormattingOnly => "whitespace_or_formatting_only",
            Self::CommentOnly => "comment_only",
            Self::DocCommentOnly => "doc_comment_only",
            Self::PrivateBodyOnly => "private_body_only",
            Self::SignatureChange => "signature_change",
            Self::SymbolRename => "symbol_rename",
            Self::ImportOrModuleChange => "import_or_module_change",
            Self::NewOrDeletedFile => "new_or_deleted_file",
            Self::BranchOrWorktreeSwitch => "branch_or_worktree_switch",
            Self::PermissionOrAclChange => "permission_or_acl_change",
            Self::IdenticalCopyOrReplay => "identical_copy_or_replay",
        }
    }

    pub fn requires_new_embedding(self, e1_changed: bool) -> bool {
        match self {
            Self::WhitespaceOrFormattingOnly
            | Self::CommentOnly
            | Self::PrivateBodyOnly
            | Self::PermissionOrAclChange
            | Self::IdenticalCopyOrReplay => false,
            _ => e1_changed,
        }
    }
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct SymbolStructuralSignature {
    pub qualified_name: String,
    pub symbol_name: String,
    pub kind: SymbolKind,
    pub signature: String,
    pub doc_comment: String,
    pub e1_digest: Digest,
    pub body_digest: Digest,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct FileMaintenanceFingerprint {
    pub content_blake3: Digest,
    pub normalized_tokens_digest: Digest,
    pub comments_stripped_digest: Digest,
    pub imports_digest: Digest,
    pub decl_sig_digest: Digest,
    pub doc_digest: Digest,
    pub e1_composite_digest: Digest,
    pub symbol_signatures: Vec<SymbolStructuralSignature>,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct ChangeClassificationReport {
    pub class: ChangeClass,
    pub structure_changed: bool,
    pub chrysalis_dirty: bool,
    pub genesis_dirty: bool,
    pub e1_dirty: bool,
    pub pharos_dirty: bool,
    pub changed_symbol_names: Vec<String>,
    pub unchanged_symbol_count: usize,
}

/// Computes normalized source fingerprints from raw file bytes & FDR-03 extracted syntax.
pub fn compute_maintenance_fingerprint(
    path: &str,
    bytes: &[u8],
    extracted: &ExtractedFile,
) -> FileMaintenanceFingerprint {
    let content_blake3 = Digest::from_blake3(bytes);
    let text = String::from_utf8_lossy(bytes);

    // Tokenize ignoring layout whitespace & comments to detect pure formatting or comment-only edits
    let ws_stripped: String = text.split_whitespace().collect::<Vec<_>>().join(" ");
    let normalized_tokens_digest = Digest::from_blake3(ws_stripped.as_bytes());

    let no_comments = strip_line_comments_preserving_docs(&text, extracted.language);
    let comments_stripped_digest = Digest::from_blake3(no_comments.as_bytes());

    let mut h_imp = blake3::Hasher::new();
    let mut h_sig = blake3::Hasher::new();
    let mut h_doc = blake3::Hasher::new();
    let mut h_e1 = blake3::Hasher::new();

    let mut symbol_signatures = Vec::new();
    for sym in &extracted.symbols {
        let slice_end = (sym.end_byte as usize).min(bytes.len());
        let slice_start = (sym.start_byte as usize).min(slice_end);
        let raw_sym_bytes = &bytes[slice_start..slice_end];
        let raw_sym_text = String::from_utf8_lossy(raw_sym_bytes);
        let sig_text = extract_signature_slice(bytes, sym);
        let doc_text = extract_doc_slice(bytes, sym);

        if sym.kind == SymbolKind::Import {
            h_imp.update(raw_sym_text.trim().as_bytes());
            h_imp.update(b"\0");
            continue;
        }

        h_sig.update(&(sym.kind as u16).to_le_bytes());
        h_sig.update(sym.qualified_name.as_bytes());
        h_sig.update(b"|");
        h_sig.update(sig_text.as_bytes());
        h_sig.update(b"\0");

        h_doc.update(sym.qualified_name.as_bytes());
        h_doc.update(b"|");
        h_doc.update(doc_text.as_bytes());
        h_doc.update(b"\0");

        let e1_str = format!(
            "{} {} :: {}\n{}\n{}",
            extracted.language.as_str(),
            sym.kind.as_str(),
            sym.qualified_name,
            sig_text,
            doc_text
        );
        let e1_digest = Digest::from_blake3(e1_str.as_bytes());
        h_e1.update(&e1_digest.0);

        let ws_body: String = raw_sym_text.split_whitespace().collect::<Vec<_>>().join(" ");
        let body_digest = Digest::from_blake3(ws_body.as_bytes());

        symbol_signatures.push(SymbolStructuralSignature {
            qualified_name: sym.qualified_name.clone(),
            symbol_name: sym.name.clone(),
            kind: sym.kind,
            signature: sig_text,
            doc_comment: doc_text,
            e1_digest,
            body_digest,
        });
    }

    let _ = path;
    FileMaintenanceFingerprint {
        content_blake3,
        normalized_tokens_digest,
        comments_stripped_digest,
        imports_digest: Digest(*h_imp.finalize().as_bytes()),
        decl_sig_digest: Digest(*h_sig.finalize().as_bytes()),
        doc_digest: Digest(*h_doc.finalize().as_bytes()),
        e1_composite_digest: Digest(*h_e1.finalize().as_bytes()),
        symbol_signatures,
    }
}

/// Classifies a transition `(prev_fp -> next_fp)` into exact Section 5 change classes & per-organ dirty flags.
pub fn classify_file_change(
    prev: Option<&FileMaintenanceFingerprint>,
    next: Option<&FileMaintenanceFingerprint>,
    is_branch_switch: bool,
    is_perm_only: bool,
) -> ChangeClassificationReport {
    if is_perm_only {
        return ChangeClassificationReport {
            class: ChangeClass::PermissionOrAclChange,
            structure_changed: false,
            chrysalis_dirty: false,
            genesis_dirty: false,
            e1_dirty: false,
            pharos_dirty: false,
            changed_symbol_names: Vec::new(),
            unchanged_symbol_count: prev.map(|p| p.symbol_signatures.len()).unwrap_or(0),
        };
    }

    if is_branch_switch {
        return ChangeClassificationReport {
            class: ChangeClass::BranchOrWorktreeSwitch,
            structure_changed: true,
            chrysalis_dirty: true,
            genesis_dirty: true,
            e1_dirty: true,
            pharos_dirty: true,
            changed_symbol_names: Vec::new(),
            unchanged_symbol_count: 0,
        };
    }

    let (Some(p), Some(n)) = (prev, next) else {
        let count = next.map(|x| x.symbol_signatures.len()).unwrap_or(0);
        return ChangeClassificationReport {
            class: ChangeClass::NewOrDeletedFile,
            structure_changed: true,
            chrysalis_dirty: true,
            genesis_dirty: true,
            e1_dirty: next.is_some(),
            pharos_dirty: true,
            changed_symbol_names: next
                .map(|x| x.symbol_signatures.iter().map(|s| s.qualified_name.clone()).collect())
                .unwrap_or_default(),
            unchanged_symbol_count: 0.max(count),
        };
    };

    if p.content_blake3 == n.content_blake3 {
        return ChangeClassificationReport {
            class: ChangeClass::IdenticalCopyOrReplay,
            structure_changed: false,
            chrysalis_dirty: false,
            genesis_dirty: false,
            e1_dirty: false,
            pharos_dirty: false,
            changed_symbol_names: Vec::new(),
            unchanged_symbol_count: n.symbol_signatures.len(),
        };
    }

    if p.normalized_tokens_digest == n.normalized_tokens_digest {
        return ChangeClassificationReport {
            class: ChangeClass::WhitespaceOrFormattingOnly,
            structure_changed: false,
            chrysalis_dirty: false,
            genesis_dirty: false,
            e1_dirty: false,
            pharos_dirty: false,
            changed_symbol_names: Vec::new(),
            unchanged_symbol_count: n.symbol_signatures.len(),
        };
    }

    if p.comments_stripped_digest == n.comments_stripped_digest && p.doc_digest == n.doc_digest {
        return ChangeClassificationReport {
            class: ChangeClass::CommentOnly,
            structure_changed: false,
            chrysalis_dirty: false,
            genesis_dirty: true, // non-doc comments may appear in body_text tokens
            e1_dirty: false,
            pharos_dirty: false,
            changed_symbol_names: Vec::new(),
            unchanged_symbol_count: n.symbol_signatures.len(),
        };
    }

    if p.imports_digest != n.imports_digest {
        return ChangeClassificationReport {
            class: ChangeClass::ImportOrModuleChange,
            structure_changed: true,
            chrysalis_dirty: false,
            genesis_dirty: true,
            e1_dirty: p.e1_composite_digest != n.e1_composite_digest,
            pharos_dirty: true,
            changed_symbol_names: Vec::new(),
            unchanged_symbol_count: n.symbol_signatures.len(),
        };
    }

    // Check rename vs signature change vs doc comment vs private body
    let p_map: BTreeMap<&str, &SymbolStructuralSignature> = p
        .symbol_signatures
        .iter()
        .map(|s| (s.qualified_name.as_str(), s))
        .collect();
    let n_map: BTreeMap<&str, &SymbolStructuralSignature> = n
        .symbol_signatures
        .iter()
        .map(|s| (s.qualified_name.as_str(), s))
        .collect();

    let mut changed_syms = Vec::new();
    let mut unchanged = 0usize;
    let mut sig_changed = p.decl_sig_digest != n.decl_sig_digest;
    for (qname, nsym) in &n_map {
        match p_map.get(qname) {
            Some(psym) if psym.body_digest == nsym.body_digest && psym.e1_digest == nsym.e1_digest => {
                unchanged += 1;
            }
            Some(psym) => {
                if psym.signature != nsym.signature {
                    sig_changed = true;
                }
                changed_syms.push((*qname).to_owned());
            }
            None => {
                sig_changed = true;
                changed_syms.push((*qname).to_owned());
            }
        }
    }

    // Detect clean single or batch rename: same count & changed symbol keys
    if p_map.keys().collect::<Vec<_>>() != n_map.keys().collect::<Vec<_>>() {
        let is_rename = p.symbol_signatures.len() == n.symbol_signatures.len()
            && !n.symbol_signatures.is_empty()
            && p_map.keys().ne(n_map.keys());
        if is_rename {
            return ChangeClassificationReport {
                class: ChangeClass::SymbolRename,
                structure_changed: true,
                chrysalis_dirty: true,
                genesis_dirty: true,
                e1_dirty: true,
                pharos_dirty: true,
                changed_symbol_names: changed_syms,
                unchanged_symbol_count: unchanged,
            };
        }
    }

    if sig_changed {
        return ChangeClassificationReport {
            class: ChangeClass::SignatureChange,
            structure_changed: true,
            chrysalis_dirty: true,
            genesis_dirty: true,
            e1_dirty: p.e1_composite_digest != n.e1_composite_digest,
            pharos_dirty: true,
            changed_symbol_names: changed_syms,
            unchanged_symbol_count: unchanged,
        };
    }

    if p.doc_digest != n.doc_digest && p.comments_stripped_digest == n.comments_stripped_digest {
        return ChangeClassificationReport {
            class: ChangeClass::DocCommentOnly,
            structure_changed: true,
            chrysalis_dirty: false,
            genesis_dirty: true,
            e1_dirty: p.e1_composite_digest != n.e1_composite_digest,
            pharos_dirty: false,
            changed_symbol_names: changed_syms,
            unchanged_symbol_count: unchanged,
        };
    }

    // Body-only change: notice E1 is ONLY dirty if E1 composite changed (which shouldn't happen for private body!).
    let e1_dirty = p.e1_composite_digest != n.e1_composite_digest;
    ChangeClassificationReport {
        class: ChangeClass::PrivateBodyOnly,
        structure_changed: true,
        chrysalis_dirty: false,
        genesis_dirty: true,
        e1_dirty,
        pharos_dirty: true, // internal body refs/calls may have changed
        changed_symbol_names: changed_syms,
        unchanged_symbol_count: unchanged,
    }
}

pub fn parse_file_for_maintenance(path: &str, bytes: &[u8]) -> Option<ExtractedFile> {
    let lang = LanguageId::from_path(path)?;
    let cfg = ParserConfig::default();
    parse_and_extract(lang, bytes, cfg).map(|(_, ext)| ext)
}

pub fn extract_doc_slice(bytes: &[u8], sym: &ExtractedSymbol) -> String {
    match sym.doc_span {
        Some((s, e)) => {
            let e = (e as usize).min(bytes.len());
            let s = (s as usize).min(e);
            String::from_utf8_lossy(&bytes[s..e]).trim().to_owned()
        }
        None => String::new(),
    }
}

fn extract_signature_slice(bytes: &[u8], sym: &ExtractedSymbol) -> String {
    let s = (sym.start_byte as usize).min(bytes.len());
    let sig_e = (sym.signature_end as usize).min(bytes.len()).max(s);
    String::from_utf8_lossy(&bytes[s..sig_e])
        .split_whitespace()
        .collect::<Vec<_>>()
        .join(" ")
}

fn strip_line_comments_preserving_docs(text: &str, lang: LanguageId) -> String {
    let mut out = String::with_capacity(text.len());
    for line in text.lines() {
        let trimmed = line.trim();
        let is_non_doc_comment = match lang {
            LanguageId::Rust => {
                trimmed.starts_with("//") && !trimmed.starts_with("///") && !trimmed.starts_with("//!")
            }
            LanguageId::Python => trimmed.starts_with('#'),
        };
        if !is_non_doc_comment {
            for tok in line.split_whitespace() {
                out.push_str(tok);
                out.push(' ');
            }
        }
    }
    out
}
