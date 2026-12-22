package bionic_nli

import "core:mem"
import win "core:sys/windows"

// Zero-mmap streaming UBRT01 crystal loader using Windows OVERLAPPED ReadFile.
// Verifies full-file BLAKE3-256 custody digest before exposing any section!
// Keeps VOCAB_Q8 strictly off-VRAM in host RAM; returns GPU weight sections separately
// so engine_vulkan uploads them into a <= 64 MiB DEVICE_LOCAL slab and frees the staging copy.

Slab_Range :: struct {
	is_q8:      bool,
	out_dim:    u32,
	in_dim:     u32,
	rel_off:    u64, // offset inside trunk_bytes (codes for Q4, Q8_0 blocks for Q8)
	codes_len:  u64,
	scales_off: u64, // offset inside trunk_bytes (for Q4)
	scales_len: u64,
}

Crystal :: struct {
	hdr:           Ubrt_Header,
	tocs:          [16]Toc_Entry,
	section_count: int,
	verified:      bool,
	blake3_hex:    [64]u8,

	// Off-VRAM host data (kept resident)
	tok_raw:       []u8,
	vocab_q8_i8:   []i8,  // [V * D]
	vocab_q8_sc:   []u16, // [V] f16 scales

	// Temporary device-section slices freed right after Vulkan upload (or kept for CPU ref tests)
	rope_raw:      []u8,  // [4 * max_pos * head_dim/2] u16 (cos_l, sin_l, cos_g, sin_g)
	norms_raw:     []u8,  // [(2*L + 1) * D] u16
	codebk_raw:    []u8,  // 16*f32 + 16*u16
	signs_raw:     []u8,  // (D + F) * f32
	trunk_raw:     []u8,  // 24 layers x 4 slabs
	head_raw:      []u8,  // [3, D] u16 + [3] u16 + 2B pad

	slabs:         [NLI_NUM_LAYERS][4]Slab_Range,
}

@(private = "file")
read_at_overlapped :: proc(h: win.HANDLE, ev: win.HANDLE, offset: u64, dst: rawptr, length: u64) -> Nli_Error {
	rem := length
	off := offset
	p := cast([^]u8)dst
	for rem > 0 {
		chunk := min(rem, u64(0x4000_0000)) // <= 1 GiB per Win32 call
		ov := win.OVERLAPPED{
			Offset = u32(off),
			OffsetHigh = u32(off >> 32),
			hEvent = ev,
		}
		_ = win.ResetEvent(ev)
		got: win.DWORD = 0
		ok := win.ReadFile(h, p, win.DWORD(chunk), &got, &ov)
		if !ok {
			le := win.GetLastError()
			if le == win.ERROR_IO_PENDING {
				if !win.GetOverlappedResult(h, &ov, &got, true) do return .File_Read
			} else {
				return .File_Read
			}
		}
		if got == 0 do return .File_Read
		rem -= u64(got)
		off += u64(got)
		p = p[got:]
	}
	return .None
}

@(private = "file")
tag_eq :: proc "contextless" (tag: [8]u8, name: string) -> bool {
	if len(name) > 8 do return false
	for i in 0 ..< 8 {
		c := i < len(name) ? name[i] : 0
		if tag[i] != c do return false
	}
	return true
}

@(private = "file")
find_toc :: proc "contextless" (tocs: []Toc_Entry, name: string) -> (Toc_Entry, bool) {
	for t in tocs {
		if tag_eq(t.tag, name) do return t, true
	}
	return {}, false
}

