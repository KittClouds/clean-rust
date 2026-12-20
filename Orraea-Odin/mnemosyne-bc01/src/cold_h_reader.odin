package mnemosyne_bc01

import "core:sys/windows"
import cbwa "../../cbwa-v2/src"

MAX_SUPPORTED_PAYLOAD_CAP :: u32(1 << 20)
MAX_CACHE_BYTES          :: u64(256 * 1024 * 1024)

Reader_Status :: enum u8 {
	Ok,
	Io_Open,
	Io_Read,
	Io_Size,
	Bad_File_Length,
	Bad_Layout,
	Bad_Index,
	Bad_Index_Root,
	Bad_Envelope,
	Bad_Handoff,
	Bad_Chunk_Index,
	Bad_Chunk_Header,
	Bad_Chunk_Digest,
	Bad_Cache_Config,
}

Expected_Gen_Parent :: struct {
	required_tier:        cbwa.Continuation_Equiv_Tier,
	active_parent_gen_id: u64,
	active_parent_digest: [32]u8,
}

Chunk_Index_Entry :: struct {
	index:        u32,
	first_seq:    u32,
	record_count: u32,
	payload_len:  u32,
	offset:       u64,
	digest:       [32]u8,
}

Chunk_Cache_Slot :: struct {
	valid:       bool,
	chunk_idx:   u32,
	payload_len: u32,
	lru_stamp:   u64,
	raw_buf:     []u8,
}

Reader_Telemetry :: struct {
	open_read_bytes:  u64,
	open_sha_checks:  u64,
	query_read_bytes: u64,
	query_sha_checks: u64,
	cache_hits:       u64,
	cache_misses:     u64,
}

Cold_H_Reader :: struct {
	handle:        windows.HANDLE,
	read_event:    windows.HANDLE,
	is_open:       bool,
	header:        File_Header,
	envelope:      cbwa.Sealed_Gen_Envelope,
	file_bytes:    u64,
	chunks:        []Chunk_Index_Entry,
	scratch_buf:   []u8,
	cache:         []Chunk_Cache_Slot,
	cache_storage: []u8,
	lru_clock:     u64,
	telemetry:     Reader_Telemetry,
}

@(private)
reader_read_at :: proc(h, event: windows.HANDLE, offset: u64, dst: []u8) -> Reader_Status {
	if h == nil || h == windows.INVALID_HANDLE_VALUE || event == nil || len(dst) == 0 {
		if len(dst) == 0 do return .Ok
		return .Io_Read
	}
	total := 0
	for total < len(dst) {
		count := windows.DWORD(min(len(dst)-total, 0x4000_0000))
		ov: windows.OVERLAPPED
		ov.OffsetFull = offset + u64(total)
		ov.hEvent = event
		windows.ResetEvent(event)
		read: windows.DWORD
		ok := windows.ReadFile(h, raw_data(dst[total:]), count, &read, &ov)
		if !ok {
			if windows.GetLastError() != windows.ERROR_IO_PENDING do return .Io_Read
			if !windows.GetOverlappedResult(h, &ov, &read, windows.TRUE) do return .Io_Read
		}
		if read == 0 do return .Io_Read
		total += int(read)
	}
	return .Ok
}

@(private)
reader_zero :: proc(bytes: []u8) -> bool {
	acc: u8 = 0
	for b in bytes do acc |= b
	return acc == 0
}

@(private)
reader_equal :: proc(a, b: []u8) -> bool {
	if len(a) != len(b) do return false
	for i in 0..<len(a) do if a[i] != b[i] do return false
	return true
}

@(private)
reader_cache_tick :: proc(reader: ^Cold_H_Reader) -> u64 {
	if reader.lru_clock == max(u64) {
		minimum := max(u64)
		for &slot in reader.cache {
			if slot.valid && slot.lru_stamp < minimum do minimum = slot.lru_stamp
		}
		if minimum == max(u64) {
			reader.lru_clock = 0
		} else {
			for &slot in reader.cache {
				if slot.valid do slot.lru_stamp -= minimum
			}
			reader.lru_clock -= minimum
		}
	}
	reader.lru_clock += 1
	return reader.lru_clock
}

