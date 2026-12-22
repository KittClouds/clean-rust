package looking_glass_db

import "core:mem"
import "core:sys/windows"
import ph "../../pharos-substrate/src"

LGCS_HEADER_BYTES :: 64
LGCS_INDEX_ENTRY_BYTES :: 48
LGCS_FOOTER_BYTES :: 64
LGCS_DEFAULT_CHUNK_BYTES :: 4096
LGCS_DEFAULT_LRU_BYTES :: 32*1024*1024
LGCS_MAGIC :: [8]u8{'L','G','C','S','0','1',0,0}
LGCS_FOOTER_MAGIC :: [8]u8{'L','G','C','F','0','1',0,0}
// Format 1 (A007) starts every appended span at a fresh chunk boundary, so a
// ~630 B span occupies a whole chunk on disk. Format 2 (A008) packs spans into
// one contiguous stream: every chunk except the last is exactly chunk_size
// bytes and a span may begin at any chunk offset or straddle chunks. The file
// layout and index entry encoding are unchanged; the version field is what
// stops a format-1-only reader from misreading packed coordinates.
LGCS_FORMAT_V1_CHUNK_ALIGNED :: u32(1)
LGCS_FORMAT_V2_PACKED :: u32(2)

Cold_Span_Coord :: struct { start_chunk: u32, chunk_offset: u32, byte_len: u64 }
Cold_Span_Chunk_Entry :: struct { chunk_id: u32, file_offset: u64, payload_len: u32, digest: [32]u8 }
Cold_Span_Error :: enum u8 { Ok, Invalid_Input, Io, Bad_Header, Bad_Chunk_Digest, Cache_Capacity, Output_Too_Small, Invalid_Utf8_Boundary, Allocation_Failure }

Cold_Span_Store :: struct {
 allocator: mem.Allocator, path: string, file: windows.HANDLE, read_event: windows.HANDLE,
 chunk_size, chunk_count: u32, total_bytes: u64, finalized: bool,
 format_version: u32, pending: []u8, pending_len: int,
 entries: [dynamic]Cold_Span_Chunk_Entry, lru_cap_bytes, lru_live_bytes, lru_peak_bytes: u64,
 cache_bytes: []u8, slot_chunk: []u32, slot_valid: []bool, slot_stamp: []u64,
 chunk_to_slot: map[u32]int, lru_clock: u64,
 cache_hits, cache_misses, evictions, disk_bytes_read, digest_checks: u64,
}

@(private)
cold_put_u32 :: #force_inline proc(dst: []u8, at: int, value: u32) { for i in 0..<4 do dst[at+i] = u8(value >> (8*u32(i))) }
@(private)
cold_put_u64 :: #force_inline proc(dst: []u8, at: int, value: u64) { for i in 0..<8 do dst[at+i] = u8(value >> (8*u64(i))) }
@(private)
cold_get_u32 :: #force_inline proc(src: []u8, at: int) -> u32 { v: u32; for i in 0..<4 do v |= u32(src[at+i]) << (8*u32(i)); return v }
@(private)
cold_get_u64 :: #force_inline proc(src: []u8, at: int) -> u64 { v: u64; for i in 0..<8 do v |= u64(src[at+i]) << (8*u64(i)); return v }

