package mnemosyne_bc01

import "core:crypto/sha2"
import "core:os"
import "core:sys/windows"

A004_WAL_MAGIC :: [4]u8{'M', 'W', 'A', 'L'}
A004_WAL_HEADER_BYTES :: 60
A004_WAL_TRAILER_BYTES :: 4
A004_WAL_FIXED_BYTES :: A004_WAL_HEADER_BYTES + A004_WAL_TRAILER_BYTES
A004_WAL_PAYLOAD_BYTES :: int(RECORD_BYTES)

Wal_Sync_Mode :: enum u8 {
	Flush_Every_Append,
	Flush_On_Seal,
}

Recovery_Mode :: enum u8 {
	Refuse_Torn_Tail,
	Recover_Truncate_Tail,
}

Wal_Error :: enum u8 {
	None,
	Io_Error,
	Wal_Torn_Tail,
	Wal_Midstream_Corruption,
	Wal_Gen_Mismatch,
	Wal_Seq_Discontinuity,
	Invalid_Retraction_Target,
	Invalid_Retraction_Kind,
	Wal_Record_Capacity,
}

Wal_Scan_Result :: struct {
	status:       Wal_Error,
	valid_bytes:  u64,
	record_count: u32,
	last_seq:     u64,
	tail_cut:     bool,
}

@(private)
a004_put_u16 :: #force_inline proc(bytes: []u8, offset: int, value: u16) {
	for i in 0..<2 do bytes[offset+i] = u8(value >> uint(i*8))
}

@(private)
a004_put_u32 :: #force_inline proc(bytes: []u8, offset: int, value: u32) {
	for i in 0..<4 do bytes[offset+i] = u8(value >> uint(i*8))
}

@(private)
a004_put_u64 :: #force_inline proc(bytes: []u8, offset: int, value: u64) {
	for i in 0..<8 do bytes[offset+i] = u8(value >> uint(i*8))
}

@(private)
a004_get_u16 :: #force_inline proc(bytes: []u8, offset: int) -> u16 {
	return u16(bytes[offset]) | u16(bytes[offset+1]) << 8
}

@(private)
a004_get_u32 :: #force_inline proc(bytes: []u8, offset: int) -> u32 {
	value: u32 = 0
	for i in 0..<4 do value |= u32(bytes[offset+i]) << uint(i*8)
	return value
}

@(private)
a004_get_u64 :: #force_inline proc(bytes: []u8, offset: int) -> u64 {
	value: u64 = 0
	for i in 0..<8 do value |= u64(bytes[offset+i]) << uint(i*8)
	return value
}

@(private)
a004_sha256_pair :: proc(first, second: []u8) -> (digest: [32]u8) {
	ctx: sha2.Context_256
	sha2.init_256(&ctx)
	if len(first) > 0 do sha2.update(&ctx, first)
	if len(second) > 0 do sha2.update(&ctx, second)
	sha2.final(&ctx, digest[:])
	return
}

@(private)
a004_encode_record :: proc(record: Cold_H_Record, bytes: []u8) -> bool {
	if len(bytes) < int(RECORD_BYTES) do return false
	a004_put_u64(bytes, 0, record.seq)
	a004_put_u32(bytes, 8, record.item_id)
	bytes[12] = record.kind
	bytes[13] = record.root
	a004_put_u16(bytes, 14, record.outcome)
	a004_put_u64(bytes, 16, record.tick)
	return true
}

@(private)
a004_decode_record :: proc(bytes: []u8) -> (record: Cold_H_Record, ok: bool) {
	if len(bytes) < int(RECORD_BYTES) do return {}, false
	record.seq = a004_get_u64(bytes, 0)
	record.item_id = a004_get_u32(bytes, 8)
	record.kind = bytes[12]
	record.root = bytes[13]
	record.outcome = a004_get_u16(bytes, 14)
	record.tick = a004_get_u64(bytes, 16)
	return record, true
}

wal_encode_frame :: proc(dst: []u8, gen_id: u64, record: Cold_H_Record) -> int {
	total := A004_WAL_FIXED_BYTES + A004_WAL_PAYLOAD_BYTES
	if len(dst) < total do return 0
	for &b in dst[:total] do b = 0
	magic := A004_WAL_MAGIC
	copy(dst[0:4], magic[:])
	a004_put_u64(dst, 4, gen_id)
	a004_put_u64(dst, 12, record.seq)
	a004_put_u32(dst, 20, u32(RECORD_BYTES))
	dst[24] = record.kind
	dst[25] = 0
	a004_put_u16(dst, 26, 0)
	if !a004_encode_record(record, dst[A004_WAL_HEADER_BYTES:A004_WAL_HEADER_BYTES+A004_WAL_PAYLOAD_BYTES]) do return 0
	digest := a004_sha256_pair(dst[0:28], dst[A004_WAL_HEADER_BYTES:A004_WAL_HEADER_BYTES+A004_WAL_PAYLOAD_BYTES])
	copy(dst[28:60], digest[:])
	a004_put_u32(dst, total-A004_WAL_TRAILER_BYTES, u32(total))
	return total
}

