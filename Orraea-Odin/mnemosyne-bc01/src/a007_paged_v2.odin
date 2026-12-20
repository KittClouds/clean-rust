package mnemosyne_bc01

import "core:crypto/sha2"
import "core:fmt"
import "core:mem"
import "core:sys/windows"
import cbwa "../../cbwa-v2/src"

foreign import kernel32_a007 "system:Kernel32.lib"
foreign kernel32_a007 {
	GetDiskFreeSpaceW :: proc(root: windows.LPCWSTR, sectors_per_cluster, bytes_per_sector, free_clusters, total_clusters: ^windows.DWORD) -> windows.BOOL ---
}

A007_MAX_GENERATIONS :: 64
A007_MAX_CACHE_SLOTS :: 32
A007_MAX_MANIFEST_BYTES :: 1 << 20
A007_MANIFEST_HEADER_BYTES :: 96
A007_MANIFEST_GEN_BYTES :: 72
A007_MANIFEST_CHUNK_BYTES :: 32
A007_MANIFEST_MAGIC :: [8]u8{'M','N','M','A','0','0','7','1'}
A007_MAX_OPEN_HANDLES :: 4
A007_IO_SECTOR_BYTES :: 4096
A007_IO_MAX_ALIGNED_BYTES :: 8192
A007_MAX_CHUNKS :: 32768

A007_IO_Mode :: enum u8 { Buffered_OS_Cached, Unbuffered_No_Cache }
A007_Paged_Error :: enum u8 {
	None,
	Invalid_Input,
	Manifest_Invalid,
	Manifest_Digest_Mismatch,
	Capacity,
	Io_Open,
	Io_Read,
	File_Extent,
	Header_Invalid,
	Header_Digest,
	Envelope_Invalid,
	Envelope_Chain,
	Index_Invalid,
	Chunk_Header,
	Chunk_Digest,
	Record_Invalid,
	Record_Sequence,
	Cache_Invalid,
	Unbuffered_Alignment,
	Uncached_Tamper,
	Wal_Torn_Tail,
	Wal_Midstream_Corruption,
	Seal_Validation,
	Recovery_Failed,
}

A007_Gen_Meta :: struct {
	gen_id: u64,
	first_seq: u64,
	record_count: u32,
	chunk_count: u32,
	file_bytes: u64,
	chunk_start: u32,
	_envelope_digest: [32]u8,
}

A007_Chunk_Meta :: struct {
	gen_index: u32,
	chunk_index: u32,
	first_seq: u64,
	record_count: u32,
	payload_len: u32,
	offset: u64,
	cluster_bloom: u64,
	digest: [32]u8,
}

A007_Handle_Slot :: struct {
	handle: windows.HANDLE,
	gen_index: u32,
	lru_stamp: u64,
	valid: bool,
}

A007_Cache_Slot :: struct {
	valid: bool,
	gen_index: u32,
	chunk_index: u32,
	payload_len: u32,
	lru_stamp: u64,
	buffer: []u8,
}

A007_Paged_Telemetry :: struct {
	reopen_read_bytes: u64,
	reopen_payload_bytes: u64,
	reopen_payload_sha_checks: u64,
	query_logical_bytes: u64,
	query_aligned_bytes: u64,
	query_sha_checks: u64,
	cache_hits: u64,
	cache_misses: u64,
	handle_opens: u64,
	handle_evictions: u64,
	max_live_handles: u32,
	alignment_errors: u32,
}

A007_Paged_Reader :: struct {
	directory: string,
	mode: A007_IO_Mode,
	sector_bytes: u32,
	gen_count: u32,
	chunk_count: u32,
	next_seq: u64,
	gens: []A007_Gen_Meta,
	chunks: []A007_Chunk_Meta,
	paths: [A007_MAX_GENERATIONS]string,
	path_storage: []u8,
	read_event: windows.HANDLE,
	handles: [A007_MAX_OPEN_HANDLES]A007_Handle_Slot,
	cache: [A007_MAX_CACHE_SLOTS]A007_Cache_Slot,
	cache_storage: []u8,
	cache_slots: u32,
	cache_stride: u32,
	scratch: []u8,
	aligned_ptr: rawptr,
	lru_clock: u64,
	telemetry: A007_Paged_Telemetry,
	opened: bool,
	allocator: mem.Allocator,
}

@(private)
a007_sha256 :: proc(bytes: []u8) -> (digest: [32]u8) {
	ctx: sha2.Context_256
	sha2.init_256(&ctx)
	if len(bytes) > 0 do sha2.update(&ctx, bytes)
	sha2.final(&ctx, digest[:])
	return
}

