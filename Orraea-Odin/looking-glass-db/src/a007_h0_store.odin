package looking_glass_db

import "core:fmt"
import "core:sys/windows"
import ph "../../pharos-substrate/src"

A007_H0_OUTPUT_DIR :: "G:/looking-glass-db-a007-target/a007-h0"
A007_CONTENT_EDGE_BYTES :: 24
A007_GRAPH_EDGE_BYTES :: 16
A007_CROSSWALK_BYTES :: 24

A007_H0_Store_Status :: enum u8 {
	Ok,
	Invalid_Input,
	Allocation_Failure,
	Dedup_Failure,
	Cold_Store_Failure,
	Wal_Failure,
	Snapshot_Failure,
	Vector_Dedup_Mismatch,
	Publish_Failure,
}

A007_H0_Store_Result :: struct {
	status: A007_H0_Store_Status,
	bindings: u32,
	unique_contents: u32,
	content_edges: u32,
	context_edges: u32,
	vector_rows: u32,
	crosswalk_rows: u32,
	cold_bytes: u64,
	cold_chunks: u32,
	snapshot_bytes: u64,
	wal_frames_compacted: u64,
	wal_next_sequence: u64,
	warm_reopen_sections: u32,
	warm_reopen_bytes: u64,
	all_duplicate_vectors_identical: bool,
	warm_reopen_bitwise_parity: bool,
	no_hot_text_after_return: bool,
}

A007_Content_Edge :: struct { entity_hash: u64, content_id: u32, relation_kind: u32, weight: f32 }

@(private)
a007_put_u32 :: #force_inline proc(dst: []u8, at: int, value: u32) { for i in 0..<4 do dst[at+i] = u8(value >> (8*u32(i))) }
@(private)
a007_put_u64 :: #force_inline proc(dst: []u8, at: int, value: u64) { for i in 0..<8 do dst[at+i] = u8(value >> (8*u64(i))) }
@(private)
a007_entity_hash :: proc(text: string) -> u64 {
	digest := ph.blake3_hash(transmute([]u8)text)
	value: u64
	for i in 0..<8 do value |= u64(digest[i]) << (8*u64(i))
	return value
}

@(private)
a007_move_replace :: proc(from_path, to_path: string) -> bool {
	from_wide: [2048]u16
	to_wide: [2048]u16
	from := windows.utf8_to_wstring_buf(from_wide[:], from_path)
	to := windows.utf8_to_wstring_buf(to_wide[:], to_path)
	return from != nil && to != nil && bool(windows.MoveFileExW(from, to, windows.MOVEFILE_REPLACE_EXISTING|windows.MOVEFILE_WRITE_THROUGH))
}

@(private)
a007_serialize_bindings :: proc(rows: []Doc_Binding_Row, alloc := context.temp_allocator) -> []u8 {
	out := make([]u8, len(rows)*56, alloc)
	if out == nil do return nil
	for row, i in rows {
		at := i*56
		a007_put_u64(out,at,row.path_id);a007_put_u32(out,at+8,row.scope_id);a007_put_u32(out,at+12,row.content_id)
		a007_put_u64(out,at+16,row.acl_mask);a007_put_u64(out,at+24,row.born_clock);a007_put_u64(out,at+32,row.retired_clock)
		a007_put_u64(out,at+40,row.valid_from_tick);a007_put_u64(out,at+48,row.next_change_tick)
	}
	return out
}

@(private)
a007_serialize_contents :: proc(rows: []Content_Entry, alloc := context.temp_allocator) -> []u8 {
	out := make([]u8, len(rows)*80, alloc)
	if out == nil do return nil
	for row, i in rows {
		at:=i*80
		a007_put_u32(out,at,row.content_id);a007_put_u32(out,at+4,row.ref_count);a007_put_u32(out,at+8,row.cold_start_chunk)
		a007_put_u32(out,at+12,row.cold_chunk_offset);a007_put_u64(out,at+16,row.raw_byte_len)
		a007_put_u32(out,at+24,row.canopy_node_start);a007_put_u32(out,at+28,row.canopy_node_count)
		a007_put_u32(out,at+32,row.csr_edge_start);a007_put_u32(out,at+36,row.csr_edge_count)
		a007_put_u32(out,at+40,row.vector_row_start);a007_put_u32(out,at+44,row.vector_row_count)
		digest:=row.content_blake3
		copy(out[at+48:at+80],digest[:])
	}
	return out
}

