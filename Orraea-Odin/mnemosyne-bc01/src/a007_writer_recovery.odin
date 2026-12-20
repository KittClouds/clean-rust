package mnemosyne_bc01

import "core:fmt"
import "core:os"

A007_MAX_ACTIVE_RECORDS :: 4096

@(private)
a007_wal_path :: proc(directory: string, gen_index: u32) -> string { return fmt.tprintf("%s\\gen_%04d.wal",directory,gen_index) }

@(private)
a007_tmp_seal_path :: proc(directory: string, gen_index: u32) -> string { return fmt.tprintf("%s\\gen_%04d.cold_H.bin.tmp",directory,gen_index) }

@(private)
a007_chunk_summaries_from_image :: proc(image: []u8, gen_index: u32, first_seq: u64, dst: []A007_Chunk_Meta) -> (count: int, status: A007_Paged_Error) {
	if len(image)<FILE_HEADER_BYTES+ENVELOPE_BYTES || a006_get_u32(image,8)!=A006_V2_WIRE_VERSION do return 0,.Header_Invalid
	chunk_count:=int(a006_get_u32(image,24));index_offset:=int(a006_get_u64(image,32))
	if chunk_count>len(dst) || index_offset>len(image) || index_offset<FILE_HEADER_BYTES+ENVELOPE_BYTES do return 0,.Capacity
	pos:=FILE_HEADER_BYTES+ENVELOPE_BYTES
	seen:u64=0
	for ci in 0..<chunk_count {
		if pos+CHUNK_HEADER_BYTES>index_offset do return 0,.Chunk_Header
		h:=image[pos:pos+CHUNK_HEADER_BYTES]
		plen:=int(a006_get_u32(h,16));rc:=a006_get_u32(h,12)
		if plen<=0 || pos+CHUNK_HEADER_BYTES+plen>index_offset do return 0,.Chunk_Header
		c:=&dst[ci]
		c.gen_index=gen_index;c.chunk_index=u32(ci);c.first_seq=first_seq+seen;c.record_count=rc;c.payload_len=u32(plen);c.offset=u64(pos);copy(c.digest[:],h[24:56])
		payload:=image[pos+CHUNK_HEADER_BYTES:pos+CHUNK_HEADER_BYTES+plen]
		at:=0;actual:u32=0
		for at<len(payload) {
			r,n,s:=a006_v2_decode_record(payload[at:])
			if s!=.Ok || n<=0 || at+n>len(payload) do return 0,.Record_Invalid
			if r.seq!=c.first_seq+u64(actual) do return 0,.Record_Sequence
			c.cluster_bloom |= a007_cluster_bit(r.stratum_id,r.cluster_id)
			actual+=1;at+=n
		}
		if actual!=rc do return 0,.Record_Invalid
		seen+=u64(rc);count+=1;pos+=CHUNK_HEADER_BYTES+plen
	}
	if pos!=index_offset || seen!=u64(a006_get_u32(image,20)) do return 0,.Index_Invalid
	return count,.None
}

@(private)
a007_record_in_cluster_chunk :: proc(reader: ^A007_Paged_Reader, gen_index:u32, seq:u64, stratum,cluster:u16) -> (record:A006_V2_Record, found:bool, status:A007_Paged_Error) {
	if gen_index>=reader.gen_count do return {},false,.Invalid_Input
	g:=reader.gens[int(gen_index)]
	if seq<g.first_seq || seq>=g.first_seq+u64(g.record_count) do return {},false,.None
	for ci in 0..<int(g.chunk_count) {
		entry:=&reader.chunks[int(g.chunk_start)+ci]
		if seq<entry.first_seq || seq>=entry.first_seq+u64(entry.record_count) do continue
		payload,s:=a007_paged_read_chunk(reader,gen_index,u32(ci))
		if s!=.None do return {},false,s
		at:=0
		for at<len(payload) {
			r,n,rs:=a006_v2_decode_record(payload[at:])
			if rs!=.Ok || n<=0 do return {},false,.Record_Invalid
			if r.seq==seq {return r,r.stratum_id==stratum && r.cluster_id==cluster,.None}
			at+=n
		}
		return {},false,.Record_Invalid
	}
	return {},false,.None
}