// Opens, streams, BLAKE3-verifies (zero-mmap), and parses a UBRT01 crystal.
// Fails closed on any 1-byte tampering when require_verified == true!
crystal_open :: proc(path: string, require_verified := true, allocator := context.allocator) -> (c: Crystal, err: Nli_Error) {
	wpath := win.utf8_to_wstring(path, context.temp_allocator)
	h := win.CreateFileW(
		wpath,
		win.GENERIC_READ,
		win.FILE_SHARE_READ | win.FILE_SHARE_WRITE | win.FILE_SHARE_DELETE,
		nil,
		win.OPEN_EXISTING,
		win.FILE_FLAG_OVERLAPPED,
		nil,
	)
	if h == win.INVALID_HANDLE_VALUE || h == nil do return {}, .File_Open
	defer win.CloseHandle(h)

	ev := win.CreateEventW(nil, true, false, nil)
	if ev == nil do return {}, .File_Open
	defer win.CloseHandle(ev)

	sz_li: win.LARGE_INTEGER
	if !win.GetFileSizeEx(h, &sz_li) || i64(sz_li) < UBRT_HEADER_SIZE do return {}, .Bad_Crystal
	file_size := u64(sz_li)

	// 1. Streaming BLAKE3-256 verification (with header bytes [96..128] zeroed)
	if err = read_at_overlapped(h, ev, 0, &c.hdr, UBRT_HEADER_SIZE); err != .None do return {}, err
	if c.hdr.magic_0 != UBRT_MAGIC_0 || c.hdr.magic_1 != UBRT_MAGIC_1 || c.hdr.version != UBRT_VERSION {
		return {}, .Bad_Crystal
	}
	if c.hdr.hidden_size != NLI_HIDDEN_SIZE || c.hdr.intermediate_size != NLI_INTER_SIZE ||
	   c.hdr.num_layers != NLI_NUM_LAYERS || c.hdr.num_heads != NLI_NUM_HEADS ||
	   c.hdr.head_dim != NLI_HEAD_DIM || c.hdr.section_count == 0 || c.hdr.section_count > 16 {
		return {}, .Bad_Crystal
	}

	hasher: Blake3_Hasher
	blake3_init(&hasher)
	hdr_zero := c.hdr
	hdr_zero.file_blake3 = {}
	blake3_update(&hasher, mem.ptr_to_bytes(&hdr_zero))

	stream_buf := make([]u8, 4 * 1024 * 1024)
	defer delete(stream_buf)
	pos: u64 = UBRT_HEADER_SIZE
	for pos < file_size {
		take := min(u64(len(stream_buf)), file_size - pos)
		if err = read_at_overlapped(h, ev, pos, raw_data(stream_buf), take); err != .None do return {}, err
		blake3_update(&hasher, stream_buf[:int(take)])
		pos += take
	}
	got_digest := blake3_finalize(&hasher)
	_ = blake3_to_hex(got_digest, &c.blake3_hex)
	c.verified = (got_digest == c.hdr.file_blake3)
	if require_verified && !c.verified {
		return {}, .Custody_Mismatch
	}

	// 2. Read TOC
	c.section_count = int(c.hdr.section_count)
	toc_bytes := u64(c.section_count * UBRT_TOC_ENTRY_SIZE)
	if UBRT_HEADER_SIZE + toc_bytes > file_size do return {}, .Bad_Crystal
	if err = read_at_overlapped(h, ev, UBRT_HEADER_SIZE, &c.tocs[0], toc_bytes); err != .None do return {}, err

	defer if err != .None do crystal_destroy(&c, allocator)
	tocs := c.tocs[:c.section_count]

	read_sec :: proc(h, ev: win.HANDLE, file_size: u64, tocs: []Toc_Entry, name: string, alloc: mem.Allocator) -> (out: []u8, e: Nli_Error) {
		t, ok := find_toc(tocs, name)
		if !ok || t.offset + t.size > file_size do return nil, .Bad_Crystal
		out = make([]u8, int(t.size), alloc)
		if re := read_at_overlapped(h, ev, t.offset, raw_data(out), t.size); re != .None {
			delete(out, alloc)
			return nil, re
		}
		return out, .None
	}

	if c.tok_raw, err = read_sec(h, ev, file_size, tocs, "TOK", allocator); err != .None do return c, err

	// VOCAB_Q8 strictly off-VRAM in host memory
	vt, vok := find_toc(tocs, "VOCAB_Q8")
	v_i8_bytes := u64(c.hdr.vocab_size) * u64(c.hdr.hidden_size)
	v_sc_bytes := u64(c.hdr.vocab_size) * 2
	if !vok || vt.size != v_i8_bytes + v_sc_bytes || vt.offset + vt.size > file_size {
		return c, .Bad_Crystal
	}
	c.vocab_q8_i8 = make([]i8, int(v_i8_bytes), allocator)
	c.vocab_q8_sc = make([]u16, int(c.hdr.vocab_size), allocator)
	if err = read_at_overlapped(h, ev, vt.offset, raw_data(c.vocab_q8_i8), v_i8_bytes); err != .None do return c, err
	if err = read_at_overlapped(h, ev, vt.offset + v_i8_bytes, raw_data(c.vocab_q8_sc), v_sc_bytes); err != .None do return c, err

	if c.rope_raw, err   = read_sec(h, ev, file_size, tocs, "ROPE_CS", allocator); err != .None do return c, err
	if c.norms_raw, err  = read_sec(h, ev, file_size, tocs, "NORMS", allocator); err != .None do return c, err
	if c.codebk_raw, err = read_sec(h, ev, file_size, tocs, "CODEBK", allocator); err != .None do return c, err
	if c.signs_raw, err  = read_sec(h, ev, file_size, tocs, "SIGNS", allocator); err != .None do return c, err
	if c.trunk_raw, err  = read_sec(h, ev, file_size, tocs, "TRUNK", allocator); err != .None do return c, err
	if c.head_raw, err   = read_sec(h, ev, file_size, tocs, "NLI_HEAD", allocator); err != .None do return c, err

	// Validate & index trunk slabs (supports both C6B_Q4 and Q8_0 bookend layers via bookend_q8_mask!)
	dims := [4][2]u32{
		{NLI_HIDDEN_SIZE * 3, NLI_HIDDEN_SIZE},
		{NLI_HIDDEN_SIZE, NLI_HIDDEN_SIZE},
		{NLI_INTER_SIZE * 2, NLI_HIDDEN_SIZE},
		{NLI_HIDDEN_SIZE, NLI_INTER_SIZE},
	}
	off: u64 = 0
	for l in 0 ..< NLI_NUM_LAYERS {
		is_q8 := ((c.hdr.bookend_q8_mask >> u32(l)) & 1) != 0
		for si in 0 ..< 4 {
			od := dims[si][0]
			id := dims[si][1]
			if is_q8 {
				nb := u64(od) * u64(id / 32) * 34
				if off + nb > u64(len(c.trunk_raw)) do return c, .Bad_Crystal
				c.slabs[l][si] = Slab_Range{is_q8 = true, out_dim = od, in_dim = id, rel_off = off, codes_len = nb}
				off += nb
			} else {
				ng := u64(id / NLI_ROT_BLOCK_SIZE)
				cl := u64(od) * ng * 128
				sl := u64(od) * ng * 2
				if off + cl + sl > u64(len(c.trunk_raw)) do return c, .Bad_Crystal
				c.slabs[l][si] = Slab_Range{is_q8 = false, out_dim = od, in_dim = id, rel_off = off, codes_len = cl, scales_off = off + cl, scales_len = sl}
				off += cl + sl
			}
		}
	}
	if off != u64(len(c.trunk_raw)) do return c, .Bad_Crystal
	return c, .None
}

