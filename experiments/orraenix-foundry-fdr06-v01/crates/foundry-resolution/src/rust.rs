use foundry_contract::{Digest, WorktreeId};
use foundry_syntax::{ExtractedFile, LanguageId, SymbolKind, symbol_flags};
use std::collections::HashMap;
use tree_sitter::{Node, Parser};

use crate::environment::derive_stable_symbol_id;
use crate::scope::{
    CodeEdgeKind, CodeNodeKind, CrossLangCue, CrossLangCueKind, RefIntent, ResolvedFileUnit,
    ResolvedNodeSpec, derive_module_path,
};

pub fn extract_rust_resolution_unit(
    worktree_id: &WorktreeId,
    repository_name: &str,
    file_path: &str,
    bytes: &[u8],
    ext: &ExtractedFile,
    content_blake3: Digest,
    env_digest: Digest,
) -> ResolvedFileUnit {
    let module_path = derive_module_path(file_path, LanguageId::Rust);

    let mut parser = Parser::new();
    let _ = parser.set_language(&tree_sitter_rust::LANGUAGE.into());
    let tree = parser.parse(bytes, None);

    // 1. Parse `use` import aliases
    let mut imports: HashMap<String, String> = HashMap::new();
    for s in &ext.symbols {
        if s.kind == SymbolKind::Import {
            parse_rust_use(&s.name, &mut imports);
        }
    }

    // 2. Build node specs: File node at index 0, plus symbol nodes cleanly preserving parent hierarchy
    let mut nodes = Vec::with_capacity(ext.symbols.len() + 1);
    let file_node_idx = 0u32;
    nodes.push(ResolvedNodeSpec {
        local_idx: file_node_idx,
        parent_local_idx: None,
        stable_id: derive_stable_symbol_id(
            worktree_id,
            &env_digest,
            file_path,
            file_path,
            CodeNodeKind::File as u16,
            file_path,
        ),
        kind: CodeNodeKind::File,
        name: file_path.rsplit('/').next().unwrap_or(file_path).to_owned(),
        qualified_name: file_path.to_owned(),
        signature: file_path.to_owned(),
        container_type: None,
        implemented_trait: None,
        base_classes: Vec::new(),
        start_byte: 0,
        end_byte: bytes.len() as u32,
        is_public: true,
        is_test: false,
    });

    let mut sym_idx_to_node_idx: Vec<Option<u32>> = vec![None; ext.symbols.len()];
    let mut impl_target_by_sym: HashMap<u32, String> = HashMap::new();
    let mut impl_trait_by_sym: HashMap<u32, String> = HashMap::new();
    for s in &ext.symbols {
        if s.kind == SymbolKind::Impl {
            impl_target_by_sym.insert(s.local_idx, s.name.clone());
            if let Some(tr) = &s.return_type {
                impl_trait_by_sym.insert(s.local_idx, tr.clone());
            }
        }
    }

    for s in &ext.symbols {
        let Some(nk) = map_rust_symbol_kind(s.kind) else {
            continue;
        };
        let parent_local = s
            .parent_idx
            .and_then(|pi| sym_idx_to_node_idx.get(pi as usize).copied().flatten())
            .or(Some(file_node_idx));
        let container_type = s
            .parent_idx
            .and_then(|pi| impl_target_by_sym.get(&pi).cloned());
        let impl_trait = impl_trait_by_sym.get(&s.local_idx).cloned();
        let node_idx = nodes.len() as u32;
        sym_idx_to_node_idx[s.local_idx as usize] = Some(node_idx);

        nodes.push(ResolvedNodeSpec {
            local_idx: node_idx,
            parent_local_idx: parent_local,
            stable_id: derive_stable_symbol_id(
                worktree_id,
                &env_digest,
                file_path,
                &s.qualified_name,
                nk as u16,
                &s.signature,
            ),
            kind: nk,
            name: s.name.clone(),
            qualified_name: s.qualified_name.clone(),
            signature: s.signature.clone(),
            container_type,
            implemented_trait: impl_trait,
            base_classes: Vec::new(),
            start_byte: s.start_byte,
            end_byte: s.end_byte,
            is_public: (s.flags & symbol_flags::PUBLIC) != 0,
            is_test: (s.flags & symbol_flags::TEST) != 0,
        });
    }

    // 3. Walk AST to gather local variable type bindings & cross-language cues (`Command::new`, match CLI arms, SQLite table names)
    let mut local_var_types: HashMap<(u32, String), String> = HashMap::new();
    let mut cross_lang_cues = Vec::new();
    if let Some(t) = &tree {
        collect_rust_cues_and_types(
            t.root_node(),
            bytes,
            &nodes,
            &mut local_var_types,
            &mut cross_lang_cues,
        );
    }

    // 4. Emit containment, implements, and progressive call/reference intents preserving exact byte witness ranges!
    let mut refs = Vec::new();
    let mut ord = 0u32;
    for n in &nodes {
        if let Some(p) = n.parent_local_idx {
            refs.push(RefIntent {
                src_local_idx: p,
                edge_kind: CodeEdgeKind::Contains,
                target_name: n.qualified_name.clone(),
                receiver_expr: None,
                receiver_type_hint: Some(n.local_idx.to_string()), // direct local child marker
                enclosing_type: None,
                start_byte: n.start_byte,
                end_byte: n.end_byte,
                occurrence_ord: ord,
            });
            ord += 1;
        }
        if n.kind == CodeNodeKind::Impl
            && let Some(tr) = &n.implemented_trait
        {
            refs.push(RefIntent {
                src_local_idx: n.local_idx,
                edge_kind: CodeEdgeKind::Implements,
                target_name: tr.clone(),
                receiver_expr: Some(n.name.clone()),
                receiver_type_hint: Some(n.name.clone()),
                enclosing_type: Some(n.name.clone()),
                start_byte: n.start_byte,
                end_byte: n.end_byte,
                occurrence_ord: ord,
            });
            ord += 1;
        }
    }

    for r in &ext.references {
        let src_idx = r
            .enclosing_symbol_idx
            .and_then(|si| sym_idx_to_node_idx.get(si as usize).copied().flatten())
            .unwrap_or(file_node_idx);
        let src_node = &nodes[src_idx as usize];
        let enclosing_type = src_node.container_type.clone();
        let receiver_type_hint = r.qualifier.as_deref().and_then(|q| {
            let trimmed = q.trim();
            if trimmed == "self" || trimmed == "Self" {
                enclosing_type.clone()
            } else {
                local_var_types
                    .get(&(src_idx, trimmed.to_owned()))
                    .cloned()
                    .or_else(|| {
                        // Look at chain like Session::open(&path)?.drain() -> `Session`
                        trimmed.split("::").next().filter(|s| s.starts_with(|c: char| c.is_uppercase())).map(ToOwned::to_owned)
                    })
            }
        });
        let edge_kind = match r.kind {
            foundry_syntax::ReferenceKind::Call | foundry_syntax::ReferenceKind::MethodCall => {
                CodeEdgeKind::Calls
            }
            foundry_syntax::ReferenceKind::MacroCall => CodeEdgeKind::InvokesMacro,
            foundry_syntax::ReferenceKind::ImportRef => CodeEdgeKind::Imports,
            foundry_syntax::ReferenceKind::ImplTrait => CodeEdgeKind::Implements,
            foundry_syntax::ReferenceKind::Inherit => CodeEdgeKind::Inherits,
            _ => CodeEdgeKind::References,
        };
        refs.push(RefIntent {
            src_local_idx: src_idx,
            edge_kind,
            target_name: r.name.clone(),
            receiver_expr: r.qualifier.clone(),
            receiver_type_hint,
            enclosing_type,
            start_byte: r.start_byte,
            end_byte: r.end_byte,
            occurrence_ord: ord,
        });
        ord += 1;
    }

    // Structural fingerprint captures normalized AST nodes + refs (used for reactive change diffing!)
    let mut fp = blake3::Hasher::new();
    fp.update(b"rust-fp-v1\0");
    for n in &nodes {
        fp.update(n.qualified_name.as_bytes());
        fp.update(n.signature.as_bytes());
        fp.update(b"\0");
    }
    for rf in &refs {
        fp.update(rf.target_name.as_bytes());
        fp.update(&rf.start_byte.to_le_bytes());
    }

    ResolvedFileUnit {
        worktree_id: worktree_id.clone(),
        repository_name: repository_name.to_owned(),
        file_path: file_path.to_owned(),
        module_path,
        language: LanguageId::Rust,
        content_blake3,
        env_digest,
        structural_fingerprint: Digest(*fp.finalize().as_bytes()),
        imports,
        nodes,
        refs,
        cross_lang_cues,
    }
}

