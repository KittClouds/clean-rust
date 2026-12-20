package pharos_graph

import "core:mem"
import sub "../../pharos-substrate/src"

@(private)
align64 :: #force_inline proc "contextless" (v: u64) -> u64 {
	return (v + 63) & ~u64(63)
}

@(private)
section_expected_record_size :: proc "contextless" (kind: PHGX_Section_Kind) -> u32 {
	switch kind {
	case .Document:       return u32(size_of(Document_Record))
	case .Chunks:         return u32(size_of(Chunk_Record))
	case .Sentences:      return u32(size_of(Sentence_Record))
	case .Spans:          return u32(size_of(Span_Record))
	case .Strings:        return 1
	case .Entities:       return u32(size_of(Entity_Record))
	case .Mentions:       return u32(size_of(Mention_Record))
	case .Evidence:       return u32(size_of(Evidence_Record))
	case .AcceptedEdges:  return u32(size_of(Accepted_Edge_Record))
	case .CandidateEdges: return u32(size_of(Candidate_Edge_Record))
	case .Adjudications:  return u32(size_of(Adjudication_Record))
	case .Decisions:      return u32(size_of(Decision_Record))
	case .Capabilities:   return u32(size_of(Capability_Record))
	case .Identities:     return u32(size_of(Identity_Record))
	case .StageReceipts:  return u32(size_of(Stage_Receipt_Record))
	case .Nodes:          return u32(size_of(Graph_Node))
	case .NodeDead:       return u32(size_of(u64))
	case .OutOffsets:     return u32(size_of(u32))
	case .OutEdges:       return u32(size_of(CSR_Edge))
	case .InOffsets:      return u32(size_of(u32))
	case .InEdgeIds:      return u32(size_of(u32))
	case .EdgeSources:    return u32(size_of(u32))
	case .BaseEdgeDead:   return u32(size_of(u64))
	case .Bindings:       return u32(size_of(Evidence_Binding))
	case .EvLinks:        return u32(size_of(u32))
	case .EdgeEvSpans:    return u32(size_of(Ev_Link_Span))
	}
	return 0
}

@(private)
Section_Write_Entry :: struct {
	kind:        PHGX_Section_Kind,
	record_size: u32,
	count:       u64,
	raw:         []u8,
}

@(private)
slice_as_bytes :: #force_inline proc "contextless" (s: []$T) -> []u8 {
	if len(s) == 0 do return nil
	return (([^]u8)(raw_data(s)))[:len(s) * size_of(T)]
}

