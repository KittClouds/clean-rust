package mnemosyne_bc01

import "core:crypto/sha2"
import "core:fmt"
import "core:mem"
import "core:os"
import "core:sys/windows"
import cbwa "../../cbwa-v2/src"

A006_STORE_MAX_RECORDS :: 4096
A006_STORE_RECORDS_PER_GEN :: 256
A006_MANIFEST_BYTES :: 88

A006_Store_Status :: enum u8 { None, Invalid_Input, Exists, Io, Record_Invalid, Retraction_Invalid, Capacity, Wire, Manifest, Generation }

A006_V2_Store :: struct {
	directory:string,
	records:[]A006_V2_Record,
	record_count:u32,
	active_start:u32,
	gen_ordinal:u32,
	next_seq:u64,
	parent_digest:[32]u8,
	last_envelope:cbwa.Sealed_Gen_Envelope,
	initialized:bool,
	allocator:mem.Allocator,
}

@(private)
a006_store_manifest_encode :: proc(gen_ordinal:u32,next_seq:u64,parent_digest:[32]u8)->(b:[A006_MANIFEST_BYTES]u8) {
	for &x in b do x=0
	magic:=[8]u8{'M','N','A','0','0','6','M','1'}
	parent_copy:=parent_digest
	copy(b[0:8],magic[:]);a006_put_u32(b[:],8,1);a006_put_u32(b[:],12,gen_ordinal);a006_put_u64(b[:],16,next_seq);copy(b[24:56],parent_copy[:])
	d:=a006_sha256(b[0:56]);copy(b[56:88],d[:]);return
}

@(private)
a006_store_frontier_digest :: proc(records:[]A006_V2_Record)->(d:[32]u8) {
	c:sha2.Context_256;sha2.init_256(&c)
	for r0 in records {
		r:=r0
		encoded:[A006_V2_MAX_RECORD_BYTES]u8
		n,s:=a006_v2_encode_record(&r,encoded[:])
		if s!=.Ok {continue}
		sha2.update(&c,encoded[:n])
	}
	sha2.final(&c,d[:]);return
}

@(private)
a006_store_gen_path :: proc(directory:string,ordinal:u32,suffix:string)->string {return fmt.tprintf("%s/gen_%04d.%s",directory,ordinal,suffix)}

@(private)
a006_store_write_manifest :: proc(directory:string,ordinal:u32,next_seq:u64,parent_digest:[32]u8)->bool {
	b:=a006_store_manifest_encode(ordinal,next_seq,parent_digest)
	tmp:=fmt.tprintf("%s/MANIFEST.active.tmp",directory);final:=fmt.tprintf("%s/MANIFEST.active",directory)
	return write_file_sync(tmp,b[:]) && rename_write_through(tmp,final,true)
}

a006_store_init :: proc(store:^A006_V2_Store,directory:string,max_records:=A006_STORE_MAX_RECORDS,allocator:=context.allocator)->A006_Store_Status {
	if store==nil || len(directory)==0 || max_records<A006_STORE_RECORDS_PER_GEN || max_records>A006_STORE_MAX_RECORDS do return .Invalid_Input
	if os.exists(directory) do return .Exists
	if os.make_directory_all(directory)!=nil do return .Io
	store^={};store.directory=directory;store.allocator=allocator
	store.records=make([]A006_V2_Record,max_records,allocator)
	if len(store.records)!=max_records {store^={};return .Capacity}
	if !a006_store_write_manifest(directory,0,0,{}) {delete(store.records,allocator);store^={};return .Io}
	store.initialized=true
	return .None
}

a006_store_destroy :: proc(store:^A006_V2_Store) {
	if store==nil do return
	if len(store.records)>0 do delete(store.records,store.allocator)
	store^={}
}

@(private)
a006_store_validate_retraction :: proc(store:^A006_V2_Store,r:^A006_V2_Record)->bool {
	if r==nil || r.kind!=A006_V2_KIND_RETRACTION do return false
	target:=a006_get_u64(r.body[:],0)
	for i:=int(store.record_count)-1;i>=0;i-=1 {
		prior:=store.records[i]
		if prior.seq!=target do continue
		return prior.seq<r.seq && prior.stratum_id==r.stratum_id && prior.cluster_id==r.cluster_id &&
			(prior.kind==A006_V2_KIND_HMM || prior.kind==A006_V2_KIND_CURVATURE)
	}
	return false
}

