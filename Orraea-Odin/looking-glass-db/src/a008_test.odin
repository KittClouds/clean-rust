package looking_glass_db

import "core:encoding/json"
import "core:fmt"
import "core:os"
import "core:sys/windows"
import "core:testing"
import ph "../../pharos-substrate/src"

A008_TEST_DIR :: "G:/looking-glass-db-a008-target"

@(private="file")
a008_test_mkdir :: proc(path: string) {
	wide: [1024]u16
	w := windows.utf8_to_wstring_buf(wide[:], path)
	if w != nil do _ = windows.CreateDirectoryW(w, nil)
}

@(private="file")
a008_test_write :: proc(path: string, bytes: []u8) -> bool {
	_ = os.remove(path)
	wide: [1024]u16
	w := windows.utf8_to_wstring_buf(wide[:], path)
	if w == nil do return false
	h := windows.CreateFileW(w, windows.GENERIC_WRITE, 0, nil, windows.CREATE_ALWAYS, windows.FILE_ATTRIBUTE_NORMAL, nil)
	if h == nil || h == windows.INVALID_HANDLE_VALUE do return false
	defer windows.CloseHandle(h)
	at := 0
	for at < len(bytes) {
		wrote: windows.DWORD
		if !windows.WriteFile(h, raw_data(bytes[at:]), windows.DWORD(len(bytes)-at), &wrote, nil) || wrote == 0 do return false
		at += int(wrote)
	}
	return true
}

// Rewrites the LGCS01 header and footer version fields (with valid digests),
// simulating a file that claims another format.
@(private="file")
a008_relabel_lgcs :: proc(path: string, version: u32) -> bool {
	bytes, err := os.read_entire_file(path, context.temp_allocator)
	if err != nil || len(bytes) < LGCS_HEADER_BYTES+LGCS_FOOTER_BYTES do return false
	defer delete(bytes, context.temp_allocator)
	cold_put_u32(bytes, 8, version)
	d := ph.blake3_hash(bytes[:32]); copy(bytes[32:64], d[:])
	f := len(bytes)-LGCS_FOOTER_BYTES
	cold_put_u32(bytes, f+8, version)
	fd := ph.blake3_hash(bytes[f:f+56]); copy(bytes[f+56:f+64], fd[:8])
	return a008_test_write(path, bytes)
}

@(test)
a008_lgcs_v2_packs_spans_densely_and_straddles_chunks :: proc(t: ^testing.T) {
	path := A008_TEST_DIR+"/a008-test-packed.lgcs01"
	texts := [4]string{"alpha copper flask", "é-beta valve", "gamma: a much longer piece of text that spans chunks", "δ"}
	w, ws := cold_span_store_create(path, 16, 64)
	if ws != .Ok { testing.expect(t, false, "v2 writer opens"); return }
	coords: [4]Cold_Span_Coord
	total := 0
	for text, i in texts {
		c, s := cold_span_store_append(&w, transmute([]u8)text)
		testing.expect(t, s == .Ok, "packed append")
		coords[i] = c
		total += len(text)
	}
	fs := cold_span_store_finalize(&w)
	testing.expect(t, fs == .Ok && w.format_version == LGCS_FORMAT_V2_PACKED, "packed finalize")
	cold_span_store_close(&w)
	testing.expect(t, coords[1].start_chunk == 1 && coords[1].chunk_offset == 2, "second span begins mid-chunk right after the first")
	expected_chunks := (total+15)/16
	size, _ := a008_file_size(path)
	testing.expect(t, size == u64(LGCS_HEADER_BYTES+expected_chunks*16+expected_chunks*LGCS_INDEX_ENTRY_BYTES+LGCS_FOOTER_BYTES), "dense layout: no per-span chunk padding")
	r, rs := cold_span_store_open(path, 16)
	if rs != .Ok { testing.expect(t, false, "v2 reader opens"); return }
	defer cold_span_store_close(&r)
	testing.expect(t, r.format_version == LGCS_FORMAT_V2_PACKED && int(r.chunk_count) == expected_chunks, "reader sees format 2")
	out: [128]u8
	for text, i in texts {
		n, s := cold_span_read_verified(&r, coords[i], 0, coords[i].byte_len, out[:])
		testing.expect(t, s == .Ok && string(out[:n]) == text, "every packed span round-trips through one-slot LRU")
	}
	testing.expect(t, r.evictions > 0 && r.lru_peak_bytes <= r.lru_cap_bytes, "bounded LRU evicts")
	_ = os.remove(path)
}

