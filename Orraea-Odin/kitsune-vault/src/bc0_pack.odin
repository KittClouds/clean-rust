package kitsune_vault

import "core:fmt"
import "core:mem"
import "core:slice"
import "core:sync"
import "core:sys/windows"
import ps "../../pharos-substrate/src"

pack_file_path :: proc(packs_dir: string, pack_id: u32, allocator := context.allocator) -> string {
	return fmt.aprintf("%s/pack-%06d.kpak", packs_dir, pack_id, allocator = allocator)
}

bao_file_path :: proc(bao_dir: string, bao_id: u32, allocator := context.allocator) -> string {
	return fmt.aprintf("%s/bao-%06d.kbao", bao_dir, bao_id, allocator = allocator)
}

@(private)
zero_pad_bytes := [64]u8{}

bc0_write_frame_at :: proc(
	h: windows.HANDLE,
	offset: u64,
	payload: []u8,
	flags: u32,
	commit_seq: u64,
	payload_blake3: [32]u8,
) -> (u64, Vault_Error) {
	byte_len := u64(len(payload))
	pad_len := pad_len_64(byte_len)
	frame_len := FRAME_HEADER_SIZE + byte_len + pad_len

	hdr := Pack_Frame_Header{
		magic      = KFRM_MAGIC,
		flags      = flags,
		byte_len   = byte_len,
		blake3_32  = payload_blake3,
		commit_seq = commit_seq,
		reserved   = 0,
	}
	hdr_bytes := (^[size_of(Pack_Frame_Header)]u8)(&hdr)[:]
	if err := win_write_at(h, offset, hdr_bytes); err != .None {
		return 0, err
	}
	if byte_len > 0 {
		if err := win_write_at(h, offset + FRAME_HEADER_SIZE, payload); err != .None {
			return 0, err
		}
	}
	if pad_len > 0 {
		if err := win_write_at(h, offset + FRAME_HEADER_SIZE + byte_len, zero_pad_bytes[:int(pad_len)]); err != .None {
			return 0, err
		}
	}
	return frame_len, .None
}

// Gets or opens a cached OVERLAPPED read-only handle for `pack_id` (thread-safe).
bc0_get_pack_reader :: proc(v: ^Vault, pack_id: u32) -> (windows.HANDLE, Vault_Error) {
	sync.mutex_lock(&v.reader_lock)
	defer sync.mutex_unlock(&v.reader_lock)

	if existing, ok := v.pack_readers[pack_id]; ok {
		return existing.handle, .None
	}

	p_path := pack_file_path(v.packs_dir, pack_id, context.allocator)
	defer delete(p_path)

	is_active := (pack_id == v.state.active_pack_id)
	h, err := win_open_overlapped_reader(p_path, is_active)
	if err != .None do return nil, err

	v.pack_readers[pack_id] = Pack_Reader_Handle{
		pack_id = pack_id,
		handle  = h,
		sealed  = !is_active,
	}
	return h, .None
}

bc0_get_bao_reader :: proc(v: ^Vault, bao_id: u32) -> (windows.HANDLE, Vault_Error) {
	sync.mutex_lock(&v.reader_lock)
	defer sync.mutex_unlock(&v.reader_lock)

	if existing, ok := v.bao_readers[bao_id]; ok {
		return existing, .None
	}

	b_path := bao_file_path(v.bao_dir, bao_id, context.allocator)
	defer delete(b_path)

	is_active := (bao_id == v.state.active_bao_id)
	h, err := win_open_overlapped_reader(b_path, is_active)
	if err != .None do return nil, err

	v.bao_readers[bao_id] = h
	return h, .None
}

bc0_invalidate_pack_reader :: proc(v: ^Vault, pack_id: u32) {
	sync.mutex_lock(&v.reader_lock)
	defer sync.mutex_unlock(&v.reader_lock)
	if pr, ok := v.pack_readers[pack_id]; ok {
		h := pr.handle
		win_close_handle(&h)
		delete_key(&v.pack_readers, pack_id)
	}
}