@(private)
a007_digest_pair :: proc(a, b: []u8) -> (digest: [32]u8) {
	ctx: sha2.Context_256
	sha2.init_256(&ctx)
	if len(a) > 0 do sha2.update(&ctx, a)
	if len(b) > 0 do sha2.update(&ctx, b)
	sha2.final(&ctx, digest[:])
	return
}

@(private)
a007_manifest_digest :: proc(bytes: []u8) -> (digest: [32]u8) {
	if len(bytes) < A007_MANIFEST_HEADER_BYTES+32 do return
	ctx: sha2.Context_256
	sha2.init_256(&ctx)
	sha2.update(&ctx,bytes[0:48])
	zero: [32]u8
	sha2.update(&ctx,zero[:])
	sha2.update(&ctx,bytes[80:len(bytes)-32])
	sha2.final(&ctx,digest[:])
	return
}

@(private)
a007_cluster_bit :: #force_inline proc(stratum, cluster: u16) -> u64 {
	x := u32(stratum)*0x9e3779b1 ~ u32(cluster)*0x85ebca6b
	x = x ~ (x >> 16)
	return u64(1) << (x & 63)
}

@(private)
a007_encode_chunk_summary :: proc(dst: []u8, c: ^A007_Chunk_Meta) {
	a006_put_u32(dst,0,c.gen_index)
	a006_put_u32(dst,4,c.chunk_index)
	a006_put_u64(dst,8,c.first_seq)
	a006_put_u32(dst,16,c.record_count)
	a006_put_u32(dst,20,c.payload_len)
	a006_put_u64(dst,24,c.cluster_bloom)
}

// Canonical manifest serializer used by the append-only generation committer
// and test fixture builder. Each generation envelope's frontier summary must
// equal SHA-256 of that generation's exact chunk-summary rows.
a007_manifest_build :: proc(gens: []A007_Gen_Meta, chunks: []A007_Chunk_Meta, next_seq: u64, allocator := context.allocator) -> (bytes: []u8, status: A007_Paged_Error) {
	if len(gens)==0 || len(gens)>A007_MAX_GENERATIONS || len(chunks)==0 || len(chunks)>A007_MAX_CHUNKS do return {},.Capacity
	length := A007_MANIFEST_HEADER_BYTES+len(gens)*A007_MANIFEST_GEN_BYTES+len(chunks)*A007_MANIFEST_CHUNK_BYTES+32
	bytes=make([]u8,length,allocator)
	if len(bytes)!=length do return {},.Capacity
	for &b in bytes do b=0
	magic:=A007_MANIFEST_MAGIC
	copy(bytes[0:8],magic[:]);a006_put_u32(bytes,8,1);a006_put_u32(bytes,12,u32(len(gens)));a006_put_u32(bytes,16,u32(len(chunks)))
	a006_put_u64(bytes,24,next_seq);a006_put_u64(bytes,32,A007_MANIFEST_HEADER_BYTES);a006_put_u64(bytes,40,u64(length))
	for i in 0..<len(gens) {
		at:=A007_MANIFEST_HEADER_BYTES+i*A007_MANIFEST_GEN_BYTES
		g:=gens[i]
		a006_put_u64(bytes,at,g.gen_id);a006_put_u64(bytes,at+8,g.first_seq);a006_put_u32(bytes,at+16,g.record_count);a006_put_u32(bytes,at+20,g.chunk_count);a006_put_u64(bytes,at+24,g.file_bytes);a006_put_u32(bytes,at+32,g.chunk_start)
		copy(bytes[at+40:at+72],g._envelope_digest[:])
	}
	chunk_base:=A007_MANIFEST_HEADER_BYTES+len(gens)*A007_MANIFEST_GEN_BYTES
	for i in 0..<len(chunks) {a007_encode_chunk_summary(bytes[chunk_base+i*A007_MANIFEST_CHUNK_BYTES:chunk_base+(i+1)*A007_MANIFEST_CHUNK_BYTES],&chunks[i])}
	d:=a007_manifest_digest(bytes)
	copy(bytes[48:80],d[:]);copy(bytes[len(bytes)-32:],d[:])
	return bytes,.None
}

@(private)
a007_digest_equal :: #force_inline proc(a, b: []u8) -> bool {
	if len(a) != len(b) do return false
	for i in 0..<len(a) do if a[i] != b[i] do return false
	return true
}

@(private)
a007_add_ok :: #force_inline proc(a, b: u64) -> (u64, bool) {
	if a > max(u64)-b do return 0, false
	return a+b, true
}