@(test)
a008_lgcs_version_gate_reads_v1_and_refuses_unknown_or_malformed :: proc(t: ^testing.T) {
	path := A008_TEST_DIR+"/a008-test-version.lgcs01"
	w, ws := cold_span_store_create(path, 16, 64, context.allocator, LGCS_FORMAT_V1_CHUNK_ALIGNED)
	if ws != .Ok { testing.expect(t, false, "v1 writer opens"); return }
	a, _ := cold_span_store_append(&w, transmute([]u8)string("short one"))
	b, _ := cold_span_store_append(&w, transmute([]u8)string("a second span longer than one chunk"))
	_ = cold_span_store_finalize(&w)
	cold_span_store_close(&w)
	testing.expect(t, a.start_chunk == 0 && b.start_chunk == 1 && b.chunk_offset == 0, "format 1 keeps chunk-aligned starts")
	r, rs := cold_span_store_open(path, 64)
	out: [128]u8
	if rs == .Ok {
		n, s := cold_span_read_verified(&r, b, 0, b.byte_len, out[:])
		testing.expect(t, r.format_version == LGCS_FORMAT_V1_CHUNK_ALIGNED && s == .Ok && string(out[:n]) == "a second span longer than one chunk", "format 1 files are read correctly by the A008 reader")
		cold_span_store_close(&r)
	} else {
		testing.expect(t, false, "format 1 opens")
	}
	testing.expect(t, a008_relabel_lgcs(path, 2), "relabel v1 as v2")
	_, bad_dense := cold_span_store_open(path, 64)
	testing.expect(t, bad_dense == .Bad_Header, "a short non-final chunk is not accepted as a packed stream")
	testing.expect(t, a008_relabel_lgcs(path, 3), "relabel as unknown version")
	_, unknown := cold_span_store_open(path, 64)
	testing.expect(t, unknown == .Bad_Header, "unknown format versions fail closed")
	_ = os.remove(path)
}

@(test)
a008_json_stream_decodes_escapes_and_skips_nested_values :: proc(t: ^testing.T) {
	path := A008_TEST_DIR+"/a008-test-meta.json"
	doc := `{"adj":[[1,[2,3]],[4,[]]],"x":{"a":"]}","b":[true,false,null,-1.5e3]},"queries":[{"id":"Q1","text":"Find \"Copper\" \u00b7 now","is_abstention_probe":false,"regime":"r","relevant_span_ids":["s2"]},{"id":"Q2","text":"none","is_abstention_probe":true,"relevant_span_ids":[]}],"dataset":"t","dim":768,"model_id":"m","spans":[` +
		`{"category":"c","doc_id":"d1","heading_level":1,"heading_path":"Root","namespace":"n","numeric_id":1,"parent_numeric_id":null,"prev_sibling_numeric_id":null,"span_id":"s1","start_byte":0,"text":"Line\none \ud83d\ude00 caf\u00e9 \\ \/ tab\t"},` +
		`{"doc_id":"d1","heading_path":"Root > Child","numeric_id":2,"parent_numeric_id":1,"span_id":"s2","start_byte":40,"text":"Copper Flask"}]}`
	testing.expect(t, a008_test_write(path, transmute([]u8)doc), "write fixture")
	parsed, perr := json.parse(transmute([]u8)doc, parse_integers = true)
	defer json.destroy_value(parsed)
	testing.expect(t, perr == .None, "core json parses the fixture")
	r: A008_Meta_Reader
	defer a008_meta_close(&r)
	if !a008_meta_open(&r, path, true, context.allocator) { testing.expect(t, false, "stream reader reaches spans"); return }
	f: A008_Span_Fields
	a008_span_fields_init(&f, context.allocator)
	defer a008_span_fields_destroy(&f)
	root := parsed.(json.Object)
	spans := root["spans"].(json.Array)
	count := 0
	for {
		got, ok := a008_meta_next_span(&r, &f)
		testing.expect(t, ok, "span parse")
		if !ok || !got do break
		ref := spans[count].(json.Object)
		text, _ := a006_json_string(ref, "text")
		heading, _ := a006_json_string(ref, "heading_path")
		testing.expect(t, string(f.text[:]) == text && string(f.heading_path[:]) == heading, "streamed strings equal core json decoding")
		count += 1
	}
	testing.expect(t, count == 2 && a008_meta_finish(&r), "both spans and the trailer are consumed")
	testing.expect(t, r.dim == 768 && len(r.queries) == 2 && r.queries[0].text == "Find \"Copper\" \u00b7 now" && len(r.queries[0].relevant_span_ids) == 1 && r.queries[1].is_abstention_probe, "queries are kept with ids and labels")
	bad := `{"spans":[{"span_id":"s","doc_id":"d","text":"\ud800x","heading_path":"","numeric_id":1,"parent_numeric_id":null,"start_byte":0}]}`
	bad_path := A008_TEST_DIR+"/a008-test-meta-bad.json"
	testing.expect(t, a008_test_write(bad_path, transmute([]u8)bad), "write bad fixture")
	br: A008_Meta_Reader
	defer a008_meta_close(&br)
	if a008_meta_open(&br, bad_path, false, context.allocator) {
		_, ok := a008_meta_next_span(&br, &f)
		testing.expect(t, !ok, "a lone surrogate fails closed")
	}
	_ = os.remove(path); _ = os.remove(bad_path)
}

