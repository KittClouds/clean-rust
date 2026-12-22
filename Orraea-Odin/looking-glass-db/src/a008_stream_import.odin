package looking_glass_db

import "core:fmt"
import "core:mem"
import "core:sys/windows"
import "core:unicode/utf8"

// A008 streaming H0 import.
//
// The A006/A007 runner read both 5.28 MB metadata files whole, parsed them into
// two JSON trees, and kept every span text resident (as slices of those trees)
// for the entire import, graph build, embedding and persistence call. This file
// replaces that path with a pull parser over a fixed read window. Each span is
// parsed into reusable field buffers, compared against its Gemma twin, written
// once to the packed LGCS01 v2 cold store, scanned for graph mentions, and then
// dropped. Only identifiers, integer graph rows and the candidate entity
// vocabulary outlive a span; raw text is re-read from the verified cold store
// when it is needed again (embedding).

A008_JSON_WINDOW_BYTES :: 64*1024
A008_ARENA_BLOCK_BYTES :: 64*1024

A008_Import_Status :: enum u8 {
	Ok,
	Invalid_Input,
	Allocation_Failure,
	Open_Failure,
	Parse_Failure,
	Header_Mismatch,
	Twin_Mismatch,
	Span_Count_Mismatch,
	Query_Mismatch,
	Graph_Failure,
	Dedup_Failure,
	Cold_Store_Failure,
	Crosswalk_Failure,
	Publish_Failure,
}

A008_Json_Stream :: struct {
	file: windows.HANDLE,
	buf: []u8,
	pos, n: int,
	eof, failed: bool,
	bytes_read: u64,
	allocator: mem.Allocator,
}

a008_js_open :: proc(js: ^A008_Json_Stream, path: string, window: int, allocator: mem.Allocator) -> bool {
	if js == nil || window <= 0 do return false
	wide: [2048]u16
	wpath := windows.utf8_to_wstring_buf(wide[:], path)
	if wpath == nil do return false
	js.allocator = allocator
	js.file = windows.CreateFileW(wpath, windows.GENERIC_READ, windows.FILE_SHARE_READ, nil, windows.OPEN_EXISTING, windows.FILE_ATTRIBUTE_NORMAL|windows.FILE_FLAG_SEQUENTIAL_SCAN, nil)
	if js.file == nil || js.file == windows.INVALID_HANDLE_VALUE { js.file = nil; return false }
	js.buf = make([]u8, window, allocator)
	if js.buf == nil { a008_js_close(js); return false }
	return true
}

a008_js_close :: proc(js: ^A008_Json_Stream) {
	if js == nil do return
	if js.file != nil && js.file != windows.INVALID_HANDLE_VALUE do windows.CloseHandle(js.file)
	delete(js.buf, js.allocator)
	js.file, js.buf = nil, nil
}

@(private="file")
js_fill :: proc(js: ^A008_Json_Stream) -> bool {
	if js.pos < js.n do return true
	if js.eof || js.failed do return false
	got: windows.DWORD
	if !windows.ReadFile(js.file, raw_data(js.buf), windows.DWORD(len(js.buf)), &got, nil) { js.failed = true; return false }
	if got == 0 { js.eof = true; return false }
	js.pos, js.n = 0, int(got)
	js.bytes_read += u64(got)
	return true
}

@(private="file")
js_peek :: #force_inline proc(js: ^A008_Json_Stream) -> (u8, bool) {
	if !js_fill(js) do return 0, false
	return js.buf[js.pos], true
}

@(private="file")
js_take :: #force_inline proc(js: ^A008_Json_Stream) -> (u8, bool) {
	c, ok := js_peek(js)
	if ok do js.pos += 1
	return c, ok
}

@(private="file")
js_ws :: proc(js: ^A008_Json_Stream) -> (u8, bool) {
	for {
		c, ok := js_peek(js)
		if !ok do return 0, false
		if c == ' ' || c == '\t' || c == '\n' || c == '\r' { js.pos += 1; continue }
		return c, true
	}
}

@(private="file")
js_expect :: proc(js: ^A008_Json_Stream, ch: u8) -> bool {
	c, ok := js_ws(js)
	if !ok || c != ch do return false
	js.pos += 1
	return true
}

@(private="file")
js_hex4 :: proc(js: ^A008_Json_Stream) -> (r: u32, ok: bool) {
	for _ in 0..<4 {
		c, k := js_take(js)
		if !k do return 0, false
		v: u32
		switch c {
		case '0'..='9': v = u32(c-'0')
		case 'a'..='f': v = u32(c-'a')+10
		case 'A'..='F': v = u32(c-'A')+10
		case: return 0, false
		}
		r = r*16+v
	}
	return r, true
}