@(private)
a007_serialize_content_edges :: proc(rows: []A007_Content_Edge, alloc := context.temp_allocator) -> []u8 {
	out:=make([]u8,len(rows)*A007_CONTENT_EDGE_BYTES,alloc)
	if out==nil do return nil
	for row,i in rows { at:=i*A007_CONTENT_EDGE_BYTES;a007_put_u64(out,at,row.entity_hash);a007_put_u32(out,at+8,row.content_id);a007_put_u32(out,at+12,row.relation_kind);a007_put_u32(out,at+16,transmute(u32)row.weight) }
	return out
}

@(private)
a007_serialize_graph_edges :: proc(rows: []Graptor_Edge, alloc := context.temp_allocator) -> []u8 {
	out:=make([]u8,len(rows)*A007_GRAPH_EDGE_BYTES,alloc)
	if out==nil do return nil
	for row,i in rows { at:=i*A007_GRAPH_EDGE_BYTES;a007_put_u32(out,at,row.src);a007_put_u32(out,at+4,row.dst);a007_put_u32(out,at+8,u32(row.kind));a007_put_u32(out,at+12,transmute(u32)row.weight) }
	return out
}

@(private)
a007_serialize_crosswalk :: proc(rows: []A006_Crosswalk_Entry, bindings: []Doc_Binding_Row, content_ids, unique_vector_rows: []u32, alloc := context.temp_allocator) -> []u8 {
	if len(rows)==0 || len(bindings)!=len(content_ids) || len(content_ids)==0 || len(unique_vector_rows)!=len(content_ids) do return nil
	out:=make([]u8,len(rows)*A007_CROSSWALK_BYTES,alloc)
	if out==nil do return nil
	for row,i in rows {
		at:=i*A007_CROSSWALK_BYTES
		path_id:=bindings[int(row.graptor_node_id)].path_id
		content_id:=content_ids[int(row.graptor_node_id)]
		vector_row:=row.vector_row
		if row.space==.Bionic_Jina_Q8V_Live do vector_row=unique_vector_rows[int(row.graptor_node_id)]
		a007_put_u64(out,at,path_id);a007_put_u32(out,at+8,row.graptor_node_id);a007_put_u32(out,at+12,vector_row)
		a007_put_u32(out,at+16,u32(row.space));a007_put_u32(out,at+20,content_id)
	}
	return out
}

@(private)
a007_content_local_edges :: proc(content_id:u32,text:string,edges:^ [dynamic]A007_Content_Edge) {
	cursor:=0
	for cursor<len(text) {
		for cursor<len(text)&&!graptor_ascii_word(text[cursor]) do cursor+=1
		start:=cursor
		for cursor<len(text)&&graptor_ascii_word(text[cursor]) do cursor+=1
		if cursor-start<3||!graptor_ascii_upper(text[start]) do continue
		append(edges,A007_Content_Edge{entity_hash=a007_entity_hash(text[start:cursor]),content_id=content_id,relation_kind=u32(Graptor_Edge_Kind.Entity_Mention),weight=1})
	}
}

@(private)
a007_wal_identity_apply :: proc(frame:^LGWL_Frame,user_data:rawptr)->bool { _=frame;_=user_data;return true }

// Reopens the just-published LGDB01 file through the normal verified reader and
// compares every section with its still-live serialized source bytes. This is a
// read-only parity check: it does not rebuild the graph or content index.
a007_snapshot_reopen_parity :: proc(path:string,sections:[]LGDB_Section_Input)->(verified_sections:u32,verified_bytes:u64,ok:bool){
	if len(sections)==0 do return 0,0,false
	max_section_bytes:=0
	for section in sections do max_section_bytes=max(max_section_bytes,len(section.bytes))
	buffer:=make([]u8,max_section_bytes,context.temp_allocator)
	if buffer==nil do return 0,0,false
	defer delete(buffer,context.temp_allocator)
	for section in sections {
		n,status:=lgdb01_read_verified(path,section.section_id,buffer)
		if status!=.Ok||n!=len(section.bytes) do return verified_sections,verified_bytes,false
		for i in 0..<n do if buffer[i]!=section.bytes[i] do return verified_sections,verified_bytes,false
		verified_sections+=1
		verified_bytes+=u64(n)
	}
	return verified_sections,verified_bytes,true
}