fn map_rust_symbol_kind(k: SymbolKind) -> Option<CodeNodeKind> {
    Some(match k {
        SymbolKind::Module => CodeNodeKind::Module,
        SymbolKind::Function => CodeNodeKind::Function,
        SymbolKind::Method => CodeNodeKind::Method,
        SymbolKind::Struct => CodeNodeKind::Struct,
        SymbolKind::Enum => CodeNodeKind::Enum,
        SymbolKind::Trait => CodeNodeKind::Trait,
        SymbolKind::Impl => CodeNodeKind::Impl,
        SymbolKind::MacroDef => CodeNodeKind::Macro,
        _ => return None,
    })
}

fn parse_rust_use(raw: &str, out: &mut HashMap<String, String>) {
    let cleaned = raw.trim().trim_end_matches(';');
    if let Some((path, alias)) = cleaned.split_once(" as ") {
        out.insert(alias.trim().to_owned(), path.trim().to_owned());
        return;
    }
    if let Some(brace_start) = cleaned.find('{')
        && let Some(brace_end) = cleaned.rfind('}')
    {
        let prefix = cleaned[..brace_start].trim().trim_end_matches("::");
        for item in cleaned[brace_start + 1..brace_end].split(',') {
            let item = item.trim();
            if item.is_empty() {
                continue;
            }
            if let Some((sub, alias)) = item.split_once(" as ") {
                out.insert(alias.trim().to_owned(), format!("{prefix}::{}", sub.trim()));
            } else if item == "self" {
                let last = prefix.rsplit("::").next().unwrap_or(prefix);
                out.insert(last.to_owned(), prefix.to_owned());
            } else {
                out.insert(item.to_owned(), format!("{prefix}::{item}"));
            }
        }
        return;
    }
    if let Some(last) = cleaned.rsplit("::").next() {
        out.insert(last.trim().to_owned(), cleaned.to_owned());
    }
}