@(private)
wal_frame_valid :: proc(bytes: []u8, offset: int, expected_gen, expected_seq: u64) -> (record: Cold_H_Record, next: int, status: Wal_Error) {
	remaining := len(bytes)-offset
	if remaining < A004_WAL_FIXED_BYTES do return {}, offset, .Wal_Torn_Tail
	if bytes[offset] != A004_WAL_MAGIC[0] || bytes[offset+1] != A004_WAL_MAGIC[1] ||
		bytes[offset+2] != A004_WAL_MAGIC[2] || bytes[offset+3] != A004_WAL_MAGIC[3] {
		return {}, offset, .Wal_Torn_Tail
	}
	gen_id := a004_get_u64(bytes, offset+4)
	seq := a004_get_u64(bytes, offset+12)
	payload_len := a004_get_u32(bytes, offset+20)
	if payload_len != u32(RECORD_BYTES) || bytes[offset+25] != 0 || a004_get_u16(bytes, offset+26) != 0 {
		return {}, offset, .Wal_Torn_Tail
	}
	total := A004_WAL_FIXED_BYTES+int(payload_len)
	if remaining < total do return {}, offset, .Wal_Torn_Tail
	if gen_id != expected_gen do return {}, offset, .Wal_Gen_Mismatch
	if seq != expected_seq do return {}, offset, .Wal_Seq_Discontinuity
	frame := bytes[offset:offset+total]
	payload := frame[A004_WAL_HEADER_BYTES:A004_WAL_HEADER_BYTES+int(payload_len)]
	stored := frame[28:60]
	digest := a004_sha256_pair(frame[0:28], payload)
	if !equal_bytes(stored, digest[:]) || a004_get_u32(frame, total-A004_WAL_TRAILER_BYTES) != u32(total) {
		return {}, offset, .Wal_Torn_Tail
	}
	decoded, ok := a004_decode_record(payload)
	if !ok || decoded.seq != seq || decoded.kind != frame[24] do return {}, offset, .Wal_Torn_Tail
	if decoded.kind != OBSERVATION_KIND && decoded.kind != RETRACTION_KIND do return {}, offset, .Wal_Torn_Tail
	return decoded, offset+total, .None
}

@(private)
wal_has_valid_later_frame :: proc(bytes: []u8, start, expected_gen, last_seq: u64) -> bool {
	if start >= u64(len(bytes)) do return false
	for off in int(start)..<len(bytes) {
		if off+20 > len(bytes) || bytes[off] != 'M' do continue
		if bytes[off+1] != 'W' || bytes[off+2] != 'A' || bytes[off+3] != 'L' do continue
		candidate_seq := a004_get_u64(bytes, off+12)
		if candidate_seq <= last_seq do continue
		_, _, status := wal_frame_valid(bytes, off, expected_gen, candidate_seq)
		if status == .None do return true
	}
	return false
}

wal_scan_frames :: proc(bytes: []u8, expected_gen, first_seq: u64, output: []Cold_H_Record) -> Wal_Scan_Result {
	result := Wal_Scan_Result{status = .None, last_seq = first_seq-1}
	off := 0
	expected_seq := first_seq
	for off < len(bytes) {
		record, next, status := wal_frame_valid(bytes, off, expected_gen, expected_seq)
		if status != .None {
			remaining := len(bytes)-off
			midstream := wal_has_valid_later_frame(bytes, u64(off+1), expected_gen, result.last_seq)
			if !midstream && status == .Wal_Torn_Tail && remaining >= A004_WAL_FIXED_BYTES {
				payload_len := a004_get_u32(bytes, off+20)
				if payload_len == u32(RECORD_BYTES) {
					declared_end := off+A004_WAL_FIXED_BYTES+int(payload_len)
					if declared_end < len(bytes) do midstream = true
				}
			}
			if midstream { result.status = .Wal_Midstream_Corruption } else { result.status = .Wal_Torn_Tail }
			result.valid_bytes = u64(off)
			result.tail_cut = true
			return result
		}
		if int(result.record_count) >= len(output) {
			result.status = .Wal_Record_Capacity
			result.valid_bytes = u64(off)
			return result
		}
		if record.kind == OBSERVATION_KIND {
		if record.root > 1 || record.outcome > 1 {
			result.status = .Wal_Torn_Tail
			result.valid_bytes = u64(off)
			return result
		}
		} else if record.tick >= record.seq {
			result.status = .Invalid_Retraction_Target
			result.valid_bytes = u64(off)
			return result
		}
		output[int(result.record_count)] = record
		result.record_count += 1
		result.last_seq = record.seq
		expected_seq += 1
		off = next
	}
	result.valid_bytes = u64(off)
	return result
}