cold_h_close :: proc(reader: ^Cold_H_Reader) {
	if reader == nil do return
	if reader.handle != nil && reader.handle != windows.INVALID_HANDLE_VALUE {
		windows.CloseHandle(reader.handle)
	}
	if reader.read_event != nil && reader.read_event != windows.INVALID_HANDLE_VALUE {
		windows.CloseHandle(reader.read_event)
	}
	if len(reader.chunks) > 0 do delete(reader.chunks)
	if len(reader.cache) > 0 do delete(reader.cache)
	if len(reader.cache_storage) > 0 do delete(reader.cache_storage)
	if len(reader.scratch_buf) > 0 do delete(reader.scratch_buf)
	reader^ = {}
}

// Opens a canonical a009 Cold-H file with positional reads. Passing nil for
// expected_parent skips only the optional generation-chain comparison.
cold_h_open :: proc(
	path: string,
	cache_slots: u32,
	expected_parent: ^Expected_Gen_Parent,
) -> (reader: Cold_H_Reader, status: Reader_Status) {
	if cache_slots > 4096 do return {}, .Bad_Cache_Config
	defer if status != .Ok do cold_h_close(&reader)

	wide: [4096]u16
	wpath := windows.utf8_to_wstring_buf(wide[:], path)
	if wpath == nil do return {}, .Io_Open
	h := windows.CreateFileW(
		wpath,
		windows.GENERIC_READ,
		windows.FILE_SHARE_READ,
		nil,
		windows.OPEN_EXISTING,
		windows.FILE_FLAG_OVERLAPPED | windows.FILE_FLAG_RANDOM_ACCESS,
		nil,
	)
	if h == nil || h == windows.INVALID_HANDLE_VALUE do return {}, .Io_Open
	reader.handle = h
	size: windows.LARGE_INTEGER
	if !windows.GetFileSizeEx(h, &size) || size < 0 {
		status = .Io_Size
		return
	}
	reader.file_bytes = u64(size)
	if reader.file_bytes < u64(FILE_HEADER_BYTES+ENVELOPE_BYTES+INDEX_HEADER_BYTES) {
		status = .Bad_File_Length
		return
	}
	event := windows.CreateEventW(nil, windows.TRUE, windows.FALSE, nil)
	if event == nil || event == windows.INVALID_HANDLE_VALUE {
		status = .Io_Open
		return
	}
	reader.read_event = event

	header_bytes: [FILE_HEADER_BYTES]u8
	status = reader_read_at(h, event, 0, header_bytes[:])
	if status != .Ok do return
	reader.telemetry.open_read_bytes += FILE_HEADER_BYTES
	decoded_header, header_status := decode_file_header(header_bytes[:])
	reader.header = decoded_header
	reader.telemetry.open_sha_checks += 1
	if header_status != .Ok {
		status = .Bad_Layout
		return
	}
	if reader.header.file_total_bytes != reader.file_bytes {
		status = .Bad_File_Length
		return
	}
	if reader.header.payload_chunk_cap < RECORD_BYTES || reader.header.payload_chunk_cap > MAX_SUPPORTED_PAYLOAD_CAP {
		status = .Bad_Layout
		return
	}

	envelope_bytes: [ENVELOPE_BYTES]u8
	status = reader_read_at(h, event, FILE_HEADER_BYTES, envelope_bytes[:])
	if status != .Ok do return
	reader.telemetry.open_read_bytes += ENVELOPE_BYTES
	decoded_envelope, env_ok := decode_envelope(envelope_bytes[:])
	reader.envelope = decoded_envelope
	reader.telemetry.open_sha_checks += 1
	if !env_ok || reader.envelope.envelope_digest != reader.header.envelope_digest {
		status = .Bad_Envelope
		return
	}
	if reader.envelope.cold_archive_digest != reader.header.chunk_root_digest {
		status = .Bad_Envelope
		return
	}

	if expected_parent != nil {
		handoff := cbwa.verify_gen_chain_handoff(
			&reader.envelope,
			expected_parent.required_tier,
			expected_parent.active_parent_gen_id,
			expected_parent.active_parent_digest,
		)
		if handoff != .Ok {
			status = .Bad_Handoff
			return
		}
	}

	records_per_chunk := u64(reader.header.payload_chunk_cap / RECORD_BYTES)
	if records_per_chunk == 0 {
		status = .Bad_Layout
		return
	}
	expected_chunk_count := u64(reader.header.record_count) / records_per_chunk
	if u64(reader.header.record_count)%records_per_chunk != 0 do expected_chunk_count += 1
	if expected_chunk_count != u64(reader.header.chunk_count) {
		status = .Bad_Layout
		return
	}
	table_bytes, mul_ok := checked_mul_u64(u64(reader.header.chunk_count), INDEX_DIGEST_BYTES)
	if !mul_ok || table_bytes > u64(max(int)-INDEX_HEADER_BYTES) {
		status = .Bad_Layout
		return
	}
	index_end, add_ok := checked_add_u64(reader.header.index_offset, INDEX_HEADER_BYTES)
	if !add_ok {
		status = .Bad_Layout
		return
	}
	index_end, add_ok = checked_add_u64(index_end, table_bytes)
	if !add_ok || index_end != reader.file_bytes || reader.header.index_offset < u64(FILE_HEADER_BYTES+ENVELOPE_BYTES) {
		status = .Bad_File_Length
		return
	}
	index_len := int(INDEX_HEADER_BYTES) + int(table_bytes)
	index_bytes := make([]u8, index_len, context.allocator)
	defer delete(index_bytes)
	status = reader_read_at(h, event, reader.header.index_offset, index_bytes)
	if status != .Ok do return
	reader.telemetry.open_read_bytes += u64(index_len)
	index_header := index_bytes[:INDEX_HEADER_BYTES]
	index_magic := INDEX_MAGIC
	if !reader_equal(index_header[0:8], index_magic[:]) ||
		get_u32_le(index_header, 8) != reader.header.chunk_count ||
		get_u32_le(index_header, 12) != u32(table_bytes) ||
		!reader_equal(index_header[16:48], reader.header.chunk_root_digest[:]) ||
		!reader_zero(index_header[48:64]) {
		status = .Bad_Index
		return
	}
	table := index_bytes[INDEX_HEADER_BYTES:]
	if sha256_bytes(table) != reader.header.chunk_root_digest {
		reader.telemetry.open_sha_checks += 1
		status = .Bad_Index_Root
		return
	}
	reader.telemetry.open_sha_checks += 1

	if reader.header.chunk_count > 0 {
		reader.chunks = make([]Chunk_Index_Entry, int(reader.header.chunk_count), context.allocator)
	}
	offset := u64(FILE_HEADER_BYTES + ENVELOPE_BYTES)
	first_seq: u64 = 0
	for i in 0..<int(reader.header.chunk_count) {
		count := min(records_per_chunk, u64(reader.header.record_count)-first_seq)
		payload_bytes, payload_ok := checked_mul_u64(count, u64(RECORD_BYTES))
		if !payload_ok || count == 0 || payload_bytes > u64(max(u32)) {
			status = .Bad_Layout
			return
		}
		end, end_ok := checked_add_u64(offset, CHUNK_HEADER_BYTES+payload_bytes)
		if !end_ok || end > reader.header.index_offset {
			status = .Bad_Layout
			return
		}
		entry := Chunk_Index_Entry{
			index = u32(i),
			first_seq = u32(first_seq),
			record_count = u32(count),
			payload_len = u32(payload_bytes),
			offset = offset,
		}
		copy(entry.digest[:], table[i*32:(i+1)*32])
		reader.chunks[i] = entry
		offset = end
		first_seq += count
	}
	if first_seq != u64(reader.header.record_count) || offset != reader.header.index_offset {
		status = .Bad_Layout
		return
	}

	chunk_buf_bytes := int(CHUNK_HEADER_BYTES + u64(reader.header.payload_chunk_cap))
	if cache_slots == 0 {
		reader.scratch_buf = make([]u8, chunk_buf_bytes, context.allocator)
	} else {
		storage_bytes_u64 := u64(chunk_buf_bytes) * u64(cache_slots)
		if storage_bytes_u64 > MAX_CACHE_BYTES {
			status = .Bad_Cache_Config
			return
		}
		reader.cache = make([]Chunk_Cache_Slot, int(cache_slots), context.allocator)
		storage_bytes := int(storage_bytes_u64)
		reader.cache_storage = make([]u8, storage_bytes, context.allocator)
		for i in 0..<int(cache_slots) {
			lo := i * chunk_buf_bytes
			reader.cache[i].raw_buf = reader.cache_storage[lo:lo+chunk_buf_bytes]
		}
	}
	reader.is_open = true
	status = .Ok
	return
}