@(private)
cold_path_wide :: proc(path: string, wide: []u16) -> cstring16 {
 if len(path) == 0 || len(wide) < len(path)+1 do return {}
 result := windows.utf8_to_wstring_buf(wide, path)
 if result == nil do return {}
 return result
}
@(private)
cold_read_at :: proc(store: ^Cold_Span_Store, offset: u64, dst: []u8) -> bool {
 if store == nil || store.file == nil || store.file == windows.INVALID_HANDLE_VALUE || store.read_event == nil do return false
 total := 0
 for total < len(dst) {
  ov: windows.OVERLAPPED
  ov.OffsetFull, ov.hEvent = offset+u64(total), store.read_event
  windows.ResetEvent(store.read_event)
  got: windows.DWORD
  ok := windows.ReadFile(store.file, raw_data(dst[total:]), windows.DWORD(len(dst)-total), &got, &ov)
  if !ok && (windows.GetLastError() != windows.ERROR_IO_PENDING || !windows.GetOverlappedResult(store.file, &ov, &got, windows.TRUE)) do return false
  if got == 0 do return false
  total += int(got)
 }
 return true
}
@(private)
cold_write_at :: proc(store: ^Cold_Span_Store, offset: u64, src: []u8) -> bool {
 if store == nil || store.file == nil || store.file == windows.INVALID_HANDLE_VALUE || store.read_event == nil do return false
 total := 0
 for total < len(src) {
  ov: windows.OVERLAPPED
  ov.OffsetFull, ov.hEvent = offset+u64(total), store.read_event
  windows.ResetEvent(store.read_event)
  wrote: windows.DWORD
  ok := windows.WriteFile(store.file, raw_data(src[total:]), windows.DWORD(len(src)-total), &wrote, &ov)
  if !ok && (windows.GetLastError() != windows.ERROR_IO_PENDING || !windows.GetOverlappedResult(store.file, &ov, &wrote, windows.TRUE)) do return false
  if wrote == 0 do return false
  total += int(wrote)
 }
 return true
}

@(private)
cold_header_build :: proc(store: ^Cold_Span_Store, out: []u8) {
 for &b in out[:LGCS_HEADER_BYTES] do b = 0
 magic := LGCS_MAGIC
 copy(out[:8], magic[:])
 cold_put_u32(out, 8, store.format_version); cold_put_u32(out, 12, store.chunk_size)
 cold_put_u32(out, 16, store.chunk_count); cold_put_u64(out, 24, store.total_bytes)
 digest := ph.blake3_hash(out[:32]); copy(out[32:64], digest[:])
}

cold_span_store_create :: proc(path: string, chunk_size: u32 = LGCS_DEFAULT_CHUNK_BYTES, lru_cap_bytes: u64 = LGCS_DEFAULT_LRU_BYTES, allocator := context.allocator, format_version: u32 = LGCS_FORMAT_V2_PACKED) -> (store: Cold_Span_Store, status: Cold_Span_Error) {
 if chunk_size == 0 || (chunk_size & (chunk_size-1)) != 0 || lru_cap_bytes < u64(chunk_size) do return {}, .Invalid_Input
 if format_version != LGCS_FORMAT_V1_CHUNK_ALIGNED && format_version != LGCS_FORMAT_V2_PACKED do return {}, .Invalid_Input
 store.allocator, store.path, store.chunk_size, store.lru_cap_bytes, store.format_version = allocator, path, chunk_size, lru_cap_bytes, format_version
 store.entries = make([dynamic]Cold_Span_Chunk_Entry, 0, 256, allocator)
 if format_version == LGCS_FORMAT_V2_PACKED {
  store.pending = make([]u8, int(chunk_size), allocator)
  if store.pending == nil { delete(store.entries); return {}, .Allocation_Failure }
 }
 wide: [1024]u16
 wpath := cold_path_wide(path, wide[:])
 if wpath == nil do return {}, .Invalid_Input
 store.file = windows.CreateFileW(wpath, windows.GENERIC_READ|windows.GENERIC_WRITE, windows.FILE_SHARE_READ, nil, windows.CREATE_ALWAYS, windows.FILE_FLAG_OVERLAPPED|windows.FILE_FLAG_RANDOM_ACCESS, nil)
 if store.file == nil || store.file == windows.INVALID_HANDLE_VALUE do return {}, .Io
 store.read_event = windows.CreateEventW(nil, windows.TRUE, windows.FALSE, nil)
 if store.read_event == nil || store.read_event == windows.INVALID_HANDLE_VALUE { cold_span_store_close(&store); return {}, .Io }
 header: [LGCS_HEADER_BYTES]u8
 cold_header_build(&store, header[:])
 if !cold_write_at(&store, 0, header[:]) { cold_span_store_close(&store); return {}, .Io }
 return store, .Ok
}

