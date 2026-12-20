use tree_sitter::{Node, Tree};

use crate::extraction::{
    ExtractedFile, ExtractedReference, ExtractedRelation, ExtractedSymbol, LanguageId,
    ReferenceKind, RelationKind, ResolutionLevel, SymbolKind, collapse_whitespace,
    compute_line_offsets, is_valid_utf8_span, slice_text, symbol_flags,
};

struct RustExtractor<'a> {
    bytes: &'a [u8],
    out: ExtractedFile,
    scope_stack: Vec<(u32, String, bool)>, // (symbol_idx, qualified_name, is_impl_or_trait)
}

impl<'a> RustExtractor<'a> {
    fn text(&self, node: Node<'_>) -> String {
        slice_text(self.bytes, node.start_byte(), node.end_byte())
    }

    fn push_symbol(&mut self, mut sym: ExtractedSymbol) -> u32 {
        if sym.end_byte <= sym.start_byte
            || !is_valid_utf8_span(self.bytes, sym.start_byte, sym.end_byte)
        {
            // Defensive clamp onto valid byte boundaries
            sym.end_byte = sym.end_byte.max(sym.start_byte).min(self.bytes.len() as u32);
        }
        let idx = self.out.symbols.len() as u32;
        sym.local_idx = idx;
        if let Some(parent) = sym.parent_idx {
            self.out.relations.push(ExtractedRelation {
                src_symbol_idx: Some(parent),
                target_name: sym.qualified_name.clone(),
                qualifier: None,
                kind: match sym.kind {
                    SymbolKind::Field => RelationKind::HasField,
                    SymbolKind::Variant => RelationKind::HasVariant,
                    _ => RelationKind::Contains,
                },
                resolution: ResolutionLevel::StructurallyResolved,
            });
        }
        self.out.symbols.push(sym);
        idx
    }

    fn current_parent(&self) -> Option<(u32, &str, bool)> {
        self.scope_stack
            .last()
            .map(|(i, q, it)| (*i, q.as_str(), *it))
    }

    fn visit_node(&mut self, node: Node<'_>) {
        if node.is_error() || node.is_missing() {
            self.out.has_syntax_errors = true;
            if node.start_byte() < node.end_byte() {
                self.out
                    .error_spans
                    .push((node.start_byte() as u32, node.end_byte() as u32));
            }
            if let Some((p_idx, _, _)) = self.current_parent()
                && let Some(sym) = self.out.symbols.get_mut(p_idx as usize)
            {
                sym.flags |= symbol_flags::SYNTAX_ERROR;
            }
        }

        match node.kind() {
            "source_file" | "declaration_list" => {
                self.visit_children(node);
            }
            "mod_item" => self.handle_mod(node),
            "struct_item" => self.handle_struct(node),
            "enum_item" => self.handle_enum(node),
            "trait_item" => self.handle_trait(node),
            "impl_item" => self.handle_impl(node),
            "function_item" | "function_signature_item" => self.handle_function(node),
            "type_item" | "associated_type" => self.handle_type_alias(node),
            "const_item" | "static_item" => self.handle_const_or_static(node),
            "use_declaration" => self.handle_use(node),
            "macro_definition" => self.handle_macro_def(node),
            "macro_invocation" => self.handle_macro_invocation(node),
            "call_expression" => self.handle_call(node),
            "unsafe_block" => {
                if let Some((p_idx, _, _)) = self.current_parent()
                    && let Some(sym) = self.out.symbols.get_mut(p_idx as usize)
                {
                    sym.flags |= symbol_flags::HAS_UNSAFE_BLOCK;
                }
                self.visit_children(node);
            }
            _ => {
                self.visit_children(node);
            }
        }
    }

    fn visit_children(&mut self, node: Node<'_>) {
        let mut cursor = node.walk();
        for child in node.children(&mut cursor) {
            self.visit_node(child);
        }
    }