// Decodes one JSON string. Raw UTF-8 bytes pass through unchanged; escapes are
// decoded per RFC 8259. Lone surrogates fail closed. dst == nil skips the value.
@(private="file")
js_string :: proc(js: ^A008_Json_Stream, dst: ^[dynamic]u8) -> bool {
	if dst != nil do clear(dst)
	if !js_expect(js, '"') do return false
	for {
		c, ok := js_take(js)
		if !ok do return false
		if c == '"' do return true
		if c < 0x20 do return false
		if c != '\\' {
			if dst != nil do append(dst, c)
			continue
		}
		e, ok2 := js_take(js)
		if !ok2 do return false
		out: u8
		switch e {
		case '"', '\\', '/': out = e
		case 'b': out = 8
		case 'f': out = 12
		case 'n': out = 10
		case 'r': out = 13
		case 't': out = 9
		case 'u':
			r, k := js_hex4(js)
			if !k do return false
			if r >= 0xD800 && r <= 0xDBFF {
				b1, k1 := js_take(js)
				b2, k2 := js_take(js)
				if !k1 || !k2 || b1 != '\\' || b2 != 'u' do return false
				lo, k3 := js_hex4(js)
				if !k3 || lo < 0xDC00 || lo > 0xDFFF do return false
				r = 0x10000+((r-0xD800)<<10)+(lo-0xDC00)
			} else if r >= 0xDC00 && r <= 0xDFFF {
				return false
			}
			if dst != nil {
				bytes, n := utf8.encode_rune(rune(r))
				append(dst, ..bytes[:n])
			}
			continue
		case: return false
		}
		if dst != nil do append(dst, out)
	}
}

@(private="file")
js_u64 :: proc(js: ^A008_Json_Stream) -> (u64, bool) {
	c, ok := js_ws(js)
	if !ok || c < '0' || c > '9' do return 0, false
	v: u64
	digits := 0
	for {
		d, k := js_peek(js)
		if !k || d < '0' || d > '9' do break
		v = v*10+u64(d-'0')
		js.pos += 1
		digits += 1
		if digits > 19 do return 0, false
	}
	t, k := js_peek(js)
	if k && (t == '.' || t == 'e' || t == 'E') do return 0, false
	return v, true
}

@(private="file")
js_literal :: proc(js: ^A008_Json_Stream, word: string) -> bool {
	c, ok := js_ws(js)
	if !ok || c != word[0] do return false
	for i in 0..<len(word) {
		b, k := js_take(js)
		if !k || b != word[i] do return false
	}
	return true
}

@(private="file")
js_null_or_u64 :: proc(js: ^A008_Json_Stream) -> (u64, bool) {
	c, ok := js_ws(js)
	if !ok do return 0, false
	if c == 'n' do return 0, js_literal(js, "null")
	return js_u64(js)
}

@(private="file")
js_bool :: proc(js: ^A008_Json_Stream) -> (bool, bool) {
	c, ok := js_ws(js)
	if !ok do return false, false
	if c == 't' do return true, js_literal(js, "true")
	if c == 'f' do return false, js_literal(js, "false")
	return false, false
}

// Skips one complete value without allocating. Bracket depth is tracked and
// strings are decoded (and discarded) so that quoted brackets cannot confuse it.
@(private="file")
js_skip_value :: proc(js: ^A008_Json_Stream) -> bool {
	depth := 0
	for {
		c, ok := js_ws(js)
		if !ok do return false
		switch c {
		case '{', '[':
			js.pos += 1; depth += 1
		case '}', ']':
			js.pos += 1; depth -= 1
			if depth < 0 do return false
		case '"':
			if !js_string(js, nil) do return false
		case ',', ':':
			if depth == 0 do return false
			js.pos += 1
		case:
			consumed := 0
			for {
				d, k := js_peek(js)
				if !k || d == ',' || d == ']' || d == '}' || d == ':' || d == ' ' || d == '\t' || d == '\n' || d == '\r' do break
				js.pos += 1
				consumed += 1
			}
			if consumed == 0 do return false
		}
		if depth == 0 do return true
	}
}

// ---------------------------------------------------------------------------
// String arena: identifiers and candidate entity labels only (never span text).

A008_Str_Arena :: struct {
	allocator: mem.Allocator,
	blocks: [dynamic][]u8,
	used: int,
	bytes: u64,
	reserved: u64,
}

a008_arena_clone :: proc(a: ^A008_Str_Arena, s: []u8) -> (string, bool) {
	if len(s) == 0 do return "", true
	if len(a.blocks) == 0 || a.used+len(s) > len(a.blocks[len(a.blocks)-1]) {
		size := max(A008_ARENA_BLOCK_BYTES, len(s))
		block := make([]u8, size, a.allocator)
		if block == nil do return "", false
		append(&a.blocks, block)
		a.used = 0
		a.reserved += u64(size)
	}
	block := a.blocks[len(a.blocks)-1]
	copy(block[a.used:a.used+len(s)], s)
	out := string(block[a.used:a.used+len(s)])
	a.used += len(s)
	a.bytes += u64(len(s))
	return out, true
}

a008_arena_destroy :: proc(a: ^A008_Str_Arena) {
	for block in a.blocks do delete(block, a.allocator)
	delete(a.blocks)
	a^ = {}
}