// Serialize compact graph generation into a self-verifying 64B-aligned "PHGX01" byte buffer.
phgx_to_bytes :: proc(g: ^Pharos_Graph, content_hash: [32]u8 = {}) -> [dynamic]u8 {
	if len(g.delta_edges) > 0 || g.dead_base_edges > 0 || g.dead_delta_edges > 0 {
		pharos_compact(g)
	}

	entries: [MAX_SECTIONS]Section_Write_Entry
	ecnt := 0
	push_sec :: proc(entries: ^[MAX_SECTIONS]Section_Write_Entry, ecnt: ^int, kind: PHGX_Section_Kind, arr: []$T) {
		if len(arr) == 0 do return
		entries[ecnt^] = Section_Write_Entry{
			kind        = kind,
			record_size = u32(size_of(T)),
			count       = u64(len(arr)),
			raw         = slice_as_bytes(arr),
		}
		ecnt^ += 1
	}

	push_sec(&entries, &ecnt, .Strings, g.strings[:])
	push_sec(&entries, &ecnt, .Document, g.narrative.documents[:])
	push_sec(&entries, &ecnt, .Chunks, g.narrative.chunks[:])
	push_sec(&entries, &ecnt, .Sentences, g.narrative.sentences[:])
	push_sec(&entries, &ecnt, .Spans, g.narrative.spans[:])
	push_sec(&entries, &ecnt, .Entities, g.narrative.entities[:])
	push_sec(&entries, &ecnt, .Mentions, g.narrative.mentions[:])
	push_sec(&entries, &ecnt, .Evidence, g.narrative.evidence[:])
	push_sec(&entries, &ecnt, .AcceptedEdges, g.narrative.accepted_edges[:])
	push_sec(&entries, &ecnt, .CandidateEdges, g.narrative.candidate_edges[:])
	push_sec(&entries, &ecnt, .Adjudications, g.narrative.adjudications[:])
	push_sec(&entries, &ecnt, .Decisions, g.narrative.decisions[:])
	push_sec(&entries, &ecnt, .Capabilities, g.narrative.capabilities[:])
	push_sec(&entries, &ecnt, .Identities, g.narrative.identities[:])
	push_sec(&entries, &ecnt, .StageReceipts, g.narrative.stage_receipts[:])

	push_sec(&entries, &ecnt, .Nodes, g.nodes[:])
	push_sec(&entries, &ecnt, .NodeDead, g.node_dead[:])
	push_sec(&entries, &ecnt, .OutOffsets, g.out_offsets[:])
	push_sec(&entries, &ecnt, .OutEdges, g.out_edges[:])
	push_sec(&entries, &ecnt, .InOffsets, g.in_offsets[:])
	push_sec(&entries, &ecnt, .InEdgeIds, g.in_edge_ids[:])
	push_sec(&entries, &ecnt, .EdgeSources, g.edge_sources[:])
	push_sec(&entries, &ecnt, .BaseEdgeDead, g.base_edge_dead[:])
	push_sec(&entries, &ecnt, .Bindings, g.bindings[:])
	push_sec(&entries, &ecnt, .EvLinks, g.ev_links[:])
	push_sec(&entries, &ecnt, .EdgeEvSpans, g.edge_ev_spans[:])

	hdr_size := u64(size_of(PHGX_Header))
	tbl_size := u64(ecnt) * u64(size_of(PHGX_Section_Desc))
	cursor := align64(hdr_size + tbl_size)

	descs: [MAX_SECTIONS]PHGX_Section_Desc
	for i in 0 ..< ecnt {
		e := entries[i]
		plen := u64(len(e.raw))
		descs[i] = PHGX_Section_Desc{
			kind        = u16(e.kind),
			record_size = e.record_size,
			offset      = cursor,
			length      = plen,
			count       = e.count,
			hash        = sub.blake3_hash(e.raw),
		}
		cursor = align64(cursor + plen)
	}

	out := make([dynamic]u8, int(cursor))
	for i in 0 ..< ecnt {
		if len(entries[i].raw) > 0 {
			copy(out[descs[i].offset:], entries[i].raw)
		}
	}

	flags := PHGX_FLAG_COMPACTED
	if len(g.nodes) > 0 do flags |= PHGX_FLAG_HAS_CSR
	if len(g.narrative.documents) > 0 || len(g.narrative.entities) > 0 do flags |= PHGX_FLAG_HAS_NARRATIVE

	hdr := PHGX_Header{
		magic         = PHGX_MAGIC,
		version       = PHGX_VERSION,
		header_size   = u32(hdr_size),
		section_count = u32(ecnt),
		flags         = flags,
		total_len     = cursor,
		generation_id = g.generation_id,
		vault_epoch   = g.vault_epoch,
		bc1_commit_id = g.bc1_commit_id,
		env_digest    = g.env_digest,
		content_hash  = content_hash,
	}

	// Copy header (with zeroed generation_hash) + section descriptors first, then compute generation_hash
	mem.copy(raw_data(out), &hdr, int(hdr_size))
	if ecnt > 0 {
		mem.copy(&out[hdr_size], &descs[0], int(tbl_size))
	}
	meta_len := int(hdr_size + tbl_size)
	hdr.generation_hash = sub.blake3_hash(out[:meta_len])
	mem.copy(raw_data(out), &hdr, int(hdr_size))
	return out
}

