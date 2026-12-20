package bionic_jina

import "core:fmt"
import "core:mem"
import "core:os"
import "core:slice"
import "core:strings"
import win "core:sys/windows"
import sub "../../pharos-substrate/src"

foreign import kernel32 "system:Kernel32.lib"

@(default_calling_convention = "system")
foreign kernel32 {
	FlushViewOfFile :: proc(lpBaseAddress: rawptr, dwNumberOfBytesToFlush: uint) -> win.BOOL ---
}

Crystal :: struct {
	source_path:     string,
	host_bytes:      []u8, // header + TOC + BPE_TOK + VOCAB
	dev_bytes:       []u8, // empty when GPU streams directly from mmap
	dev_start:       u64,
	hdr:             Crystal_Header,
	tocs:            [16]Toc_Entry,
	section_count:   int,
	vocab_format:    Vocab_Format,
	verified:        bool,
	computed_blake3: [32]u8,

	// Tokenizer section view (slices into host_bytes)
	bpe_raw:         []u8,

	// Off-VRAM Host Vocab views (slices into host_bytes)
	vocab_f16:       []u16, // [128256 * 768] if F16_Row
	vocab_q8:        []i8,  // [128256 * 768] if Q8_Row
	vocab_q8_scales: []u16, // [128256] FP16 scales if Q8_Row

	// Device/CPU Weight & Constant views (valid when mapped or keep_device_sections == true)
	cos_cache:       []u16, // [8192 * 32] FP16
	sin_cache:       []u16, // [8192 * 32] FP16
	in_norms:        [NUM_LAYERS][]u16,
	post_norms:      [NUM_LAYERS][]u16,
	final_norm:      []u16, // [768] FP16
	centroids_f32:   [16]f32,
	centroids_f16:   [16]u16,
	signs_768:       []f32, // [768]
	signs_3072:      []f32, // [3072]
	c6b_slabs:       [NUM_LAYERS][4]C6b_Slab_View,
}

Mapped_Crystal_RO :: struct {
	file:    win.HANDLE,
	mapping: win.HANDLE,
	view:    rawptr,
	bytes:   []u8,
}

toc_tag_eq :: proc "contextless" (tag: [8]u8, name: string) -> bool {
	if len(name) > 8 do return false
	for i in 0..<8 {
		c := name[i] if i < len(name) else 0
		if tag[i] != c do return false
	}
	return true
}

find_toc_sec :: proc "contextless" (tocs: []Toc_Entry, name: string) -> (Toc_Entry, bool) {
	for t in tocs {
		if toc_tag_eq(t.tag, name) do return t, true
	}
	return {}, false
}

map_crystal_readonly :: proc(path: string) -> (m: Mapped_Crystal_RO, ok: bool) {
	wpath := win.utf8_to_wstring(path, context.temp_allocator)
	f := win.CreateFileW(
		wpath,
		win.GENERIC_READ,
		win.FILE_SHARE_READ | win.FILE_SHARE_WRITE | win.FILE_SHARE_DELETE,
		nil,
		win.OPEN_EXISTING,
		win.FILE_ATTRIBUTE_NORMAL,
		nil,
	)
	if f == win.INVALID_HANDLE_VALUE || f == nil {
		return {}, false
	}
	sz: win.LARGE_INTEGER
	if !win.GetFileSizeEx(f, &sz) || i64(sz) < i64(BJIN_HEADER_SIZE) {
		win.CloseHandle(f)
		return {}, false
	}
	hmap := win.CreateFileMappingW(f, nil, win.PAGE_READONLY, 0, 0, nil)
	if hmap == nil {
		win.CloseHandle(f)
		return {}, false
	}
	view := win.MapViewOfFile(hmap, win.FILE_MAP_READ, 0, 0, uint(sz))
	if view == nil {
		win.CloseHandle(hmap)
		win.CloseHandle(f)
		return {}, false
	}
	return Mapped_Crystal_RO{
		file    = f,
		mapping = hmap,
		view    = view,
		bytes   = ([^]u8)(view)[:int(sz)],
	}, true
}