// ---------------------------------------------------------------------------
// Metadata pull reader (one per H0 metadata file).

A008_Query :: struct {
	id: string,
	text: string,
	is_abstention_probe: bool,
	relevant_span_ids: []string,
}

A008_Span_Fields :: struct {
	span_id, doc_id, text, heading_path: [dynamic]u8,
	numeric_id, parent_numeric_id, start_byte: u64,
}

A008_Meta_Reader :: struct {
	js: A008_Json_Stream,
	allocator: mem.Allocator,
	key: [dynamic]u8,
	scratch: [dynamic]u8,
	top_first, top_closed: bool,
	in_spans, first_span, spans_done: bool,
	saw_spans, saw_queries, keep_queries: bool,
	dim: u64,
	model_id_len: int,
	spans_read: u32,
	queries: [dynamic]A008_Query,
	query_arena: A008_Str_Arena,
}

a008_span_fields_init :: proc(f: ^A008_Span_Fields, allocator: mem.Allocator) {
	f.span_id = make([dynamic]u8, 0, 64, allocator)
	f.doc_id = make([dynamic]u8, 0, 64, allocator)
	f.text = make([dynamic]u8, 0, 2048, allocator)
	f.heading_path = make([dynamic]u8, 0, 256, allocator)
}

a008_span_fields_destroy :: proc(f: ^A008_Span_Fields) {
	delete(f.span_id); delete(f.doc_id); delete(f.text); delete(f.heading_path)
	f^ = {}
}

a008_span_fields_capacity :: proc(f: ^A008_Span_Fields) -> int {
	return cap(f.span_id)+cap(f.doc_id)+cap(f.text)+cap(f.heading_path)
}

a008_meta_open :: proc(r: ^A008_Meta_Reader, path: string, keep_queries: bool, allocator: mem.Allocator) -> bool {
	r.allocator, r.keep_queries = allocator, keep_queries
	r.key = make([dynamic]u8, 0, 64, allocator)
	r.scratch = make([dynamic]u8, 0, 256, allocator)
	r.queries = make([dynamic]A008_Query, 0, 32, allocator)
	r.query_arena = A008_Str_Arena{allocator = allocator}
	if !a008_js_open(&r.js, path, A008_JSON_WINDOW_BYTES, allocator) do return false
	if !js_expect(&r.js, '{') do return false
	r.top_first = true
	reached, ok := a008_meta_top_loop(r)
	return ok && reached
}

a008_meta_close :: proc(r: ^A008_Meta_Reader) {
	a008_js_close(&r.js)
	for q in r.queries do delete(q.relevant_span_ids, r.allocator)
	delete(r.queries); delete(r.key); delete(r.scratch)
	a008_arena_destroy(&r.query_arena)
	r^ = {}
}

@(private="file")
a008_meta_parse_queries :: proc(r: ^A008_Meta_Reader) -> bool {
	if !js_expect(&r.js, '[') do return false
	first := true
	qkey := make([dynamic]u8, 0, 32, context.temp_allocator)
	defer delete(qkey)
	ids := make([dynamic]string, 0, 8, context.temp_allocator)
	defer delete(ids)
	for {
		c, ok := js_ws(&r.js)
		if !ok do return false
		if c == ']' { r.js.pos += 1; return true }
		if !first { if c != ',' do return false; r.js.pos += 1 }
		first = false
		if !js_expect(&r.js, '{') do return false
		q: A008_Query
		have := 0
		clear(&ids)
		ofirst := true
		for {
			d, k := js_ws(&r.js)
			if !k do return false
			if d == '}' { r.js.pos += 1; break }
			if !ofirst { if d != ',' do return false; r.js.pos += 1 }
			ofirst = false
			if !js_string(&r.js, &qkey) || !js_expect(&r.js, ':') do return false
			switch string(qkey[:]) {
			case "id":
				if !js_string(&r.js, &r.scratch) do return false
				s, cloned := a008_arena_clone(&r.query_arena, r.scratch[:]); if !cloned do return false
				q.id = s; have |= 1
			case "text":
				if !js_string(&r.js, &r.scratch) do return false
				s, cloned := a008_arena_clone(&r.query_arena, r.scratch[:]); if !cloned do return false
				q.text = s; have |= 2
			case "is_abstention_probe":
				b, bok := js_bool(&r.js); if !bok do return false
				q.is_abstention_probe = b; have |= 4
			case "relevant_span_ids":
				if !js_expect(&r.js, '[') do return false
				afirst := true
				for {
					e, ek := js_ws(&r.js)
					if !ek do return false
					if e == ']' { r.js.pos += 1; break }
					if !afirst { if e != ',' do return false; r.js.pos += 1 }
					afirst = false
					if !js_string(&r.js, &r.scratch) do return false
					s, cloned := a008_arena_clone(&r.query_arena, r.scratch[:]); if !cloned do return false
					append(&ids, s)
				}
				have |= 8
			case:
				if !js_skip_value(&r.js) do return false
			}
		}
		if have != 15 do return false
		if r.keep_queries {
			q.relevant_span_ids = make([]string, len(ids), r.allocator)
			if len(ids) > 0 && q.relevant_span_ids == nil do return false
			copy(q.relevant_span_ids, ids[:])
			append(&r.queries, q)
		}
	}
}