@(private)
a007_handle_open :: proc(path: string, mode: A007_IO_Mode) -> windows.HANDLE {
	wide: [4096]u16
	wpath := windows.utf8_to_wstring_buf(wide[:], path)
	if wpath == nil do return nil
	flags := windows.FILE_FLAG_OVERLAPPED | windows.FILE_FLAG_RANDOM_ACCESS
	if mode == .Unbuffered_No_Cache do flags |= windows.FILE_FLAG_NO_BUFFERING
	return windows.CreateFileW(wpath, windows.GENERIC_READ,
		windows.FILE_SHARE_READ|windows.FILE_SHARE_WRITE|windows.FILE_SHARE_DELETE,
		nil, windows.OPEN_EXISTING, flags, nil)
}

@(private)
a007_read_at :: proc(handle, event: windows.HANDLE, offset: u64, dst: []u8) -> bool {
	if handle == nil || handle == windows.INVALID_HANDLE_VALUE || event == nil do return false
	total := 0
	for total < len(dst) {
		ov: windows.OVERLAPPED
		ov.OffsetFull = offset+u64(total)
		ov.hEvent = event
		windows.ResetEvent(event)
		got: windows.DWORD
		ok := windows.ReadFile(handle, raw_data(dst[total:]), windows.DWORD(len(dst)-total), &got, &ov)
		if !ok {
			if windows.GetLastError() != windows.ERROR_IO_PENDING || !windows.GetOverlappedResult(handle, &ov, &got, windows.TRUE) do return false
		}
		if got == 0 do return false
		total += int(got)
	}
	return true
}

@(private)
a007_file_size :: proc(handle: windows.HANDLE) -> (bytes: u64, ok: bool) {
	value: windows.LARGE_INTEGER
	if !windows.GetFileSizeEx(handle, &value) || value < 0 do return 0, false
	return u64(value), true
}

@(private)
a007_manifest_path :: proc(directory: string) -> string { return fmt.tprintf("%s\\MANIFEST.active", directory) }

@(private)
a007_gen_path :: proc(directory: string, gen_index: u32) -> string {
	return fmt.tprintf("%s\\gen_%04d.cold_H.bin", directory, gen_index)
}

@(private)
a007_hash_header :: proc(header: []u8) -> bool {
	if len(header) != FILE_HEADER_BYTES do return false
	canonical: [FILE_HEADER_BYTES]u8
	copy(canonical[:], header)
	stored := header[112:144]
	for i in 112..<144 do canonical[i] = 0
	digest := a007_sha256(canonical[:])
	return a007_digest_equal(digest[:], stored)
}

@(private)
a007_next_stamp :: proc(reader: ^A007_Paged_Reader) -> u64 {
	if reader.lru_clock == max(u64) {
		minimum := max(u64)
		for &slot in reader.cache[:int(reader.cache_slots)] {
			if slot.valid && slot.lru_stamp < minimum do minimum = slot.lru_stamp
		}
		for &slot in reader.handles {
			if slot.valid && slot.lru_stamp < minimum do minimum = min(minimum, slot.lru_stamp)
		}
		if minimum == max(u64) { reader.lru_clock = 0 }
		else {
			for &slot in reader.cache[:int(reader.cache_slots)] { if slot.valid do slot.lru_stamp -= minimum }
			for &slot in reader.handles { if slot.valid do slot.lru_stamp -= minimum }
			reader.lru_clock -= minimum
		}
	}
	reader.lru_clock += 1
	return reader.lru_clock
}

@(private)
a007_close_resources :: proc(reader: ^A007_Paged_Reader) {
	if reader == nil do return
	for &slot in reader.handles {
		if slot.handle != nil && slot.handle != windows.INVALID_HANDLE_VALUE do windows.CloseHandle(slot.handle)
		slot = {}
	}
	if reader.read_event != nil && reader.read_event != windows.INVALID_HANDLE_VALUE do windows.CloseHandle(reader.read_event)
	if reader.aligned_ptr != nil do windows.VirtualFree(reader.aligned_ptr, 0, windows.MEM_RELEASE)
	if len(reader.gens) > 0 do delete(reader.gens, reader.allocator)
	if len(reader.chunks) > 0 do delete(reader.chunks, reader.allocator)
	if len(reader.cache_storage) > 0 do delete(reader.cache_storage, reader.allocator)
	if len(reader.scratch) > 0 do delete(reader.scratch, reader.allocator)
	if len(reader.path_storage) > 0 do delete(reader.path_storage, reader.allocator)
	reader^ = {}
}

