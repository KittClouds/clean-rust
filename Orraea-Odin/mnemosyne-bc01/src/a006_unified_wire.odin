package mnemosyne_bc01

import "core:crypto/sha2"
import cbwa "../../cbwa-v2/src"

A006_V2_WIRE_VERSION :: u32(2)
A006_V2_FLAG_VARLEN :: u32(1) << 0
A006_V2_RECORD_HEADER_BYTES :: 20
A006_V2_MAX_RECORD_BYTES :: 548
A006_V2_WAL_HEADER_BYTES :: 60
A006_V2_WAL_TRAILER_BYTES :: 4
A006_V2_KIND_HMM :: u8(11)
A006_V2_KIND_CURVATURE :: u8(12)
A006_V2_KIND_RETRACTION :: u8(13)

A006_V2_Record :: struct {
	seq:        u64,
	kind:       u8,
	flags:      u8,
	stratum_id: u16,
	cluster_id: u16,
	body_len:   u16,
	body:       [A006_V2_MAX_RECORD_BYTES-A006_V2_RECORD_HEADER_BYTES]u8,
}

A006_V2_Wire_Status :: enum u8 {
	Ok,
	Invalid_Input,
	Record_Invalid,
	Record_Too_Large,
	Sequence_Not_Monotonic,
	Arithmetic_Overflow,
	Header_Invalid,
	Header_Digest_Mismatch,
	File_Extent_Invalid,
	Envelope_Invalid,
	Index_Invalid,
	Chunk_Invalid,
	Chunk_Digest_Mismatch,
	Root_Digest_Mismatch,
	Wal_Torn_Tail,
	Wal_Midstream_Corruption,
}

A006_V2_Build :: struct {
	bytes:    []u8,
	envelope: cbwa.Sealed_Gen_Envelope,
	status:   A006_V2_Wire_Status,
}

A006_V2_Validation :: struct {
	status:       A006_V2_Wire_Status,
	record_count: u32,
	chunk_count:  u32,
	gen_id:       u64,
	envelope:     cbwa.Sealed_Gen_Envelope,
}

A006_V2_Wal_Scan :: struct {
	status:       A006_V2_Wire_Status,
	valid_bytes:  u64,
	record_count: u32,
	last_seq:     u64,
}

@(private)
a006_put_u16 :: #force_inline proc(b: []u8, at: int, v: u16) { for i in 0..<2 do b[at+i] = u8(v >> uint(i*8)) }
@(private)
a006_put_u32 :: #force_inline proc(b: []u8, at: int, v: u32) { for i in 0..<4 do b[at+i] = u8(v >> uint(i*8)) }
@(private)
a006_put_u64 :: #force_inline proc(b: []u8, at: int, v: u64) { for i in 0..<8 do b[at+i] = u8(v >> uint(i*8)) }
@(private)
a006_get_u16 :: #force_inline proc(b: []u8, at: int) -> u16 { return u16(b[at]) | u16(b[at+1]) << 8 }
@(private)
a006_get_u32 :: #force_inline proc(b: []u8, at: int) -> u32 { v:u32=0; for i in 0..<4 do v |= u32(b[at+i]) << uint(i*8); return v }
@(private)
a006_get_u64 :: #force_inline proc(b: []u8, at: int) -> u64 { v:u64=0; for i in 0..<8 do v |= u64(b[at+i]) << uint(i*8); return v }

@(private)
a006_sha256 :: proc(b: []u8) -> (d: [32]u8) {
	c: sha2.Context_256
	sha2.init_256(&c)
	if len(b) > 0 do sha2.update(&c, b)
	sha2.final(&c, d[:])
	return
}

@(private)
a006_sha256_pair :: proc(a, b: []u8) -> (d: [32]u8) {
	c: sha2.Context_256
	sha2.init_256(&c)
	if len(a) > 0 do sha2.update(&c, a)
	if len(b) > 0 do sha2.update(&c, b)
	sha2.final(&c, d[:])
	return
}