@(private)
check_str_ref :: #force_inline proc "contextless" (r: String_Ref, slen: u64) -> bool {
	return u64(r.offset) + u64(r.length) <= slen
}

@(private)
copy_section :: proc(bytes: []u8, desc: PHGX_Section_Desc, dst: ^[dynamic]$T) {
	resize(dst, int(desc.count))
	if desc.length > 0 {
		mem.copy(raw_data(dst^), &bytes[desc.offset], int(desc.length))
	}
}

// Zero-trust checked binary loader (no unsafe mmap). Verifies magic, BLAKE3 hashes, alignment,
// non-overlapping bounds, CSR monotonicity, edge endpoint bounds, and string/evidence bounds.
phgx_from_bytes_checked :: proc(bytes: []u8) -> (g: Pharos_Graph, err: PHGX_Error) {
	if len(bytes) < size_of(PHGX_Header) {
		return {}, .Truncated
	}
	if u64(len(bytes)) > MAX_WIRE_BYTES {
		return {}, .Too_Large
	}

	hdr: PHGX_Header
	mem.copy(&hdr, raw_data(bytes), size_of(PHGX_Header))

	if hdr.magic != PHGX_MAGIC do return {}, .Bad_Magic
	if hdr.version != PHGX_VERSION do return {}, .Bad_Version
	if hdr.header_size != u32(size_of(PHGX_Header)) do return {}, .Bad_Header_Size
	if hdr.section_count > MAX_SECTIONS do return {}, .Bad_Section_Count
	if hdr.total_len != u64(len(bytes)) do return {}, .Bad_Total_Length

	tbl_bytes := u64(hdr.section_count) * u64(size_of(PHGX_Section_Desc))
	meta_end := u64(hdr.header_size) + tbl_bytes
	if meta_end > hdr.total_len {
		return {}, .Truncated
	}

	// Verify generation_hash over header(zeroed generation_hash) + section descriptor table
	meta_buf := make([]u8, int(meta_end), context.temp_allocator)
	copy(meta_buf, bytes[:meta_end])
	hdr_zero := hdr
	hdr_zero.generation_hash = {}
	mem.copy(raw_data(meta_buf), &hdr_zero, size_of(PHGX_Header))
	if sub.blake3_hash(meta_buf) != hdr.generation_hash {
		return {}, .Bad_Generation_Hash
	}

	descs: [MAX_SECTIONS]PHGX_Section_Desc
	if hdr.section_count > 0 {
		mem.copy(&descs[0], &bytes[hdr.header_size], int(tbl_bytes))
	}

	seen_kinds: [256]bool
	prev_end := align64(meta_end)
	for i in 0 ..< int(hdr.section_count) {
		d := descs[i]
		if (d.offset & 63) != 0 {
			return {}, .Bad_Section_Alignment
		}
		if d.offset < prev_end || d.offset > hdr.total_len || d.length > hdr.total_len - d.offset {
			return {}, .Bad_Section_Bounds
		}
		prev_end = d.offset + d.length

		if d.kind >= 256 do return {}, .Bad_Section_Record_Size
		if seen_kinds[d.kind] do return {}, .Duplicate_Section
		seen_kinds[d.kind] = true

		exp_rsize := section_expected_record_size(PHGX_Section_Kind(d.kind))
		if exp_rsize == 0 || d.record_size != exp_rsize || d.count * u64(d.record_size) != d.length {
			return {}, .Bad_Section_Record_Size
		}

		payload := bytes[d.offset : d.offset + d.length]
		if sub.blake3_hash(payload) != d.hash {
			return {}, .Bad_Section_Hash
		}
	}

	g = graph_init(hdr.generation_id, DEFAULT_COMPACTION_POLICY)
	g.vault_epoch = hdr.vault_epoch
	g.bc1_commit_id = hdr.bc1_commit_id
	g.env_digest = hdr.env_digest

	for i in 0 ..< int(hdr.section_count) {
		d := descs[i]
		switch PHGX_Section_Kind(d.kind) {
		case .Strings:        copy_section(bytes, d, &g.strings)
		case .Document:       copy_section(bytes, d, &g.narrative.documents)
		case .Chunks:         copy_section(bytes, d, &g.narrative.chunks)
		case .Sentences:      copy_section(bytes, d, &g.narrative.sentences)
		case .Spans:          copy_section(bytes, d, &g.narrative.spans)
		case .Entities:       copy_section(bytes, d, &g.narrative.entities)
		case .Mentions:       copy_section(bytes, d, &g.narrative.mentions)
		case .Evidence:       copy_section(bytes, d, &g.narrative.evidence)
		case .AcceptedEdges:  copy_section(bytes, d, &g.narrative.accepted_edges)
		case .CandidateEdges: copy_section(bytes, d, &g.narrative.candidate_edges)
		case .Adjudications:  copy_section(bytes, d, &g.narrative.adjudications)
		case .Decisions:      copy_section(bytes, d, &g.narrative.decisions)
		case .Capabilities:   copy_section(bytes, d, &g.narrative.capabilities)
		case .Identities:     copy_section(bytes, d, &g.narrative.identities)
		case .StageReceipts:  copy_section(bytes, d, &g.narrative.stage_receipts)
		case .Nodes:          copy_section(bytes, d, &g.nodes)
		case .NodeDead:       copy_section(bytes, d, &g.node_dead)
		case .OutOffsets:     copy_section(bytes, d, &g.out_offsets)
		case .OutEdges:       copy_section(bytes, d, &g.out_edges)
		case .InOffsets:      copy_section(bytes, d, &g.in_offsets)
		case .InEdgeIds:      copy_section(bytes, d, &g.in_edge_ids)
		case .EdgeSources:    copy_section(bytes, d, &g.edge_sources)
		case .BaseEdgeDead:   copy_section(bytes, d, &g.base_edge_dead)
		case .Bindings:       copy_section(bytes, d, &g.bindings)
		case .EvLinks:        copy_section(bytes, d, &g.ev_links)
		case .EdgeEvSpans:    copy_section(bytes, d, &g.edge_ev_spans)
		}
	}

	// Strict post-load structural verification
	n_cnt := u32(len(g.nodes))
	e_cnt := u32(len(g.out_edges))
	slen  := u64(len(g.strings))
	blen  := u64(len(g.bindings))
	llen  := u64(len(g.ev_links))
	sp_len := u64(len(g.edge_ev_spans))

	if n_cnt == 0 {
		if e_cnt != 0 { graph_destroy(&g); return {}, .Bad_Edge_Source }
	} else {
		if len(g.out_offsets) != int(n_cnt) + 1 || len(g.in_offsets) != int(n_cnt) + 1 {
			graph_destroy(&g); return {}, .Bad_CSR_Offsets
		}
		if g.out_offsets[0] != 0 || g.in_offsets[0] != 0 || g.out_offsets[n_cnt] != e_cnt || g.in_offsets[n_cnt] != e_cnt {
			graph_destroy(&g); return {}, .Bad_CSR_Offsets
		}
		for i in 0 ..< int(n_cnt) {
			if g.out_offsets[i] > g.out_offsets[i + 1] || g.in_offsets[i] > g.in_offsets[i + 1] {
				graph_destroy(&g); return {}, .Bad_CSR_Offsets
			}
		}
		if len(g.in_edge_ids) != int(e_cnt) || len(g.edge_sources) != int(e_cnt) {
			graph_destroy(&g); return {}, .Bad_CSR_Offsets
		}
		for eid in g.in_edge_ids {
			if eid >= e_cnt {
				graph_destroy(&g); return {}, .Bad_CSR_Offsets
			}
		}
	}

	for li in g.ev_links {
		if u64(li) >= blen {
			graph_destroy(&g); return {}, .Bad_Evidence_Bounds
		}
	}
	for sp in g.edge_ev_spans {
		if u64(sp.offset) + u64(sp.length) > llen {
			graph_destroy(&g); return {}, .Bad_Evidence_Bounds
		}
	}
	for b in g.bindings {
		if !check_str_ref(b.reason, slen) {
			graph_destroy(&g); return {}, .Bad_String_Bounds
		}
	}
	for nd in g.nodes {
		if !check_str_ref(nd.name, slen) || !check_str_ref(nd.qualified, slen) ||
		   !check_str_ref(nd.source_path, slen) || !check_str_ref(nd.repo_or_ns, slen) {
			graph_destroy(&g); return {}, .Bad_String_Bounds
		}
		if u64(nd.ev_off) + u64(nd.ev_len) > llen {
			graph_destroy(&g); return {}, .Bad_Evidence_Bounds
		}
	}
	for ce, eid in g.out_edges {
		if ce.target >= n_cnt {
			graph_destroy(&g); return {}, .Bad_Edge_Target
		}
		if g.edge_sources[eid] >= n_cnt {
			graph_destroy(&g); return {}, .Bad_Edge_Source
		}
		if ce.ev_off != NONE_U32 {
			if (ce.flags & EDGE_FLAG_MULTI_EV) != 0 {
				if u64(ce.ev_off) >= sp_len {
					graph_destroy(&g); return {}, .Bad_Evidence_Bounds
				}
			} else if u64(ce.ev_off) >= blen {
				graph_destroy(&g); return {}, .Bad_Evidence_Bounds
			}
		}
	}

	// Pre-reserve maps cleanly in g to avoid 10+ incremental rehashes at 153k scale
	reserve(&g.stable_to_idx, int(n_cnt))
	reserve(&g.by_qual_lower, int(n_cnt))
	reserve(&g.by_name_lower, int(n_cnt))
	reserve(&g.seed_links, int(n_cnt) * 2)

	// Reconstruct delta heads, node/partition lookup maps & seed indexes in one linear pass
	bitset_resize_zero(&g.node_dead, int(n_cnt))
	bitset_resize_zero(&g.base_edge_dead, int(e_cnt))
	resize(&g.delta_out_head, int(n_cnt))
	resize(&g.delta_in_head, int(n_cnt))
	for &h in g.delta_out_head do h = NONE_U32
	for &h in g.delta_in_head do h = NONE_U32

	lbuf := make([dynamic]u8, 0, 256, context.temp_allocator)
	for i in 0 ..< int(n_cnt) {
		idx := u32(i)
		nd := g.nodes[idx]
		g.stable_to_idx[nd.stable_id] = idx
		if !node_is_dead(&g, idx) {
			g.live_nodes += 1
			register_node_seeds(&g, idx, &lbuf)
		}
		if nd.owner_part in g.part_nodes {
			append(&g.part_nodes[nd.owner_part], idx)
		} else {
			pn := make([dynamic]u32, 0, 32)
			append(&pn, idx)
			g.part_nodes[nd.owner_part] = pn
		}
	}
	cached_part := NONE_U32
	cached_pe: ^[dynamic]u32 = nil
	for ce, ei in g.out_edges {
		eid := u32(ei)
		if !bitset_get(g.base_edge_dead[:], eid) {
			g.live_edges += 1
		} else {
			g.dead_base_edges += 1
		}
		if ce.owner_part != cached_part || cached_pe == nil {
			cached_part = ce.owner_part
			if !(cached_part in g.part_base_edges) {
				g.part_base_edges[cached_part] = make([dynamic]u32, 0, 64)
			}
			cached_pe = &g.part_base_edges[cached_part]
		}
		append(cached_pe, eid)
	}

	return g, .None
}