unmap_crystal_readonly :: proc(m: ^Mapped_Crystal_RO) {
	if m.view != nil {
		_ = win.UnmapViewOfFile(m.view)
		m.view = nil
	}
	if m.mapping != nil {
		_ = win.CloseHandle(m.mapping)
		m.mapping = nil
	}
	if m.file != nil && m.file != win.INVALID_HANDLE_VALUE {
		_ = win.CloseHandle(m.file)
		m.file = nil
	}
	m.bytes = nil
}

crystal_bind_device_sections :: proc(c: ^Crystal, dev_buf: []u8, dev_start: u64) -> bool {
	tocs := c.tocs[:c.section_count]

	// 1. ROPE_CS
	if t, ok := find_toc_sec(tocs, "ROPE_CS"); ok {
		rel := int(t.offset - dev_start)
		n_u16 := int(t.size) / 2
		if rel < 0 || rel + int(t.size) > len(dev_buf) || n_u16 != 2 * MAX_POSITIONS * HALF_HEAD_DIM {
			return false
		}
		rp := ([^]u16)(&dev_buf[rel])[:n_u16]
		c.cos_cache = rp[:MAX_POSITIONS * HALF_HEAD_DIM]
		c.sin_cache = rp[MAX_POSITIONS * HALF_HEAD_DIM:]
	} else {
		return false
	}

	// 2. NORMS
	if t, ok := find_toc_sec(tocs, "NORMS"); ok {
		rel := int(t.offset - dev_start)
		n_u16 := int(t.size) / 2
		if rel < 0 || rel + int(t.size) > len(dev_buf) || n_u16 != (NUM_LAYERS * 2 + 1) * HIDDEN_SIZE {
			return false
		}
		np := ([^]u16)(&dev_buf[rel])[:n_u16]
		off := 0
		for l in 0..<NUM_LAYERS {
			c.in_norms[l] = np[off : off + HIDDEN_SIZE]; off += HIDDEN_SIZE
			c.post_norms[l] = np[off : off + HIDDEN_SIZE]; off += HIDDEN_SIZE
		}
		c.final_norm = np[off : off + HIDDEN_SIZE]
	} else {
		return false
	}

	// 3. CODEBK
	if t, ok := find_toc_sec(tocs, "CODEBK"); ok {
		rel := int(t.offset - dev_start)
		if rel < 0 || rel + 16 * 4 + 16 * 2 > len(dev_buf) do return false
		mem.copy(&c.centroids_f32[0], &dev_buf[rel], 16 * 4)
		mem.copy(&c.centroids_f16[0], &dev_buf[rel + 16 * 4], 16 * 2)
	} else {
		return false
	}

	// 4. SIGNS
	if t, ok := find_toc_sec(tocs, "SIGNS"); ok {
		rel := int(t.offset - dev_start)
		if rel < 0 || rel + (HIDDEN_SIZE + INTERMEDIATE_SIZE) * 4 > len(dev_buf) do return false
		sp := ([^]f32)(&dev_buf[rel])[:HIDDEN_SIZE + INTERMEDIATE_SIZE]
		c.signs_768 = sp[:HIDDEN_SIZE]
		c.signs_3072 = sp[HIDDEN_SIZE:]
	} else {
		return false
	}

	// 5. C6B_Q4 (12 layers x 4 slabs: QKV, O, GateUp, Down)
	if t, ok := find_toc_sec(tocs, "C6B_Q4"); ok {
		rel := int(t.offset - dev_start)
		if rel < 0 || rel + int(t.size) > len(dev_buf) do return false
		qb := dev_buf[rel : rel + int(t.size)]
		slab_dims := [4][2]int{
			{HIDDEN_SIZE * 3, HIDDEN_SIZE},
			{HIDDEN_SIZE, HIDDEN_SIZE},
			{INTERMEDIATE_SIZE * 2, HIDDEN_SIZE},
			{HIDDEN_SIZE, INTERMEDIATE_SIZE},
		}
		off := 0
		for l in 0..<NUM_LAYERS {
			for si in 0..<4 {
				od := slab_dims[si][0]
				id := slab_dims[si][1]
				ng := id / ROTATION_BLOCK_SIZE
				frag_sz := od * ng * 128
				sc_cnt := od * ng
				sc_sz := sc_cnt * 2
				if off + frag_sz + sc_sz > len(qb) do return false
				c.c6b_slabs[l][si] = C6b_Slab_View{
					out_dim    = od,
					in_dim     = id,
					frag_bytes = qb[off : off + frag_sz],
					scales_f16 = ([^]u16)(&qb[off + frag_sz])[:sc_cnt],
				}
				off += frag_sz + sc_sz
			}
		}
		if off != len(qb) do return false
	} else {
		return false
	}

	return true
}