@(private)
verify_chunk_bytes :: proc(entry: ^Chunk_Index_Entry, bytes: []u8) -> Reader_Status {
	if len(bytes) < CHUNK_HEADER_BYTES+int(entry.payload_len) do return .Bad_Chunk_Header
	hdr := bytes[:CHUNK_HEADER_BYTES]
	chunk_magic := CHUNK_MAGIC
	if !reader_equal(hdr[0:8], chunk_magic[:]) ||
		get_u32_le(hdr, 8) != entry.index ||
		get_u32_le(hdr, 12) != entry.record_count ||
		get_u32_le(hdr, 16) != entry.payload_len ||
		get_u32_le(hdr, 20) != 0 ||
		!reader_equal(hdr[24:56], entry.digest[:]) ||
		!reader_zero(hdr[56:64]) {
		return .Bad_Chunk_Header
	}
	payload := bytes[CHUNK_HEADER_BYTES:CHUNK_HEADER_BYTES+int(entry.payload_len)]
	if sha256_two(hdr[0:24], payload) != entry.digest do return .Bad_Chunk_Digest
	return .Ok
}

cold_h_read_chunk :: proc(reader: ^Cold_H_Reader, chunk_idx: u32) -> (payload: []u8, status: Reader_Status) {
	if reader == nil || !reader.is_open || chunk_idx >= u32(len(reader.chunks)) do return nil, .Bad_Chunk_Index
	entry := &reader.chunks[chunk_idx]
	if len(reader.cache) > 0 {
		for &slot in reader.cache {
			if slot.valid && slot.chunk_idx == chunk_idx {
				slot.lru_stamp = reader_cache_tick(reader)
				reader.telemetry.cache_hits += 1
				return slot.raw_buf[CHUNK_HEADER_BYTES:CHUNK_HEADER_BYTES+int(slot.payload_len)], .Ok
			}
		}
	}
	reader.telemetry.cache_misses += 1
	target: []u8
	chosen: ^Chunk_Cache_Slot
	if len(reader.cache) == 0 {
		target = reader.scratch_buf
	} else {
		chosen = &reader.cache[0]
		for &slot in reader.cache {
			if !slot.valid {
				chosen = &slot
				break
			}
			if slot.lru_stamp < chosen.lru_stamp do chosen = &slot
		}
		chosen.valid = false
		target = chosen.raw_buf
	}
	read_len := CHUNK_HEADER_BYTES+int(entry.payload_len)
	if len(target) < read_len do return nil, .Bad_Cache_Config
	status = reader_read_at(reader.handle, reader.read_event, entry.offset, target[:read_len])
	if status != .Ok do return nil, status
	reader.telemetry.query_read_bytes += u64(read_len)
	reader.telemetry.query_sha_checks += 1
	status = verify_chunk_bytes(entry, target[:read_len])
	if status != .Ok do return nil, status
	if chosen != nil {
		chosen.chunk_idx = chunk_idx
		chosen.payload_len = entry.payload_len
		chosen.lru_stamp = reader_cache_tick(reader)
		chosen.valid = true
	}
	return target[CHUNK_HEADER_BYTES:read_len], .Ok
}

