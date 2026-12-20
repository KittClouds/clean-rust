package foundry_syntax

import "core:fmt"
import "core:mem"
import "core:slice"
import "core:strings"
import fc "../../foundry-catalog/src"
import ps "../../pharos-substrate/src"
import pg "../../pharos-graph/src"

@(private)
fnv1a_64 :: proc "contextless" (s: string, salt: u64 = 0) -> u64 {
	h: u64 = 14695981039346656037 ~ salt
	for i in 0 ..< len(s) {
		h ~= u64(s[i])
		h *= 1099511628211
	}
	if h == 0 do h = 1
	return h
}

@(private)
is_ident_char :: #force_inline proc "contextless" (b: u8) -> bool {
	return (b >= 'a' && b <= 'z') || (b >= 'A' && b <= 'Z') || (b >= '0' && b <= '9') || b == '_'
}

@(private)
is_keyword_call :: proc "contextless" (name: string) -> bool {
	switch name {
	case "if", "for", "switch", "while", "return", "sizeof", "size_of", "align_of", "len", "cap", "min", "max", "transmute", "cast", "proc", "fn", "def":
		return true
	}
	return false
}

// Normalize non-comment tokens for comment/whitespace-insensitive ast_digest.
@(private)
compute_ast_digest :: proc(src: string, lang: fc.Lang_Tag) -> [32]u8 {
	sb := strings.builder_make(0, len(src) + 16, context.temp_allocator)
	n := len(src)
	i := 0
	for i < n {
		b := src[i]
		// Skip whitespace
		if b == ' ' || b == '\t' || b == '\r' || b == '\n' {
			i += 1
			continue
		}
		// Skip line comments
		if lang == .Python && b == '#' {
			for i < n && src[i] != '\n' do i += 1
			continue
		}
		if (lang == .Odin || lang == .Rust) && b == '/' && i + 1 < n && src[i + 1] == '/' {
			for i < n && src[i] != '\n' do i += 1
			continue
		}
		// Skip block comments /* ... */
		if (lang == .Odin || lang == .Rust) && b == '/' && i + 1 < n && src[i + 1] == '*' {
			i += 2
			for i + 1 < n && !(src[i] == '*' && src[i + 1] == '/') do i += 1
			i += 2
			continue
		}
		strings.write_byte(&sb, b)
		if is_ident_char(b) {
			i += 1
			for i < n && is_ident_char(src[i]) {
				strings.write_byte(&sb, src[i])
				i += 1
			}
			strings.write_byte(&sb, ' ')
			continue
		}
		i += 1
	}
	return ps.blake3_hash(transmute([]u8)strings.to_string(sb))
}

syntax_snapshot_destroy :: proc(snap: ^Syntax_File_Snapshot, allocator := context.allocator) {
	if snap == nil do return
	delete(snap.rel_path, allocator)
	for &sym in snap.symbols {
		delete(sym.name, allocator)
		delete(sym.qualified_name, allocator)
		delete(sym.signature, allocator)
	}
	delete(snap.symbols)
	for &c in snap.calls do delete(c.callee_name, allocator)
	delete(snap.calls)
	snap^ = {}
}

