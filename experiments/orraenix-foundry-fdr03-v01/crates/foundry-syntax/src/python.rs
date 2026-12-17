use tree_sitter::{Node, Tree};

use crate::extraction::{
    ExtractedFile, ExtractedReference, ExtractedRelation, ExtractedSymbol, LanguageId,
    ReferenceKind, RelationKind, ResolutionLevel, SymbolKind, collapse_whitespace,
    compute_line_offsets, is_valid_utf8_span, slice_text, symbol_flags,
};

struct PythonExtractor<'a> {
    bytes: &'a [u8],
    out: ExtractedFile,
    scope_stack: Vec<(u32, String, bool)>, // (symbol_idx, qualified_name, is_class)
}

impl<'a> PythonExtractor<'a> {
    fn text(&self, node: Node<'_>) -> String {
        slice_text(self.bytes, node.start_byte(), node.end_byte())
    }

    fn current_parent(&self) -> Option<(u32, &str, bool)> {
        self.scope_stack
            .last()
            .map(|(i, q, cls)| (*i, q.as_str(), *cls))
    }

    fn qual_name(&self, name: &str) -> String {
        if let Some((_, pq, _)) = self.current_parent() {
            format!("{pq}.{name}")
        } else {
            name.to_owned()
        }
    }

    fn push_symbol(&mut self, mut sym: ExtractedSymbol) -> u32 {
        if sym.end_byte <= sym.start_byte
            || !is_valid_utf8_span(self.bytes, sym.start_byte, sym.end_byte)
        {
            sym.end_byte = sym.end_byte.max(sym.start_byte).min(self.bytes.len() as u32);
        }
        let idx = self.out.symbols.len() as u32;
        sym.local_idx = idx;
        if let Some(parent) = sym.parent_idx {
            self.out.relations.push(ExtractedRelation {
                src_symbol_idx: Some(parent),
                target_name: sym.qualified_name.clone(),
                qualifier: None,
                kind: RelationKind::Contains,
                resolution: ResolutionLevel::StructurallyResolved,
            });
        }
        self.out.symbols.push(sym);
        idx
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
            "decorated_definition" => self.handle_decorated(node),
            "class_definition" => self.handle_class(node, Vec::new(), node.start_byte()),
            "function_definition" => self.handle_function(node, Vec::new(), node.start_byte()),
            "import_statement" | "import_from_statement" => self.handle_import(node),
            "expression_statement" => {
                // Capture module-level / class-level assignments if at module/class scope
                let mut cursor = node.walk();
                let mut handled = false;
                for ch in node.named_children(&mut cursor) {
                    if ch.kind() == "assignment"
                        && self.current_parent().is_none_or(|(_, _, cls)| cls)
                    {
                        self.handle_assignment(ch);
                        handled = true;
                    }
                }
                if !handled {
                    self.visit_children(node);
                }
            }
            "call" => self.handle_call(node),
            _ => self.visit_children(node),
        }
    }

    fn visit_children(&mut self, node: Node<'_>) {
        let mut cursor = node.walk();
        for child in node.children(&mut cursor) {
            self.visit_node(child);
        }
    }

    fn handle_decorated(&mut self, node: Node<'_>) {
        let mut decorators = Vec::new();
        let mut definition = None;
        let mut cursor = node.walk();
        for ch in node.named_children(&mut cursor) {
            match ch.kind() {
                "decorator" => decorators.push(collapse_whitespace(&self.text(ch), 120)),
                "function_definition" | "class_definition" => definition = Some(ch),
                _ => {}
            }
        }
        if let Some(def) = definition {
            match def.kind() {
                "function_definition" => self.handle_function(def, decorators, node.start_byte()),
                "class_definition" => self.handle_class(def, decorators, node.start_byte()),
                _ => {}
            }
        } else {
            self.visit_children(node);
        }
    }

    fn extract_docstring(&self, body: Option<Node<'_>>) -> Option<(u32, u32)> {
        let body = body?;
        let mut cursor = body.walk();
        let first = body.named_children(&mut cursor).next()?;
        if first.kind() == "expression_statement" {
            let mut inner = first.walk();
            let s = first.named_children(&mut inner).next()?;
            if s.kind() == "string" && s.start_byte() < s.end_byte() {
                return Some((s.start_byte() as u32, s.end_byte() as u32));
            }
        }
        None
    }

    fn handle_class(&mut self, node: Node<'_>, decorators: Vec<String>, outer_start: usize) {
        let Some(name_node) = node.child_by_field_name("name") else {
            self.visit_children(node);
            return;
        };
        let name = self.text(name_node);
        let mut flags = if name.starts_with('_') {
            0
        } else {
            symbol_flags::PUBLIC
        };
        if !decorators.is_empty() {
            flags |= symbol_flags::DECORATED;
        }
        if name.starts_with("Test") {
            flags |= symbol_flags::TEST;
        }
        let body = node.child_by_field_name("body");
        let sig_end = body
            .map_or(node.end_byte(), |b| b.start_byte())
            .clamp(node.start_byte(), node.end_byte()) as u32;
        let doc_span = self.extract_docstring(body);
        let qname = self.qual_name(&name);
        let parent_idx = self.current_parent().map(|(i, _, _)| i);

        let cls_idx = self.push_symbol(ExtractedSymbol {
            local_idx: 0,
            parent_idx,
            name,
            qualified_name: qname.clone(),
            signature: collapse_whitespace(&slice_text(self.bytes, node.start_byte(), sig_end as usize), 200),
            kind: SymbolKind::Class,
            flags,
            start_byte: outer_start as u32,
            end_byte: node.end_byte() as u32,
            signature_end: sig_end,
            doc_span,
            attributes: decorators.clone(),
            generic_params: Vec::new(),
            param_types: Vec::new(),
            receiver: None,
            return_type: None,
        });

        for dec in &decorators {
            let dname = dec.trim_start_matches('@').split('(').next().unwrap_or(dec).trim().to_owned();
            self.out.relations.push(ExtractedRelation {
                src_symbol_idx: Some(cls_idx),
                target_name: dname,
                qualifier: None,
                kind: RelationKind::DecoratedBy,
                resolution: ResolutionLevel::SyntaxObserved,
            });
        }

        if let Some(supers) = node.child_by_field_name("superclasses") {
            let mut cursor = supers.walk();
            for base in supers.named_children(&mut cursor) {
                if base.kind() != "keyword_argument" {
                    let btxt = collapse_whitespace(&self.text(base), 96);
                    if !btxt.is_empty() {
                        self.out.references.push(ExtractedReference {
                            enclosing_symbol_idx: Some(cls_idx),
                            name: btxt.clone(),
                            qualifier: None,
                            kind: ReferenceKind::Inherit,
                            resolution: ResolutionLevel::SyntaxObserved,
                            start_byte: base.start_byte() as u32,
                            end_byte: base.end_byte() as u32,
                        });
                        self.out.relations.push(ExtractedRelation {
                            src_symbol_idx: Some(cls_idx),
                            target_name: btxt,
                            qualifier: None,
                            kind: RelationKind::Inherits,
                            resolution: ResolutionLevel::SyntaxObserved,
                        });
                    }
                }
            }
        }

        if let Some(b) = body {
            self.scope_stack.push((cls_idx, qname, true));
            self.visit_node(b);
            self.scope_stack.pop();
        }
    }

    fn handle_function(&mut self, node: Node<'_>, decorators: Vec<String>, outer_start: usize) {
        let Some(name_node) = node.child_by_field_name("name") else {
            self.visit_children(node);
            return;
        };
        let name = self.text(name_node);
        let mut flags = if name.starts_with('_') {
            0
        } else {
            symbol_flags::PUBLIC
        };
        let header_slice = slice_text(self.bytes, node.start_byte(), name_node.start_byte());
        if header_slice.trim_start().starts_with("async") {
            flags |= symbol_flags::ASYNC;
        }
        if !decorators.is_empty() {
            flags |= symbol_flags::DECORATED;
        }
        if name.starts_with("test_")
            || decorators
                .iter()
                .any(|d| d.contains("pytest") || d.contains("unittest"))
        {
            flags |= symbol_flags::TEST;
        }

        let mut receiver = None;
        let mut param_types = Vec::new();
        if let Some(params_n) = node.child_by_field_name("parameters") {
            let mut cursor = params_n.walk();
            for (i, ch) in params_n.named_children(&mut cursor).enumerate() {
                let txt = collapse_whitespace(&self.text(ch), 80);
                if i == 0 && (txt == "self" || txt == "cls") {
                    receiver = Some(txt);
                } else {
                    if let Some(ty) = ch.child_by_field_name("type") {
                        param_types.push(collapse_whitespace(&self.text(ty), 80));
                    } else if !txt.is_empty() {
                        param_types.push(txt);
                    }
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
        let doc_span = self.extract_docstring(body);
        let parent_info = self.current_parent();
        let is_method = parent_info.is_some_and(|(_, _, in_cls)| in_cls);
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
            start_byte: outer_start as u32,
            end_byte: node.end_byte() as u32,
            signature_end: sig_end,
            doc_span,
            attributes: decorators.clone(),
            generic_params: Vec::new(),
            param_types,
            receiver,
            return_type,
        });

        for dec in &decorators {
            let dname = dec.trim_start_matches('@').split('(').next().unwrap_or(dec).trim().to_owned();
            self.out.references.push(ExtractedReference {
                enclosing_symbol_idx: Some(fn_idx),
                name: dname.clone(),
                qualifier: None,
                kind: ReferenceKind::Attribute,
                resolution: ResolutionLevel::SyntaxObserved,
                start_byte: outer_start as u32,
                end_byte: node.start_byte() as u32,
            });
            self.out.relations.push(ExtractedRelation {
                src_symbol_idx: Some(fn_idx),
                target_name: dname,
                qualifier: None,
                kind: RelationKind::DecoratedBy,
                resolution: ResolutionLevel::SyntaxObserved,
            });
        }

        if let Some(b) = body {
            self.scope_stack.push((fn_idx, qname, false));
            self.visit_node(b);
            self.scope_stack.pop();
        }
    }

    fn handle_import(&mut self, node: Node<'_>) {
        let txt = collapse_whitespace(&self.text(node), 180);
        let parent_idx = self.current_parent().map(|(i, _, _)| i);
        self.push_symbol(ExtractedSymbol {
            local_idx: 0,
            parent_idx,
            name: txt.clone(),
            qualified_name: self.qual_name(&txt),
            signature: txt.clone(),
            kind: SymbolKind::Import,
            flags: 0,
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
            name: txt.clone(),
            qualifier: None,
            kind: ReferenceKind::ImportRef,
            resolution: ResolutionLevel::SyntaxObserved,
            start_byte: node.start_byte() as u32,
            end_byte: node.end_byte() as u32,
        });
        self.out.relations.push(ExtractedRelation {
            src_symbol_idx: parent_idx,
            target_name: txt,
            qualifier: None,
            kind: RelationKind::Imports,
            resolution: ResolutionLevel::SyntaxObserved,
        });
    }

    fn handle_assignment(&mut self, node: Node<'_>) {
        if let Some(left) = node.child_by_field_name("left")
            && left.kind() == "identifier"
        {
            let name = self.text(left);
            let is_upper = !name.is_empty()
                && name
                    .chars()
                    .all(|c| c.is_ascii_uppercase() || c.is_ascii_digit() || c == '_');
            let kind = if is_upper {
                SymbolKind::Constant
            } else {
                SymbolKind::Variable
            };
            let mut flags = if name.starts_with('_') {
                0
            } else {
                symbol_flags::PUBLIC
            };
            if is_upper {
                flags |= symbol_flags::CONST;
            }
            let rtype = node
                .child_by_field_name("type")
                .map(|t| collapse_whitespace(&self.text(t), 96));
            let parent_idx = self.current_parent().map(|(i, _, _)| i);
            self.push_symbol(ExtractedSymbol {
                local_idx: 0,
                parent_idx,
                name: name.clone(),
                qualified_name: self.qual_name(&name),
                signature: collapse_whitespace(&self.text(node), 160),
                kind,
                flags,
                start_byte: node.start_byte() as u32,
                end_byte: node.end_byte() as u32,
                signature_end: node.end_byte() as u32,
                doc_span: None,
                attributes: Vec::new(),
                generic_params: Vec::new(),
                param_types: Vec::new(),
                receiver: None,
                return_type: rtype,
            });
        }
        self.visit_children(node);
    }

    fn handle_call(&mut self, node: Node<'_>) {
        if let Some(func) = node.child_by_field_name("function") {
            let enclosing = self.current_parent().map(|(i, _, _)| i);
            match func.kind() {
                "attribute" => {
                    let attr = func
                        .child_by_field_name("attribute")
                        .map(|n| self.text(n))
                        .unwrap_or_default();
                    let obj = func
                        .child_by_field_name("object")
                        .map(|n| collapse_whitespace(&self.text(n), 64));
                    if !attr.is_empty() {
                        self.out.references.push(ExtractedReference {
                            enclosing_symbol_idx: enclosing,
                            name: attr.clone(),
                            qualifier: obj.clone(),
                            kind: ReferenceKind::MethodCall,
                            resolution: ResolutionLevel::Candidate,
                            start_byte: node.start_byte() as u32,
                            end_byte: node.end_byte() as u32,
                        });
                        self.out.relations.push(ExtractedRelation {
                            src_symbol_idx: enclosing,
                            target_name: attr,
                            qualifier: obj,
                            kind: RelationKind::Calls,
                            resolution: ResolutionLevel::Candidate,
                        });
                    }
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
}

pub fn extract_python(bytes: &[u8], tree: &Tree, parser_version: u32) -> ExtractedFile {
    let line_offsets = compute_line_offsets(bytes);
    let mut extractor = PythonExtractor {
        bytes,
        out: ExtractedFile {
            language: LanguageId::Python,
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