@(private)
a007_publish_generation_manifest :: proc(directory:string, reader:^A007_Paged_Reader, added:A007_Gen_Meta, added_chunks:[]A007_Chunk_Meta) -> A007_Paged_Error {
	if reader==nil || int(added.chunk_start)!=int(reader.chunk_count) || int(added.chunk_count)!=len(added_chunks) || reader.gen_count>=A007_MAX_GENERATIONS || int(reader.chunk_count)+len(added_chunks)>A007_MAX_CHUNKS do return .Capacity
	gens:=make([]A007_Gen_Meta,int(reader.gen_count)+1,context.allocator)
	chunks:=make([]A007_Chunk_Meta,int(reader.chunk_count)+len(added_chunks),context.allocator)
	if len(gens)!=int(reader.gen_count)+1 || len(chunks)!=int(reader.chunk_count)+len(added_chunks) {delete(gens);delete(chunks);return .Capacity}
	copy(gens,reader.gens);copy(chunks,reader.chunks);copy(chunks[int(reader.chunk_count):],added_chunks)
	gens[int(reader.gen_count)]=added
	manifest,status:=a007_manifest_build(gens,chunks,reader.next_seq+u64(added.record_count),context.allocator)
	delete(gens);delete(chunks)
	if status!=.None do return status
	defer delete(manifest)
	tmp:=fmt.tprintf("%s\\MANIFEST.active.tmp",directory)
	if !write_file_sync(tmp,manifest) do return .Io_Read
	if !rename_write_through(tmp,a007_manifest_path(directory),true) do return .Io_Read
	return .None
}

// Append one validated MWAL frame to the current unsealed generation.
a007_append_record :: proc(directory:string, record:A006_V2_Record, sync:=true) -> A007_Paged_Error {
	r:=record
	reader:A007_Paged_Reader
	if s:=a007_paged_open(&reader,directory,0);s!=.None do return s
	defer a007_paged_close(&reader)
	if reader.gen_count>=A007_MAX_GENERATIONS || r.seq<reader.next_seq do return .Invalid_Input
	gen_index:=reader.gen_count
	wal:=a007_wal_path(directory,gen_index)
	wal_bytes:[]u8
	if os.exists(wal) {
		data,err:=os.read_entire_file(wal,context.allocator)
		if err!=nil do return .Io_Read
		wal_bytes=data
		defer delete(wal_bytes)
	}
	scan:=a006_v2_wal_scan(wal_bytes,u64(gen_index)+1,reader.next_seq)
	if scan.status==.Wal_Midstream_Corruption do return .Wal_Midstream_Corruption
	if scan.status!=.Ok do return .Wal_Torn_Tail
	if r.seq!=reader.next_seq+u64(scan.record_count) || a006_record_validate(&r)!=.Ok do return .Invalid_Input
	if r.kind==A006_V2_KIND_RETRACTION {
		target:=a006_get_u64(r.body[:],0)
		if target>=r.seq do return .Invalid_Input
		found:=false
		active_records:=make([]A006_V2_Record,int(scan.record_count),context.allocator)
		defer delete(active_records)
		if scan.record_count>0 {
			count,ws:=a006_v2_wal_decode_records(wal_bytes,active_records,u64(gen_index)+1,reader.next_seq)
			if ws!=.Ok || count!=scan.record_count do return .Wal_Midstream_Corruption
			for prior in active_records {if prior.seq==target && prior.stratum_id==r.stratum_id && prior.cluster_id==r.cluster_id && (prior.kind==A006_V2_KIND_HMM || prior.kind==A006_V2_KIND_CURVATURE) {found=true}}
		}
		if !found && target<reader.next_seq {
			for gi:=int(reader.gen_count)-1;gi>=0;gi-=1 {
				prior,ok,s:=a007_record_in_cluster_chunk(&reader,u32(gi),target,r.stratum_id,r.cluster_id)
				if s!=.None do return s
				if ok {found=prior.kind==A006_V2_KIND_HMM || prior.kind==A006_V2_KIND_CURVATURE;break}
			}
		}
		if !found do return .Invalid_Input
	}
	frame:[A006_V2_WAL_HEADER_BYTES+A006_V2_MAX_RECORD_BYTES+A006_V2_WAL_TRAILER_BYTES]u8
	n,ws:=a006_v2_wal_encode(frame[:],u64(gen_index)+1,&r)
	if ws!=.Ok || !wal_append_bytes(wal,frame[:n],sync) do return .Io_Read
	return .None
}