fn collect_rust_cues_and_types(
    root: Node<'_>,
    bytes: &[u8],
    nodes: &[ResolvedNodeSpec],
    local_var_types: &mut HashMap<(u32, String), String>,
    cues: &mut Vec<CrossLangCue>,
) {
    let enclosing_node_for_span = |sb: usize| -> u32 {
        let pos = sb as u32;
        nodes
            .iter()
            .rev()
            .find(|n| matches!(n.kind, CodeNodeKind::Function | CodeNodeKind::Method) && pos >= n.start_byte && pos <= n.end_byte)
            .map_or(0, |n| n.local_idx)
    };

    let mut stack = vec![root];
    while let Some(n) = stack.pop() {
        match n.kind() {
            "parameter" => {
                if let (Some(pat), Some(ty)) = (n.child_by_field_name("pattern"), n.child_by_field_name("type")) {
                    let pname = slice_utf8(bytes, pat.start_byte(), pat.end_byte());
                    let tname = clean_rust_type(&slice_utf8(bytes, ty.start_byte(), ty.end_byte()));
                    if !tname.is_empty() {
                        local_var_types.insert((enclosing_node_for_span(n.start_byte()), pname), tname);
                    }
                }
            }
            "let_declaration" => {
                if let Some(pat) = n.child_by_field_name("pattern") {
                    let pname = slice_utf8(bytes, pat.start_byte(), pat.end_byte());
                    if let Some(ty) = n.child_by_field_name("type") {
                        let tname = clean_rust_type(&slice_utf8(bytes, ty.start_byte(), ty.end_byte()));
                        if !tname.is_empty() {
                            local_var_types.insert((enclosing_node_for_span(n.start_byte()), pname.clone()), tname);
                        }
                    } else if let Some(val) = n.child_by_field_name("value") {
                        let vtxt = slice_utf8(bytes, val.start_byte(), val.end_byte());
                        if let Some((ty_cand, _)) = vtxt.split_once("::")
                            && ty_cand.starts_with(|c: char| c.is_uppercase())
                        {
                            local_var_types.insert((enclosing_node_for_span(n.start_byte()), pname), clean_rust_type(ty_cand));
                        }
                    }
                }
            }
            "match_arm" => {
                let txt = slice_utf8(bytes, n.start_byte(), n.end_byte());
                // Detect `Some("drain") => ...` CLI subcommand dispatcher
                if let Some(idx) = txt.find("Some(\"") {
                    let rest = &txt[idx + 6..];
                    if let Some(endq) = rest.find('"') {
                        let cmd = &rest[..endq];
                        if !cmd.is_empty() && cmd.len() <= 48 && cmd.chars().all(|c| c.is_alphanumeric() || c == '-' || c == '_') {
                            cues.push(CrossLangCue {
                                src_local_idx: enclosing_node_for_span(n.start_byte()),
                                cue_kind: CrossLangCueKind::CliDispatch,
                                target_name: cmd.to_owned(),
                                subcommand: Some(cmd.to_owned()),
                                start_byte: n.start_byte() as u32,
                                end_byte: n.end_byte() as u32,
                            });
                        }
                    }
                }
            }
            "string_literal" => {
                let txt = slice_utf8(bytes, n.start_byte(), n.end_byte());
                for table in extract_sql_table_names(&txt) {
                    cues.push(CrossLangCue {
                        src_local_idx: enclosing_node_for_span(n.start_byte()),
                        cue_kind: CrossLangCueKind::StoreTableAccess,
                        target_name: table,
                        subcommand: None,
                        start_byte: n.start_byte() as u32,
                        end_byte: n.end_byte() as u32,
                    });
                }
            }
            _ => {}
        }
        let mut cur = n.walk();
        for ch in n.children(&mut cur) {
            stack.push(ch);
        }
    }
}

pub(crate) fn extract_sql_table_names(s: &str) -> Vec<String> {
    let low = s.to_ascii_lowercase();
    let mut out = Vec::new();
    for kw in ["from ", "into ", "update ", "create table if not exists ", "create table "] {
        let mut start = 0usize;
        while let Some(pos) = low[start..].find(kw) {
            let after = &low[start + pos + kw.len()..];
            let ident: String = after
                .trim_start()
                .chars()
                .take_while(|c| c.is_ascii_alphanumeric() || *c == '_')
                .collect();
            if ident.len() >= 3 && !out.contains(&ident) {
                out.push(ident);
            }
            start += pos + kw.len();
        }
    }
    out
}

fn clean_rust_type(raw: &str) -> String {
    let t = raw.trim().trim_start_matches('&').trim_start_matches("mut ").trim();
    t.split('<').next().unwrap_or(t).trim().to_owned()
}

fn slice_utf8(bytes: &[u8], start: usize, end: usize) -> String {
    let s = start.min(bytes.len());
    let e = end.clamp(s, bytes.len());
    String::from_utf8_lossy(&bytes[s..e]).into_owned()
}