// Frees host staging copies of GPU-resident sections after upload to lower peak working set.
crystal_release_gpu_staging :: proc(c: ^Crystal, allocator := context.allocator) {
	if len(c.rope_raw) > 0   { delete(c.rope_raw, allocator);   c.rope_raw = nil }
	if len(c.norms_raw) > 0  { delete(c.norms_raw, allocator);  c.norms_raw = nil }
	if len(c.codebk_raw) > 0 { delete(c.codebk_raw, allocator); c.codebk_raw = nil }
	if len(c.signs_raw) > 0  { delete(c.signs_raw, allocator);  c.signs_raw = nil }
	if len(c.trunk_raw) > 0  { delete(c.trunk_raw, allocator);  c.trunk_raw = nil }
	if len(c.head_raw) > 0   { delete(c.head_raw, allocator);   c.head_raw = nil }
}

crystal_destroy :: proc(c: ^Crystal, allocator := context.allocator) {
	crystal_release_gpu_staging(c, allocator)
	if len(c.tok_raw) > 0     do delete(c.tok_raw, allocator)
	if len(c.vocab_q8_i8) > 0 do delete(c.vocab_q8_i8, allocator)
	if len(c.vocab_q8_sc) > 0 do delete(c.vocab_q8_sc, allocator)
	c^ = {}
}