// The manifest commits generation metadata and per-chunk cluster summaries.
// Its exact little-endian layout is emitted by a007_manifest_build below.
a007_paged_open :: proc(
	reader: ^A007_Paged_Reader,
	directory: string,
	cache_slots: u32,
	mode: A007_IO_Mode = .Buffered_OS_Cached,
	allocator := context.allocator,
) -> A007_Paged_Error {
	if reader == nil || len(directory) == 0 || cache_slots > A007_MAX_CACHE_SLOTS do return .Invalid_Input
	reader^ = {}
	reader.directory = directory
	reader.mode = mode
	reader.sector_bytes = A007_IO_SECTOR_BYTES
	reader.cache_slots = cache_slots
	reader.allocator = allocator
	ok := false
	defer if !ok do a007_close_resources(reader)

	manifest_path := a007_manifest_path(directory)
	manifest_handle := a007_handle_open(manifest_path, .Buffered_OS_Cached)
	if manifest_handle == nil || manifest_handle == windows.INVALID_HANDLE_VALUE do return .Io_Open
	defer windows.CloseHandle(manifest_handle)
	manifest_bytes, size_ok := a007_file_size(manifest_handle)
	if !size_ok || manifest_bytes < A007_MANIFEST_HEADER_BYTES || manifest_bytes > A007_MAX_MANIFEST_BYTES do return .Manifest_Invalid
	manifest := make([]u8, int(manifest_bytes), allocator)
	defer delete(manifest, allocator)
	reader.read_event = windows.CreateEventW(nil, windows.TRUE, windows.FALSE, nil)
	if reader.read_event == nil || reader.read_event == windows.INVALID_HANDLE_VALUE do return .Io_Open
	if !a007_read_at(manifest_handle, reader.read_event, 0, manifest) do return .Io_Read
	reader.telemetry.reopen_read_bytes += manifest_bytes
	magic := A007_MANIFEST_MAGIC
	if !a007_digest_equal(manifest[0:8], magic[:]) || a006_get_u32(manifest,8) != 1 do return .Manifest_Invalid
	reader.gen_count = a006_get_u32(manifest,12)
	reader.chunk_count = a006_get_u32(manifest,16)
	reader.next_seq = a006_get_u64(manifest,24)
	table_offset := a006_get_u64(manifest,32)
	file_total := a006_get_u64(manifest,40)
	if reader.gen_count == 0 || reader.gen_count > A007_MAX_GENERATIONS || reader.chunk_count == 0 || reader.chunk_count > A007_MAX_CHUNKS || file_total != manifest_bytes || table_offset != A007_MANIFEST_HEADER_BYTES do return .Manifest_Invalid
	gen_end := u64(A007_MANIFEST_HEADER_BYTES)+u64(reader.gen_count)*A007_MANIFEST_GEN_BYTES
	chunk_end := gen_end+u64(reader.chunk_count)*A007_MANIFEST_CHUNK_BYTES
	if chunk_end+32 != file_total do return .Manifest_Invalid
	manifest_digest := a007_manifest_digest(manifest)
	if !a007_digest_equal(manifest_digest[:], manifest[len(manifest)-32:]) do return .Manifest_Digest_Mismatch
	if !a007_digest_equal(manifest_digest[:], manifest[48:80]) do return .Manifest_Digest_Mismatch
	if mode == .Unbuffered_No_Cache {
		root: [4]u16
		if len(directory)<3 do return .Unbuffered_Alignment
		root[0]=u16(directory[0]);root[1]=u16(directory[1]);root[2]=u16(directory[2]);root[3]=0
		spc,bps,free,total: windows.DWORD
		if !GetDiskFreeSpaceW(cast(windows.LPCWSTR)&root[0],&spc,&bps,&free,&total) || bps==0 || bps>A007_IO_SECTOR_BYTES do return .Unbuffered_Alignment
		reader.sector_bytes=max(A007_IO_SECTOR_BYTES,bps)
	}
	if len(directory)>480 do return .Invalid_Input
	reader.gens = make([]A007_Gen_Meta, int(reader.gen_count), allocator)
	reader.chunks = make([]A007_Chunk_Meta, int(reader.chunk_count), allocator)
	reader.path_storage=make([]u8,int(reader.gen_count)*512,allocator)
	if len(reader.gens) != int(reader.gen_count) || len(reader.chunks) != int(reader.chunk_count) || len(reader.path_storage)!=int(reader.gen_count)*512 do return .Capacity
	for i in 0..<int(reader.gen_count) {
		at := A007_MANIFEST_HEADER_BYTES+i*A007_MANIFEST_GEN_BYTES
		row := manifest[at:at+A007_MANIFEST_GEN_BYTES]
		g := &reader.gens[i]
		g.gen_id = a006_get_u64(row,0)
		g.first_seq = a006_get_u64(row,8)
		g.record_count = a006_get_u32(row,16)
		g.chunk_count = a006_get_u32(row,20)
		g.file_bytes = a006_get_u64(row,24)
		g.chunk_start = a006_get_u32(row,32)
		copy(g._envelope_digest[:], row[40:72])
		if g.gen_id == 0 || g.chunk_count == 0 || g.record_count == 0 || u64(g.chunk_start)+u64(g.chunk_count) > u64(reader.chunk_count) do return .Manifest_Invalid
		reader.paths[i] = fmt.bprintf(reader.path_storage[i*512:(i+1)*512],"%s\\gen_%04d.cold_H.bin",directory,u32(i))
	}
	for i in 0..<int(reader.chunk_count) {
		at := int(gen_end)+i*A007_MANIFEST_CHUNK_BYTES
		row := manifest[at:at+A007_MANIFEST_CHUNK_BYTES]
		c := &reader.chunks[i]
		c.gen_index = a006_get_u32(row,0)
		c.chunk_index = a006_get_u32(row,4)
		c.first_seq = a006_get_u64(row,8)
		c.record_count = a006_get_u32(row,16)
		c.payload_len = a006_get_u32(row,20)
		c.cluster_bloom = a006_get_u64(row,24)
		if c.gen_index >= reader.gen_count || c.record_count == 0 || c.payload_len == 0 || c.payload_len > 4096 do return .Manifest_Invalid
	}

	reader.cache_stride = CHUNK_HEADER_BYTES+4096
	if cache_slots > 0 {
		reader.cache_storage = make([]u8, int(cache_slots*reader.cache_stride), allocator)
		if len(reader.cache_storage) != int(cache_slots*reader.cache_stride) do return .Capacity
		for i in 0..<int(cache_slots) do reader.cache[i].buffer = reader.cache_storage[i*int(reader.cache_stride):(i+1)*int(reader.cache_stride)]
	}
	reader.scratch = make([]u8, int(reader.cache_stride), allocator)
	if len(reader.scratch) != int(reader.cache_stride) do return .Capacity
	if mode == .Unbuffered_No_Cache {
		reader.aligned_ptr = windows.VirtualAlloc(nil, windows.SIZE_T(A007_IO_MAX_ALIGNED_BYTES), windows.MEM_RESERVE|windows.MEM_COMMIT, windows.PAGE_READWRITE)
		if reader.aligned_ptr == nil do return .Capacity
	}

	parent_digest: [32]u8
	parent_id: u64 = 0
	seen_chunks: u32 = 0
	seen_records: u64 = 0
	for gi in 0..<int(reader.gen_count) {
		g := &reader.gens[gi]
		if g.chunk_start != seen_chunks || (gi > 0 && g.first_seq != seen_records) do return .Manifest_Invalid
		if gi == 0 && g.first_seq != 0 do return .Manifest_Invalid
		h := a007_handle_open(reader.paths[gi], .Buffered_OS_Cached)
		if h == nil || h == windows.INVALID_HANDLE_VALUE do return .Io_Open
		file_bytes, f_ok := a007_file_size(h)
		if !f_ok || file_bytes != g.file_bytes {
			windows.CloseHandle(h)
			return .File_Extent
		}
		header: [FILE_HEADER_BYTES]u8
		envelope_bytes: [ENVELOPE_BYTES]u8
		if !a007_read_at(h, reader.read_event, 0, header[:]) || !a007_read_at(h, reader.read_event, FILE_HEADER_BYTES, envelope_bytes[:]) { windows.CloseHandle(h); return .Io_Read }
		reader.telemetry.reopen_read_bytes += FILE_HEADER_BYTES+ENVELOPE_BYTES
		if !a007_hash_header(header[:]) || a006_get_u32(header[:],8) != A006_V2_WIRE_VERSION || a006_get_u32(header[:],28) != A006_V2_FLAG_VARLEN || a006_get_u64(header[:],40) != file_bytes { windows.CloseHandle(h); return .Header_Invalid }
		idx_off := a006_get_u64(header[:],32)
		file_chunk_count := a006_get_u32(header[:],24)
		if file_chunk_count != g.chunk_count || a006_get_u32(header[:],20) != g.record_count || idx_off < FILE_HEADER_BYTES+ENVELOPE_BYTES || idx_off >= file_bytes { windows.CloseHandle(h); return .Header_Invalid }
		env, env_ok := a006_decode_envelope_v2(envelope_bytes[:])
		if !env_ok || env.gen_id != g.gen_id || env.event_count != u64(g.record_count) || !a007_digest_equal(env.envelope_digest[:],header[80:112]) || !a007_digest_equal(env.envelope_digest[:],g._envelope_digest[:]) || !a007_digest_equal(env.cold_archive_digest[:],header[48:80]) { windows.CloseHandle(h); return .Envelope_Invalid }
		if cbwa.verify_gen_chain_handoff(&env,.Revision_Capable_Crystal,parent_id,parent_digest) != .Ok { windows.CloseHandle(h); return .Envelope_Chain }
		chunk_base:=A007_MANIFEST_HEADER_BYTES+int(reader.gen_count)*A007_MANIFEST_GEN_BYTES
		summary_start:=chunk_base+int(g.chunk_start)*A007_MANIFEST_CHUNK_BYTES
		summary_end:=summary_start+int(g.chunk_count)*A007_MANIFEST_CHUNK_BYTES
		summary_digest:=a007_sha256(manifest[summary_start:summary_end])
		if !a007_digest_equal(summary_digest[:],env.frontier_summary_digest[:]) { windows.CloseHandle(h); return .Manifest_Digest_Mismatch }
		parent_id = env.gen_id
		parent_digest = env.envelope_digest
		index_len := u64(INDEX_HEADER_BYTES)+u64(g.chunk_count)*32
		index_end, extent_ok := a007_add_ok(idx_off,index_len)
		if !extent_ok || index_end != file_bytes {
			windows.CloseHandle(h)
			return .Index_Invalid
		}
		index := make([]u8,int(index_len),allocator)
		if len(index) != int(index_len) { delete(index,allocator); windows.CloseHandle(h); return .Capacity }
		if !a007_read_at(h,reader.read_event,idx_off,index) { delete(index,allocator); windows.CloseHandle(h); return .Io_Read }
		reader.telemetry.reopen_read_bytes += index_len
		index_magic := INDEX_MAGIC
		if !a007_digest_equal(index[0:8],index_magic[:]) || a006_get_u32(index,8) != g.chunk_count || a006_get_u32(index,12) != g.chunk_count*32 || !a007_digest_equal(index[16:48],header[48:80]) { delete(index,allocator); windows.CloseHandle(h); return .Index_Invalid }
		root := a007_sha256(index[INDEX_HEADER_BYTES:])
		if !a007_digest_equal(root[:],header[48:80]) { delete(index,allocator); windows.CloseHandle(h); return .Index_Invalid }
		pos := u64(FILE_HEADER_BYTES+ENVELOPE_BYTES)
		local_records: u32 = 0
		for ci in 0..<int(g.chunk_count) {
			mi := int(g.chunk_start)+ci
			c := &reader.chunks[mi]
			if c.gen_index != u32(gi) || c.chunk_index != u32(ci) || c.first_seq != g.first_seq+u64(local_records) {
				delete(index,allocator); windows.CloseHandle(h); return .Manifest_Invalid
			}
			chunk_header: [CHUNK_HEADER_BYTES]u8
			if pos+CHUNK_HEADER_BYTES > idx_off || !a007_read_at(h,reader.read_event,pos,chunk_header[:]) { delete(index,allocator); windows.CloseHandle(h); return .Chunk_Header }
			reader.telemetry.reopen_read_bytes += CHUNK_HEADER_BYTES
			chunk_magic := CHUNK_MAGIC
			plen := a006_get_u32(chunk_header[:],16)
			rcount := a006_get_u32(chunk_header[:],12)
			if !a007_digest_equal(chunk_header[0:8],chunk_magic[:]) || a006_get_u32(chunk_header[:],8) != u32(ci) || a006_get_u32(chunk_header[:],20) != 0 || plen != c.payload_len || rcount != c.record_count || plen > a006_get_u32(header[:],12) || plen == 0 { delete(index,allocator); windows.CloseHandle(h); return .Chunk_Header }
			if !a007_digest_equal(chunk_header[24:56],index[INDEX_HEADER_BYTES+ci*32:INDEX_HEADER_BYTES+(ci+1)*32]) { delete(index,allocator); windows.CloseHandle(h); return .Index_Invalid }
			copy(c.digest[:],chunk_header[24:56]); c.offset = pos
			pos, extent_ok = a007_add_ok(pos,CHUNK_HEADER_BYTES+u64(plen))
			if !extent_ok || pos > idx_off { delete(index,allocator); windows.CloseHandle(h); return .Index_Invalid }
			local_records += rcount
		}
		delete(index,allocator)
		windows.CloseHandle(h)
		if pos != idx_off || local_records != g.record_count { return .Index_Invalid }
		seen_records += u64(g.record_count)
		seen_chunks += g.chunk_count
	}
	if seen_chunks != reader.chunk_count || seen_records != reader.next_seq do return .Manifest_Invalid
	reader.opened = true
	ok = true
	return .None
}