@(private)
cold_flush_pending :: proc(store: ^Cold_Span_Store) -> Cold_Span_Error {
 if store.pending_len == 0 do return .Ok
 payload := store.pending[:store.pending_len]
 id := store.chunk_count
 offset := u64(LGCS_HEADER_BYTES)+u64(id)*u64(store.chunk_size)
 if !cold_write_at(store, offset, payload) do return .Io
 append(&store.entries, Cold_Span_Chunk_Entry{id, offset, u32(len(payload)), ph.blake3_hash(payload)})
 store.chunk_count += 1; store.total_bytes += u64(len(payload)); store.pending_len = 0
 return .Ok
}

cold_span_store_append :: proc(store: ^Cold_Span_Store, raw: []u8) -> (coord: Cold_Span_Coord, status: Cold_Span_Error) {
 if store == nil || store.finalized || len(raw) == 0 do return {}, .Invalid_Input
 if store.format_version == LGCS_FORMAT_V2_PACKED {
  // The open chunk always has room for at least one byte: it is flushed as
  // soon as it fills, so the coordinate names the chunk currently pending.
  coord = {start_chunk=store.chunk_count, chunk_offset=u32(store.pending_len), byte_len=u64(len(raw))}
  at := 0
  for at < len(raw) {
   room := int(store.chunk_size)-store.pending_len
   count := min(room, len(raw)-at)
   copy(store.pending[store.pending_len:store.pending_len+count], raw[at:at+count])
   store.pending_len += count; at += count
   if store.pending_len == int(store.chunk_size) {
    if err := cold_flush_pending(store); err != .Ok do return {}, err
   }
  }
  return coord, .Ok
 }
 coord = {start_chunk=store.chunk_count, byte_len=u64(len(raw))}
 size := int(store.chunk_size)
 for start := 0; start < len(raw); start += size {
  payload := raw[start:min(len(raw), start+size)]
  id := store.chunk_count
  offset := u64(LGCS_HEADER_BYTES)+u64(id)*u64(store.chunk_size)
  if !cold_write_at(store, offset, payload) do return {}, .Io
  append(&store.entries, Cold_Span_Chunk_Entry{id, offset, u32(len(payload)), ph.blake3_hash(payload)})
  store.chunk_count += 1; store.total_bytes += u64(len(payload))
 }
 return coord, .Ok
}

cold_span_store_finalize :: proc(store: ^Cold_Span_Store) -> Cold_Span_Error {
 if store == nil || store.file == nil || store.finalized do return .Invalid_Input
 if store.format_version == LGCS_FORMAT_V2_PACKED {
  if err := cold_flush_pending(store); err != .Ok do return err
 }
	index_offset := u64(LGCS_HEADER_BYTES)+u64(store.chunk_count)*u64(store.chunk_size)
	index_bytes := make([]u8, int(store.chunk_count)*LGCS_INDEX_ENTRY_BYTES, store.allocator)
	if index_bytes == nil do return .Allocation_Failure
	defer delete(index_bytes, store.allocator)
	for entry in store.entries {
		at := int(entry.chunk_id)*LGCS_INDEX_ENTRY_BYTES
		cold_put_u32(index_bytes, at, entry.chunk_id); cold_put_u64(index_bytes, at+4, entry.file_offset); cold_put_u32(index_bytes, at+12, entry.payload_len)
		digest := entry.digest
		copy(index_bytes[at+16:at+48], digest[:])
	}
	if len(index_bytes)>0 && !cold_write_at(store,index_offset,index_bytes) do return .Io
	footer_offset:=index_offset+u64(len(index_bytes))
	footer:[LGCS_FOOTER_BYTES]u8
	for &b in footer[:] do b=0
	footer_magic:=LGCS_FOOTER_MAGIC;copy(footer[:8],footer_magic[:])
	cold_put_u32(footer[:],8,store.format_version);cold_put_u32(footer[:],12,store.chunk_count);cold_put_u64(footer[:],16,store.total_bytes)
	index_digest:=ph.blake3_hash(index_bytes);copy(footer[24:56],index_digest[:])
	footer_digest:=ph.blake3_hash(footer[:56]);copy(footer[56:64],footer_digest[:8])
	if !cold_write_at(store,footer_offset,footer[:]) do return .Io
 header: [LGCS_HEADER_BYTES]u8
 cold_header_build(store, header[:])
 if !cold_write_at(store, 0, header[:]) || !windows.FlushFileBuffers(store.file) do return .Io
 store.finalized = true
 return .Ok
}