syntax_extract_file :: proc(
	file_id:  fc.File_Id,
	rel_path: string,
	lang:     fc.Lang_Tag,
	acl_mask: u64,
	raw_src:  string,
	allocator := context.allocator,
) -> Syntax_File_Snapshot {
	snap := Syntax_File_Snapshot{
		file_id  = file_id,
		rel_path = strings.clone(rel_path, allocator),
		lang     = lang,
		acl_mask = acl_mask,
		symbols  = make([dynamic]Extracted_Symbol, 0, 16, allocator),
		calls    = make([dynamic]Extracted_Call, 0, 32, allocator),
	}
	snap.ast_digest = compute_ast_digest(raw_src, lang)

	// Module/package prefix
	mod_name := "root"
	line_start := 0
	cur_owner_id: u64 = fnv1a_64(rel_path, u64(file_id))

	sig_sb := strings.builder_make(0, 512, context.temp_allocator)
	call_sb := strings.builder_make(0, 512, context.temp_allocator)

	n := len(raw_src)
	pos := 0
	for pos <= n {
		nl := strings.index_byte(raw_src[pos:], '\n')
		line_end := n if nl < 0 else pos + nl
		raw_line := raw_src[pos:line_end]
		trimmed := strings.trim_space(raw_line)
		line_start = pos

		add_sym :: proc(
			snap: ^Syntax_File_Snapshot, mod_name: string, kind: Symbol_Kind,
			name, sig: string, s_off, e_off: u32, acl: u64, alloc: mem.Allocator,
			sig_sb: ^strings.Builder,
		) -> u64 {
			qname := fmt.aprintf("%s.%s", mod_name, name, allocator = alloc)
			sid := fnv1a_64(qname, u64(snap.file_id) * 0x9E3779B97F4A7C15)
			sdig := ps.blake3_hash(transmute([]u8)sig)
			append(&snap.symbols, Extracted_Symbol{
				stable_id      = sid,
				file_id        = snap.file_id,
				kind           = kind,
				name           = strings.clone(name, alloc),
				qualified_name = qname,
				signature      = strings.clone(sig, alloc),
				span_start     = s_off,
				span_end       = e_off,
				acl_mask       = acl,
				sig_digest     = sdig,
			})
			fmt.sbprintf(sig_sb, "%s|%d|%s\n", qname, u8(kind), sig)
			return sid
		}

		if len(trimmed) > 0 {
			switch lang {
			case .Odin:
				if strings.has_prefix(trimmed, "package ") {
					mod_name = strings.trim_space(trimmed[8:])
				} else if sep := strings.index(trimmed, " :: "); sep > 0 {
					lhs := strings.trim_space(trimmed[:sep])
					rhs := strings.trim_space(trimmed[sep + 4:])
					if len(lhs) > 0 && is_ident_char(lhs[0]) {
						kind: Symbol_Kind = .Const
						if strings.contains(rhs, "proc") do kind = .Proc
						else if strings.has_prefix(rhs, "struct") do kind = .Struct
						else if strings.has_prefix(rhs, "enum") do kind = .Enum
						cur_owner_id = add_sym(&snap, mod_name, kind, lhs, trimmed, u32(line_start), u32(line_end), acl_mask, allocator, &sig_sb)
					}
				}
			case .Rust:
				if strings.has_prefix(trimmed, "pub fn ") || strings.has_prefix(trimmed, "fn ") {
					after := trimmed[7:] if strings.has_prefix(trimmed, "pub fn ") else trimmed[3:]
					if lp := strings.index_byte(after, '('); lp > 0 {
						nm := strings.trim_space(after[:lp])
						cur_owner_id = add_sym(&snap, mod_name, .Proc, nm, trimmed, u32(line_start), u32(line_end), acl_mask, allocator, &sig_sb)
					}
				} else if strings.has_prefix(trimmed, "pub struct ") || strings.has_prefix(trimmed, "struct ") {
					after := trimmed[11:] if strings.has_prefix(trimmed, "pub struct ") else trimmed[7:]
					end_i := 0
					for end_i < len(after) && is_ident_char(after[end_i]) do end_i += 1
					if end_i > 0 {
						cur_owner_id = add_sym(&snap, mod_name, .Struct, after[:end_i], trimmed, u32(line_start), u32(line_end), acl_mask, allocator, &sig_sb)
					}
				}
			case .Python:
				if strings.has_prefix(trimmed, "def ") {
					after := trimmed[4:]
					if lp := strings.index_byte(after, '('); lp > 0 {
						nm := strings.trim_space(after[:lp])
						cur_owner_id = add_sym(&snap, mod_name, .Proc, nm, trimmed, u32(line_start), u32(line_end), acl_mask, allocator, &sig_sb)
					}
				} else if strings.has_prefix(trimmed, "class ") {
					after := trimmed[6:]
					end_i := 0
					for end_i < len(after) && is_ident_char(after[end_i]) do end_i += 1
					if end_i > 0 {
						cur_owner_id = add_sym(&snap, mod_name, .Class, after[:end_i], trimmed, u32(line_start), u32(line_end), acl_mask, allocator, &sig_sb)
					}
				}
			case .Unknown, .Markdown, .Config:
			}

			// Extract call sites `ident(` excluding declaration line itself when matching the defining name
			ci := 0
			for ci < len(raw_line) {
				if raw_line[ci] == '(' && ci > 0 {
					end_id := ci
					start_id := end_id
					for start_id > 0 && is_ident_char(raw_line[start_id - 1]) {
						start_id -= 1
					}
					if start_id < end_id {
						cname := raw_line[start_id:end_id]
						if !is_keyword_call(cname) && !strings.contains(trimmed, fmt.tprintf("%s :: ", cname)) &&
							!strings.has_prefix(trimmed, fmt.tprintf("fn %s", cname)) &&
							!strings.has_prefix(trimmed, fmt.tprintf("pub fn %s", cname)) &&
							!strings.has_prefix(trimmed, fmt.tprintf("def %s", cname)) {
							append(&snap.calls, Extracted_Call{
								caller_stable_id = cur_owner_id,
								callee_name      = strings.clone(cname, allocator),
								span_start       = u32(line_start + start_id),
								span_end         = u32(line_start + end_id),
							})
							fmt.sbprintf(&call_sb, "%d->%s\n", cur_owner_id, cname)
						}
					}
				}
				ci += 1
			}
		}

		if nl < 0 do break
		pos = line_end + 1
	}

	snap.sig_tree_digest = ps.blake3_hash(transmute([]u8)strings.to_string(sig_sb))
	snap.calls_digest = ps.blake3_hash(transmute([]u8)strings.to_string(call_sb))
	return snap
}