a007_paged_close :: proc(reader: ^A007_Paged_Reader) { a007_close_resources(reader) }

@(private)
a007_find_chunk :: proc(reader: ^A007_Paged_Reader, gen_index, chunk_index: u32) -> int {
	if gen_index >= reader.gen_count do return -1
	g := reader.gens[int(gen_index)]
	if chunk_index >= g.chunk_count do return -1
	return int(g.chunk_start+chunk_index)
}

@(private)
a007_acquire_handle :: proc(reader: ^A007_Paged_Reader, gen_index: u32) -> windows.HANDLE {
	for &slot in reader.handles {
		if slot.valid && slot.gen_index == gen_index {
			slot.lru_stamp = a007_next_stamp(reader)
			return slot.handle
		}
	}
	target := -1
	oldest := max(u64)
	for i in 0..<A007_MAX_OPEN_HANDLES {
		slot := &reader.handles[i]
		if !slot.valid { target=i;break }
		if slot.lru_stamp < oldest { oldest=slot.lru_stamp;target=i }
	}
	if target < 0 do return nil
	slot := &reader.handles[target]
	if slot.valid {
		windows.CloseHandle(slot.handle)
		reader.telemetry.handle_evictions += 1
	}
	h := a007_handle_open(reader.paths[int(gen_index)],reader.mode)
	if h == nil || h == windows.INVALID_HANDLE_VALUE { slot^={};return nil }
	slot^=A007_Handle_Slot{handle=h,gen_index=gen_index,lru_stamp=a007_next_stamp(reader),valid=true}
	reader.telemetry.handle_opens += 1
	live: u32=0
	for s in reader.handles do if s.valid do live+=1
	reader.telemetry.max_live_handles=max(reader.telemetry.max_live_handles,live)
	return h
}