@(private)
cold_header_valid :: proc(header: []u8) -> bool {
 if len(header) != LGCS_HEADER_BYTES do return false
 magic := LGCS_MAGIC
 for i in 0..<8 do if header[i] != magic[i] do return false
 version := cold_get_u32(header, 8)
 if version != LGCS_FORMAT_V1_CHUNK_ALIGNED && version != LGCS_FORMAT_V2_PACKED do return false
 digest := ph.blake3_hash(header[:32])
 for i in 0..<32 do if digest[i] != header[32+i] do return false
 return true
}

cold_span_store_open :: proc(path: string, lru_cap_bytes: u64 = LGCS_DEFAULT_LRU_BYTES, allocator := context.allocator) -> (store: Cold_Span_Store, status: Cold_Span_Error) {
 store.allocator, store.path, store.lru_cap_bytes = allocator, path, lru_cap_bytes
 wide: [1024]u16
 wpath := cold_path_wide(path, wide[:])
 if wpath == nil do return {}, .Invalid_Input
 store.file = windows.CreateFileW(wpath, windows.GENERIC_READ, windows.FILE_SHARE_READ, nil, windows.OPEN_EXISTING, windows.FILE_FLAG_OVERLAPPED|windows.FILE_FLAG_RANDOM_ACCESS, nil)
 if store.file == nil || store.file == windows.INVALID_HANDLE_VALUE do return {}, .Io
 store.read_event = windows.CreateEventW(nil, windows.TRUE, windows.FALSE, nil)
 if store.read_event == nil || store.read_event == windows.INVALID_HANDLE_VALUE { cold_span_store_close(&store); return {}, .Io }
 header: [LGCS_HEADER_BYTES]u8
 if !cold_read_at(&store, 0, header[:]) { cold_span_store_close(&store); return {}, .Io }
 if !cold_header_valid(header[:]) { cold_span_store_close(&store); return {}, .Bad_Header }
 store.format_version = cold_get_u32(header[:], 8)
 store.chunk_size, store.chunk_count, store.total_bytes = cold_get_u32(header[:], 12), cold_get_u32(header[:], 16), cold_get_u64(header[:], 24)
 if store.chunk_size == 0 || lru_cap_bytes < u64(store.chunk_size) { cold_span_store_close(&store); return {}, .Cache_Capacity }
 store.entries = make([dynamic]Cold_Span_Chunk_Entry, 0, int(store.chunk_count), allocator)
 index := u64(LGCS_HEADER_BYTES)+u64(store.chunk_count)*u64(store.chunk_size)
	index_bytes := make([]u8, int(store.chunk_count)*LGCS_INDEX_ENTRY_BYTES, allocator)
	if store.entries == nil || index_bytes == nil { delete(index_bytes, allocator); cold_span_store_close(&store); return {}, .Allocation_Failure }
	defer delete(index_bytes, allocator)
	file_size:windows.LARGE_INTEGER
	expected_size:=index+u64(len(index_bytes))+LGCS_FOOTER_BYTES
	if !windows.GetFileSizeEx(store.file,&file_size)||file_size<0||u64(file_size)!=expected_size { cold_span_store_close(&store); return {}, .Bad_Header }
	if len(index_bytes)>0&&!cold_read_at(&store,index,index_bytes) { cold_span_store_close(&store); return {}, .Io }
	footer:[LGCS_FOOTER_BYTES]u8
	if !cold_read_at(&store,index+u64(len(index_bytes)),footer[:]) { cold_span_store_close(&store); return {}, .Io }
	footer_magic:=LGCS_FOOTER_MAGIC;for i in 0..<8 do if footer[i]!=footer_magic[i] { cold_span_store_close(&store);return {},.Bad_Header }
	footer_digest:=ph.blake3_hash(footer[:56]);for i in 0..<8 do if footer[56+i]!=footer_digest[i] { cold_span_store_close(&store);return {},.Bad_Header }
	index_digest:=ph.blake3_hash(index_bytes)
	if cold_get_u32(footer[:],8)!=store.format_version||cold_get_u32(footer[:],12)!=store.chunk_count||cold_get_u64(footer[:],16)!=store.total_bytes { cold_span_store_close(&store);return {},.Bad_Header }
	for i in 0..<32 do if footer[24+i]!=index_digest[i] { cold_span_store_close(&store);return {},.Bad_Header }
	verified_total:u64
 for i in 0..<int(store.chunk_count) {
		at:=i*LGCS_INDEX_ENTRY_BYTES
		entry := Cold_Span_Chunk_Entry{chunk_id=cold_get_u32(index_bytes,at), file_offset=cold_get_u64(index_bytes,at+4), payload_len=cold_get_u32(index_bytes,at+12)}
		copy(entry.digest[:], index_bytes[at+16:at+48])
		if entry.chunk_id != u32(i) || entry.file_offset != u64(LGCS_HEADER_BYTES)+u64(i)*u64(store.chunk_size) || entry.payload_len == 0 || entry.payload_len > store.chunk_size { cold_span_store_close(&store); return {}, .Bad_Header }
		// Packed streams are dense: only the final chunk may be short.
		if store.format_version == LGCS_FORMAT_V2_PACKED && i+1 < int(store.chunk_count) && entry.payload_len != store.chunk_size { cold_span_store_close(&store); return {}, .Bad_Header }
		verified_total+=u64(entry.payload_len)
  append(&store.entries, entry)
 }
	if verified_total!=store.total_bytes { cold_span_store_close(&store);return {},.Bad_Header }
 slots := int(lru_cap_bytes/u64(store.chunk_size))
 store.lru_cap_bytes = u64(slots)*u64(store.chunk_size)
 store.cache_bytes = make([]u8, slots*int(store.chunk_size), allocator)
 store.slot_chunk = make([]u32, slots, allocator); store.slot_valid = make([]bool, slots, allocator); store.slot_stamp = make([]u64, slots, allocator)
 store.chunk_to_slot = make(map[u32]int, slots, allocator)
 if store.cache_bytes == nil || store.slot_chunk == nil || store.slot_valid == nil || store.slot_stamp == nil { cold_span_store_close(&store); return {}, .Allocation_Failure }
 store.finalized = true
 return store, .Ok
}