// Builds the content-addressed persistence image from the authorized H0 spans.
// Raw text is written once per digest to LGCS01; only hashes and integer ranges
// enter the hot LGDB01 index. The caller releases its metadata-backed strings
// and embedding buffer when a006_run_h0_dev returns.
a007_persist_h0 :: proc(
	spans: []Graptor_H0_Span,
	index: ^Graptor_Index,
	crosswalk: []A006_Crosswalk_Entry,
	embedded: []f32,
	output_dir: string = A007_H0_OUTPUT_DIR,
	allocator := context.allocator,
) -> A007_H0_Store_Result {
	result:A007_H0_Store_Result
	if index==nil||len(spans)==0||len(crosswalk)!=len(spans)*3||len(embedded)<len(spans)*SEMANTIC_DIM {result.status=.Invalid_Input;return result}
	content_store:=content_dedup_store_init(allocator)
	defer content_dedup_store_destroy(&content_store)
	content_ids:=make([]u32,len(spans),allocator)
	unique_vector_rows:=make([]u32,len(spans),allocator)
	unique_vectors:=make([]f32,len(spans)*SEMANTIC_DIM,allocator)
	content_edges:=make([dynamic]A007_Content_Edge,0,512,allocator)
	defer delete(content_ids,allocator);defer delete(unique_vector_rows,allocator);defer delete(unique_vectors,allocator);defer delete(content_edges)
	if content_ids==nil||unique_vector_rows==nil||unique_vectors==nil{result.status=.Allocation_Failure;return result}
	cold_final:=fmt.tprintf("%s/spans.lgcs01",output_dir)
	cold_building:=fmt.tprintf("%s/spans.lgcs01.building",output_dir)
	cold,cs:=cold_span_store_create(cold_building,16*1024,LGCS_DEFAULT_LRU_BYTES,allocator)
	if cs!=.Ok{result.status=.Cold_Store_Failure;return result}
	cold_open:=true
	defer {if cold_open{cold_span_store_close(&cold)}}
	for span,row in spans {
		path_key:=fmt.tprintf("%s/%s",span.doc_id,span.span_id)
		raw:=transmute([]u8)span.text
		binding,content_id,is_new,bind_status:=content_dedup_bind(&content_store,path_key,0,max(u64),1,0,max(u64),raw,0,0)
		if bind_status!=.Ok||binding<0{result.status=.Dedup_Failure;return result}
		content_ids[row]=content_id
		if is_new {
			coord,append_status:=cold_span_store_append(&cold,raw)
			if append_status!=.Ok{result.status=.Cold_Store_Failure;return result}
			entry:=&content_store.contents[int(content_id)]
			entry.cold_start_chunk,entry.cold_chunk_offset=coord.start_chunk,coord.chunk_offset
			entry.canopy_node_start,entry.canopy_node_count=content_id,1
			entry.csr_edge_start=u32(len(content_edges))
			a007_content_local_edges(content_id,span.text,&content_edges)
			entry.csr_edge_count=u32(len(content_edges))-entry.csr_edge_start
			entry.vector_row_start=u32(result.vector_rows);entry.vector_row_count=1
			copy(unique_vectors[int(result.vector_rows)*SEMANTIC_DIM:(int(result.vector_rows)+1)*SEMANTIC_DIM],embedded[row*SEMANTIC_DIM:(row+1)*SEMANTIC_DIM])
			unique_vector_rows[row]=result.vector_rows
			result.vector_rows+=1
		} else {
			vector_row:=content_store.contents[int(content_id)].vector_row_start
			unique_vector_rows[row]=vector_row
			prior:=unique_vectors[int(vector_row)*SEMANTIC_DIM:(int(vector_row)+1)*SEMANTIC_DIM]
			for d in 0..<SEMANTIC_DIM{if prior[d]!=embedded[row*SEMANTIC_DIM+d]{result.status=.Vector_Dedup_Mismatch;return result}}
		}
	}
	if cold_span_store_finalize(&cold)!=.Ok{result.status=.Cold_Store_Failure;return result}
	result.cold_bytes,result.cold_chunks=cold.total_bytes,cold.chunk_count
	cold_span_store_close(&cold);cold_open=false
	if !a007_move_replace(cold_building,cold_final){result.status=.Publish_Failure;return result}
	if !a007_publish_store(&content_store,content_edges[:],index,crosswalk,content_ids,unique_vector_rows,unique_vectors,output_dir,&result,allocator) do return result
	result.no_hot_text_after_return=true
	result.status=.Ok
	return result
}