bc0_close_all_readers :: proc(v: ^Vault) {
	sync.mutex_lock(&v.reader_lock)
	defer sync.mutex_unlock(&v.reader_lock)
	for _, pr in v.pack_readers {
		h := pr.handle
		win_close_handle(&h)
	}
	clear(&v.pack_readers)
	for _, bh in v.bao_readers {
		h := bh
		win_close_handle(&h)
	}
	clear(&v.bao_readers)
}

// Seals `pack_id` at `cursor_offset` by writing a 128-byte KFRM seal footer,
// truncating away unused preallocated bytes, flushing, closing the write handle,
// and optionally marking the sealed `.kpak` read-only.
bc0_seal_pack :: proc(
	v: ^Vault,
	pack_id: u32,
	write_handle: ^windows.HANDLE,
	cursor_offset: u64,
	frame_count: u32,
	commit_seq_max: u64,
	cum_hash: [32]u8,
) -> Vault_Error {
	seal := Pack_Seal_Payload{
		seal_tag          = KSEAL_TAG,
		pack_id           = pack_id,
		frame_count       = frame_count,
		data_end_offset   = cursor_offset,
		commit_seq_max    = commit_seq_max,
		cumulative_blake3 = cum_hash,
	}
	seal_bytes := (^[size_of(Pack_Seal_Payload)]u8)(&seal)[:]
	seal_b3 := ps.blake3_hash(seal_bytes)

	seal_frame_len, w_err := bc0_write_frame_at(
		write_handle^,
		cursor_offset,
		seal_bytes,
		FRAME_FLAG_SEAL_FOOTER,
		commit_seq_max,
		seal_b3,
	)
	if w_err != .None do return w_err

	final_size := cursor_offset + seal_frame_len
	if err := win_set_eof(write_handle^, final_size); err != .None {
		return err
	}
	if err := win_flush(write_handle^); err != .None {
		return err
	}

	// Close cached OVERLAPPED reader opened with FILE_SHARE_WRITE before setting read-only
	bc0_invalidate_pack_reader(v, pack_id)
	win_close_handle(write_handle)

	if v.cfg.read_only_sealed {
		p_path := pack_file_path(v.packs_dir, pack_id, context.allocator)
		defer delete(p_path)
		if err := win_set_read_only(p_path, true); err != .None {
			return err
		}
	}
	return .None
}