@(private)
a006_bytes_equal :: #force_inline proc(a, b: []u8) -> bool {
	if len(a) != len(b) do return false
	for i in 0..<len(a) do if a[i] != b[i] do return false
	return true
}

@(private)
a006_is_zero :: #force_inline proc(b: []u8) -> bool { x:u8=0; for v in b do x |= v; return x == 0 }

@(private)
a006_record_validate :: proc(r: ^A006_V2_Record) -> A006_V2_Wire_Status {
	if r == nil || int(r.body_len) > len(r.body) do return .Record_Invalid
	body := r.body[:int(r.body_len)]
	switch r.kind {
	case A006_V2_KIND_HMM:
		if len(body) < 24 || body[0] < 2 || body[0] > 16 || !a006_is_zero(body[1:8]) do return .Record_Invalid
		if len(body) != 8+int(body[0])*8 do return .Record_Invalid
		for i in 0..<int(body[0]) do if a006_get_u64(body,8+i*8) == 0 do return .Record_Invalid
	case A006_V2_KIND_CURVATURE:
		if len(body) < 32 do return .Record_Invalid
		dim := int(a006_get_u16(body,0))
		if dim < 2 || dim > 64 || a006_get_u16(body,2) != 0 || a006_get_u32(body,4) != 0 || len(body) != 16+dim*8 do return .Record_Invalid
		for i in 0..=dim { off:=8+i*8; x:=transmute(f64)a006_get_u64(body,off); if math_is_nonfinite_a006(x) do return .Record_Invalid }
	case A006_V2_KIND_RETRACTION:
		if len(body) != 8 || a006_get_u64(body,0) >= r.seq do return .Record_Invalid
	case:
		return .Record_Invalid
	}
	return .Ok
}

@(private)
math_is_nonfinite_a006 :: #force_inline proc(x: f64) -> bool {
	// IEEE exponent all-ones marks either infinity or NaN without a libm call.
	b := transmute(u64)x
	return (b & 0x7ff0000000000000) == 0x7ff0000000000000
}

a006_v2_encode_record :: proc(r: ^A006_V2_Record, dst: []u8) -> (n: int, status: A006_V2_Wire_Status) {
	if r == nil do return 0,.Invalid_Input
	if s := a006_record_validate(r); s != .Ok do return 0,s
	n = A006_V2_RECORD_HEADER_BYTES+int(r.body_len)
	if n > len(dst) do return 0,.Record_Too_Large
	a006_put_u32(dst,0,u32(n)); a006_put_u64(dst,4,r.seq)
	dst[12],dst[13]=r.kind,r.flags
	a006_put_u16(dst,14,r.stratum_id); a006_put_u16(dst,16,r.cluster_id); a006_put_u16(dst,18,0)
	copy(dst[A006_V2_RECORD_HEADER_BYTES:n],r.body[:int(r.body_len)])
	return n,.Ok
}

a006_v2_decode_record :: proc(src: []u8) -> (r: A006_V2_Record, n: int, status: A006_V2_Wire_Status) {
	if len(src) < A006_V2_RECORD_HEADER_BYTES do return {},0,.Record_Invalid
	n=int(a006_get_u32(src,0))
	if n < A006_V2_RECORD_HEADER_BYTES || n > A006_V2_MAX_RECORD_BYTES || n > len(src) || a006_get_u16(src,18) != 0 do return {},0,.Record_Invalid
	r.seq=a006_get_u64(src,4); r.kind=src[12]; r.flags=src[13]
	r.stratum_id=a006_get_u16(src,14); r.cluster_id=a006_get_u16(src,16)
	r.body_len=u16(n-A006_V2_RECORD_HEADER_BYTES)
	copy(r.body[:int(r.body_len)],src[A006_V2_RECORD_HEADER_BYTES:n])
	if status=a006_record_validate(&r); status != .Ok do return {},0,status
	return r,n,.Ok
}