    fn collect_preceding_docs_and_attrs(&self, node: Node<'_>) -> (Option<(u32, u32)>, Vec<String>, bool, bool) {
        let mut doc_start: Option<u32> = None;
        let mut doc_end: Option<u32> = None;
        let mut attrs = Vec::new();
        let mut is_test = false;
        let mut has_doc_attr = false;

        let mut cur = node.prev_sibling();
        while let Some(prev) = cur {
            match prev.kind() {
                "line_comment" | "block_comment" => {
                    let txt = self.text(prev);
                    let t = txt.trim_start();
                    if t.starts_with("///") || t.starts_with("/**") {
                        doc_start = Some(prev.start_byte() as u32);
                        if doc_end.is_none() {
                            doc_end = Some(prev.end_byte() as u32);
                        }
                        cur = prev.prev_sibling();
                        continue;
                    }
                    break;
                }
                "attribute_item" => {
                    let raw = collapse_whitespace(&self.text(prev), 160);
                    if raw.contains("test") && !raw.contains("cfg(not(test))") {
                        if raw == "#[test]" || raw.contains("::test") || raw.contains("cfg(test)") {
                            is_test = true;
                        }
                    }
                    if raw.starts_with("#[doc") {
                        has_doc_attr = true;
                        if doc_start.is_none() {
                            doc_start = Some(prev.start_byte() as u32);
                            doc_end = Some(prev.end_byte() as u32);
                        }
                    }
                    attrs.push(raw);
                    cur = prev.prev_sibling();
                    continue;
                }
                _ => break,
            }
        }
        attrs.reverse();
        let doc_span = match (doc_start, doc_end) {
            (Some(s), Some(e)) if s < e => Some((s, e)),
            _ => None,
        };
        (doc_span, attrs, is_test, has_doc_attr)
    }

    fn collect_visibility(&self, node: Node<'_>) -> u16 {
        let mut cursor = node.walk();
        for ch in node.children(&mut cursor) {
            if ch.kind() == "visibility_modifier" {
                return symbol_flags::PUBLIC;
            }
        }
        0
    }

    fn collect_generics(&self, node: Node<'_>) -> Vec<String> {
        let mut out = Vec::new();
        if let Some(tp) = node.child_by_field_name("type_parameters") {
            let mut cursor = tp.walk();
            for ch in tp.named_children(&mut cursor) {
                match ch.kind() {
                    "type_parameter" | "lifetime_parameter" | "const_parameter" => {
                        out.push(collapse_whitespace(&self.text(ch), 64));
                    }
                    _ => {}
                }
            }
        }
        out
    }

    fn qual_name(&self, name: &str) -> String {
        if let Some((_, pq, _)) = self.current_parent() {
            format!("{pq}::{name}")
        } else {
            name.to_owned()
        }
    }

    fn handle_mod(&mut self, node: Node<'_>) {
        let Some(name_node) = node.child_by_field_name("name") else {
            self.visit_children(node);
            return;
        };
        let name = self.text(name_node);
        let (doc_span, attrs, is_test, _) = self.collect_preceding_docs_and_attrs(node);
        let mut flags = self.collect_visibility(node);
        if is_test || name == "tests" {
            flags |= symbol_flags::TEST;
        }
        let body = node.child_by_field_name("body");
        let sig_end = body
            .map_or(node.end_byte(), |b| b.start_byte())
            .clamp(node.start_byte(), node.end_byte()) as u32;
        let qname = self.qual_name(&name);
        let parent_idx = self.current_parent().map(|(i, _, _)| i);
        let idx = self.push_symbol(ExtractedSymbol {
            local_idx: 0,
            parent_idx,
            name,
            qualified_name: qname.clone(),
            signature: collapse_whitespace(&slice_text(self.bytes, node.start_byte(), sig_end as usize), 180),
            kind: SymbolKind::Module,
            flags,
            start_byte: node.start_byte() as u32,
            end_byte: node.end_byte() as u32,
            signature_end: sig_end,
            doc_span,
            attributes: attrs,
            generic_params: Vec::new(),
            param_types: Vec::new(),
            receiver: None,
            return_type: None,
        });
        if let Some(b) = body {
            self.scope_stack.push((idx, qname, false));
            self.visit_node(b);
            self.scope_stack.pop();
        }
    }