// Advances through top-level keys. Returns reached_spans=true positioned just
// inside the "spans" array, or reached_spans=false after the closing brace.
@(private="file")
a008_meta_top_loop :: proc(r: ^A008_Meta_Reader) -> (reached_spans: bool, ok: bool) {
	for {
		c, k := js_ws(&r.js)
		if !k do return false, false
		if c == '}' { r.js.pos += 1; r.top_closed = true; return false, true }
		if !r.top_first { if c != ',' do return false, false; r.js.pos += 1 }
		r.top_first = false
		if !js_string(&r.js, &r.key) || !js_expect(&r.js, ':') do return false, false
		switch string(r.key[:]) {
		case "spans":
			if r.saw_spans || !js_expect(&r.js, '[') do return false, false
			r.saw_spans, r.in_spans, r.first_span = true, true, true
			return true, true
		case "queries":
			if r.saw_queries do return false, false
			r.saw_queries = true
			if !a008_meta_parse_queries(r) do return false, false
		case "dim":
			v, vok := js_u64(&r.js)
			if !vok do return false, false
			r.dim = v
		case "model_id":
			if !js_string(&r.js, &r.scratch) do return false, false
			r.model_id_len = len(r.scratch)
		case:
			if !js_skip_value(&r.js) do return false, false
		}
	}
}

// Pulls the next span into reusable buffers. got=false,ok=true marks the end of
// the spans array.
a008_meta_next_span :: proc(r: ^A008_Meta_Reader, f: ^A008_Span_Fields) -> (got: bool, ok: bool) {
	if !r.in_spans do return false, false
	c, k := js_ws(&r.js)
	if !k do return false, false
	if c == ']' { r.js.pos += 1; r.in_spans, r.spans_done = false, true; return false, true }
	if !r.first_span { if c != ',' do return false, false; r.js.pos += 1 }
	r.first_span = false
	if !js_expect(&r.js, '{') do return false, false
	have := 0
	first := true
	for {
		d, dk := js_ws(&r.js)
		if !dk do return false, false
		if d == '}' { r.js.pos += 1; break }
		if !first { if d != ',' do return false, false; r.js.pos += 1 }
		first = false
		if !js_string(&r.js, &r.key) || !js_expect(&r.js, ':') do return false, false
		switch string(r.key[:]) {
		case "span_id": if !js_string(&r.js, &f.span_id) do return false, false; have |= 1
		case "doc_id": if !js_string(&r.js, &f.doc_id) do return false, false; have |= 2
		case "text": if !js_string(&r.js, &f.text) do return false, false; have |= 4
		case "heading_path": if !js_string(&r.js, &f.heading_path) do return false, false; have |= 8
		case "numeric_id":
			v, vok := js_u64(&r.js); if !vok do return false, false
			f.numeric_id = v; have |= 16
		case "parent_numeric_id":
			v, vok := js_null_or_u64(&r.js); if !vok do return false, false
			f.parent_numeric_id = v; have |= 32
		case "start_byte":
			v, vok := js_u64(&r.js); if !vok do return false, false
			f.start_byte = v; have |= 64
		case:
			if !js_skip_value(&r.js) do return false, false
		}
	}
	if have != 127 do return false, false
	r.spans_read += 1
	return true, true
}

// Consumes the remaining top-level keys and trailing whitespace after the spans
// array; fails closed on any trailing garbage.
a008_meta_finish :: proc(r: ^A008_Meta_Reader) -> bool {
	if !r.spans_done || r.in_spans do return false
	reached, ok := a008_meta_top_loop(r)
	if !ok || reached || !r.top_closed do return false
	_, more := js_ws(&r.js)
	return !more && !r.js.failed
}

@(private="file")
a008_bytes_equal :: proc(a, b: []u8) -> bool {
	if len(a) != len(b) do return false
	for i in 0..<len(a) do if a[i] != b[i] do return false
	return true
}

a008_span_fields_equal :: proc(a, b: ^A008_Span_Fields) -> bool {
	return a008_bytes_equal(a.span_id[:], b.span_id[:]) && a008_bytes_equal(a.doc_id[:], b.doc_id[:]) &&
		a008_bytes_equal(a.text[:], b.text[:]) && a008_bytes_equal(a.heading_path[:], b.heading_path[:]) &&
		a.numeric_id == b.numeric_id && a.parent_numeric_id == b.parent_numeric_id && a.start_byte == b.start_byte
}

// ---------------------------------------------------------------------------
// Incremental graph builder. Produces the same nodes and edge sequence as
// graptor_build_index over the same rows (checked by the A008 tests and by the
// byte-identical LGDB01 graph section on H0), without holding span text.