a006_store_append :: proc(store:^A006_V2_Store,r:A006_V2_Record,sync:=true)->A006_Store_Status {
	if store==nil || !store.initialized || store.record_count>=u32(len(store.records)) || r.seq!=store.next_seq do return .Invalid_Input
	record:=r
	if s:=a006_record_validate(&record);s!=.Ok do return .Record_Invalid
	if record.kind==A006_V2_KIND_RETRACTION && !a006_store_validate_retraction(store,&record) do return .Retraction_Invalid
	wal:=a006_store_gen_path(store.directory,store.gen_ordinal,"wal")
	frame:[A006_V2_WAL_HEADER_BYTES+A006_V2_MAX_RECORD_BYTES+A006_V2_WAL_TRAILER_BYTES]u8
	n,status:=a006_v2_wal_encode(frame[:],u64(store.gen_ordinal)+1,&record)
	if status!=.Ok || !wal_append_bytes(wal,frame[:n],sync) do return .Io
	store.records[int(store.record_count)]=record;store.record_count+=1;store.next_seq+=1
	if store.record_count-store.active_start==A006_STORE_RECORDS_PER_GEN {
		if a006_store_seal(store)!=.None do return .Generation
	}
	return .None
}

a006_store_seal :: proc(store:^A006_V2_Store)->A006_Store_Status {
	if store==nil || !store.initialized || store.record_count==store.active_start do return .Invalid_Input
	if store.gen_ordinal>=16 do return .Capacity
	start:=int(store.active_start);end:=int(store.record_count);gen_id:=u64(store.gen_ordinal)+1
	frontier:=a006_store_frontier_digest(store.records[start:end])
	build:=a006_v2_build_cold_image(store.records[start:end],gen_id,gen_id-1,store.parent_digest,frontier,4096,store.allocator)
	if build.status!=.Ok do return .Wire
	defer delete(build.bytes,store.allocator)
	tmp:=a006_store_gen_path(store.directory,store.gen_ordinal,"cold_H.bin.tmp")
	final:=a006_store_gen_path(store.directory,store.gen_ordinal,"cold_H.bin")
	if !write_file_sync(tmp,build.bytes) do return .Io
	readback,err:=os.read_entire_file(tmp,store.allocator)
	if err!=nil {delete_file_if_exists(tmp);return .Io}
	verified:=a006_v2_validate_cold_image(readback,.Revision_Capable_Crystal,gen_id-1,store.parent_digest)
	delete(readback,store.allocator)
	if verified.status!=.Ok {delete_file_if_exists(tmp);return .Wire}
	if !rename_write_through(tmp,final,false) do return .Io
	new_ordinal:=store.gen_ordinal+1
	if !a006_store_write_manifest(store.directory,new_ordinal,store.next_seq,build.envelope.envelope_digest) do return .Io
	wal:=a006_store_gen_path(store.directory,store.gen_ordinal,"wal")
	if !delete_file_if_exists(wal) do return .Io
	store.last_envelope=build.envelope;store.parent_digest=build.envelope.envelope_digest
	store.gen_ordinal=new_ordinal;store.active_start=store.record_count
	return .None
}

// Select the greatest generation boundary that has no as-of retraction from
// this continuation cluster crossing back over it.
a006_store_latest_valid_cluster_start :: proc(store:^A006_V2_Store,stratum,cluster:u16,cursor:u64)->u64 {
	if store==nil || !store.initialized do return 0
	best:=u64(0);max_boundary:=min(u64(store.gen_ordinal)*A006_STORE_RECORDS_PER_GEN,store.next_seq)
	for boundary:=u64(A006_STORE_RECORDS_PER_GEN);boundary<=max_boundary;boundary+=A006_STORE_RECORDS_PER_GEN {
		if boundary>cursor do break
		crossed:=false
		for r in store.records[:int(store.record_count)] {
			if r.seq>cursor do break
			if r.kind!=A006_V2_KIND_RETRACTION || r.stratum_id!=stratum || r.cluster_id!=cluster do continue
			body:=r.body
			if a006_get_u64(body[:],0)<boundary && r.seq>=boundary {crossed=true;break}
		}
		if !crossed do best=boundary
	}
	return best
}

@(private)
a006_store_records_equal :: #force_inline proc(a,b:A006_V2_Record)->bool {
	if a.seq!=b.seq || a.kind!=b.kind || a.flags!=b.flags || a.stratum_id!=b.stratum_id || a.cluster_id!=b.cluster_id || a.body_len!=b.body_len do return false
	for i in 0..<int(a.body_len) do if a.body[i]!=b.body[i] do return false
	return true
}