@(private)
a007_read_chunk_bytes :: proc(reader: ^A007_Paged_Reader, entry: ^A007_Chunk_Meta, dst: []u8) -> bool {
	h := a007_acquire_handle(reader,entry.gen_index)
	if h == nil do return false
	logical_len := CHUNK_HEADER_BYTES+int(entry.payload_len)
	if reader.mode == .Buffered_OS_Cached {
		return a007_read_at(h,reader.read_event,entry.offset,dst[:logical_len])
	}
	if reader.aligned_ptr == nil || logical_len > A007_IO_MAX_ALIGNED_BYTES-int(reader.sector_bytes) do return false
	sector:=int(reader.sector_bytes)
	aligned_off := entry.offset & ~u64(sector-1)
	lead := int(entry.offset-aligned_off)
	need := lead+logical_len
	aligned_len := ((need+sector-1)/sector)*sector
	if aligned_off%u64(sector) != 0 || aligned_len%sector != 0 || aligned_len > A007_IO_MAX_ALIGNED_BYTES { reader.telemetry.alignment_errors+=1;return false }
	page := cast(^[A007_IO_MAX_ALIGNED_BYTES]u8)reader.aligned_ptr
	page_bytes := page[:]
	for &b in page_bytes[:aligned_len] do b=0
	ov: windows.OVERLAPPED
	ov.OffsetFull=aligned_off;ov.hEvent=reader.read_event;windows.ResetEvent(reader.read_event)
	got: windows.DWORD
	ok:=windows.ReadFile(h,raw_data(page_bytes[:aligned_len]),windows.DWORD(aligned_len),&got,&ov)
	if !ok {
		if windows.GetLastError()!=windows.ERROR_IO_PENDING || !windows.GetOverlappedResult(h,&ov,&got,windows.TRUE) do return false
	}
	reader.telemetry.query_aligned_bytes += u64(aligned_len)
	if int(got)<lead+logical_len do return false
	copy(dst[:logical_len],page_bytes[lead:lead+logical_len])
	return true
}