reader_reset_query_telemetry :: proc(reader: ^Cold_H_Reader) {
	if reader == nil do return
	reader.telemetry.query_read_bytes = 0
	reader.telemetry.query_sha_checks = 0
	reader.telemetry.cache_hits = 0
	reader.telemetry.cache_misses = 0
}

reader_chunk_for_seq :: proc(reader: ^Cold_H_Reader, seq: u64) -> (u32, bool) {
	if reader == nil || seq >= u64(reader.header.record_count) do return 0, false
	per_chunk := u64(reader.header.payload_chunk_cap / RECORD_BYTES)
	if per_chunk == 0 do return 0, false
	idx := seq / per_chunk
	if idx >= u64(len(reader.chunks)) do return 0, false
	return u32(idx), true
}

reader_get_record :: proc(payload: []u8, record_index: u32) -> (record: Cold_H_Record, ok: bool) {
	offset := int(record_index) * int(RECORD_BYTES)
	if offset < 0 || offset+int(RECORD_BYTES) > len(payload) do return {}, false
	bytes := payload[offset:offset+int(RECORD_BYTES)]
	record.seq = get_u64_le(bytes, 0)
	record.item_id = get_u32_le(bytes, 8)
	record.kind = bytes[12]
	record.root = bytes[13]
	record.outcome = u16(bytes[14]) | (u16(bytes[15]) << 8)
	record.tick = get_u64_le(bytes, 16)
	return record, true
}