@(private)
cold_slot_load :: proc(store: ^Cold_Span_Store, chunk_id: u32) -> (slot: int, status: Cold_Span_Error) {
 if store == nil || chunk_id >= store.chunk_count do return -1, .Invalid_Input
 if existing, ok := store.chunk_to_slot[chunk_id]; ok {
  store.cache_hits += 1; store.lru_clock += 1; store.slot_stamp[existing] = store.lru_clock
  return existing, .Ok
 }
 store.cache_misses += 1
 slot = -1
 for i in 0..<len(store.slot_valid) { if !store.slot_valid[i] { slot=i; break } }
 if slot < 0 {
  oldest := max(u64)
  for i in 0..<len(store.slot_stamp) { if store.slot_stamp[i] < oldest { oldest, slot = store.slot_stamp[i], i } }
  if slot < 0 do return -1, .Cache_Capacity
  old_entry := store.entries[int(store.slot_chunk[slot])]
  if store.lru_live_bytes >= u64(old_entry.payload_len) do store.lru_live_bytes -= u64(old_entry.payload_len)
  delete_key(&store.chunk_to_slot, store.slot_chunk[slot]); store.evictions += 1
 }
 store.slot_valid[slot] = false
 entry := store.entries[int(chunk_id)]
	buf := store.cache_bytes[slot*int(store.chunk_size):(slot+1)*int(store.chunk_size)]
 if !cold_read_at(store, entry.file_offset, buf[:int(entry.payload_len)]) do return -1, .Io
 store.disk_bytes_read += u64(entry.payload_len); store.digest_checks += 1
 if ph.blake3_hash(buf[:int(entry.payload_len)]) != entry.digest do return -1, .Bad_Chunk_Digest
 for i := int(entry.payload_len); i < len(buf); i += 1 do buf[i] = 0
 store.slot_valid[slot], store.slot_chunk[slot] = true, chunk_id
 store.lru_live_bytes += u64(entry.payload_len)
 store.lru_peak_bytes = max(store.lru_peak_bytes, store.lru_live_bytes)
 store.lru_clock += 1; store.slot_stamp[slot] = store.lru_clock; store.chunk_to_slot[chunk_id] = slot
 return slot, .Ok
}