A008_Span_Row :: struct {
	doc_index, heading_index: u32,
	numeric_id, parent_numeric_id: u64,
	start_byte, text_len: u32,
}

A008_Mention :: struct { label: u32, row: u32 }

A008_Graph_Builder :: struct {
	allocator: mem.Allocator,
	arena: A008_Str_Arena,
	rows: [dynamic]A008_Span_Row,
	span_ids: [dynamic]string,
	doc_ids: [dynamic]string,
	doc_lookup: map[string]u32,
	heading_lookup: map[string]u32,
	heading_count: u32,
	span_lookup: map[string]u32,
	by_document_numeric: map[Graptor_Parent_Key]u32,
	labels: [dynamic]string,
	label_lookup: map[string]u32,
	first_heading: [dynamic]u32,
	mentions: [dynamic]A008_Mention,
	cross_chapter_links: u32,
}

a008_graph_builder_init :: proc(b: ^A008_Graph_Builder, hint: int, allocator: mem.Allocator) {
	b.allocator = allocator
	b.arena = A008_Str_Arena{allocator = allocator}
	b.rows = make([dynamic]A008_Span_Row, 0, hint, allocator)
	b.span_ids = make([dynamic]string, 0, hint, allocator)
	b.doc_ids = make([dynamic]string, 0, 64, allocator)
	b.doc_lookup = make(map[string]u32, 64, allocator)
	b.heading_lookup = make(map[string]u32, 256, allocator)
	b.span_lookup = make(map[string]u32, hint, allocator)
	b.by_document_numeric = make(map[Graptor_Parent_Key]u32, hint, allocator)
	b.labels = make([dynamic]string, 0, 1024, allocator)
	b.label_lookup = make(map[string]u32, 1024, allocator)
	b.first_heading = make([dynamic]u32, 0, 1024, allocator)
	b.mentions = make([dynamic]A008_Mention, 0, hint*8, allocator)
}

a008_graph_builder_destroy :: proc(b: ^A008_Graph_Builder) {
	delete(b.rows); delete(b.span_ids); delete(b.doc_ids); delete(b.doc_lookup); delete(b.heading_lookup)
	delete(b.span_lookup); delete(b.by_document_numeric); delete(b.labels); delete(b.label_lookup)
	delete(b.first_heading); delete(b.mentions)
	a008_arena_destroy(&b.arena)
	b^ = {}
}

a008_graph_add_span :: proc(b: ^A008_Graph_Builder, span_id, doc_id, text, heading: []u8, numeric_id, parent_numeric_id, start_byte: u64) -> Graptor_Index_Status {
	if len(span_id) == 0 || len(doc_id) == 0 || start_byte > u64(max(u32)) || len(text) > int(max(u32)) do return .Invalid_Input
	if len(b.rows) >= int(max(u32)) do return .Invalid_Input
	row := u32(len(b.rows))
	if _, exists := b.span_lookup[string(span_id)]; exists do return .Duplicate_Span
	sid, sid_ok := a008_arena_clone(&b.arena, span_id)
	if !sid_ok do return .Allocation_Failure
	b.span_lookup[sid] = row
	append(&b.span_ids, sid)
	doc_index, doc_found := b.doc_lookup[string(doc_id)]
	if !doc_found {
		did, did_ok := a008_arena_clone(&b.arena, doc_id)
		if !did_ok do return .Allocation_Failure
		doc_index = u32(len(b.doc_ids))
		append(&b.doc_ids, did)
		b.doc_lookup[did] = doc_index
	}
	heading_index, heading_found := b.heading_lookup[string(heading)]
	if !heading_found {
		hid, hid_ok := a008_arena_clone(&b.arena, heading)
		if !hid_ok do return .Allocation_Failure
		heading_index = b.heading_count
		b.heading_count += 1
		b.heading_lookup[hid] = heading_index
	}
	b.by_document_numeric[graptor_parent_key(b.doc_ids[doc_index], numeric_id)] = row
	s := string(text)
	cursor := 0
	for cursor < len(s) {
		for cursor < len(s) && !graptor_ascii_word(s[cursor]) do cursor += 1
		start := cursor
		for cursor < len(s) && graptor_ascii_word(s[cursor]) do cursor += 1
		if cursor-start < 3 || !graptor_ascii_upper(s[start]) do continue
		token := s[start:cursor]
		label, found := b.label_lookup[token]
		if !found {
			owned, owned_ok := a008_arena_clone(&b.arena, transmute([]u8)token)
			if !owned_ok do return .Allocation_Failure
			label = u32(len(b.labels))
			append(&b.labels, owned)
			append(&b.first_heading, heading_index)
			b.label_lookup[owned] = label
		} else if b.first_heading[label] != heading_index {
			b.cross_chapter_links += 1
		}
		append(&b.mentions, A008_Mention{label = label, row = row})
	}
	append(&b.rows, A008_Span_Row{doc_index = doc_index, heading_index = heading_index, numeric_id = numeric_id,
		parent_numeric_id = parent_numeric_id, start_byte = u32(start_byte), text_len = u32(len(text))})
	return .Ok
}