syntax_diff :: proc(old_snap, new_snap: ^Syntax_File_Snapshot) -> Dirty_Lanes {
	if old_snap == nil do return Dirty_Lanes{ast_equivalent = false, dirty_chrysalis = true, dirty_lexical = true, dirty_semantic = true, dirty_graph = true}
	if new_snap == nil do return Dirty_Lanes{ast_equivalent = false, dirty_chrysalis = true, dirty_lexical = true, dirty_semantic = true, dirty_graph = true}

	if old_snap.ast_digest == new_snap.ast_digest {
		return Dirty_Lanes{ast_equivalent = true}
	}
	if old_snap.sig_tree_digest == new_snap.sig_tree_digest {
		return Dirty_Lanes{
			ast_equivalent  = false,
			dirty_chrysalis = false,
			dirty_lexical   = true,
			dirty_semantic  = false, // E1 winning signature representation unchanged!
			dirty_graph     = (old_snap.calls_digest != new_snap.calls_digest),
		}
	}
	return Dirty_Lanes{
		ast_equivalent  = false,
		dirty_chrysalis = true,
		dirty_lexical   = true,
		dirty_semantic  = true,
		dirty_graph     = true,
	}
}

// ── Cross-File Resolver & Pharos Delta-CSR++ Patcher ──────────────────────────

syntax_resolver_init :: proc(allocator := context.allocator) -> ^Syntax_Resolver {
	sr := new(Syntax_Resolver, allocator)
	sr^ = Syntax_Resolver{
		allocator   = allocator,
		snapshots   = make(map[fc.File_Id]Syntax_File_Snapshot, 64, allocator),
		sym_by_name = make(map[string][dynamic]u64, 256, allocator),
		sym_file_of = make(map[u64]fc.File_Id, 256, allocator),
		sym_acl_of  = make(map[u64]u64, 256, allocator),
	}
	return sr
}

syntax_resolver_destroy :: proc(sr: ^Syntax_Resolver) {
	if sr == nil do return
	alloc := sr.allocator
	for _, &snap in sr.snapshots do syntax_snapshot_destroy(&snap, alloc)
	delete(sr.snapshots)
	for k, &arr in sr.sym_by_name {
		delete(k, alloc)
		delete(arr)
	}
	delete(sr.sym_by_name)
	delete(sr.sym_file_of)
	delete(sr.sym_acl_of)
	free(sr, alloc)
}