@(private)
wal_path_to_wide :: proc(path: string, wide: []u16) -> windows.wstring {
	if len(wide) < 2 do return nil
	return windows.utf8_to_wstring_buf(wide, path)
}

wal_append_bytes :: proc(path: string, bytes: []u8, sync: bool) -> bool {
	if len(bytes) == 0 do return true
	wide: [4096]u16
	wpath := wal_path_to_wide(path, wide[:])
	if wpath == nil do return false
	h := windows.CreateFileW(wpath, windows.GENERIC_WRITE, windows.FILE_SHARE_READ, nil, windows.OPEN_ALWAYS, windows.FILE_ATTRIBUTE_NORMAL, nil)
	if h == nil || h == windows.INVALID_HANDLE_VALUE do return false
	defer windows.CloseHandle(h)
	if !windows.SetFilePointerEx(h, windows.LARGE_INTEGER(0), nil, windows.FILE_END) do return false
	written: windows.DWORD
	if !windows.WriteFile(h, raw_data(bytes), windows.DWORD(len(bytes)), &written, nil) || int(written) != len(bytes) do return false
	if sync && !windows.FlushFileBuffers(h) do return false
	return true
}

wal_append_record :: proc(path: string, gen_id: u64, record: Cold_H_Record, mode: Wal_Sync_Mode) -> bool {
	frame: [A004_WAL_FIXED_BYTES+A004_WAL_PAYLOAD_BYTES]u8
	n := wal_encode_frame(frame[:], gen_id, record)
	if n == 0 do return false
	return wal_append_bytes(path, frame[:n], mode == .Flush_Every_Append)
}

@(private)
wal_truncate_file :: proc(path: string, length: u64) -> bool {
	wide: [4096]u16
	wpath := wal_path_to_wide(path, wide[:])
	if wpath == nil do return false
	h := windows.CreateFileW(wpath, windows.GENERIC_WRITE, windows.FILE_SHARE_READ, nil, windows.OPEN_EXISTING, windows.FILE_ATTRIBUTE_NORMAL, nil)
	if h == nil || h == windows.INVALID_HANDLE_VALUE do return false
	defer windows.CloseHandle(h)
	if !windows.SetFilePointerEx(h, windows.LARGE_INTEGER(length), nil, windows.FILE_BEGIN) do return false
	ok := windows.SetEndOfFile(h)
	return bool(ok)
}

wal_flush_file :: proc(path: string) -> bool {
	wide: [4096]u16
	wpath := wal_path_to_wide(path, wide[:])
	if wpath == nil do return false
	h := windows.CreateFileW(wpath, windows.GENERIC_WRITE, windows.FILE_SHARE_READ, nil, windows.OPEN_EXISTING, windows.FILE_ATTRIBUTE_NORMAL, nil)
	if h == nil || h == windows.INVALID_HANDLE_VALUE do return false
	defer windows.CloseHandle(h)
	return bool(windows.FlushFileBuffers(h))
}

wal_recover_file :: proc(path: string, expected_gen, first_seq: u64, mode: Recovery_Mode, output: []Cold_H_Record) -> (result: Wal_Scan_Result) {
	bytes, err := os.read_entire_file(path, context.allocator)
	if err != nil { result.status = .Io_Error; return }
	defer delete(bytes)
	result = wal_scan_frames(bytes, expected_gen, first_seq, output)
	if result.status == .Wal_Midstream_Corruption || result.status == .Wal_Gen_Mismatch ||
		result.status == .Wal_Seq_Discontinuity || result.status == .Invalid_Retraction_Target ||
		result.status == .Wal_Record_Capacity {
		return
	}
	if result.status == .Wal_Torn_Tail {
		if mode == .Refuse_Torn_Tail do return
		if !wal_truncate_file(path, result.valid_bytes) { result.status = .Io_Error; return }
		result.status = .None
	}
	return
}
