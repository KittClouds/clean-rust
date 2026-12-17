use foundry_contract::{Digest, WorktreeId};
use foundry_syntax::{ExtractedFile, LanguageId, SymbolKind, symbol_flags};
use std::collections::HashMap;
use tree_sitter::{Node, Parser};

use crate::environment::derive_stable_symbol_id;
use crate::rust::extract_sql_table_names;
use crate::scope::{
    CodeEdgeKind, CodeNodeKind, CrossLangCue, CrossLangCueKind, RefIntent, ResolvedFileUnit,
    ResolvedNodeSpec, derive_module_path,
};

pub fn extract_python_resolution_unit(
    worktree_id: &WorktreeId,
    repository_name: &str,
    file_path: &str,
    bytes: &[u8],
    ext: &ExtractedFile,
    content_blake3: Digest,
    env_digest: Digest,
) -> ResolvedFileUnit {
    let module_path = derive_module_path(file_path, LanguageId::Python);

    let mut parser = Parser::new();
    let _ = parser.set_language(&tree_sitter_python::LANGUAGE.into());
    let tree = parser.parse(bytes, None);

    let mut imports: HashMap<String, String> = HashMap::new();
    for s in &ext.symbols {
        if s.kind == SymbolKind::Import {
            parse_python_import(&s.name, &mut imports);
        }
    }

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

    let mut class_name_by_sym: HashMap<u32, String> = HashMap::new();
    let mut bases_by_sym: HashMap<u32, Vec<String>> = HashMap::new();
    for s in &ext.symbols {
        if s.kind == SymbolKind::Class {
            class_name_by_sym.insert(s.local_idx, s.name.clone());
        }
    }
    for rel in &ext.relations {
        if rel.kind == foundry_syntax::RelationKind::Inherits
            && let Some(src_s) = rel.src_symbol_idx
        {
            bases_by_sym.entry(src_s).or_default().push(rel.target_name.clone());
        }
    }

    let mut sym_idx_to_node_idx: Vec<Option<u32>> = vec![None; ext.symbols.len()];
    for s in &ext.symbols {
        let Some(nk) = map_py_symbol_kind(s.kind) else {
            continue;
        };
        let parent_local = s
            .parent_idx
            .and_then(|pi| sym_idx_to_node_idx.get(pi as usize).copied().flatten())
            .or(Some(file_node_idx));
        let container_type = s
            .parent_idx
            .and_then(|pi| class_name_by_sym.get(&pi).cloned());
        let bases = bases_by_sym.get(&s.local_idx).cloned().unwrap_or_default();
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
            implemented_trait: None,
            base_classes: bases,
            start_byte: s.start_byte,
            end_byte: s.end_byte,
            is_public: (s.flags & symbol_flags::PUBLIC) != 0,
            is_test: (s.flags & symbol_flags::TEST) != 0,
        });
    }

    let mut local_var_types: HashMap<(u32, String), String> = HashMap::new();
    let mut const_strings: HashMap<String, String> = HashMap::new();
    let mut cross_lang_cues = Vec::new();
    if let Some(t) = &tree {
        collect_python_cues_and_types(
            t.root_node(),
            bytes,
            &nodes,
            &mut const_strings,
            &mut local_var_types,
            &mut cross_lang_cues,
        );
    }

    let mut refs = Vec::new();
    let mut ord = 0u32;
    for n in &nodes {
        if let Some(p) = n.parent_local_idx {
            refs.push(RefIntent {
                src_local_idx: p,
                edge_kind: CodeEdgeKind::Contains,
                target_name: n.qualified_name.clone(),
                receiver_expr: None,
                receiver_type_hint: Some(n.local_idx.to_string()),
                enclosing_type: None,
                start_byte: n.start_byte,
                end_byte: n.end_byte,
                occurrence_ord: ord,
            });
            ord += 1;
        }
        for b in &n.base_classes {
            refs.push(RefIntent {
                src_local_idx: n.local_idx,
                edge_kind: CodeEdgeKind::Inherits,
                target_name: b.clone(),
                receiver_expr: None,
                receiver_type_hint: Some(b.clone()),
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
        let enclosing_type = nodes[src_idx as usize].container_type.clone();
        let receiver_type_hint = r.qualifier.as_deref().and_then(|q| {
            let trimmed = q.trim();
            if trimmed == "self" || trimmed == "cls" {
                enclosing_type.clone()
            } else {
                local_var_types.get(&(src_idx, trimmed.to_owned())).cloned()
            }
        });
        let edge_kind = match r.kind {
            foundry_syntax::ReferenceKind::Call | foundry_syntax::ReferenceKind::MethodCall => {
                CodeEdgeKind::Calls
            }
            foundry_syntax::ReferenceKind::ImportRef => CodeEdgeKind::Imports,
            foundry_syntax::ReferenceKind::Inherit => CodeEdgeKind::Inherits,
            foundry_syntax::ReferenceKind::Attribute => CodeEdgeKind::DecoratedBy,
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

    let mut fp = blake3::Hasher::new();
    fp.update(b"py-fp-v1\0");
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
        language: LanguageId::Python,
        content_blake3,
        env_digest,
        structural_fingerprint: Digest(*fp.finalize().as_bytes()),
        imports,
        nodes,
        refs,
        cross_lang_cues,
    }
}

fn map_py_symbol_kind(k: SymbolKind) -> Option<CodeNodeKind> {
    Some(match k {
        SymbolKind::Function => CodeNodeKind::Function,
        SymbolKind::Method => CodeNodeKind::Method,
        SymbolKind::Class => CodeNodeKind::Class,
        _ => return None,
    })
}

fn parse_python_import(raw: &str, out: &mut HashMap<String, String>) {
    let t = raw.trim();
    if let Some(rest) = t.strip_prefix("from ")
        && let Some((mod_part, items_part)) = rest.split_once(" import ")
    {
        let mod_clean = mod_part.trim();
        for item in items_part.split(',') {
            let item = item.trim();
            if let Some((orig, alias)) = item.split_once(" as ") {
                out.insert(alias.trim().to_owned(), format!("{mod_clean}.{}", orig.trim()));
            } else {
                out.insert(item.to_owned(), format!("{mod_clean}.{item}"));
            }
        }
    } else if let Some(rest) = t.strip_prefix("import ") {
        for item in rest.split(',') {
            let item = item.trim();
            if let Some((orig, alias)) = item.split_once(" as ") {
                out.insert(alias.trim().to_owned(), orig.trim().to_owned());
            } else {
                out.insert(item.to_owned(), item.to_owned());
            }
        }
    }
}

fn collect_python_cues_and_types(
    root: Node<'_>,
    bytes: &[u8],
    nodes: &[ResolvedNodeSpec],
    consts: &mut HashMap<String, String>,
    local_var_types: &mut HashMap<(u32, String), String>,
    cues: &mut Vec<CrossLangCue>,
) {
    let enclosing_fn = |sb: usize| -> u32 {
        let pos = sb as u32;
        nodes
            .iter()
            .rev()
            .find(|n| matches!(n.kind, CodeNodeKind::Function | CodeNodeKind::Method) && pos >= n.start_byte && pos <= n.end_byte)
            .map_or(0, |n| n.local_idx)
    };

    let raw_all = String::from_utf8_lossy(bytes);
    // Capture simple path definitions such as `WORKER=ROOT/'orraenix-workspace.exe'`
    for line in raw_all.lines() {
        if let Some((lhs, rhs)) = line.split_once('=') {
            let k = lhs.trim();
            if !k.is_empty() && k.chars().all(|c| c.is_ascii_alphanumeric() || c == '_')
                && let Some(exe) = extract_exe_literal(rhs)
            {
                consts.insert(k.to_owned(), exe);
            }
        }
    }

    let mut stack = vec![root];
    while let Some(n) = stack.pop() {
        match n.kind() {
            "assignment" => {
                if let (Some(l), Some(r)) = (n.child_by_field_name("left"), n.child_by_field_name("right")) {
                    let lname = slice(bytes, l.start_byte(), l.end_byte());
                    let rtxt = slice(bytes, r.start_byte(), r.end_byte());
                    if r.kind() == "call"
                        && let Some(fn_part) = rtxt.split('(').next()
                    {
                        let cls = fn_part.trim().rsplit('.').next().unwrap_or("").to_owned();
                        if cls.starts_with(|c: char| c.is_uppercase()) {
                            local_var_types.insert((enclosing_fn(n.start_byte()), lname), cls);
                        }
                    }
                }
            }
            "call" => {
                let txt = slice(bytes, n.start_byte(), n.end_byte());
                if txt.contains("subprocess.run") || txt.contains("Popen") {
                    let mut target_exe = extract_exe_literal(&txt);
                    let first_bracket_tok = extract_first_list_arg(&txt);
                    if target_exe.is_none() {
                        if let Some(tok) = &first_bracket_tok {
                            if let Some(exe) = consts.get(tok.as_str()) {
                                target_exe = Some(exe.clone());
                            } else if let Some((_, exe)) = consts.iter().find(|(cname, _)| cname.eq_ignore_ascii_case(tok)) {
                                target_exe = Some(exe.clone());
                            }
                        }
                        if target_exe.is_none() {
                            for (cname, exe) in consts.iter() {
                                if txt.contains(cname.as_str()) {
                                    target_exe = Some(exe.clone());
                                    break;
                                }
                            }
                        }
                    }
                    let subcmd = extract_quoted_subcmd(&txt);
                    if let Some(exe) = target_exe {
                        cues.push(CrossLangCue {
                            src_local_idx: enclosing_fn(n.start_byte()),
                            cue_kind: CrossLangCueKind::ProcessLaunch,
                            target_name: exe,
                            subcommand: subcmd,
                            start_byte: n.start_byte() as u32,
                            end_byte: n.end_byte() as u32,
                        });
                    }
                }
            }
            "string" => {
                let txt = slice(bytes, n.start_byte(), n.end_byte());
                for tbl in extract_sql_table_names(&txt) {
                    cues.push(CrossLangCue {
                        src_local_idx: enclosing_fn(n.start_byte()),
                        cue_kind: CrossLangCueKind::StoreTableAccess,
                        target_name: tbl,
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

fn extract_exe_literal(s: &str) -> Option<String> {
    for quote in ['\'', '"'] {
        for part in s.split(quote) {
            if part.ends_with(".exe") {
                return Some(part.rsplit(['/', '\\']).next().unwrap_or(part).to_owned());
            }
        }
    }
    None
}

fn extract_first_list_arg(s: &str) -> Option<String> {
    let bracket = s.find('[')?;
    let end_b = s[bracket..].find(']')? + bracket;
    let first = s[bracket + 1..end_b].split(',').next()?.trim();
    if first.is_empty() { None } else { Some(first.to_owned()) }
}

fn extract_quoted_subcmd(s: &str) -> Option<String> {
    let bracket = s.find('[')?;
    let end_b = s[bracket..].find(']')? + bracket;
    let list_inner = &s[bracket + 1..end_b];
    for tok in list_inner.split(',') {
        let tr = tok.trim();
        let is_quoted = (tr.starts_with('\'') && tr.ends_with('\'') && tr.len() >= 2)
            || (tr.starts_with('"') && tr.ends_with('"') && tr.len() >= 2);
        if !is_quoted {
            continue;
        }
        let t = &tr[1..tr.len() - 1];
        if !t.is_empty() && !t.ends_with(".exe") && t.chars().all(|c| c.is_ascii_lowercase() || c == '_' || c == '-') {
            return Some(t.to_owned());
        }
    }
    None
}

fn slice(bytes: &[u8], start: usize, end: usize) -> String {
    let s = start.min(bytes.len());
    let e = end.clamp(s, bytes.len());
    String::from_utf8_lossy(&bytes[s..e]).into_owned()
}