@(private)
a006_encode_envelope_v2 :: proc(e: ^cbwa.Sealed_Gen_Envelope) -> (b:[ENVELOPE_BYTES]u8) {
	for &x in b do x=0
	magic:=ENVELOPE_MAGIC
	copy(b[0:8],magic[:]); a006_put_u32(b[:],8,e.abi_version)
	a006_put_u64(b[:],12,e.gen_id); a006_put_u64(b[:],20,e.parent_gen_id)
	copy(b[28:60],e.parent_envelope_digest[:]); b[60]=u8(e.contract_tier)
	a006_put_u32(b[:],64,e.capability_loss_mask); a006_put_u64(b[:],68,e.continuation_err_bound_micro)
	a006_put_u64(b[:],76,e.event_count); a006_put_u32(b[:],84,e.max_causal_height)
	a006_put_u32(b[:],88,e.live_root_count); a006_put_u32(b[:],92,e.active_law_count)
	copy(b[96:128],e.frontier_summary_digest[:]); copy(b[128:160],e.cold_archive_digest[:])
	return
}

@(private)
a006_decode_envelope_v2 :: proc(b: []u8) -> (e:cbwa.Sealed_Gen_Envelope, ok:bool) {
	magic:=ENVELOPE_MAGIC
	if len(b)!=ENVELOPE_BYTES || !a006_bytes_equal(b[0:8],magic[:]) || !a006_is_zero(b[61:64]) do return {},false
	e.abi_version=a006_get_u32(b,8); e.gen_id=a006_get_u64(b,12); e.parent_gen_id=a006_get_u64(b,20)
	copy(e.parent_envelope_digest[:],b[28:60]); e.contract_tier=cbwa.Continuation_Equiv_Tier(b[60])
	e.capability_loss_mask=a006_get_u32(b,64); e.continuation_err_bound_micro=a006_get_u64(b,68)
	e.event_count=a006_get_u64(b,76); e.max_causal_height=a006_get_u32(b,84)
	e.live_root_count=a006_get_u32(b,88); e.active_law_count=a006_get_u32(b,92)
	copy(e.frontier_summary_digest[:],b[96:128]); copy(e.cold_archive_digest[:],b[128:160])
	e.envelope_digest=cbwa.compute_envelope_digest(&e)
	return e,true
}