// The returned index borrows entity labels from the builder arena: destroy the
// index before the builder.
a008_graph_finalize :: proc(b: ^A008_Graph_Builder) -> (index: Graptor_Index, status: Graptor_Index_Status) {
	span_count := len(b.rows)
	if span_count == 0 || span_count+len(b.labels) > int(max(u32)) do return {}, .Invalid_Input
	index = Graptor_Index{allocator = b.allocator}
	index.span_nodes = u32(span_count)
	index.entity_nodes = u32(len(b.labels))
	index.edges = make([dynamic]Graptor_Edge, 0, span_count*4, b.allocator)
	index.nodes = make([]Graptor_Node, span_count+len(b.labels), b.allocator)
	if index.edges == nil || len(index.nodes) != span_count+len(b.labels) { graptor_index_destroy(&index); return {}, .Allocation_Failure }
	for r, row in b.rows {
		index.nodes[row] = Graptor_Node{id = u32(row), span_row = u32(row), doc_hash = graptor_fnv1a64(b.doc_ids[r.doc_index]),
			parent_id = max(u32), start_byte = r.start_byte, end_byte = r.start_byte+r.text_len, kind = .Span}
	}
	for label, i in b.labels {
		entity_id := u32(span_count+i)
		index.nodes[int(entity_id)] = Graptor_Node{id = entity_id, span_row = max(u32), entity_label = label, kind = .Entity}
	}
	for r, row in b.rows {
		if r.parent_numeric_id != 0 {
			if parent, found := b.by_document_numeric[graptor_parent_key(b.doc_ids[r.doc_index], r.parent_numeric_id)]; found {
				if parent != u32(row) {
					index.nodes[row].parent_id = parent
					append(&index.edges, Graptor_Edge{src = parent, dst = u32(row), kind = .Contains, weight = 1})
					index.parent_links += 1
				}
			}
		}
		if row > 0 && b.rows[row-1].doc_index == r.doc_index {
			append(&index.edges, Graptor_Edge{src = u32(row-1), dst = u32(row), kind = .Next_Sibling, weight = 1})
			index.sequential_links += 1
		}
	}
	index.span_edge_count = u32(len(index.edges))
	for m in b.mentions {
		append(&index.edges, Graptor_Edge{src = u32(span_count)+m.label, dst = m.row, kind = .Entity_Mention, weight = 1})
	}
	index.cross_chapter_links = b.cross_chapter_links
	return index, .Ok
}

// ---------------------------------------------------------------------------
// Import driver.

A008_Import_Options :: struct {
	jina_meta_path: string,
	gemma_meta_path: string,
	output_dir: string,
	span_limit: int,          // 0 = all spans (and full-file validation)
	expected_spans: int,      // 0 = no exact count check
	expected_queries: int,
	cold_format: u32,
	cold_chunk_bytes: u32,
}

A008_Import_Stats :: struct {
	spans: u32,
	queries: u32,
	judged_queries: u32,
	abstention_probes: u32,
	jina_bytes_read: u64,
	gemma_bytes_read: u64,
	window_bytes: u64,
	field_buffer_capacity_bytes: u64,  // peak capacity of the reusable span field buffers
	max_span_text_bytes: u64,
	identifier_arena_bytes: u64,
	identifier_arena_reserved: u64,
	text_bytes_streamed: u64,
	cold_bytes: u64,
	cold_chunks: u32,
	cold_file_bytes: u64,
	cold_format: u32,
}

A008_Import :: struct {
	allocator: mem.Allocator,
	status: A008_Import_Status,
	failure_detail: string,
	builder: A008_Graph_Builder,
	index: Graptor_Index,
	index_ready: bool,
	content_store: Content_Dedup_Store,
	content_ids: [dynamic]u32,
	content_is_first: [dynamic]bool,
	content_edges: [dynamic]A007_Content_Edge,
	spans_light: []Graptor_H0_Span,
	crosswalk: []A006_Crosswalk_Entry,
	queries: [dynamic]A008_Query,
	query_arena: A008_Str_Arena,
	cold_final_path: string,
	stats: A008_Import_Stats,
}

a008_import_destroy :: proc(imp: ^A008_Import) {
	if imp == nil do return
	alloc := imp.allocator
	if imp.index_ready do graptor_index_destroy(&imp.index)
	a008_graph_builder_destroy(&imp.builder)
	content_dedup_store_destroy(&imp.content_store)
	delete(imp.content_ids); delete(imp.content_is_first); delete(imp.content_edges)
	delete(imp.spans_light, alloc)
	delete(imp.crosswalk, alloc)
	for q in imp.queries do delete(q.relevant_span_ids, alloc)
	delete(imp.queries)
	a008_arena_destroy(&imp.query_arena)
	delete(imp.cold_final_path, alloc)
	imp^ = {}
}