    fn handle_struct(&mut self, node: Node<'_>) {
        let Some(name_node) = node.child_by_field_name("name") else {
            self.visit_children(node);
            return;
        };
        let name = self.text(name_node);
        let (doc_span, attrs, is_test, _) = self.collect_preceding_docs_and_attrs(node);
        let mut flags = self.collect_visibility(node);
        if is_test {
            flags |= symbol_flags::TEST;
        }
        let generics = self.collect_generics(node);
        if !generics.is_empty() {
            flags |= symbol_flags::HAS_GENERICS;
        }
        let body = node.child_by_field_name("body");
        let sig_end = body
            .map_or(node.end_byte(), |b| b.start_byte())
            .clamp(node.start_byte(), node.end_byte()) as u32;
        let qname = self.qual_name(&name);
        let parent_idx = self.current_parent().map(|(i, _, _)| i);
        let struct_idx = self.push_symbol(ExtractedSymbol {
            local_idx: 0,
            parent_idx,
            name,
            qualified_name: qname.clone(),
            signature: collapse_whitespace(&slice_text(self.bytes, node.start_byte(), sig_end as usize), 200),
            kind: SymbolKind::Struct,
            flags,
            start_byte: node.start_byte() as u32,
            end_byte: node.end_byte() as u32,
            signature_end: sig_end,
            doc_span,
            attributes: attrs,
            generic_params: generics,
            param_types: Vec::new(),
            receiver: None,
            return_type: None,
        });

        if let Some(b) = body {
            let mut cursor = b.walk();
            for ch in b.named_children(&mut cursor) {
                if ch.kind() == "field_declaration"
                    && let Some(fname_n) = ch.child_by_field_name("name")
                {
                    let fname = self.text(fname_n);
                    let fflags = self.collect_visibility(ch);
                    let ftype = ch
                        .child_by_field_name("type")
                        .map(|t| collapse_whitespace(&self.text(t), 80));
                    let (fdoc, fattrs, _, _) = self.collect_preceding_docs_and_attrs(ch);
                    self.push_symbol(ExtractedSymbol {
                        local_idx: 0,
                        parent_idx: Some(struct_idx),
                        name: fname.clone(),
                        qualified_name: format!("{qname}::{fname}"),
                        signature: collapse_whitespace(&self.text(ch), 160),
                        kind: SymbolKind::Field,
                        flags: fflags,
                        start_byte: ch.start_byte() as u32,
                        end_byte: ch.end_byte() as u32,
                        signature_end: ch.end_byte() as u32,
                        doc_span: fdoc,
                        attributes: fattrs,
                        generic_params: Vec::new(),
                        param_types: Vec::new(),
                        receiver: None,
                        return_type: ftype,
                    });
                }
            }
        }
    }

    fn handle_enum(&mut self, node: Node<'_>) {
        let Some(name_node) = node.child_by_field_name("name") else {
            self.visit_children(node);
            return;
        };
        let name = self.text(name_node);
        let (doc_span, attrs, _, _) = self.collect_preceding_docs_and_attrs(node);
        let mut flags = self.collect_visibility(node);
        let generics = self.collect_generics(node);
        if !generics.is_empty() {
            flags |= symbol_flags::HAS_GENERICS;
        }
        let body = node.child_by_field_name("body");
        let sig_end = body
            .map_or(node.end_byte(), |b| b.start_byte())
            .clamp(node.start_byte(), node.end_byte()) as u32;
        let qname = self.qual_name(&name);
        let parent_idx = self.current_parent().map(|(i, _, _)| i);
        let enum_idx = self.push_symbol(ExtractedSymbol {
            local_idx: 0,
            parent_idx,
            name,
            qualified_name: qname.clone(),
            signature: collapse_whitespace(&slice_text(self.bytes, node.start_byte(), sig_end as usize), 200),
            kind: SymbolKind::Enum,
            flags,
            start_byte: node.start_byte() as u32,
            end_byte: node.end_byte() as u32,
            signature_end: sig_end,
            doc_span,
            attributes: attrs,
            generic_params: generics,
            param_types: Vec::new(),
            receiver: None,
            return_type: None,
        });

        if let Some(b) = body {
            let mut cursor = b.walk();
            for ch in b.named_children(&mut cursor) {
                if ch.kind() == "enum_variant"
                    && let Some(vname_n) = ch.child_by_field_name("name")
                {
                    let vname = self.text(vname_n);
                    let (vdoc, vattrs, _, _) = self.collect_preceding_docs_and_attrs(ch);
                    self.push_symbol(ExtractedSymbol {
                        local_idx: 0,
                        parent_idx: Some(enum_idx),
                        name: vname.clone(),
                        qualified_name: format!("{qname}::{vname}"),
                        signature: collapse_whitespace(&self.text(ch), 160),
                        kind: SymbolKind::Variant,
                        flags: 0,
                        start_byte: ch.start_byte() as u32,
                        end_byte: ch.end_byte() as u32,
                        signature_end: ch.end_byte() as u32,
                        doc_span: vdoc,
                        attributes: vattrs,
                        generic_params: Vec::new(),
                        param_types: Vec::new(),
                        receiver: None,
                        return_type: None,
                    });
                }
            }
        }
    }

