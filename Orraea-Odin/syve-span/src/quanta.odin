package syve_span

import "core:slice"
import sw "../../syve-weave/src"
import ph "../../pharos-substrate/src"

QUANTUM_TARGET_TOKENS :: 500

Local_Quantum :: struct {
	start: u32,
	end:   u32,
	tokens:u32,
}

quantum_sidecar_init :: proc() -> Quantum_Sidecar {
	return Quantum_Sidecar{long_docs = make([dynamic]Quantum_Doc, 0, 0)}
}

quantum_sidecar_destroy :: proc(sidecar: ^Quantum_Sidecar) {
	if sidecar == nil do return
	for &doc in sidecar.long_docs {
		delete(doc.masks)
		delete(doc.spans)
	}
	delete(sidecar.long_docs)
	delete(sidecar.long_by_id)
	sidecar^ = {}
}

span_index_destroy :: proc(idx: ^Span_Index) {
	if idx == nil do return
	quantum_sidecar_destroy(&idx.quantum)
	sw.weave_index_destroy(&idx.weave)
	idx^ = {}
}

text_for_handle :: proc(st: ^ph.Source_Table, h: ph.Text_Handle) -> (string, bool) {
	if h.rev_id == 0 do return "", h.start_byte == 0 && h.end_byte == 0
	bytes, ok := ph.source_get_bytes(st, h.rev_id)
	if !ok || h.start_byte > h.end_byte || u64(h.end_byte) > u64(len(bytes)) do return "", false
	return transmute(string)bytes[h.start_byte:h.end_byte], true
}

weave_token_count :: proc(text: string) -> u32 {
	pos := 0
	count: u32 = 0
	for {
		_, ok := sw.next_raw_token(text, &pos)
		if !ok do break
		count += 1
	}
	return count
}

quantum_for_offset :: #force_inline proc "contextless" (bounds: []Local_Quantum, offset: u32, cursor: ^int) -> int {
	for cursor^ < len(bounds) && offset >= bounds[cursor^].end {
		cursor^ += 1
	}
	if cursor^ < len(bounds) && offset >= bounds[cursor^].start && offset < bounds[cursor^].end {
		return cursor^
	}
	return -1
}

append_term_mask :: #force_inline proc "contextless" (wi: ^sw.Weave_Index, masks: ^map[u32]u64, ns: u8, key: []u8, bit: u64) {
	if len(key) == 0 do return
	if tid, ok := wi.ns_term_map[sw.ns_hash64(ns, key)]; ok {
		masks^[tid] = masks^[tid] | bit
	}
}

record_surface :: proc(
	wi:    ^sw.Weave_Index,
	raw:   string,
	bit:   u64,
	masks: ^map[u32]u64,
	low:   ^[sw.MAX_TOK_LEN]u8,
	sep:   ^[sw.MAX_TOK_LEN]u8,
	fused: ^[sw.MAX_TOK_LEN]u8,
	stem:  ^[sw.MAX_TOK_LEN]u8,
) {
	low_len := sw.write_lowercased(raw, low)
	if low_len == 0 do return
	append_term_mask(wi, masks, sw.NS_LITERAL, low[:low_len], bit)
	if wi.opts.enable_compound_v02 && sw.is_compound_identifier(raw) {
		sep_len := sw.write_sep_normalized(raw, sep)
		append_term_mask(wi, masks, sw.NS_SEP_NORM, sep[:sep_len], bit)
		fused_len := sw.write_fused_canonical(raw, fused)
		append_term_mask(wi, masks, sw.NS_FUSED, fused[:fused_len], bit)
	} else if wi.opts.enable_stemming {
		if stem_len, eligible := sw.stem_ascii_inflection(raw, stem); eligible {
			append_term_mask(wi, masks, sw.NS_STEM, stem[:stem_len], bit)
		}
	}
}