syntax_resolver_upsert_and_patch :: proc(
	sr:       ^Syntax_Resolver,
	graph:    ^pg.Pharos_Graph,
	new_snap: Syntax_File_Snapshot,
) -> (lanes: Dirty_Lanes) {
	alloc := sr.allocator
	ns := new_snap
	fid := ns.file_id
	if old_p, has_old := &sr.snapshots[fid]; has_old {
		lanes = syntax_diff(old_p, &ns)
		// Unregister old symbol IDs
		for sym in old_p.symbols {
			if arr, ok := &sr.sym_by_name[sym.name]; ok {
				for i := len(arr) - 1; i >= 0; i -= 1 {
					if arr[i] == sym.stable_id do ordered_remove(arr, i)
				}
			}
			delete_key(&sr.sym_file_of, sym.stable_id)
			delete_key(&sr.sym_acl_of, sym.stable_id)
		}
		syntax_snapshot_destroy(old_p, alloc)
	} else {
		lanes = syntax_diff(nil, &ns)
	}

	sr.snapshots[fid] = ns
	snap := &sr.snapshots[fid]
	for sym in snap.symbols {
		if arr, ok := &sr.sym_by_name[sym.name]; ok {
			append(arr, sym.stable_id)
		} else {
			na := make([dynamic]u64, 0, 2, alloc)
			append(&na, sym.stable_id)
			sr.sym_by_name[strings.clone(sym.name, alloc)] = na
		}
		sr.sym_file_of[sym.stable_id] = fid
		sr.sym_acl_of[sym.stable_id] = sym.acl_mask
	}

	if graph != nil && (lanes.dirty_graph || lanes.dirty_chrysalis) {
		nodes := make([dynamic]pg.Partition_Input_Node, 0, len(snap.symbols), context.temp_allocator)
		edges := make([dynamic]pg.Partition_Input_Edge, 0, len(snap.calls), context.temp_allocator)
		binds := make([dynamic]pg.Partition_Input_Binding, 0, len(snap.symbols) + len(snap.calls), context.temp_allocator)
		ev_idxs := make([dynamic]u32, 0, len(snap.symbols) + len(snap.calls), context.temp_allocator)

		for sym in snap.symbols {
			bi := u32(len(binds))
			append(&binds, pg.Partition_Input_Binding{
				binding_id = sym.stable_id,
				handle     = ps.Text_Handle{rev_id = ps.Rev_Id(fid), start_byte = sym.span_start, end_byte = sym.span_end},
				reason     = "symbol_definition",
				confidence = 1.0,
				role       = .Definition,
			})
			ev_s := len(ev_idxs)
			append(&ev_idxs, bi)
			append(&nodes, pg.Partition_Input_Node{
				stable_id   = sym.stable_id,
				acl_mask    = sym.acl_mask,
				name        = sym.name,
				qualified   = sym.qualified_name,
				source_path = snap.rel_path,
				kind        = u16(sym.kind),
				domain      = .Code_Symbol,
				flags       = pg.NODE_FLAG_ACCEPTED,
				ev_indices  = ev_idxs[ev_s:ev_s + 1],
			})
		}

		for call in snap.calls {
			if targets, ok_t := sr.sym_by_name[call.callee_name]; ok_t {
				for tgt_id in targets {
					bi := u32(len(binds))
					append(&binds, pg.Partition_Input_Binding{
						binding_id = call.caller_stable_id ~ tgt_id,
						handle     = ps.Text_Handle{rev_id = ps.Rev_Id(fid), start_byte = call.span_start, end_byte = call.span_end},
						reason     = "call_site",
						confidence = 1.0,
						role       = .Call_Site,
					})
					ev_s := len(ev_idxs)
					append(&ev_idxs, bi)
					append(&edges, pg.Partition_Input_Edge{
						src_stable_id = call.caller_stable_id,
						dst_stable_id = tgt_id,
						acl_mask      = snap.acl_mask,
						kind          = 1, // CALLS
						certainty     = .Structurally_Resolved,
						flags         = pg.EDGE_FLAG_ACCEPTED,
						ev_indices    = ev_idxs[ev_s:ev_s + 1],
					})
				}
			}
		}
		pg.pharos_replace_partition(graph, u32(fid), nodes[:], edges[:], binds[:])
	}
	_ = slice.sort
	return lanes
}