@(private)
a006_store_accept_decoded :: proc(store:^A006_V2_Store,base,count:u32,first_seq:u64)->A006_Store_Status {
	for i in 0..<int(count) {
		r:=store.records[int(base)+i]
		if r.seq!=first_seq+u64(i) do return .Generation
		if r.kind==A006_V2_KIND_RETRACTION && !a006_store_validate_retraction(store,&r) do return .Retraction_Invalid
		store.record_count+=1
	}
	return .None
}

@(private)
a006_store_load_generation :: proc(store:^A006_V2_Store,ordinal:u32,parent_digest:[32]u8,first_seq:u64,allocator:mem.Allocator)->A006_Store_Status {
	path:=a006_store_gen_path(store.directory,ordinal,"cold_H.bin")
	bytes,err:=os.read_entire_file(path,allocator)
	if err!=nil do return .Io
	base:=store.record_count
	count,ws:=a006_v2_decode_records(bytes,store.records[int(base):],.Revision_Capable_Crystal,u64(ordinal),parent_digest)
	if ws!=.Ok || count!=A006_STORE_RECORDS_PER_GEN {delete(bytes,allocator);return .Wire}
	accept:=a006_store_accept_decoded(store,base,count,first_seq)
	if accept!=.None {delete(bytes,allocator);return accept}
	e,ok:=a006_decode_envelope_v2(bytes[FILE_HEADER_BYTES:FILE_HEADER_BYTES+ENVELOPE_BYTES])
	if !ok {delete(bytes,allocator);return .Wire}
	store.last_envelope=e
	delete(bytes,allocator)
	return .None
}

@(private)
a006_store_recover_renamed_generation :: proc(store:^A006_V2_Store,ordinal:u32,sealed_seq:u64,parent_digest:[32]u8,allocator:mem.Allocator)->(found:bool,status:A006_Store_Status) {
	final:=a006_store_gen_path(store.directory,ordinal,"cold_H.bin")
	if !os.exists(final) do return false,.None
	bytes,err:=os.read_entire_file(final,allocator)
	if err!=nil do return true,.Io
	defer delete(bytes,allocator)
	decoded:=make([]A006_V2_Record,A006_STORE_RECORDS_PER_GEN,allocator);defer delete(decoded,allocator)
	count,wire_status:=a006_v2_decode_records(bytes,decoded,.Revision_Capable_Crystal,u64(ordinal),parent_digest)
	if wire_status!=.Ok || count!=A006_STORE_RECORDS_PER_GEN || u64(store.record_count)!=sealed_seq+u64(count) do return true,.Wire
	for i in 0..<int(count) {
		if !a006_store_records_equal(store.records[int(sealed_seq)+i],decoded[i]) do return true,.Generation
	}
	validated:=a006_v2_validate_cold_image(bytes,.Read_Only_Summary,u64(ordinal),parent_digest)
	if validated.status!=.Ok do return true,.Wire
	if !a006_store_write_manifest(store.directory,ordinal+1,sealed_seq+u64(count),validated.envelope.envelope_digest) do return true,.Io
	wal:=a006_store_gen_path(store.directory,ordinal,"wal")
	if !delete_file_if_exists(wal) do return true,.Io
	store.gen_ordinal=ordinal+1;store.active_start=u32(sealed_seq+u64(count));store.next_seq=sealed_seq+u64(count)
	store.parent_digest=validated.envelope.envelope_digest;store.last_envelope=validated.envelope
	return true,.None
}