crystal_clear_device_views :: proc(c: ^Crystal) {
	c.cos_cache = nil
	c.sin_cache = nil
	for l in 0..<NUM_LAYERS {
		c.in_norms[l] = nil
		c.post_norms[l] = nil
		for si in 0..<4 {
			c.c6b_slabs[l][si] = {}
		}
	}
	c.final_norm = nil
	c.signs_768 = nil
	c.signs_3072 = nil
}

crystal_open :: proc(
	path: string,
	require_verified := true,
	keep_device_sections := true,
	allocator := context.allocator,
) -> (c: Crystal, ok: bool) {
	if !os.exists(path) do return {}, false
	mapped, m_ok := map_crystal_readonly(path)
	if !m_ok do return {}, false
	defer unmap_crystal_readonly(&mapped)

	data := mapped.bytes
	if len(data) < BJIN_HEADER_SIZE do return {}, false

	hdr := (^Crystal_Header)(raw_data(data))^
	if hdr.magic_0 != BJIN_MAGIC_0 || hdr.magic_1 != BJIN_MAGIC_1 || hdr.version != BJIN_VERSION {
		fmt.eprintln("bionic-jina: invalid BJIN01 magic/version")
		return {}, false
	}
	if hdr.vocab_size != VOCAB_SIZE ||
		hdr.hidden_size != HIDDEN_SIZE ||
		hdr.intermediate_size != INTERMEDIATE_SIZE ||
		hdr.num_layers != NUM_LAYERS ||
		hdr.num_heads != NUM_HEADS ||
		hdr.max_positions != MAX_POSITIONS ||
		hdr.eos_token_id != u32(EOS_TOKEN_ID) ||
		hdr.pad_token_id != u32(PAD_TOKEN_ID) ||
		hdr.rotation_seed != DEFAULT_ROTATION_SEED {
		fmt.eprintln("bionic-jina: BJIN01 parameter custody mismatch")
		return {}, false
	}
	expected_c6b := FROZEN_C6B_BLAKE3
	if !slice.equal(hdr.c6b_blake3[:], expected_c6b[:]) {
		fmt.eprintln("bionic-jina: FROZEN_C6B_BLAKE3 custody verification FAILED")
		return {}, false
	}
	if hdr.section_count == 0 || int(hdr.section_count) > len(c.tocs) {
		fmt.eprintln("bionic-jina: invalid BJIN01 section_count")
		return {}, false
	}

	c.hdr = hdr
	c.section_count = int(hdr.section_count)
	c.computed_blake3 = sub.blake3_hash(data[BJIN_HEADER_SIZE:])
	c.verified = slice.equal(c.computed_blake3[:], hdr.file_blake3[:])
	if require_verified && !c.verified {
		fmt.eprintln("bionic-jina: BJIN01 file BLAKE3 verification FAILED (tamper rejected)")
		return {}, false
	}

	c.vocab_format = .Q8_Row if (hdr.flags & FLAG_VOCAB_Q8) != 0 else .F16_Row

	toc_bytes_needed := BJIN_HEADER_SIZE + c.section_count * BJIN_TOC_ENTRY_SIZE
	if len(data) < toc_bytes_needed do return {}, false
	tocs := ([^]Toc_Entry)(&data[BJIN_HEADER_SIZE])[:c.section_count]
	for i in 0..<c.section_count {
		if int(tocs[i].offset + tocs[i].size) > len(data) do return {}, false
		c.tocs[i] = tocs[i]
	}

	bpe_sec, bpe_ok := find_toc_sec(tocs, "BPE_TOK")
	voc_sec, voc_ok := find_toc_sec(tocs, "VOCAB")
	if !bpe_ok || !voc_ok do return {}, false

	host_end := max(bpe_sec.offset + bpe_sec.size, voc_sec.offset + voc_sec.size)
	dev_start := u64(len(data))
	dev_tags := [5]string{"ROPE_CS", "NORMS", "CODEBK", "SIGNS", "C6B_Q4"}
	for tag in dev_tags {
		ts, found := find_toc_sec(tocs, tag)
		if !found do return {}, false
		if ts.offset < dev_start do dev_start = ts.offset
	}
	if host_end > dev_start {
		fmt.eprintln("bionic-jina: host/device section layout overlap")
		return {}, false
	}

	c.host_bytes = make([]u8, int(host_end), allocator)
	copy(c.host_bytes, data[:host_end])
	c.dev_start = dev_start
	c.source_path = strings.clone(path, allocator)
	c.bpe_raw = c.host_bytes[bpe_sec.offset : bpe_sec.offset + bpe_sec.size]

	vb := c.host_bytes[voc_sec.offset : voc_sec.offset + voc_sec.size]
	if c.vocab_format == .Q8_Row {
		q_bytes := VOCAB_SIZE * HIDDEN_SIZE
		s_bytes := VOCAB_SIZE * 2
		if len(vb) != q_bytes + s_bytes {
			crystal_destroy(&c, allocator)
			return {}, false
		}
		c.vocab_q8 = ([^]i8)(raw_data(vb))[:q_bytes]
		c.vocab_q8_scales = ([^]u16)(&vb[q_bytes])[:VOCAB_SIZE]
	} else {
		if len(vb) != VOCAB_SIZE * HIDDEN_SIZE * 2 {
			crystal_destroy(&c, allocator)
			return {}, false
		}
		c.vocab_f16 = ([^]u16)(raw_data(vb))[:VOCAB_SIZE * HIDDEN_SIZE]
	}

	if keep_device_sections {
		c.dev_bytes = make([]u8, len(data) - int(dev_start), allocator)
		copy(c.dev_bytes, data[dev_start:])
		if !crystal_bind_device_sections(&c, c.dev_bytes, dev_start) {
			crystal_destroy(&c, allocator)
			return {}, false
		}
	} else {
		// Always extract tiny 16-entry codebook metadata from mmap before unmapping
		cb_sec, _ := find_toc_sec(tocs, "CODEBK")
		mem.copy(&c.centroids_f32[0], &data[cb_sec.offset], 16 * 4)
		mem.copy(&c.centroids_f16[0], &data[cb_sec.offset + 16 * 4], 16 * 2)
	}

	return c, true
}