record_field_terms :: proc(
	wi:     ^sw.Weave_Index,
	text:   string,
	bit:    u64,
	masks:  ^map[u32]u64,
	low:    ^[sw.MAX_TOK_LEN]u8,
	sep:    ^[sw.MAX_TOK_LEN]u8,
	fused:  ^[sw.MAX_TOK_LEN]u8,
	stem:   ^[sw.MAX_TOK_LEN]u8,
) {
	pos := 0
	for {
		sp, ok := sw.next_raw_token(text, &pos)
		if !ok do break
		raw := text[sp.start:sp.end]
		record_surface(wi, raw, bit, masks, low, sep, fused, stem)
		if sw.has_internal_hyphen(raw) {
			part_start := 0
			for i := 0; i <= len(raw); i += 1 {
				if i == len(raw) || raw[i] == '-' {
					if i > part_start {
						record_surface(wi, raw[part_start:i], bit, masks, low, sep, fused, stem)
					}
					part_start = i + 1
				}
			}
		}
	}
}

build_local_quanta :: proc(
	st:       ^ph.Source_Table,
	body:     ph.Text_Handle,
	sc:       ^ph.Substrate_Scratch,
	sub:      ^ph.Structural_Substrate,
	max_body: int,
) -> (bounds: [dynamic]Local_Quantum, status: Quantum_Build_Status) {
	bounds = make([dynamic]Local_Quantum, 0, 8)
	if body.rev_id == 0 || body.start_byte == body.end_byte do return bounds, .Ok
	if ph.parse_structural_substrate(st, body.rev_id, ph.DEFAULT_CHUNKER_CONFIG, sc, sub) != .Ok {
		return bounds, .Structural_Parse_Failed
	}
	if max_body < 1 do return bounds, .Ok

	total_tokens: u32 = 0
	first_sentence := -1
	last_sentence := -1
	for i in 0 ..< len(sub.sentences) {
		s := sub.sentences[i]
		if s.handle.start_byte < body.start_byte || s.handle.end_byte > body.end_byte do continue
		if s.handle.start_byte >= s.handle.end_byte do continue
		text, ok := text_for_handle(st, s.handle)
		if !ok do return bounds, .Invalid_Source
		total_tokens += weave_token_count(text)
		if first_sentence < 0 do first_sentence = i
		last_sentence = i
	}
	if first_sentence < 0 {
		text, ok := text_for_handle(st, body)
		if !ok do return bounds, .Invalid_Source
		tokens := weave_token_count(text)
		if tokens > 0 {
			append(&bounds, Local_Quantum{start = 0, end = body.end_byte - body.start_byte, tokens = tokens})
		}
		return bounds, .Ok
	}
	if total_tokens == 0 do return bounds, .Ok

	// Sentence boundaries are indivisible. Target the existing Pharos 500-token
	// chunk scale; when that would exceed the 63/64-bit mask budget, coarsen
	// deterministically to fit the declared maximum.
	target := u32(QUANTUM_TARGET_TOKENS)
	max_q := u32(max_body)
	if total_tokens > target * max_q {
		target = (total_tokens + max_q - 1) / max_q
	}
	q_start := sub.sentences[first_sentence].handle.start_byte - body.start_byte
	q_end := q_start
	q_tokens: u32 = 0
	for i in first_sentence ..= last_sentence {
		s := sub.sentences[i]
		if s.handle.start_byte < body.start_byte || s.handle.end_byte > body.end_byte do continue
		text, ok := text_for_handle(st, s.handle)
		if !ok do return bounds, .Invalid_Source
		stokens := weave_token_count(text)
		if stokens == 0 do continue
		if q_tokens > 0 && q_tokens >= target && u32(len(bounds)) < max_q - 1 {
			append(&bounds, Local_Quantum{start = q_start, end = q_end, tokens = q_tokens})
			q_start = s.handle.start_byte - body.start_byte
			q_tokens = 0
		}
		q_end = s.handle.end_byte - body.start_byte
		q_tokens += stokens
	}
	if q_tokens > 0 {
		append(&bounds, Local_Quantum{start = q_start, end = q_end, tokens = q_tokens})
	}
	return bounds, .Ok
}