@(test)
a008_incremental_graph_matches_batch_builder :: proc(t: ^testing.T) {
	spans := [6]Graptor_H0_Span{
		{span_id = "a1", doc_id = "docA", text = "Copper Flask meets Valve.", numeric_id = 1, heading_path = "A"},
		{span_id = "a2", doc_id = "docA", text = "The Valve cools Copper again, Copper.", numeric_id = 2, parent_numeric_id = 1, heading_path = "A > B"},
		{span_id = "b1", doc_id = "docB", text = "Valve and Kettle", numeric_id = 1, heading_path = "Other"},
		{span_id = "b2", doc_id = "docB", text = "lowercase only", numeric_id = 7, parent_numeric_id = 3, heading_path = "Other"},
		{span_id = "a3", doc_id = "docA", text = "Kettle Flask", numeric_id = 3, parent_numeric_id = 2, heading_path = "A"},
		{span_id = "a4", doc_id = "docA", text = "", numeric_id = 4, parent_numeric_id = 4, heading_path = "A"},
	}
	batch, bs := graptor_build_index(spans[:])
	defer graptor_index_destroy(&batch)
	b: A008_Graph_Builder
	a008_graph_builder_init(&b, 8, context.allocator)
	defer a008_graph_builder_destroy(&b)
	for s in spans {
		st := a008_graph_add_span(&b, transmute([]u8)s.span_id, transmute([]u8)s.doc_id, transmute([]u8)s.text, transmute([]u8)s.heading_path, s.numeric_id, s.parent_numeric_id, u64(s.start_byte))
		testing.expect(t, st == .Ok, "incremental row")
	}
	inc, is := a008_graph_finalize(&b)
	defer graptor_index_destroy(&inc)
	testing.expect(t, bs == .Ok && is == .Ok, "both builders succeed")
	testing.expect(t, len(batch.nodes) == len(inc.nodes) && len(batch.edges) == len(inc.edges), "node and edge counts match")
	testing.expect(t, batch.span_edge_count == inc.span_edge_count && batch.entity_nodes == inc.entity_nodes && batch.parent_links == inc.parent_links &&
		batch.sequential_links == inc.sequential_links && batch.cross_chapter_links == inc.cross_chapter_links, "graph counters match")
	nodes_equal := len(batch.nodes) == len(inc.nodes)
	if nodes_equal {
		for n, i in batch.nodes {
			m := inc.nodes[i]
			if n.id != m.id || n.span_row != m.span_row || n.doc_hash != m.doc_hash || n.parent_id != m.parent_id || n.start_byte != m.start_byte ||
				n.end_byte != m.end_byte || n.kind != m.kind || n.entity_label != m.entity_label { nodes_equal = false }
		}
	}
	edges_equal := len(batch.edges) == len(inc.edges)
	if edges_equal { for e, i in batch.edges { if e != inc.edges[i] do edges_equal = false } }
	testing.expect(t, nodes_equal && edges_equal, "incremental graph is identical to graptor_build_index, edge order included")
	dup := a008_graph_add_span(&b, transmute([]u8)string("a1"), transmute([]u8)string("docA"), nil, nil, 9, 0, 0)
	testing.expect(t, dup == .Duplicate_Span, "duplicate span identity fails closed")
}