    fn handle_trait(&mut self, node: Node<'_>) {
        let Some(name_node) = node.child_by_field_name("name") else {
            self.visit_children(node);
            return;
        };
        let name = self.text(name_node);
        let (doc_span, attrs, _, _) = self.collect_preceding_docs_and_attrs(node);
        let mut flags = self.collect_visibility(node);
        if self.has_token_kind(node, "unsafe") {
            flags |= symbol_flags::UNSAFE;
        }
        let generics = self.collect_generics(node);
        if !generics.is_empty() {
            flags |= symbol_flags::HAS_GENERICS;
        }
        let body = node.child_by_field_name("body");
        let sig_end = body
            .map_or(node.end_byte(), |b| b.start_byte())
            .clamp(node.start_byte(), node.end_byte()) as u32;
        let qname = self.qual_name(&name);
        let parent_idx = self.current_parent().map(|(i, _, _)| i);
        let idx = self.push_symbol(ExtractedSymbol {
            local_idx: 0,
            parent_idx,
            name,
            qualified_name: qname.clone(),
            signature: collapse_whitespace(&slice_text(self.bytes, node.start_byte(), sig_end as usize), 200),
            kind: SymbolKind::Trait,
            flags,
            start_byte: node.start_byte() as u32,
            end_byte: node.end_byte() as u32,
            signature_end: sig_end,
            doc_span,
            attributes: attrs,
            generic_params: generics,
            param_types: Vec::new(),
            receiver: None,
            return_type: None,
        });
        if let Some(b) = body {
            self.scope_stack.push((idx, qname, true));
            self.visit_node(b);
            self.scope_stack.pop();
        }
    }

    fn handle_impl(&mut self, node: Node<'_>) {
        let type_name = node
            .child_by_field_name("type")
            .map(|n| collapse_whitespace(&self.text(n), 96))
            .unwrap_or_else(|| "<impl>".to_owned());
        let trait_name = node
            .child_by_field_name("trait")
            .map(|n| collapse_whitespace(&self.text(n), 96));
        let name = if let Some(tr) = &trait_name {
            format!("{tr} for {type_name}")
        } else {
            type_name.clone()
        };
        let (doc_span, attrs, _, _) = self.collect_preceding_docs_and_attrs(node);
        let mut flags = 0u16;
        if self.has_token_kind(node, "unsafe") {
            flags |= symbol_flags::UNSAFE;
        }
        let generics = self.collect_generics(node);
        if !generics.is_empty() {
            flags |= symbol_flags::HAS_GENERICS;
        }
        let body = node.child_by_field_name("body");
        let sig_end = body
            .map_or(node.end_byte(), |b| b.start_byte())
            .clamp(node.start_byte(), node.end_byte()) as u32;
        let qname = self.qual_name(&name);
        let parent_idx = self.current_parent().map(|(i, _, _)| i);
        let idx = self.push_symbol(ExtractedSymbol {
            local_idx: 0,
            parent_idx,
            name: type_name.clone(),
            qualified_name: qname.clone(),
            signature: collapse_whitespace(&slice_text(self.bytes, node.start_byte(), sig_end as usize), 220),
            kind: SymbolKind::Impl,
            flags,
            start_byte: node.start_byte() as u32,
            end_byte: node.end_byte() as u32,
            signature_end: sig_end,
            doc_span,
            attributes: attrs,
            generic_params: generics,
            param_types: Vec::new(),
            receiver: None,
            return_type: trait_name.clone(),
        });

        if let Some(tr) = trait_name {
            self.out.references.push(ExtractedReference {
                enclosing_symbol_idx: Some(idx),
                name: tr.clone(),
                qualifier: Some(type_name.clone()),
                kind: ReferenceKind::ImplTrait,
                resolution: ResolutionLevel::SyntaxObserved,
                start_byte: node.start_byte() as u32,
                end_byte: sig_end,
            });
            self.out.relations.push(ExtractedRelation {
                src_symbol_idx: Some(idx),
                target_name: tr,
                qualifier: Some(type_name),
                kind: RelationKind::Implements,
                resolution: ResolutionLevel::SyntaxObserved,
            });
        }

        if let Some(b) = body {
            self.scope_stack.push((idx, qname, true));
            self.visit_node(b);
            self.scope_stack.pop();
        }
    }