// Returns a read-only payload view. A miss is authenticated before it can
// enter the LRU. With zero cache slots, the shared scratch view is replaced
// by the next miss.
a007_paged_read_chunk :: proc(reader: ^A007_Paged_Reader, gen_index, chunk_index: u32) -> (payload: []u8, status: A007_Paged_Error) {
	if reader == nil || !reader.opened do return {},.Invalid_Input
	mi:=a007_find_chunk(reader,gen_index,chunk_index)
	if mi<0 do return {},.Invalid_Input
	entry:=&reader.chunks[mi]
	if reader.cache_slots>0 {
		for &slot in reader.cache[:int(reader.cache_slots)] {
			if slot.valid && slot.gen_index==gen_index && slot.chunk_index==chunk_index {
				slot.lru_stamp=a007_next_stamp(reader);reader.telemetry.cache_hits+=1
				return slot.buffer[CHUNK_HEADER_BYTES:CHUNK_HEADER_BYTES+int(slot.payload_len)],.None
			}
		}
	}
	reader.telemetry.cache_misses+=1
	target:=&reader.scratch
	slot_index:=-1
	if reader.cache_slots>0 {
		oldest:=max(u64)
		for i in 0..<int(reader.cache_slots) {
			s:=&reader.cache[i]
			if !s.valid {slot_index=i;break}
			if s.lru_stamp<oldest {oldest=s.lru_stamp;slot_index=i}
		}
		if slot_index<0 do return {},.Cache_Invalid
		reader.cache[slot_index].valid=false
		target=&reader.cache[slot_index].buffer
	}
	logical_len:=CHUNK_HEADER_BYTES+int(entry.payload_len)
	if !a007_read_chunk_bytes(reader,entry,target^) do return {},.Io_Read
	reader.telemetry.query_logical_bytes+=u64(logical_len)
	reader.telemetry.query_sha_checks+=1
	chunk_status:=verify_a007_chunk(entry,target^[:logical_len])
	if chunk_status!=.None {
		if reader.cache_slots>0 {return {},chunk_status}
		return {},chunk_status
	}
	if reader.cache_slots>0 {
		s:=&reader.cache[slot_index]
		s.gen_index=gen_index;s.chunk_index=chunk_index;s.payload_len=entry.payload_len;s.lru_stamp=a007_next_stamp(reader);s.valid=true
		return s.buffer[CHUNK_HEADER_BYTES:logical_len],.None
	}
	return reader.scratch[CHUNK_HEADER_BYTES:logical_len],.None
}