// Build the A006 variable-record variant in the same Cold-H container. Records
// are packed whole into chunks; no record can cross a chunk boundary.
a006_v2_build_cold_image :: proc(
	records: []A006_V2_Record,
	gen_id,parent_gen_id:u64,
	parent_digest,frontier_digest:[32]u8,
	payload_cap:u32,
	allocator:=context.allocator,
) -> A006_V2_Build {
	out:A006_V2_Build
	parent_copy:=parent_digest
	if payload_cap<1024 || payload_cap>4096 || gen_id<=parent_gen_id || ((parent_gen_id==0)!=a006_is_zero(parent_copy[:])) {out.status=.Invalid_Input;return out}
	if u64(len(records))>u64(max(u32)) {out.status=.Arithmetic_Overflow;return out}
	chunk_count:=0; used:=0; total_payload:=0; previous:u64=0
	for i in 0..<len(records) {
		r:=records[i]
		if i>0 && r.seq<=previous {out.status=.Sequence_Not_Monotonic;return out}
		previous=r.seq
		if s:=a006_record_validate(&r); s!=.Ok {out.status=s;return out}
		rn:=A006_V2_RECORD_HEADER_BYTES+int(r.body_len)
		if rn>int(payload_cap) {out.status=.Record_Too_Large;return out}
		if used+rn>int(payload_cap) {chunk_count+=1;used=0}
		used+=rn;total_payload+=rn
	}
	if len(records)>0 do chunk_count+=1
	if u64(chunk_count)>u64(max(u32)) || total_payload>max(int)-FILE_HEADER_BYTES-ENVELOPE_BYTES-INDEX_HEADER_BYTES-chunk_count*CHUNK_HEADER_BYTES-chunk_count*32 {out.status=.Arithmetic_Overflow;return out}
	index_offset:=FILE_HEADER_BYTES+ENVELOPE_BYTES+total_payload+chunk_count*CHUNK_HEADER_BYTES
	file_len:=index_offset+INDEX_HEADER_BYTES+chunk_count*32
	image:=make([]u8,file_len,allocator)
	for &x in image do x=0
	digests:=make([]u8,chunk_count*32,allocator); defer delete(digests,allocator)
	chunk_at:=0; rec_at:=0; file_at:=FILE_HEADER_BYTES+ENVELOPE_BYTES
	for ci in 0..<chunk_count {
		payload_at:=file_at+CHUNK_HEADER_BYTES
		count:=0
		for rec_at<len(records) {
			r:=records[rec_at]
			rn:=A006_V2_RECORD_HEADER_BYTES+int(r.body_len)
			if count>0 && chunk_at+rn>int(payload_cap) do break
			n,status:=a006_v2_encode_record(&r,image[payload_at+chunk_at:])
			if status!=.Ok || n!=rn {delete(image,allocator);out.status=.Record_Invalid;return out}
			chunk_at+=n;count+=1;rec_at+=1
		}
		hdr:=image[file_at:file_at+CHUNK_HEADER_BYTES]
		chunk_magic:=CHUNK_MAGIC
		copy(hdr[0:8],chunk_magic[:]);a006_put_u32(hdr,8,u32(ci));a006_put_u32(hdr,12,u32(count));a006_put_u32(hdr,16,u32(chunk_at));a006_put_u32(hdr,20,0)
		d:=a006_sha256_pair(hdr[0:24],image[payload_at:payload_at+chunk_at])
		copy(hdr[24:56],d[:]);copy(digests[ci*32:(ci+1)*32],d[:])
		for pad in 56..<64 do hdr[pad]=0
		file_at+=CHUNK_HEADER_BYTES+chunk_at;chunk_at=0
	}
	if rec_at!=len(records) {delete(image,allocator);out.status=.Record_Invalid;return out}
	root:=a006_sha256(digests)
	idx:=image[index_offset:index_offset+INDEX_HEADER_BYTES]
	index_magic:=INDEX_MAGIC
	copy(idx[0:8],index_magic[:]);a006_put_u32(idx,8,u32(chunk_count));a006_put_u32(idx,12,u32(chunk_count*32));copy(idx[16:48],root[:])
	copy(image[index_offset+INDEX_HEADER_BYTES:],digests)
	e:=cbwa.Sealed_Gen_Envelope{
		abi_version=cbwa.CBWA_ABI_V2_5,gen_id=gen_id,parent_gen_id=parent_gen_id,parent_envelope_digest=parent_digest,
		contract_tier=.Revision_Capable_Crystal,capability_loss_mask=0,continuation_err_bound_micro=0,
		event_count=u64(len(records)),max_causal_height=u32(len(records)),live_root_count=0,active_law_count=0,
		frontier_summary_digest=frontier_digest,cold_archive_digest=root,
	}
	e.envelope_digest=cbwa.compute_envelope_digest(&e)
	eb:=a006_encode_envelope_v2(&e);copy(image[FILE_HEADER_BYTES:FILE_HEADER_BYTES+ENVELOPE_BYTES],eb[:])
	file_magic:=FILE_MAGIC
	copy(image[0:8],file_magic[:]);a006_put_u32(image,8,A006_V2_WIRE_VERSION);a006_put_u32(image,12,payload_cap)
	a006_put_u32(image,16,0);a006_put_u32(image,20,u32(len(records)));a006_put_u32(image,24,u32(chunk_count));a006_put_u32(image,28,A006_V2_FLAG_VARLEN)
	a006_put_u64(image,32,u64(index_offset));a006_put_u64(image,40,u64(file_len));copy(image[48:80],root[:]);copy(image[80:112],e.envelope_digest[:])
	hd:=a006_sha256(image[0:FILE_HEADER_BYTES]);copy(image[112:144],hd[:])
	out.bytes=image;out.envelope=e;out.status=.Ok
	return out
}