// Self-verifying byte-0 scan of any `.kpak` file without requiring `bc1.sqlite`.
bc0_scan_pack :: proc(pack_path: string, expected_pack_id: u32, allocator := context.allocator) -> Scan_Report {
	report := Scan_Report{
		pack_id = expected_pack_id,
		frames  = make([dynamic]Scan_Frame_Info, 0, 64, allocator),
	}

	h, open_err := win_open_sync_ro(pack_path)
	if open_err != .None {
		report.err = open_err
		return report
	}
	defer win_close_handle(&h)

	file_size, sz_err := win_get_file_size(h)
	if sz_err != .None {
		report.err = sz_err
		return report
	}

	offset := u64(0)
	for offset + FRAME_HEADER_SIZE <= file_size {
		hdr: Pack_Frame_Header
		hdr_bytes := (^[size_of(Pack_Frame_Header)]u8)(&hdr)[:]
		n_read, r_err := win_read_sync_at(h, offset, hdr_bytes)
		if r_err != .None || n_read != size_of(Pack_Frame_Header) {
			report.err = .Io_Read_Failed
			return report
		}

		// Pre-allocated zero tail check
		if hdr.magic == ([4]u8{0, 0, 0, 0}) {
			all_zero := true
			for b in hdr_bytes {
				if b != 0 {
					all_zero = false
					break
				}
			}
			if !all_zero {
				report.err = .Corrupt_Frame_Magic
				return report
			}
			break
		}

		if hdr.magic != KFRM_MAGIC {
			report.err = .Corrupt_Frame_Magic
			return report
		}

		pad := pad_len_64(hdr.byte_len)
		frame_len := FRAME_HEADER_SIZE + hdr.byte_len + pad
		if offset + frame_len > file_size {
			report.err = .Io_Read_Failed
			return report
		}

		body_len := int(hdr.byte_len + pad)
		body_buf := make([]u8, body_len, context.allocator)
		defer delete(body_buf)

		if body_len > 0 {
			bn, br_err := win_read_sync_at(h, offset + FRAME_HEADER_SIZE, body_buf)
			if br_err != .None || bn != body_len {
				report.err = .Io_Read_Failed
				return report
			}
		}

		payload := body_buf[:int(hdr.byte_len)]
		actual_b3 := ps.blake3_hash(payload)
		if actual_b3 != hdr.blake3_32 {
			report.err = .Digest_Mismatch
			return report
		}

		if pad > 0 {
			for b in body_buf[int(hdr.byte_len):] {
				if b != 0 {
					report.err = .Corrupt_Frame_Padding
					return report
				}
			}
		}

		if (hdr.flags & FRAME_FLAG_SEAL_FOOTER) != 0 {
			if hdr.byte_len != size_of(Pack_Seal_Payload) {
				report.err = .Corrupt_Seal_Footer
				return report
			}
			seal: Pack_Seal_Payload
			mem.copy(&seal, raw_data(payload), size_of(Pack_Seal_Payload))
			if seal.seal_tag != KSEAL_TAG || seal.pack_id != expected_pack_id || seal.data_end_offset != offset {
				report.err = .Corrupt_Seal_Footer
				return report
			}
			report.sealed = true
			report.data_end_offset = offset
			report.seal_commit_max = seal.commit_seq_max
			report.cumulative_blake3 = seal.cumulative_blake3
			return report
		}

		append(&report.frames, Scan_Frame_Info{
			offset       = offset,
			frame_length = frame_len,
			byte_len     = hdr.byte_len,
			flags        = hdr.flags,
			blake3_32    = hdr.blake3_32,
			commit_seq   = hdr.commit_seq,
		})
		offset += frame_len
	}

	report.data_end_offset = offset
	return report
}

scan_report_destroy :: proc(r: ^Scan_Report) {
	delete(r.frames)
	r.frames = nil
}

// Lock-free OVERLAPPED read of an entire raw frame payload (verifying KFRM header + BLAKE3).
bc0_read_frame_overlapped :: proc(
	v: ^Vault,
	pack_id: u32,
	pack_offset: u64,
	expected_blake3: [32]u8,
	verify_hash: bool,
	session: ^Read_Session,
	allocator := context.allocator,
) -> ([]u8, Vault_Error) {
	h, h_err := bc0_get_pack_reader(v, pack_id)
	if h_err != .None do return nil, h_err

	hdr: Pack_Frame_Header
	hdr_bytes := (^[size_of(Pack_Frame_Header)]u8)(&hdr)[:]
	if err := win_read_positional(h, session, pack_offset, hdr_bytes); err != .None {
		return nil, err
	}
	if hdr.magic != KFRM_MAGIC {
		return nil, .Corrupt_Frame_Magic
	}

	payload := make([]u8, int(hdr.byte_len), allocator)
	if hdr.byte_len > 0 {
		if err := win_read_positional(h, session, pack_offset + FRAME_HEADER_SIZE, payload); err != .None {
			delete(payload)
			return nil, err
		}
	}

	if verify_hash {
		actual := ps.blake3_hash(payload)
		if actual != hdr.blake3_32 {
			delete(payload)
			return nil, .Digest_Mismatch
		}
		if expected_blake3 != ([32]u8{}) && actual != expected_blake3 {
			delete(payload)
			return nil, .Digest_Mismatch
		}
	}

	return payload, .None
}