    fn handle_function(&mut self, node: Node<'_>) {
        let Some(name_node) = node.child_by_field_name("name") else {
            self.visit_children(node);
            return;
        };
        let name = self.text(name_node);
        let (doc_span, attrs, is_test, _) = self.collect_preceding_docs_and_attrs(node);
        let mut flags = self.collect_visibility(node);
        if is_test {
            flags |= symbol_flags::TEST;
        }
        if let Some(mods) = self.find_child_kind(node, "function_modifiers") {
            let mtxt = self.text(mods);
            if mtxt.contains("async") {
                flags |= symbol_flags::ASYNC;
            }
            if mtxt.contains("unsafe") {
                flags |= symbol_flags::UNSAFE;
            }
            if mtxt.contains("const") {
                flags |= symbol_flags::CONST;
            }
            if mtxt.contains("extern") {
                flags |= symbol_flags::EXTERN;
            }
        }
        let generics = self.collect_generics(node);
        if !generics.is_empty() {
            flags |= symbol_flags::HAS_GENERICS;
        }

        let mut receiver = None;
        let mut param_types = Vec::new();
        if let Some(params_n) = node.child_by_field_name("parameters") {
            let mut cursor = params_n.walk();
            for ch in params_n.named_children(&mut cursor) {
                match ch.kind() {
                    "self_parameter" => {
                        receiver = Some(collapse_whitespace(&self.text(ch), 32));
                    }
                    "parameter" => {
                        if let Some(ty) = ch.child_by_field_name("type") {
                            param_types.push(collapse_whitespace(&self.text(ty), 80));
                        } else {
                            param_types.push(collapse_whitespace(&self.text(ch), 80));
                        }
                    }
                    _ => {}
                }
            }
        }
        let return_type = node
            .child_by_field_name("return_type")
            .map(|n| collapse_whitespace(&self.text(n), 96));

        let body = node.child_by_field_name("body");
        let sig_end = body
            .map_or(node.end_byte(), |b| b.start_byte())
            .clamp(node.start_byte(), node.end_byte()) as u32;
        let parent_info = self.current_parent();
        let is_method = parent_info.is_some_and(|(_, _, in_impl)| in_impl);
        let kind = if is_method {
            SymbolKind::Method
        } else {
            SymbolKind::Function
        };
        let parent_idx = parent_info.map(|(i, _, _)| i);
        let qname = self.qual_name(&name);
        let fn_idx = self.push_symbol(ExtractedSymbol {
            local_idx: 0,
            parent_idx,
            name,
            qualified_name: qname.clone(),
            signature: collapse_whitespace(&slice_text(self.bytes, node.start_byte(), sig_end as usize), 240),
            kind,
            flags,
            start_byte: node.start_byte() as u32,
            end_byte: node.end_byte() as u32,
            signature_end: sig_end,
            doc_span,
            attributes: attrs,
            generic_params: generics,
            param_types,
            receiver,
            return_type,
        });

        if let Some(b) = body {
            self.scope_stack.push((fn_idx, qname, false));
            self.visit_node(b);
            self.scope_stack.pop();
        }
    }

    fn handle_type_alias(&mut self, node: Node<'_>) {
        let Some(name_node) = node.child_by_field_name("name") else {
            return;
        };
        let name = self.text(name_node);
        let (doc_span, attrs, _, _) = self.collect_preceding_docs_and_attrs(node);
        let flags = self.collect_visibility(node);
        let qname = self.qual_name(&name);
        let parent_idx = self.current_parent().map(|(i, _, _)| i);
        self.push_symbol(ExtractedSymbol {
            local_idx: 0,
            parent_idx,
            name,
            qualified_name: qname,
            signature: collapse_whitespace(&self.text(node), 180),
            kind: SymbolKind::AssocType,
            flags,
            start_byte: node.start_byte() as u32,
            end_byte: node.end_byte() as u32,
            signature_end: node.end_byte() as u32,
            doc_span,
            attributes: attrs,
            generic_params: self.collect_generics(node),
            param_types: Vec::new(),
            receiver: None,
            return_type: node
                .child_by_field_name("type")
                .map(|n| collapse_whitespace(&self.text(n), 96)),
        });
    }