// Serializes the content-addressed image into LGDB01 sections, appends the
// import frame to LGWL01, compacts it into the snapshot, and verifies the
// reopened sections byte-for-byte. Shared by the A007 batch path and the A008
// streaming path; result.vector_rows must already be set by the caller.
a007_publish_store :: proc(
	content_store: ^Content_Dedup_Store,
	content_edges: []A007_Content_Edge,
	index: ^Graptor_Index,
	crosswalk: []A006_Crosswalk_Entry,
	content_ids, unique_vector_rows: []u32,
	unique_vectors: []f32,
	output_dir: string,
	result: ^A007_H0_Store_Result,
	allocator := context.allocator,
) -> bool {
	result.bindings=u32(len(content_store.bindings));result.unique_contents=u32(len(content_store.contents));result.content_edges=u32(len(content_edges))
	result.context_edges=u32(len(index.edges));result.crosswalk_rows=u32(len(crosswalk))
	result.all_duplicate_vectors_identical=true
	bindings_bytes:=a007_serialize_bindings(content_store.bindings[:],allocator)
	contents_bytes:=a007_serialize_contents(content_store.contents[:],allocator)
	content_edge_bytes:=a007_serialize_content_edges(content_edges,allocator)
	graph_edge_bytes:=a007_serialize_graph_edges(index.edges[:],allocator)
	crosswalk_bytes:=a007_serialize_crosswalk(crosswalk,content_store.bindings[:],content_ids,unique_vector_rows,allocator)
	node_bytes:=make([]u8,len(content_store.contents)*16,allocator)
	vector_bytes:=transmute([]u8)unique_vectors[:int(result.vector_rows)*SEMANTIC_DIM]
	defer delete(bindings_bytes,allocator);defer delete(contents_bytes,allocator);defer delete(content_edge_bytes,allocator);defer delete(graph_edge_bytes,allocator);defer delete(crosswalk_bytes,allocator);defer delete(node_bytes,allocator)
	if bindings_bytes==nil||contents_bytes==nil||content_edge_bytes==nil||graph_edge_bytes==nil||crosswalk_bytes==nil||node_bytes==nil{result.status=.Allocation_Failure;return false}
	for entry,i in content_store.contents {at:=i*16;a007_put_u32(node_bytes,at,entry.content_id);a007_put_u32(node_bytes,at+4,entry.canopy_node_count);a007_put_u64(node_bytes,at+8,entry.raw_byte_len)}
	sections:=[7]LGDB_Section_Input{
		{section_id=1,bytes=bindings_bytes},{section_id=2,bytes=contents_bytes},{section_id=3,bytes=node_bytes},
		{section_id=4,bytes=content_edge_bytes},{section_id=5,bytes=vector_bytes},{section_id=6,bytes=graph_edge_bytes},{section_id=7,bytes=crosswalk_bytes},
	}
	snapshot_path:=fmt.tprintf("%s/index.lgdb01",output_dir)
	wal_path:=fmt.tprintf("%s/delta.lgwl01",output_dir)
	wal,wal_status:=lgwl_open(wal_path,allocator)
	if wal_status!=.Ok{result.status=.Wal_Failure;return false}
	wal_payload:[24]u8
	a007_put_u32(wal_payload[:],0,result.bindings);a007_put_u32(wal_payload[:],4,result.unique_contents)
	a007_put_u64(wal_payload[:],8,result.cold_bytes);a007_put_u32(wal_payload[:],16,result.context_edges);a007_put_u32(wal_payload[:],20,result.vector_rows)
	_,append_status:=lgwl_append(&wal,1,transmute([]u8)string("h0-import"),wal_payload[:])
	if append_status!=.Ok{lgwl_close(&wal);result.status=.Wal_Failure;return false}
	result.wal_next_sequence=wal.next_sequence
	lgwl_close(&wal)
	frames,compact_status:=lgwl_compact_snapshot(wal_path,snapshot_path,sections[:],allocator)
	if compact_status!=.Ok{result.status=.Snapshot_Failure;return false}
	result.wal_frames_compacted=frames
	result.snapshot_bytes=u64(len(bindings_bytes)+len(contents_bytes)+len(node_bytes)+len(content_edge_bytes)+len(vector_bytes)+len(graph_edge_bytes)+len(crosswalk_bytes))
	result.warm_reopen_sections,result.warm_reopen_bytes,result.warm_reopen_bitwise_parity=a007_snapshot_reopen_parity(snapshot_path,sections[:])
	if !result.warm_reopen_bitwise_parity||result.warm_reopen_sections!=u32(len(sections))||result.warm_reopen_bytes!=result.snapshot_bytes{result.status=.Snapshot_Failure;return false}
	return true
}