verify_a007_chunk :: proc(entry: ^A007_Chunk_Meta, bytes: []u8) -> A007_Paged_Error {
	if entry==nil || len(bytes)!=CHUNK_HEADER_BYTES+int(entry.payload_len) do return .Chunk_Header
	h:=bytes[:CHUNK_HEADER_BYTES]
	chunk_magic:=CHUNK_MAGIC
	if !a007_digest_equal(h[0:8],chunk_magic[:]) || a006_get_u32(h,8)!=entry.chunk_index || a006_get_u32(h,12)!=entry.record_count || a006_get_u32(h,16)!=entry.payload_len || a006_get_u32(h,20)!=0 || !a007_digest_equal(h[24:56],entry.digest[:]) do return .Chunk_Header
	d:=a007_digest_pair(h[0:24],bytes[CHUNK_HEADER_BYTES:])
	if !a007_digest_equal(d[:],entry.digest[:]) do return .Chunk_Digest
	payload:=bytes[CHUNK_HEADER_BYTES:]
	at:=0;seen:u32=0;expected:=entry.first_seq
	bloom:u64=0
	for at<len(payload) {
		r,n,s:=a006_v2_decode_record(payload[at:])
		if s!=.Ok || n<=0 || at+n>len(payload) do return .Record_Invalid
		if r.seq!=expected do return .Record_Sequence
		bloom |= a007_cluster_bit(r.stratum_id,r.cluster_id)
		expected+=1;seen+=1;at+=n
	}
	if seen!=entry.record_count do return .Record_Invalid
	if bloom & entry.cluster_bloom != bloom do return .Manifest_Digest_Mismatch
	return .None
}

// Pages only chunks whose authenticated summary can contain this cluster.
// Records are returned in global sequence order and bounded by caller storage.
a007_paged_collect_cluster :: proc(
	reader: ^A007_Paged_Reader,
	stratum, cluster: u16,
	cursor: u64,
	dst: []A006_V2_Record,
) -> (count: int, chunks_read: u32, chunks_skipped: u32, status: A007_Paged_Error) {
	return a007_paged_collect_two_clusters(reader,stratum,cluster,stratum,cluster,cursor,dst)
}

a007_paged_collect_two_clusters :: proc(
	reader: ^A007_Paged_Reader,
	stratum_a, cluster_a, stratum_b, cluster_b: u16,
	cursor: u64,
	dst: []A006_V2_Record,
) -> (count: int, chunks_read: u32, chunks_skipped: u32, status: A007_Paged_Error) {
	if reader==nil || !reader.opened do return 0,0,0,.Invalid_Input
	bits:=a007_cluster_bit(stratum_a,cluster_a)|a007_cluster_bit(stratum_b,cluster_b)
	for ci in 0..<int(reader.chunk_count) {
		entry:=&reader.chunks[ci]
		if entry.first_seq>cursor {chunks_skipped+=1;continue}
		if entry.cluster_bloom & bits == 0 {chunks_skipped+=1;continue}
		payload,read_status:=a007_paged_read_chunk(reader,entry.gen_index,entry.chunk_index)
		if read_status!=.None {return count,chunks_read,chunks_skipped,read_status}
		chunks_read+=1
		at:=0
		for at<len(payload) {
			r,n,s:=a006_v2_decode_record(payload[at:])
			if s!=.Ok || n<=0 || at+n>len(payload) do return count,chunks_read,chunks_skipped,.Record_Invalid
			if r.seq>cursor {break}
			match_a:=r.stratum_id==stratum_a && r.cluster_id==cluster_a
			match_b:=r.stratum_id==stratum_b && r.cluster_id==cluster_b
			if match_a || match_b {
				if count>=len(dst) do return count,chunks_read,chunks_skipped,.Capacity
				dst[count]=r;count+=1
			}
			at+=n
		}
	}
	return count,chunks_read,chunks_skipped,.None
}