// Serializes a FastCDC Chunk-DAG recipe into binary bytes.
bc0_encode_recipe :: proc(
	total_byte_len: u64,
	blake3_root: [32]u8,
	entries: []Recipe_Chunk_Entry,
	allocator := context.allocator,
) -> []u8 {
	hdr_sz := size_of(Recipe_Header)
	ent_sz := size_of(Recipe_Chunk_Entry)
	out := make([]u8, hdr_sz + len(entries) * ent_sz, allocator)

	hdr := Recipe_Header{
		magic          = KRCP_MAGIC,
		version        = 1,
		chunk_count    = u32(len(entries)),
		flags          = 0,
		total_byte_len = total_byte_len,
		blake3_root    = blake3_root,
		reserved       = 0,
	}
	mem.copy(raw_data(out), &hdr, hdr_sz)
	if len(entries) > 0 {
		mem.copy(raw_data(out[hdr_sz:]), raw_data(entries), len(entries) * ent_sz)
	}
	return out
}

bc0_decode_recipe :: proc(raw: []u8) -> (Recipe_Header, []Recipe_Chunk_Entry, Vault_Error) {
	hdr_sz := size_of(Recipe_Header)
	ent_sz := size_of(Recipe_Chunk_Entry)
	if len(raw) < hdr_sz do return {}, nil, .Corrupt_Recipe

	hdr: Recipe_Header
	mem.copy(&hdr, raw_data(raw), hdr_sz)
	if hdr.magic != KRCP_MAGIC || hdr.version != 1 {
		return {}, nil, .Corrupt_Recipe
	}
	expected_len := hdr_sz + int(hdr.chunk_count) * ent_sz
	if len(raw) != expected_len {
		return {}, nil, .Corrupt_Recipe
	}
	if hdr.chunk_count == 0 {
		return hdr, nil, .None
	}
	entries := slice.from_ptr((^Recipe_Chunk_Entry)(raw_data(raw[hdr_sz:])), int(hdr.chunk_count))
	return hdr, entries, .None
}

@(private)
recipe_find_first_chunk :: proc "contextless" (entries: []Recipe_Chunk_Entry, target_off: u64) -> int {
	lo := 0
	hi := len(entries)
	for lo < hi {
		mid := lo + (hi - lo) / 2
		c := entries[mid]
		if c.logical_offset + u64(c.byte_len) <= target_off {
			lo = mid + 1
		} else {
			hi = mid
		}
	}
	return lo
}

// Reads an arbitrary byte range [read_start .. read_end) across FastCDC chunks using OVERLAPPED positional reads.
bc0_read_recipe_span :: proc(
	v: ^Vault,
	entries: []Recipe_Chunk_Entry,
	read_start: u64,
	read_end: u64,
	session: ^Read_Session,
	dst: []u8,
) -> Vault_Error {
	if read_end <= read_start do return .None
	if len(dst) < int(read_end - read_start) do return .Invalid_Argument

	idx := recipe_find_first_chunk(entries, read_start)
	cursor := read_start
	for cursor < read_end && idx < len(entries) {
		c := entries[idx]
		c_start := c.logical_offset
		c_end := c_start + u64(c.byte_len)
		if c_end <= cursor {
			idx += 1
			continue
		}
		if c_start > cursor {
			return .Corrupt_Recipe
		}

		ov_start := max(cursor, c_start)
		ov_end := min(read_end, c_end)
		copy_len := ov_end - ov_start
		rel_in_chunk := ov_start - c_start
		rel_in_dst := int(ov_start - read_start)

		ph, h_err := bc0_get_pack_reader(v, c.pack_id)
		if h_err != .None do return h_err

		// Positional OVERLAPPED read directly into dst slice (skips 64B KFRM header)
		if err := win_read_positional(
			ph,
			session,
			c.pack_offset + FRAME_HEADER_SIZE + rel_in_chunk,
			dst[rel_in_dst : rel_in_dst + int(copy_len)],
		); err != .None {
			return err
		}

		cursor = ov_end
		idx += 1
	}

	if cursor != read_end do return .Corrupt_Recipe
	return .None
}