    fn handle_const_or_static(&mut self, node: Node<'_>) {
        let Some(name_node) = node.child_by_field_name("name") else {
            return;
        };
        let name = self.text(name_node);
        let (doc_span, attrs, _, _) = self.collect_preceding_docs_and_attrs(node);
        let mut flags = self.collect_visibility(node);
        if node.kind() == "const_item" {
            flags |= symbol_flags::CONST;
        }
        let qname = self.qual_name(&name);
        let parent_idx = self.current_parent().map(|(i, _, _)| i);
        self.push_symbol(ExtractedSymbol {
            local_idx: 0,
            parent_idx,
            name,
            qualified_name: qname,
            signature: collapse_whitespace(&self.text(node), 180),
            kind: if node.kind() == "const_item" {
                SymbolKind::Constant
            } else {
                SymbolKind::Static
            },
            flags,
            start_byte: node.start_byte() as u32,
            end_byte: node.end_byte() as u32,
            signature_end: node.end_byte() as u32,
            doc_span,
            attributes: attrs,
            generic_params: Vec::new(),
            param_types: Vec::new(),
            receiver: None,
            return_type: node
                .child_by_field_name("type")
                .map(|n| collapse_whitespace(&self.text(n), 96)),
        });
    }

    fn handle_use(&mut self, node: Node<'_>) {
        let argument = node
            .child_by_field_name("argument")
            .map(|n| collapse_whitespace(&self.text(n), 180))
            .unwrap_or_else(|| collapse_whitespace(&self.text(node), 180));
        let parent_idx = self.current_parent().map(|(i, _, _)| i);
        let flags = self.collect_visibility(node);
        self.push_symbol(ExtractedSymbol {
            local_idx: 0,
            parent_idx,
            name: argument.clone(),
            qualified_name: self.qual_name(&argument),
            signature: collapse_whitespace(&self.text(node), 200),
            kind: SymbolKind::Import,
            flags,
            start_byte: node.start_byte() as u32,
            end_byte: node.end_byte() as u32,
            signature_end: node.end_byte() as u32,
            doc_span: None,
            attributes: Vec::new(),
            generic_params: Vec::new(),
            param_types: Vec::new(),
            receiver: None,
            return_type: None,
        });
        self.out.references.push(ExtractedReference {
            enclosing_symbol_idx: parent_idx,
            name: argument.clone(),
            qualifier: None,
            kind: ReferenceKind::ImportRef,
            resolution: ResolutionLevel::SyntaxObserved,
            start_byte: node.start_byte() as u32,
            end_byte: node.end_byte() as u32,
        });
        self.out.relations.push(ExtractedRelation {
            src_symbol_idx: parent_idx,
            target_name: argument,
            qualifier: None,
            kind: RelationKind::Imports,
            resolution: ResolutionLevel::SyntaxObserved,
        });
    }

    fn handle_macro_def(&mut self, node: Node<'_>) {
        let Some(name_node) = node.child_by_field_name("name") else {
            return;
        };
        let name = self.text(name_node);
        let (doc_span, attrs, _, _) = self.collect_preceding_docs_and_attrs(node);
        let parent_idx = self.current_parent().map(|(i, _, _)| i);
        self.push_symbol(ExtractedSymbol {
            local_idx: 0,
            parent_idx,
            name: name.clone(),
            qualified_name: self.qual_name(&name),
            signature: format!("macro_rules! {name}"),
            kind: SymbolKind::MacroDef,
            flags: self.collect_visibility(node),
            start_byte: node.start_byte() as u32,
            end_byte: node.end_byte() as u32,
            signature_end: name_node.end_byte() as u32,
            doc_span,
            attributes: attrs,
            generic_params: Vec::new(),
            param_types: Vec::new(),
            receiver: None,
            return_type: None,
        });
    }

    fn handle_macro_invocation(&mut self, node: Node<'_>) {
        let macro_name = node
            .child_by_field_name("macro")
            .map(|n| collapse_whitespace(&self.text(n), 96))
            .unwrap_or_else(|| "macro!".to_owned());
        let enclosing = self.current_parent().map(|(i, _, _)| i);
        self.out.references.push(ExtractedReference {
            enclosing_symbol_idx: enclosing,
            name: macro_name.clone(),
            qualifier: None,
            kind: ReferenceKind::MacroCall,
            resolution: ResolutionLevel::SyntaxObserved,
            start_byte: node.start_byte() as u32,
            end_byte: node.end_byte() as u32,
        });
        self.out.relations.push(ExtractedRelation {
            src_symbol_idx: enclosing,
            target_name: macro_name,
            qualifier: None,
            kind: RelationKind::InvokesMacro,
            resolution: ResolutionLevel::SyntaxObserved,
        });
        self.visit_children(node);
    }