build_one_quantum_doc :: proc(
	wi:      ^sw.Weave_Index,
	st:      ^ph.Source_Table,
	input:   Span_Doc_Input,
	sc:      ^ph.Substrate_Scratch,
	sub:     ^ph.Structural_Substrate,
diagnostic := false,
) -> (doc: Quantum_Doc, is_long: bool, status: Quantum_Build_Status) {
	metadata_tokens: u32 = 0
	metadata_present := false
	for f in 0 ..< BODY_FIELD {
		text, ok := text_for_handle(st, input.fields[f])
		if !ok do return doc, false, .Invalid_Source
		n := weave_token_count(text)
		metadata_tokens += n
		metadata_present = metadata_present || n > 0
	}
	body_bounds, qstatus := build_local_quanta(st, input.fields[BODY_FIELD], sc, sub, MAX_QUANTA)
	if qstatus != .Ok {
		delete(body_bounds)
		return doc, false, qstatus
	}
	body_q := len(body_bounds)
	if metadata_present && body_q > MAX_QUANTA - 1 {
		delete(body_bounds)
		body_bounds, qstatus = build_local_quanta(st, input.fields[BODY_FIELD], sc, sub, MAX_QUANTA-1)
		if qstatus != .Ok {
			delete(body_bounds)
			return doc, false, qstatus
		}
		body_q = len(body_bounds)
	}
	q_total := body_q
	if metadata_present do q_total += 1
	if q_total == 0 || (q_total <= 2 && !diagnostic) {
		delete(body_bounds)
		return doc, false, .Ok
	}
	if q_total > MAX_QUANTA {
		delete(body_bounds)
		return doc, false, .Invalid_Source
	}

	doc = Quantum_Doc{
		ext_doc_id    = input.index_doc.ext_doc_id,
		quantum_count = u8(q_total),
		body_quanta   = u8(body_q),
		masks         = make([dynamic]Quantum_Mask, 0, 16),
		spans         = make([dynamic]Quantum_Span, 0, body_q + BODY_FIELD),
	}
	term_masks := make(map[u32]u64, 512)
	defer delete(term_masks)
	low: [sw.MAX_TOK_LEN]u8
	sep: [sw.MAX_TOK_LEN]u8
	fused: [sw.MAX_TOK_LEN]u8
	stem: [sw.MAX_TOK_LEN]u8

	for f in 0 ..< BODY_FIELD {
		text, ok := text_for_handle(st, input.fields[f])
		if !ok {
			delete(body_bounds)
			delete(doc.masks)
			delete(doc.spans)
			return {}, false, .Invalid_Source
		}
		if weave_token_count(text) == 0 do continue
		meta_q := u8(body_q)
		bit := u64(1) << meta_q
		record_field_terms(wi, text, bit, &term_masks, &low, &sep, &fused, &stem)
		append(&doc.spans, Quantum_Span{handle = input.fields[f], quantum = meta_q, field = u8(f)})
	}

	body_text, bok := text_for_handle(st, input.fields[BODY_FIELD])
	if !bok {
		delete(body_bounds)
		delete(doc.masks)
		delete(doc.spans)
		return {}, false, .Invalid_Source
	}
	if body_q > 0 {
		for b, q in body_bounds {
			h := input.fields[BODY_FIELD]
			h.start_byte += b.start
			h.end_byte = input.fields[BODY_FIELD].start_byte + b.end
			append(&doc.spans, Quantum_Span{handle = h, quantum = u8(q), field = u8(BODY_FIELD)})
		}
		pos := 0
		q_cursor := 0
		for {
			tok, ok := sw.next_raw_token(body_text, &pos)
			if !ok do break
			q := quantum_for_offset(body_bounds[:], u32(tok.start), &q_cursor)
			if q < 0 do continue
			bit := u64(1) << u8(q)
			raw := body_text[tok.start:tok.end]
			record_surface(wi, raw, bit, &term_masks, &low, &sep, &fused, &stem)
			if sw.has_internal_hyphen(raw) {
				part_start := 0
				for i := 0; i <= len(raw); i += 1 {
					if i == len(raw) || raw[i] == '-' {
						if i > part_start {
							record_surface(wi, raw[part_start:i], bit, &term_masks, &low, &sep, &fused, &stem)
						}
						part_start = i + 1
					}
				}
			}
		}
	}

	for tid, mask in term_masks {
		append(&doc.masks, Quantum_Mask{term_id = tid, mask = mask})
	}
	slice.sort_by(doc.masks[:], proc(a, b: Quantum_Mask) -> bool { return a.term_id < b.term_id })
	delete(body_bounds)
	_ = metadata_tokens
	return doc, true, .Ok
}