// Seal an exact active WAL prefix. The cold generation is immutable; the
// manifest rename is the commit point and any orphan seal remains recoverable.
a007_seal_active_generation :: proc(directory:string, payload_cap:u32=4096) -> A007_Paged_Error {
	reader:A007_Paged_Reader
	if s:=a007_paged_open(&reader,directory,0);s!=.None do return s
	defer a007_paged_close(&reader)
	if reader.gen_count>=A007_MAX_GENERATIONS || payload_cap<1024 || payload_cap>4096 do return .Capacity
	gen_index:=reader.gen_count
	wal:=a007_wal_path(directory,gen_index)
	if !os.exists(wal) do return .Wal_Torn_Tail
	wal_bytes,err:=os.read_entire_file(wal,context.allocator)
	if err!=nil do return .Io_Read
	defer delete(wal_bytes)
	scan:=a006_v2_wal_scan(wal_bytes,u64(gen_index)+1,reader.next_seq)
	if scan.status==.Wal_Midstream_Corruption do return .Wal_Midstream_Corruption
	if scan.status!=.Ok || scan.record_count==0 || scan.record_count>A007_MAX_ACTIVE_RECORDS do return .Wal_Torn_Tail
	records:=make([]A006_V2_Record,int(scan.record_count),context.allocator)
	defer delete(records)
	decoded,decode_status:=a006_v2_wal_decode_records(wal_bytes,records,u64(gen_index)+1,reader.next_seq)
	if decode_status!=.Ok || decoded!=scan.record_count do return .Wal_Midstream_Corruption
	parent_digest:=reader.gens[int(reader.gen_count)-1]._envelope_digest
	parent_id:=reader.gens[int(reader.gen_count)-1].gen_id
	zero:[32]u8
	provisional:=a006_v2_build_cold_image(records,u64(gen_index)+1,parent_id,parent_digest,zero,payload_cap,context.allocator)
	if provisional.status!=.Ok {if len(provisional.bytes)>0 do delete(provisional.bytes);return .Seal_Validation}
	new_chunk_count:=int(a006_get_u32(provisional.bytes,24))
	new_chunks:=make([]A007_Chunk_Meta,new_chunk_count,context.allocator)
	if len(new_chunks)!=new_chunk_count {delete(provisional.bytes);return .Capacity}
	got,status:=a007_chunk_summaries_from_image(provisional.bytes,gen_index,reader.next_seq,new_chunks)
	if status!=.None || got!=new_chunk_count {delete(new_chunks);delete(provisional.bytes);return .Seal_Validation}
	summary:=make([]u8,new_chunk_count*A007_MANIFEST_CHUNK_BYTES,context.allocator)
	for ci in 0..<new_chunk_count {a007_encode_chunk_summary(summary[ci*A007_MANIFEST_CHUNK_BYTES:(ci+1)*A007_MANIFEST_CHUNK_BYTES],&new_chunks[ci])}
	frontier:=a007_sha256(summary)
	delete(summary);delete(provisional.bytes)
	built:=a006_v2_build_cold_image(records,u64(gen_index)+1,parent_id,parent_digest,frontier,payload_cap,context.allocator)
	if built.status!=.Ok {if len(built.bytes)>0 do delete(built.bytes);delete(new_chunks);return .Seal_Validation}
	defer delete(built.bytes);defer delete(new_chunks)
	final_path:=a007_gen_path(directory,gen_index);tmp_path:=a007_tmp_seal_path(directory,gen_index)
	if os.exists(final_path) || os.exists(tmp_path) do return .Recovery_Failed
	if !write_file_sync(tmp_path,built.bytes) do return .Io_Read
	validated:=a006_v2_validate_cold_image(built.bytes,.Revision_Capable_Crystal,parent_id,parent_digest)
	if validated.status!=.Ok || validated.record_count!=scan.record_count {delete_file_if_exists(tmp_path);return .Seal_Validation}
	if !rename_write_through(tmp_path,final_path,false) do return .Io_Read
	added:=A007_Gen_Meta{gen_id=u64(gen_index)+1,first_seq=reader.next_seq,record_count=scan.record_count,chunk_count=u32(new_chunk_count),file_bytes=u64(len(built.bytes)),chunk_start=reader.chunk_count,_envelope_digest=built.envelope.envelope_digest}
	if mstatus:=a007_publish_generation_manifest(directory,&reader,added,new_chunks);mstatus!=.None do return mstatus
	if !delete_file_if_exists(wal) do return .Io_Read
	if !write_file_sync(a007_wal_path(directory,gen_index+1),{}) do return .Io_Read
	return .None
}