// Validate header, envelope, index, all chunk digests, and every framed record.
a006_v2_validate_cold_image :: proc(file:[]u8, required_tier:cbwa.Continuation_Equiv_Tier, parent_id:u64, parent_digest:[32]u8) -> A006_V2_Validation {
	out:=A006_V2_Validation{status=.Header_Invalid}
	if len(file)<FILE_HEADER_BYTES+ENVELOPE_BYTES+INDEX_HEADER_BYTES do return out
	file_magic:=FILE_MAGIC
	if !a006_bytes_equal(file[0:8],file_magic[:]) || a006_get_u32(file,8)!=A006_V2_WIRE_VERSION || a006_get_u32(file,16)!=0 || a006_get_u32(file,28)!=A006_V2_FLAG_VARLEN do return out
	cap:=a006_get_u32(file,12);count:=a006_get_u32(file,20);chunks:=a006_get_u32(file,24)
	if cap<1024 || cap>4096 {out.status=.Header_Invalid;return out}
	if a006_get_u64(file,40)!=u64(len(file)) {out.status=.File_Extent_Invalid;return out}
	idx_off:=a006_get_u64(file,32)
	if idx_off>u64(len(file)) || idx_off<u64(FILE_HEADER_BYTES+ENVELOPE_BYTES) {out.status=.Index_Invalid;return out}
	copy_header:[FILE_HEADER_BYTES]u8
	copy(copy_header[:],file[0:FILE_HEADER_BYTES]);stored_hd:=file[112:144];for i in 112..<144 do copy_header[i]=0
	hd:=a006_sha256(copy_header[:])
	if !a006_bytes_equal(hd[:],stored_hd) {out.status=.Header_Digest_Mismatch;return out}
	e,ok:=a006_decode_envelope_v2(file[FILE_HEADER_BYTES:FILE_HEADER_BYTES+ENVELOPE_BYTES])
	if !ok || e.abi_version!=cbwa.CBWA_ABI_V2_5 || e.event_count!=u64(count) || !a006_bytes_equal(e.envelope_digest[:],file[80:112]) {out.status=.Envelope_Invalid;return out}
	if !a006_bytes_equal(e.cold_archive_digest[:],file[48:80]) {out.status=.Envelope_Invalid;return out}
	if required_tier!=.Read_Only_Summary {
		parent_copy:=parent_digest
		if e.parent_gen_id!=parent_id || !a006_bytes_equal(e.parent_envelope_digest[:],parent_copy[:]) {out.status=.Envelope_Invalid;return out}
		if cbwa.verify_gen_chain_handoff(&e,required_tier,parent_id,parent_copy)!=.Ok {out.status=.Envelope_Invalid;return out}
	}
	idx:=int(idx_off)
	if idx+INDEX_HEADER_BYTES>len(file) {out.status=.Index_Invalid;return out}
	index:=file[idx:idx+INDEX_HEADER_BYTES]
	index_magic:=INDEX_MAGIC
	if !a006_bytes_equal(index[0:8],index_magic[:]) || a006_get_u32(index,8)!=chunks || a006_get_u32(index,12)!=chunks*32 || idx+INDEX_HEADER_BYTES+int(chunks)*32!=len(file) {out.status=.Index_Invalid;return out}
	table:=file[idx+INDEX_HEADER_BYTES:]
	root:=a006_sha256(table)
	if !a006_bytes_equal(root[:],file[48:80]) || !a006_bytes_equal(root[:],index[16:48]) {out.status=.Root_Digest_Mismatch;return out}
	pos:=FILE_HEADER_BYTES+ENVELOPE_BYTES;digest_at:=0;seen_records:u32=0;last_seq:u64=0;have_seq:=false
	for ci in 0..<int(chunks) {
		if pos+CHUNK_HEADER_BYTES>idx {out.status=.Chunk_Invalid;return out}
		h:=file[pos:pos+CHUNK_HEADER_BYTES];plen:=int(a006_get_u32(h,16));rc:=a006_get_u32(h,12)
		chunk_magic:=CHUNK_MAGIC
		if !a006_bytes_equal(h[0:8],chunk_magic[:]) || a006_get_u32(h,8)!=u32(ci) || a006_get_u32(h,20)!=0 || plen<1 || plen>int(cap) || pos+CHUNK_HEADER_BYTES+plen>idx {out.status=.Chunk_Invalid;return out}
		payload:=file[pos+CHUNK_HEADER_BYTES:pos+CHUNK_HEADER_BYTES+plen]
		d:=a006_sha256_pair(h[0:24],payload)
		if !a006_bytes_equal(d[:],h[24:56]) || !a006_bytes_equal(d[:],table[digest_at:digest_at+32]) {out.status=.Chunk_Digest_Mismatch;return out}
		at:=0;actual:u32=0
		for at<len(payload) {
			r,n,s:=a006_v2_decode_record(payload[at:])
			if s!=.Ok || n<=0 || at+n>len(payload) {out.status=.Chunk_Invalid;return out}
			if have_seq && r.seq<=last_seq {out.status=.Sequence_Not_Monotonic;return out}
			last_seq=r.seq;have_seq=true;at+=n;actual+=1
		}
		if actual!=rc {out.status=.Chunk_Invalid;return out}
		seen_records+=actual;digest_at+=32;pos+=CHUNK_HEADER_BYTES+plen
	}
	if pos!=idx || seen_records!=count {out.status=.Index_Invalid;return out}
	out.status=.Ok;out.record_count=count;out.chunk_count=chunks;out.gen_id=e.gen_id;out.envelope=e
	return out
}