crystal_destroy :: proc(c: ^Crystal, allocator := context.allocator) {
	if len(c.source_path) > 0 do delete(c.source_path, allocator)
	if len(c.dev_bytes) > 0 do delete(c.dev_bytes, allocator)
	if len(c.host_bytes) > 0 do delete(c.host_bytes, allocator)
	c^ = {}
}

// Stamps file_blake3 over bytes [BJIN_HEADER_SIZE:] cleanly in place.
crystal_stamp_file_blake3 :: proc(path: string) -> (digest: [32]u8, ok: bool) {
	wpath := win.utf8_to_wstring(path, context.temp_allocator)
	f := win.CreateFileW(
		wpath,
		win.GENERIC_READ | win.GENERIC_WRITE,
		0,
		nil,
		win.OPEN_EXISTING,
		win.FILE_ATTRIBUTE_NORMAL,
		nil,
	)
	if f == win.INVALID_HANDLE_VALUE || f == nil do return {}, false
	defer win.CloseHandle(f)

	sz: win.LARGE_INTEGER
	if !win.GetFileSizeEx(f, &sz) || i64(sz) < i64(BJIN_HEADER_SIZE) do return {}, false

	hmap := win.CreateFileMappingW(f, nil, win.PAGE_READWRITE, 0, 0, nil)
	if hmap == nil do return {}, false
	defer win.CloseHandle(hmap)

	view := win.MapViewOfFile(hmap, win.FILE_MAP_ALL_ACCESS, 0, 0, uint(sz))
	if view == nil do return {}, false
	defer win.UnmapViewOfFile(view)

	data := ([^]u8)(view)[:int(sz)]
	hdr := (^Crystal_Header)(raw_data(data))
	if hdr.magic_0 != BJIN_MAGIC_0 || hdr.magic_1 != BJIN_MAGIC_1 do return {}, false
	digest = sub.blake3_hash(data[BJIN_HEADER_SIZE:])
	hdr.file_blake3 = digest
	_ = FlushViewOfFile(view, uint(BJIN_HEADER_SIZE))
	return digest, true
}