@(test)
a008_stream_import_twins_cold_store_and_rejects_divergent_twin :: proc(t: ^testing.T) {
	dir := A008_TEST_DIR+"/a008-test-import"
	a008_test_mkdir(dir)
	jina_path := fmt.tprintf("%s/jina.json", dir)
	gemma_path := fmt.tprintf("%s/gemma.json", dir)
	bad_path := fmt.tprintf("%s/gemma-bad.json", dir)
	head := `{"queries":[{"id":"Q","text":"Copper?","is_abstention_probe":false,"relevant_span_ids":["s2"]}],"dim":768,"model_id":"m","spans":[`
	body := `{"span_id":"s1","doc_id":"d","heading_path":"H","numeric_id":1,"parent_numeric_id":null,"start_byte":0,"text":"Copper Flask cools beside Valve."},` +
		`{"span_id":"s2","doc_id":"d","heading_path":"H > I","numeric_id":2,"parent_numeric_id":1,"start_byte":33,"text":"Copper Flask cools beside Valve."},` +
		`{"span_id":"s3","doc_id":"e","heading_path":"J","numeric_id":1,"parent_numeric_id":null,"start_byte":0,"text":"Kettle \u00e9clair"}]}`
	jina := fmt.tprintf("%s%s", head, body)
	testing.expect(t, a008_test_write(jina_path, transmute([]u8)jina) && a008_test_write(gemma_path, transmute([]u8)jina), "write twins")
	opts := A008_Import_Options{jina_meta_path = jina_path, gemma_meta_path = gemma_path, output_dir = dir, expected_spans = 3, expected_queries = 1}
	imp := new(A008_Import)
	defer { a008_import_destroy(imp); free(imp) }
	ok := a008_import_stream(imp, opts)
	testing.expect(t, ok && imp.stats.spans == 3 && len(imp.content_store.contents) == 2 && imp.content_ids[0] == imp.content_ids[1], "byte-identical spans dedup to one content row")
	if ok {
		cold, cs := cold_span_store_open(imp.cold_final_path, 64*1024)
		testing.expect(t, cs == .Ok && cold.format_version == LGCS_FORMAT_V2_PACKED && cold.chunk_count == 1, "two contents share one packed chunk")
		if cs == .Ok {
			buf: [128]u8
			for &entry in imp.content_store.contents {
				n, rok := a008_read_content(&cold, &entry, buf[:])
				testing.expect(t, rok && ph.blake3_hash(buf[:n]) == entry.content_blake3, "cold bytes match the content digest")
			}
			cold_span_store_close(&cold)
		}
		testing.expect(t, imp.crosswalk != nil && len(imp.crosswalk) == 9 && len(imp.queries) == 1, "crosswalk and queries survive without span text")
	}
	divergent := fmt.tprintf("%s%s", head, body)
	bytes := transmute([]u8)divergent
	for i in 0..<len(bytes)-6 { if string(bytes[i:i+6]) == "Kettle" { bytes[i] = 'k'; break } }
	testing.expect(t, a008_test_write(bad_path, bytes), "write divergent twin")
	opts.gemma_meta_path = bad_path
	imp2 := new(A008_Import)
	defer { a008_import_destroy(imp2); free(imp2) }
	ok2 := a008_import_stream(imp2, opts)
	testing.expect(t, !ok2 && imp2.status == .Twin_Mismatch, "divergent metadata twins fail closed")
	_ = os.remove(jina_path); _ = os.remove(gemma_path); _ = os.remove(bad_path)
	_ = os.remove(fmt.tprintf("%s/spans.lgcs01", dir)); _ = os.remove(fmt.tprintf("%s/spans.lgcs01.building", dir))
}