// Variable-sized MWAL frame. The digest covers the fixed prefix and payload;
// total length is repeated at EOF so torn tails are distinguishable.
a006_v2_wal_encode :: proc(dst:[]u8, gen_id:u64, r:^A006_V2_Record) -> (n:int,status:A006_V2_Wire_Status) {
	if r==nil do return 0,.Invalid_Input
	plen:=A006_V2_RECORD_HEADER_BYTES+int(r.body_len);n=A006_V2_WAL_HEADER_BYTES+plen+A006_V2_WAL_TRAILER_BYTES
	if n>len(dst) do return 0,.Record_Too_Large
	for &b in dst[:n] do b=0
	wal_magic:=A004_WAL_MAGIC
	copy(dst[0:4],wal_magic[:]);a006_put_u64(dst,4,gen_id);a006_put_u64(dst,12,r.seq);a006_put_u32(dst,20,u32(plen));dst[24]=r.kind;dst[25]=u8(A006_V2_FLAG_VARLEN)
	wr,ws:=a006_v2_encode_record(r,dst[A006_V2_WAL_HEADER_BYTES:n-A006_V2_WAL_TRAILER_BYTES])
	if ws!=.Ok || wr!=plen {return 0,ws}
	d:=a006_sha256_pair(dst[0:28],dst[A006_V2_WAL_HEADER_BYTES:A006_V2_WAL_HEADER_BYTES+plen]);copy(dst[28:60],d[:]);a006_put_u32(dst,n-A006_V2_WAL_TRAILER_BYTES,u32(n))
	return n,.Ok
}