cold_span_read_verified :: proc(store: ^Cold_Span_Store, coord: Cold_Span_Coord, start_byte, end_byte: u64, out_buf: []u8) -> (n: int, status: Cold_Span_Error) {
 if store == nil || !store.finalized || end_byte < start_byte || end_byte > coord.byte_len || coord.start_chunk >= store.chunk_count do return 0, .Invalid_Input
 length := end_byte-start_byte
 if length > u64(len(out_buf)) do return 0, .Output_Too_Small
 if length == 0 do return 0, .Ok
 absolute := u64(coord.start_chunk)*u64(store.chunk_size)+u64(coord.chunk_offset)+start_byte
 stop := absolute+length
 if stop < absolute || stop > u64(store.chunk_count)*u64(store.chunk_size) do return 0, .Invalid_Input
 written := 0
 for absolute < stop {
  id := u32(absolute/u64(store.chunk_size)); within := int(absolute%u64(store.chunk_size))
  slot, err := cold_slot_load(store, id)
  if err != .Ok do return 0, err
  entry := store.entries[int(id)]
  if within >= int(entry.payload_len) do return 0, .Invalid_Input
  count := min(int(stop-absolute), int(entry.payload_len)-within)
  copy(out_buf[written:written+count], store.cache_bytes[slot*int(store.chunk_size)+within:slot*int(store.chunk_size)+within+count])
  written += count; absolute += u64(count)
 }
 if !cold_utf8_valid(out_buf[:written]) do return 0, .Invalid_Utf8_Boundary
 return written, .Ok
}

@(private)
cold_utf8_valid :: proc(text: []u8) -> bool {
 i := 0
 for i < len(text) {
  b := text[i]
  if b < 0x80 { i += 1; continue }
  n: int
  if b >= 0xc2 && b <= 0xdf { n=2 } else if b >= 0xe0 && b <= 0xef { n=3 } else if b >= 0xf0 && b <= 0xf4 { n=4 } else { return false }
  if i+n > len(text) do return false
  for j in 1..<n do if (text[i+j]&0xc0) != 0x80 do return false
  if n == 3 && ((b == 0xe0 && text[i+1] < 0xa0) || (b == 0xed && text[i+1] >= 0xa0)) do return false
  if n == 4 && ((b == 0xf0 && text[i+1] < 0x90) || (b == 0xf4 && text[i+1] >= 0x90)) do return false
  i += n
 }
 return true
}

cold_span_store_close :: proc(store: ^Cold_Span_Store) {
 if store == nil do return
 if store.file != nil && store.file != windows.INVALID_HANDLE_VALUE do windows.CloseHandle(store.file)
 if store.read_event != nil && store.read_event != windows.INVALID_HANDLE_VALUE do windows.CloseHandle(store.read_event)
 delete(store.entries); delete(store.pending,store.allocator); delete(store.cache_bytes,store.allocator); delete(store.slot_chunk,store.allocator)
 delete(store.slot_valid,store.allocator); delete(store.slot_stamp,store.allocator); delete(store.chunk_to_slot)
 store^ = {}
}