    fn handle_call(&mut self, node: Node<'_>) {
        if let Some(func) = node.child_by_field_name("function") {
            let enclosing = self.current_parent().map(|(i, _, _)| i);
            match func.kind() {
                "field_expression" => {
                    let method = func
                        .child_by_field_name("field")
                        .map(|n| self.text(n))
                        .unwrap_or_default();
                    let recv = func
                        .child_by_field_name("value")
                        .map(|n| collapse_whitespace(&self.text(n), 64));
                    if !method.is_empty() {
                        self.out.references.push(ExtractedReference {
                            enclosing_symbol_idx: enclosing,
                            name: method.clone(),
                            qualifier: recv.clone(),
                            kind: ReferenceKind::MethodCall,
                            resolution: ResolutionLevel::Candidate,
                            start_byte: node.start_byte() as u32,
                            end_byte: node.end_byte() as u32,
                        });
                        self.out.relations.push(ExtractedRelation {
                            src_symbol_idx: enclosing,
                            target_name: method,
                            qualifier: recv,
                            kind: RelationKind::Calls,
                            resolution: ResolutionLevel::Candidate,
                        });
                    }
                }
                "scoped_identifier" => {
                    let full = collapse_whitespace(&self.text(func), 120);
                    let (qual, name) = match full.rsplit_once("::") {
                        Some((q, n)) => (Some(q.to_owned()), n.to_owned()),
                        None => (None, full),
                    };
                    self.out.references.push(ExtractedReference {
                        enclosing_symbol_idx: enclosing,
                        name: name.clone(),
                        qualifier: qual.clone(),
                        kind: ReferenceKind::Call,
                        resolution: ResolutionLevel::SyntaxObserved,
                        start_byte: node.start_byte() as u32,
                        end_byte: node.end_byte() as u32,
                    });
                    self.out.relations.push(ExtractedRelation {
                        src_symbol_idx: enclosing,
                        target_name: name,
                        qualifier: qual,
                        kind: RelationKind::Calls,
                        resolution: ResolutionLevel::SyntaxObserved,
                    });
                }
                "identifier" => {
                    let name = self.text(func);
                    self.out.references.push(ExtractedReference {
                        enclosing_symbol_idx: enclosing,
                        name: name.clone(),
                        qualifier: None,
                        kind: ReferenceKind::Call,
                        resolution: ResolutionLevel::SyntaxObserved,
                        start_byte: node.start_byte() as u32,
                        end_byte: node.end_byte() as u32,
                    });
                    self.out.relations.push(ExtractedRelation {
                        src_symbol_idx: enclosing,
                        target_name: name,
                        qualifier: None,
                        kind: RelationKind::Calls,
                        resolution: ResolutionLevel::SyntaxObserved,
                    });
                }
                _ => {}
            }
        }
        self.visit_children(node);
    }

    fn find_child_kind<'t>(&self, node: Node<'t>, kind: &str) -> Option<Node<'t>> {
        let mut cursor = node.walk();
        node.children(&mut cursor).find(|c| c.kind() == kind)
    }

    fn has_token_kind(&self, node: Node<'_>, kind: &str) -> bool {
        let mut cursor = node.walk();
        node.children(&mut cursor).any(|c| c.kind() == kind)
    }
}

pub fn extract_rust(bytes: &[u8], tree: &Tree, parser_version: u32) -> ExtractedFile {
    let line_offsets = compute_line_offsets(bytes);
    let mut extractor = RustExtractor {
        bytes,
        out: ExtractedFile {
            language: LanguageId::Rust,
            parser_version,
            byte_len: bytes.len() as u32,
            has_syntax_errors: tree.root_node().has_error(),
            error_spans: Vec::new(),
            line_offsets,
            symbols: Vec::new(),
            references: Vec::new(),
            relations: Vec::new(),
        },
        scope_stack: Vec::new(),
    };
    extractor.visit_node(tree.root_node());
    extractor.out
}