quantum_sidecar_build :: proc(
	wi:     ^sw.Weave_Index,
	st:     ^ph.Source_Table,
	inputs: []Span_Doc_Input,
	output: ^Quantum_Sidecar,
	diagnostic := false,
) -> Quantum_Build_Status {
	if wi == nil || st == nil || output == nil do return .Invalid_Source
	quantum_sidecar_destroy(output)
	output^ = quantum_sidecar_init()
	seen := make(map[u32]struct{}, len(inputs))
	defer delete(seen)
	sc := ph.substrate_scratch_init()
	defer ph.substrate_scratch_destroy(&sc)
	sub := ph.structural_substrate_init()
	defer ph.structural_substrate_destroy(&sub)
	for input in inputs {
		id := input.index_doc.ext_doc_id
		if id in seen {
			quantum_sidecar_destroy(output)
			return .Duplicate_Document
		}
		seen[id] = {}
		doc, long, status := build_one_quantum_doc(wi, st, input, &sc, &sub, diagnostic)
		if status != .Ok {
			quantum_sidecar_destroy(output)
			return status
		}
		if !long do continue
		if len(output.long_docs) == 0 do output.long_by_id = make(map[u32]u32, 4)
		output.long_by_id[id] = u32(len(output.long_docs))
		append(&output.long_docs, doc)
	}
	for doc in output.long_docs {
		output.logical_bytes += u64(size_of(Quantum_Doc))
		output.logical_bytes += u64(len(doc.masks)) * u64(size_of(Quantum_Mask))
		output.logical_bytes += u64(len(doc.spans)) * u64(size_of(Quantum_Span))
		output.capacity_bytes += u64(cap(doc.masks)) * u64(size_of(Quantum_Mask))
		output.capacity_bytes += u64(cap(doc.spans)) * u64(size_of(Quantum_Span))
	}
	output.capacity_bytes += u64(cap(output.long_docs)) * u64(size_of(Quantum_Doc))
	return .Ok
}

quantum_doc_for_id :: #force_inline proc "contextless" (sidecar: ^Quantum_Sidecar, ext_doc_id: u32) -> (^Quantum_Doc, bool) {
	if sidecar == nil || len(sidecar.long_docs) == 0 do return nil, false
	idx, ok := sidecar.long_by_id[ext_doc_id]
	if !ok || idx >= u32(len(sidecar.long_docs)) do return nil, false
	return &sidecar.long_docs[idx], true
}

quantum_mask_for_term :: #force_inline proc "contextless" (doc: ^Quantum_Doc, term_id: u32) -> (u64, bool) {
	if doc == nil do return 0, false
	lo, hi := 0, len(doc.masks)
	for lo < hi {
		mid := lo + (hi-lo)/2
		if doc.masks[mid].term_id < term_id do lo = mid + 1
		else do hi = mid
	}
	if lo < len(doc.masks) && doc.masks[lo].term_id == term_id do return doc.masks[lo].mask, true
	return 0, false
}