// Open all sealed generations, validate the immutable chain, then scan the
// active WAL. A corrupt manifest or interior frame is never guessed through.
a006_store_open_existing :: proc(store:^A006_V2_Store,directory:string,recover_torn_tail:bool,allocator:=context.allocator)->A006_Store_Status {
	if store==nil || !os.exists(directory) do return .Invalid_Input
	manifest_path:=fmt.tprintf("%s/MANIFEST.active",directory)
	manifest,err:=os.read_entire_file(manifest_path,allocator)
	if err!=nil do return .Manifest
	defer delete(manifest,allocator)
	if len(manifest)!=A006_MANIFEST_BYTES || a006_get_u32(manifest,8)!=1 do return .Manifest
	magic:=[8]u8{'M','N','A','0','0','6','M','1'}
	if !a006_bytes_equal(manifest[0:8],magic[:]) do return .Manifest
	md:=a006_sha256(manifest[0:56]);if !a006_bytes_equal(md[:],manifest[56:88]) do return .Manifest
	ordinal:=a006_get_u32(manifest,12);next_seq:=a006_get_u64(manifest,16);parent:[32]u8;copy(parent[:],manifest[24:56])
	if ordinal>16 || next_seq!=u64(ordinal)*A006_STORE_RECORDS_PER_GEN || next_seq>A006_STORE_MAX_RECORDS do return .Manifest
	store^={};store.directory=directory;store.allocator=allocator;store.records=make([]A006_V2_Record,A006_STORE_MAX_RECORDS,allocator)
	if len(store.records)!=A006_STORE_MAX_RECORDS {store^={};return .Capacity}
	parent_digest:[32]u8;seq:u64=0
	for gi in 0..<int(ordinal) {
		if load_status:=a006_store_load_generation(store,u32(gi),parent_digest,seq,allocator);load_status!=.None {a006_store_destroy(store);return load_status}
		parent_digest=store.last_envelope.envelope_digest
		seq+=A006_STORE_RECORDS_PER_GEN
	}
	if seq!=next_seq || parent_digest!=parent {a006_store_destroy(store);return .Manifest}
	wal_path:=a006_store_gen_path(directory,ordinal,"wal")
	if os.exists(wal_path) {
		wal,wal_err:=os.read_entire_file(wal_path,allocator)
		if wal_err!=nil {a006_store_destroy(store);return .Io}
		defer delete(wal,allocator)
		scan:=a006_v2_wal_scan(wal,u64(ordinal)+1,next_seq)
		if scan.status==.Wal_Midstream_Corruption || (scan.status==.Wal_Torn_Tail && !recover_torn_tail) {a006_store_destroy(store);return .Wire}
		if scan.status==.Wal_Torn_Tail {if !a006_store_truncate_wal(wal_path,scan.valid_bytes) {a006_store_destroy(store);return .Io}}
		if scan.status!=.Ok && scan.status!=.Wal_Torn_Tail {a006_store_destroy(store);return .Wire}
		valid_wal:=wal[:int(scan.valid_bytes)]
		decoded_count,ds:=a006_v2_wal_decode_records(valid_wal,store.records[int(store.record_count):],u64(ordinal)+1,next_seq)
		if ds!=.Ok {a006_store_destroy(store);return .Wire}
		if accept:=a006_store_accept_decoded(store,store.record_count,decoded_count,next_seq);accept!=.None {a006_store_destroy(store);return accept}
	}
	store.active_start=ordinal*A006_STORE_RECORDS_PER_GEN;store.gen_ordinal=ordinal;store.next_seq=seq+u64(store.record_count-store.active_start);store.parent_digest=parent
	found,repair_status:=a006_store_recover_renamed_generation(store,ordinal,seq,parent,allocator)
	if found && repair_status!=.None {a006_store_destroy(store);return repair_status}
	if !found {
		tmp:=a006_store_gen_path(directory,ordinal,"cold_H.bin.tmp")
		if !delete_file_if_exists(tmp) {a006_store_destroy(store);return .Io}
	}
	// A committed manifest makes older WALs stale. Remove them without replay.
	for gi in 0..<int(ordinal) {old_wal:=a006_store_gen_path(directory,u32(gi),"wal");if !delete_file_if_exists(old_wal) {a006_store_destroy(store);return .Io}}
	manifest_tmp:=fmt.tprintf("%s/MANIFEST.active.tmp",directory)
	if !delete_file_if_exists(manifest_tmp) {a006_store_destroy(store);return .Io}
	store.initialized=true
	return .None
}

@(private)
a006_store_truncate_wal :: proc(path:string,length:u64)->bool {
	wide:[4096]u16;wpath:=windows.utf8_to_wstring_buf(wide[:],path);if wpath==nil do return false
	h:=windows.CreateFileW(wpath,windows.GENERIC_WRITE,windows.FILE_SHARE_READ,nil,windows.OPEN_EXISTING,windows.FILE_ATTRIBUTE_NORMAL,nil)
	if h==nil || h==windows.INVALID_HANDLE_VALUE do return false
	defer windows.CloseHandle(h)
	if !windows.SetFilePointerEx(h,windows.LARGE_INTEGER(length),nil,windows.FILE_BEGIN) do return false
	return bool(windows.SetEndOfFile(h)&&windows.FlushFileBuffers(h))
}