a006_v2_wal_scan :: proc(bytes:[]u8, gen_id,first_seq:u64) -> A006_V2_Wal_Scan {
	out:=A006_V2_Wal_Scan{status=.Ok,last_seq=first_seq-1};off:=0;expected:=first_seq
	for off<len(bytes) {
		remaining:=len(bytes)-off
		if remaining<A006_V2_WAL_HEADER_BYTES+A006_V2_WAL_TRAILER_BYTES {out.status=.Wal_Torn_Tail;out.valid_bytes=u64(off);return out}
		wal_magic:=A004_WAL_MAGIC
		if !a006_bytes_equal(bytes[off:off+4],wal_magic[:]) {out.status=.Wal_Torn_Tail;out.valid_bytes=u64(off);return out}
		g:=a006_get_u64(bytes,off+4);seq:=a006_get_u64(bytes,off+12);plen:=int(a006_get_u32(bytes,off+20));total:=A006_V2_WAL_HEADER_BYTES+plen+A006_V2_WAL_TRAILER_BYTES
		if g!=gen_id || seq!=expected || bytes[off+25]!=u8(A006_V2_FLAG_VARLEN) || a006_get_u16(bytes,off+26)!=0 || plen<A006_V2_RECORD_HEADER_BYTES || plen>A006_V2_MAX_RECORD_BYTES || total>remaining {
			out.status=.Wal_Torn_Tail;out.valid_bytes=u64(off);if total<=remaining {out.status=.Wal_Midstream_Corruption};return out
		}
		frame:=bytes[off:off+total];payload:=frame[A006_V2_WAL_HEADER_BYTES:A006_V2_WAL_HEADER_BYTES+plen]
		d:=a006_sha256_pair(frame[0:28],payload)
		if !a006_bytes_equal(d[:],frame[28:60]) || a006_get_u32(frame,total-A006_V2_WAL_TRAILER_BYTES)!=u32(total) {
			out.status=.Wal_Torn_Tail;out.valid_bytes=u64(off);if total<remaining {out.status=.Wal_Midstream_Corruption};return out
		}
		r,n,s:=a006_v2_decode_record(payload)
		if s!=.Ok || n!=plen || r.seq!=seq || r.kind!=frame[24] {out.status=.Wal_Midstream_Corruption;out.valid_bytes=u64(off);return out}
		out.record_count+=1;out.last_seq=seq;expected+=1;off+=total
	}
	out.valid_bytes=u64(off);return out
}

a006_v2_wal_decode_records :: proc(bytes:[]u8,dst:[]A006_V2_Record,gen_id,first_seq:u64)->(count:u32,status:A006_V2_Wire_Status) {
	scan:=a006_v2_wal_scan(bytes,gen_id,first_seq)
	if scan.status==.Wal_Midstream_Corruption do return 0,scan.status
	if scan.status!=.Ok && scan.status!=.Wal_Torn_Tail do return 0,scan.status
	if len(dst)<int(scan.record_count) do return 0,.Record_Too_Large
	off:=0
	for i in 0..<int(scan.record_count) {
		plen:=int(a006_get_u32(bytes,off+20));payload:=bytes[off+A006_V2_WAL_HEADER_BYTES:off+A006_V2_WAL_HEADER_BYTES+plen]
		r,n,s:=a006_v2_decode_record(payload)
		if s!=.Ok || n!=plen || r.seq!=first_seq+u64(i) do return 0,.Wal_Midstream_Corruption
		dst[i]=r;off+=A006_V2_WAL_HEADER_BYTES+plen+A006_V2_WAL_TRAILER_BYTES
	}
	return scan.record_count,.Ok
}

// Decode only after complete cryptographic and framing validation. Caller owns
// the fixed-capacity destination so replay never allocates during a query.
a006_v2_decode_records :: proc(
	file:[]u8,dst:[]A006_V2_Record,required_tier:cbwa.Continuation_Equiv_Tier,
	parent_id:u64,parent_digest:[32]u8,
)->(count:u32,status:A006_V2_Wire_Status) {
	validated:=a006_v2_validate_cold_image(file,required_tier,parent_id,parent_digest)
	if validated.status!=.Ok do return 0,validated.status
	if len(dst)<int(validated.record_count) do return 0,.Record_Too_Large
	idx:=int(a006_get_u64(file,32));pos:=FILE_HEADER_BYTES+ENVELOPE_BYTES;at_out:=0
	for _ in 0..<int(validated.chunk_count) {
		plen:=int(a006_get_u32(file,pos+16));payload:=file[pos+CHUNK_HEADER_BYTES:pos+CHUNK_HEADER_BYTES+plen];at:=0
		for at<len(payload) {
			r,n,s:=a006_v2_decode_record(payload[at:]);if s!=.Ok do return 0,s
			dst[at_out]=r;at_out+=1;at+=n
		}
		pos+=CHUNK_HEADER_BYTES+plen
	}
	if pos!=idx || at_out!=int(validated.record_count) do return 0,.Index_Invalid
	return u32(at_out),.Ok
}