@(private="file")
a008_import_fail :: proc(imp: ^A008_Import, status: A008_Import_Status, detail: string) -> bool {
	imp.status, imp.failure_detail = status, detail
	return false
}

a008_file_size :: proc(path: string) -> (u64, bool) {
	wide: [2048]u16
	wpath := windows.utf8_to_wstring_buf(wide[:], path)
	if wpath == nil do return 0, false
	h := windows.CreateFileW(wpath, windows.GENERIC_READ, windows.FILE_SHARE_READ, nil, windows.OPEN_EXISTING, windows.FILE_ATTRIBUTE_NORMAL, nil)
	if h == nil || h == windows.INVALID_HANDLE_VALUE do return 0, false
	defer windows.CloseHandle(h)
	size: windows.LARGE_INTEGER
	if !windows.GetFileSizeEx(h, &size) || size < 0 do return 0, false
	return u64(size), true
}

// Streams both H0 metadata files in lockstep. Text is dropped after each span.
// The heap-allocated A008_Import must be released with a008_import_destroy.
a008_import_stream :: proc(imp: ^A008_Import, opts: A008_Import_Options, allocator := context.allocator) -> bool {
	if imp == nil || len(opts.jina_meta_path) == 0 || len(opts.gemma_meta_path) == 0 || len(opts.output_dir) == 0 do return false
	imp.allocator = allocator
	imp.status = .Ok
	hint := max(opts.expected_spans, 64)
	a008_graph_builder_init(&imp.builder, hint, allocator)
	imp.content_store = content_dedup_store_init(allocator)
	imp.content_ids = make([dynamic]u32, 0, hint, allocator)
	imp.content_is_first = make([dynamic]bool, 0, hint, allocator)
	imp.content_edges = make([dynamic]A007_Content_Edge, 0, hint*8, allocator)
	imp.queries = make([dynamic]A008_Query, 0, 32, allocator)
	imp.query_arena = A008_Str_Arena{allocator = allocator}
	cold_format := opts.cold_format if opts.cold_format != 0 else LGCS_FORMAT_V2_PACKED
	chunk_bytes := opts.cold_chunk_bytes if opts.cold_chunk_bytes != 0 else 16*1024
	imp.stats.cold_format = cold_format
	imp.stats.window_bytes = u64(A008_JSON_WINDOW_BYTES)*2

	jina, gemma: A008_Meta_Reader
	defer a008_meta_close(&jina)
	defer a008_meta_close(&gemma)
	if !a008_meta_open(&jina, opts.jina_meta_path, true, allocator) do return a008_import_fail(imp, .Open_Failure, "jina metadata header")
	if !a008_meta_open(&gemma, opts.gemma_meta_path, false, allocator) do return a008_import_fail(imp, .Open_Failure, "gemma metadata header")

	cold_building := fmt.aprintf("%s/spans.lgcs01.building", opts.output_dir, allocator = allocator)
	defer delete(cold_building, allocator)
	imp.cold_final_path = fmt.aprintf("%s/spans.lgcs01", opts.output_dir, allocator = allocator)
	cold, cs := cold_span_store_create(cold_building, chunk_bytes, LGCS_DEFAULT_LRU_BYTES, allocator, cold_format)
	if cs != .Ok do return a008_import_fail(imp, .Cold_Store_Failure, "cold create")
	cold_open := true
	defer if cold_open do cold_span_store_close(&cold)

	jf, gf: A008_Span_Fields
	a008_span_fields_init(&jf, allocator)
	a008_span_fields_init(&gf, allocator)
	defer a008_span_fields_destroy(&jf)
	defer a008_span_fields_destroy(&gf)
	path_buf := make([dynamic]u8, 0, 128, allocator)
	defer delete(path_buf)
	limited := false
	for {
		if opts.span_limit > 0 && int(jina.spans_read) >= opts.span_limit { limited = true; break }
		got, ok := a008_meta_next_span(&jina, &jf)
		if !ok do return a008_import_fail(imp, .Parse_Failure, "jina span")
		ggot, gok := a008_meta_next_span(&gemma, &gf)
		if !gok do return a008_import_fail(imp, .Parse_Failure, "gemma span")
		if got != ggot do return a008_import_fail(imp, .Twin_Mismatch, "span counts differ between metadata twins")
		if !got do break
		if !a008_span_fields_equal(&jf, &gf) do return a008_import_fail(imp, .Twin_Mismatch, "span fields differ between metadata twins")
		row := u32(len(imp.builder.rows))
		if gs := a008_graph_add_span(&imp.builder, jf.span_id[:], jf.doc_id[:], jf.text[:], jf.heading_path[:], jf.numeric_id, jf.parent_numeric_id, jf.start_byte); gs != .Ok {
			return a008_import_fail(imp, .Graph_Failure, "graph row")
		}
		clear(&path_buf)
		append(&path_buf, ..jf.doc_id[:]); append(&path_buf, '/'); append(&path_buf, ..jf.span_id[:])
		binding, content_id, is_new, bind_status := content_dedup_bind(&imp.content_store, string(path_buf[:]), 0, max(u64), 1, 0, max(u64), jf.text[:], 0, 0)
		if bind_status != .Ok || binding < 0 do return a008_import_fail(imp, .Dedup_Failure, "content bind")
		append(&imp.content_ids, content_id)
		append(&imp.content_is_first, is_new)
		if is_new {
			coord, append_status := cold_span_store_append(&cold, jf.text[:])
			if append_status != .Ok do return a008_import_fail(imp, .Cold_Store_Failure, "cold append")
			entry := &imp.content_store.contents[int(content_id)]
			entry.cold_start_chunk, entry.cold_chunk_offset = coord.start_chunk, coord.chunk_offset
			entry.canopy_node_start, entry.canopy_node_count = content_id, 1
			entry.csr_edge_start = u32(len(imp.content_edges))
			a007_content_local_edges(content_id, string(jf.text[:]), &imp.content_edges)
			entry.csr_edge_count = u32(len(imp.content_edges))-entry.csr_edge_start
		}
		imp.stats.text_bytes_streamed += u64(len(jf.text))
		imp.stats.max_span_text_bytes = max(imp.stats.max_span_text_bytes, u64(len(jf.text)))
		imp.stats.field_buffer_capacity_bytes = max(imp.stats.field_buffer_capacity_bytes, u64(a008_span_fields_capacity(&jf)+a008_span_fields_capacity(&gf)))
		_ = row
	}
	if !limited {
		if !a008_meta_finish(&jina) || !a008_meta_finish(&gemma) do return a008_import_fail(imp, .Parse_Failure, "metadata trailer")
		if jina.dim != SEMANTIC_DIM || gemma.dim != SEMANTIC_DIM || jina.model_id_len == 0 || gemma.model_id_len == 0 do return a008_import_fail(imp, .Header_Mismatch, "dim/model header")
		if !jina.saw_queries do return a008_import_fail(imp, .Query_Mismatch, "queries missing")
	} else if !jina.saw_queries {
		return a008_import_fail(imp, .Query_Mismatch, "queries must precede spans for limited import")
	}
	imp.stats.spans = u32(len(imp.builder.rows))
	if opts.expected_spans > 0 && !limited && int(imp.stats.spans) != opts.expected_spans do return a008_import_fail(imp, .Span_Count_Mismatch, "span count")
	// Queries move into the import (their arena too); the reader keeps nothing.
	imp.query_arena, jina.query_arena = jina.query_arena, A008_Str_Arena{}
	for q in jina.queries {
		append(&imp.queries, q)
		if q.is_abstention_probe { imp.stats.abstention_probes += 1 } else { imp.stats.judged_queries += 1 }
	}
	clear(&jina.queries)
	imp.stats.queries = u32(len(imp.queries))
	if opts.expected_queries > 0 && int(imp.stats.queries) != opts.expected_queries do return a008_import_fail(imp, .Query_Mismatch, "query count")
	imp.stats.jina_bytes_read, imp.stats.gemma_bytes_read = jina.js.bytes_read, gemma.js.bytes_read

	if cold_span_store_finalize(&cold) != .Ok do return a008_import_fail(imp, .Cold_Store_Failure, "cold finalize")
	imp.stats.cold_bytes, imp.stats.cold_chunks = cold.total_bytes, cold.chunk_count
	cold_span_store_close(&cold)
	cold_open = false
	if !a007_move_replace(cold_building, imp.cold_final_path) do return a008_import_fail(imp, .Publish_Failure, "cold publish")
	size, size_ok := a008_file_size(imp.cold_final_path)
	if !size_ok do return a008_import_fail(imp, .Publish_Failure, "cold size")
	imp.stats.cold_file_bytes = size

	index, gstatus := a008_graph_finalize(&imp.builder)
	if gstatus != .Ok do return a008_import_fail(imp, .Graph_Failure, "graph finalize")
	imp.index, imp.index_ready = index, true
	imp.spans_light = make([]Graptor_H0_Span, len(imp.builder.rows), allocator)
	if imp.spans_light == nil do return a008_import_fail(imp, .Allocation_Failure, "span views")
	for r, row in imp.builder.rows {
		imp.spans_light[row] = Graptor_H0_Span{span_id = imp.builder.span_ids[row], doc_id = imp.builder.doc_ids[r.doc_index],
			start_byte = r.start_byte, numeric_id = r.numeric_id, parent_numeric_id = r.parent_numeric_id}
	}
	crosswalk, cw_status := a006_crosswalk_build(imp.spans_light, &imp.index, allocator)
	if cw_status != .Ok do return a008_import_fail(imp, .Crosswalk_Failure, "crosswalk")
	imp.crosswalk = crosswalk
	imp.stats.identifier_arena_bytes = imp.builder.arena.bytes+imp.query_arena.bytes
	imp.stats.identifier_arena_reserved = imp.builder.arena.reserved+imp.query_arena.reserved
	return true
}
