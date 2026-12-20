use foundry_syntax::{ExtractedFile, SymbolKind, byte_to_line_one_based, is_valid_utf8_span};

pub const CHUNK_FLAG_SYNTAX_FALLBACK: u16 = 1 << 0;
pub const CHUNK_FLAG_HAS_DOC: u16 = 1 << 1;

/// 32-byte compact C-layout structural chunk record for First Breath semantic indexing.
#[repr(C)]
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct ChunkRecord {
    pub symbol_id: u32,
    pub content_id: u32,
    pub context_header_id: u32,
    pub start_byte: u32,
    pub end_byte: u32,
    pub line_start: u32,
    pub line_end: u32,
    pub kind: u16,
    pub flags: u16,
}
const _: () = assert!(std::mem::size_of::<ChunkRecord>() == 32);

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct StructuralChunk {
    pub symbol_local_idx: Option<u32>,
    pub kind: SymbolKind,
    pub flags: u16,
    pub start_byte: u32,
    pub end_byte: u32,
    pub line_start: u32,
    pub line_end: u32,
    pub context_header: String,
}

/// Builds AST-boundary semantic chunks with inherited container/signature/doc headers for FDR-05.
pub fn build_structural_chunks(
    rel_path: &str,
    source_bytes: &[u8],
    extracted: &ExtractedFile,
    max_leaf_bytes: usize,
) -> Vec<StructuralChunk> {
    let mut chunks = Vec::new();
    let max_leaf = max_leaf_bytes.max(512);

    for sym in &extracted.symbols {
        let is_leaf_unit = matches!(
            sym.kind,
            SymbolKind::Function
                | SymbolKind::Method
                | SymbolKind::Struct
                | SymbolKind::Enum
                | SymbolKind::Trait
                | SymbolKind::MacroDef
                | SymbolKind::Class
        );
        if !is_leaf_unit {
            continue;
        }
        let span_len = sym.end_byte.saturating_sub(sym.start_byte) as usize;
        if span_len == 0 || !is_valid_utf8_span(source_bytes, sym.start_byte, sym.end_byte) {
            continue;
        }
        // Large classes / impl blocks emit their header summary; child methods become their own chunks.
        let has_children = extracted
            .symbols
            .iter()
            .any(|c| c.parent_idx == Some(sym.local_idx));

        let container = sym
            .parent_idx
            .and_then(|pi| extracted.symbols.get(pi as usize))
            .map(|p| p.qualified_name.as_str())
            .unwrap_or("<module>");
        let doc_flag = if sym.doc_span.is_some() {
            CHUNK_FLAG_HAS_DOC
        } else {
            0
        };
        let header = format!(
            "file:{rel_path} | lang:{} | container:{container} | kind:{} | sym:{} | sig:{}",
            extracted.language.as_str(),
            sym.kind.as_str(),
            sym.qualified_name,
            sym.signature,
        );

        let effective_end = if has_children && span_len > max_leaf {
            sym.signature_end.max(sym.start_byte)
        } else {
            sym.end_byte
        };

        if (effective_end - sym.start_byte) as usize <= max_leaf {
            let ls = byte_to_line_one_based(&extracted.line_offsets, sym.start_byte);
            let le = byte_to_line_one_based(
                &extracted.line_offsets,
                effective_end.saturating_sub(1).max(sym.start_byte),
            );
            chunks.push(StructuralChunk {
                symbol_local_idx: Some(sym.local_idx),
                kind: sym.kind,
                flags: doc_flag,
                start_byte: sym.start_byte,
                end_byte: effective_end,
                line_start: ls,
                line_end: le,
                context_header: header,
            });
        } else {
            // Split oversized function body cleanly on UTF-8 newline boundaries while inheriting context header.
            split_byte_range_chunks(
                source_bytes,
                extracted,
                Some(sym.local_idx),
                sym.kind,
                doc_flag,
                sym.start_byte,
                effective_end,
                max_leaf,
                &header,
                &mut chunks,
            );
        }
    }

    if chunks.is_empty() && !source_bytes.is_empty() {
        let header = format!(
            "file:{rel_path} | lang:{} | kind:block_chunk",
            extracted.language.as_str()
        );
        split_byte_range_chunks(
            source_bytes,
            extracted,
            None,
            SymbolKind::BlockChunk,
            CHUNK_FLAG_SYNTAX_FALLBACK,
            0,
            source_bytes.len() as u32,
            max_leaf,
            &header,
            &mut chunks,
        );
    }

    chunks
}

#[allow(clippy::too_many_arguments)]
fn split_byte_range_chunks(
    bytes: &[u8],
    extracted: &ExtractedFile,
    sym_idx: Option<u32>,
    kind: SymbolKind,
    flags: u16,
    start: u32,
    end: u32,
    max_bytes: usize,
    header: &str,
    out: &mut Vec<StructuralChunk>,
) {
    let mut cur = start as usize;
    let total_end = (end as usize).min(bytes.len());
    while cur < total_end {
        let mut target_end = (cur + max_bytes).min(total_end);
        // Back off to valid UTF-8 boundary
        if let Ok(s) = std::str::from_utf8(bytes) {
            while target_end > cur && !s.is_char_boundary(target_end) {
                target_end -= 1;
            }
        }
        // Prefer breaking at newline within the window
        if target_end < total_end
            && let Some(nl_rel) = bytes[cur..target_end].iter().rposition(|&b| b == b'\n')
            && nl_rel > 0
        {
            target_end = cur + nl_rel + 1;
        }
        if target_end <= cur {
            target_end = (cur + 1).min(total_end);
            if let Ok(s) = std::str::from_utf8(bytes) {
                while target_end < total_end && !s.is_char_boundary(target_end) {
                    target_end += 1;
                }
            }
        }
        let s_u32 = cur as u32;
        let e_u32 = target_end as u32;
        out.push(StructuralChunk {
            symbol_local_idx: sym_idx,
            kind,
            flags,
            start_byte: s_u32,
            end_byte: e_u32,
            line_start: byte_to_line_one_based(&extracted.line_offsets, s_u32),
            line_end: byte_to_line_one_based(&extracted.line_offsets, e_u32.saturating_sub(1).max(s_u32)),
            context_header: header.to_owned(),
        });
        cur = target_end;
    }
}