@(private)
a007_adopt_orphan_seal :: proc(directory:string,reader:^A007_Paged_Reader) -> A007_Paged_Error {
	if reader==nil || reader.gen_count>=A007_MAX_GENERATIONS do return .Capacity
	gen_index:=reader.gen_count
	path:=a007_gen_path(directory,gen_index)
	if !os.exists(path) do return .None
	image,err:=os.read_entire_file(path,context.allocator)
	if err!=nil do return .Io_Read
	defer delete(image)
	parent:=reader.gens[int(reader.gen_count)-1]
	validation:=a006_v2_validate_cold_image(image,.Revision_Capable_Crystal,parent.gen_id,parent._envelope_digest)
	if validation.status!=.Ok || validation.gen_id!=u64(gen_index)+1 do return .Seal_Validation
	record_count:=int(validation.record_count)
	records:=make([]A006_V2_Record,record_count,context.allocator)
	if len(records)!=record_count {delete(records);return .Capacity}
	defer delete(records)
	decoded,decode_status:=a006_v2_decode_records(image,records,.Revision_Capable_Crystal,parent.gen_id,parent._envelope_digest)
	if decode_status!=.Ok || int(decoded)!=record_count do return .Seal_Validation
	for i in 0..<record_count {if records[i].seq!=reader.next_seq+u64(i) do return .Record_Sequence}
	chunk_count:=int(validation.chunk_count)
	new_chunks:=make([]A007_Chunk_Meta,chunk_count,context.allocator)
	if len(new_chunks)!=chunk_count {delete(new_chunks);return .Capacity}
	defer delete(new_chunks)
	got,status:=a007_chunk_summaries_from_image(image,gen_index,reader.next_seq,new_chunks)
	if status!=.None || got!=chunk_count do return .Seal_Validation
	summary:=make([]u8,chunk_count*A007_MANIFEST_CHUNK_BYTES,context.allocator)
	for i in 0..<chunk_count {a007_encode_chunk_summary(summary[i*A007_MANIFEST_CHUNK_BYTES:(i+1)*A007_MANIFEST_CHUNK_BYTES],&new_chunks[i])}
	frontier:=a007_sha256(summary);delete(summary)
	if !a007_digest_equal(frontier[:],validation.envelope.frontier_summary_digest[:]) do return .Manifest_Digest_Mismatch
	added:=A007_Gen_Meta{gen_id=validation.gen_id,first_seq=reader.next_seq,record_count=validation.record_count,chunk_count=u32(chunk_count),file_bytes=u64(len(image)),chunk_start=reader.chunk_count,_envelope_digest=validation.envelope.envelope_digest}
	if publish_status:=a007_publish_generation_manifest(directory,reader,added,new_chunks);publish_status!=.None do return publish_status
	_ = delete_file_if_exists(a007_wal_path(directory,gen_index))
	if !os.exists(a007_wal_path(directory,gen_index+1)) && !write_file_sync(a007_wal_path(directory,gen_index+1),{}) do return .Io_Read
	return .None
}

// Recovery validates MANIFEST.active first and never promotes a temporary
// manifest over a corrupt active one. It reclaims orphan temps, adopts a
// fully verified post-rename seal, and repairs only a torn WAL tail when asked.
a007_recover :: proc(directory:string,truncate_torn_tail:bool) -> A007_Paged_Error {
	reader:A007_Paged_Reader
	if s:=a007_paged_open(&reader,directory,0);s!=.None do return s
	defer a007_paged_close(&reader)
	if !delete_file_if_exists(a007_tmp_seal_path(directory,reader.gen_count)) do return .Recovery_Failed
	manifest_tmp:=fmt.tprintf("%s\\MANIFEST.active.tmp",directory)
	if !delete_file_if_exists(manifest_tmp) do return .Recovery_Failed
	if s:=a007_adopt_orphan_seal(directory,&reader);s!=.None do return s
	// Adoption may have advanced the generation, so reopen the canonical manifest.
	a007_paged_close(&reader)
	if s:=a007_paged_open(&reader,directory,0);s!=.None do return s
	for gi in 0..<reader.gen_count {
		stale:=a007_wal_path(directory,gi)
		if os.exists(stale) && !delete_file_if_exists(stale) do return .Recovery_Failed
	}
	active:=a007_wal_path(directory,reader.gen_count)
	if !os.exists(active) {if !write_file_sync(active,{}) do return .Io_Read;return .None}
	bytes,err:=os.read_entire_file(active,context.allocator)
	if err!=nil do return .Io_Read
	defer delete(bytes)
	scan:=a006_v2_wal_scan(bytes,u64(reader.gen_count)+1,reader.next_seq)
	if scan.status==.Wal_Midstream_Corruption do return .Wal_Midstream_Corruption
	if scan.status==.Wal_Torn_Tail {
		if !truncate_torn_tail do return .Wal_Torn_Tail
		if !wal_truncate_file(active,scan.valid_bytes) || !wal_flush_file(active) do return .Recovery_Failed
	}
	return .None
}

