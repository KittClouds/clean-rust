package crystallis_ner

import "core:fmt"
import "core:os"
import "core:slice"
import "core:strings"
import win "core:sys/windows"
import sub "../../pharos-substrate/src"

Layer_Norms_View :: struct {
	attn_ln_w: []f32,
	attn_ln_b: []f32,
	ffn_ln_w:  []f32,
	ffn_ln_b:  []f32,
}

Layer_Biases_View :: struct {
	q_b:    []f32,
	k_b:    []f32,
	v_b:    []f32,
	o_b:    []f32,
	up_b:   []f32,
	down_b: []f32,
}

Layer_Weights_F16_View :: struct {
	q_w:    []u16,
	k_w:    []u16,
	v_w:    []u16,
	o_w:    []u16,
	up_w:   []u16,
	down_w: []u16,
}

Q4_Mat_View :: struct {
	out_dim:   int,
	in_dim:    int,
	scales:    []f32, // [out_dim * (in_dim / 128)]
	packed:    []u8,  // [out_dim * (in_dim / 2)]
	sign_bits: []u32, // [in_dim / 32]
}

Q8_Mat_View :: struct {
	out_dim: int,
	in_dim:  int,
	scales:  []f32, // [out_dim * (in_dim / 128)]
	weights: []i8,  // [out_dim * in_dim]
}

Layer_Weights_Q4_View :: struct {
	mats: [6]Q4_Mat_View, // q, k, v, o, up, down
}

Layer_Weights_Q8_View :: struct {
	mats: [6]Q8_Mat_View, // q, k, v, o, up, down
}

Head_View :: struct {
	raw_f32: []f32,
	// Byte offsets (in elements of f32) matching pack_grbin01.py order
	bos_state: []f32, eos_state: []f32,
	left_w: []f32, left_b: []f32, right_w: []f32, right_b: []f32, out_w: []f32, out_b: []f32, ln_w: []f32, ln_b: []f32,
	attn_nw: [2][]f32, attn_nb: [2][]f32, attn_qkv_w: [2][]f32, attn_qkv_b: [2][]f32, attn_out_w: [2][]f32, attn_out_b: [2][]f32,
	ref_nw: []f32, ref_nb: []f32, ref_in_w: []f32, ref_in_b: []f32, ref_out_w: []f32, ref_out_b: []f32,
	qh_sb_w: []f32, qh_sb_b: []f32, qh_sq_w: []f32, qh_sq_b: []f32,
	qh_eb_w: []f32, qh_eb_b: []f32, qh_eq_w: []f32, qh_eq_b: []f32,
	qh_it_w: []f32, qh_it_b: []f32, qh_iq_w: []f32, qh_iq_b: []f32,
	pb_s_w: []f32, pb_s_b: []f32, pb_e_w: []f32, pb_e_b: []f32,
	ps_s_w: []f32, ps_s_b: []f32, ps_e_w: []f32, ps_e_b: []f32,
	ps_len_w: []f32, ps_len_b: []f32, ps_pri_w: []f32, ps_pri_b: []f32,
	ps_cv_w: []f32, ps_cv_b: []f32, ps_cln_w: []f32, ps_cln_b: []f32,
	ps_cp_w: []f32, ps_cp_b: []f32, ps_cn_w: []f32, ps_cn_b: []f32,
	ps_q_w: []f32, ps_q_b: []f32, ps_film_w: []f32, ps_film_b: []f32,
	ps_fo0_w: []f32, ps_fo0_b: []f32, ps_fo3_w: []f32, ps_fo3_b: []f32,
	null_w: []f32, null_b: []f32,
}

Tok_View :: struct {
	hdr:          ^Tokbin_Header,
	scores:       []f32,
	nodes:        []Tok_Trie_Node,
	edge_bytes:   []u8,
	edge_targets: []u32,
	added:        []Tok_Added,
}

Crystal :: struct {
	raw_bytes:         []u8, // Header, TOC, TOKBIN1, VOCAB (host-resident)
	dev_bytes:         []u8, // Optional NORMS, BIASES, WEIGHTS, HEAD (empty when streamed on GPU)
	source_path:       string,
	dev_start:         u64,
	hdr:               ^GRBIN01_Header,
	mode:              Ner_Mode,
	verified:          bool,
	computed_blake3:   [32]u8,
	tok:               Tok_View,
	vocab_f16:         []u16,
	vocab_q8_scales:   []f32,
	vocab_q8:          []i8,
	emb_ln_w:          []f32,
	emb_ln_b:          []f32,
	rel_emb_normed:    []f32,
	layer_norms:       [NUM_LAYERS]Layer_Norms_View,
	layer_biases:      [NUM_LAYERS]Layer_Biases_View,
	layer_weights_f16: [NUM_LAYERS]Layer_Weights_F16_View,
	layer_weights_q4:  [NUM_LAYERS]Layer_Weights_Q4_View,
	layer_weights_q8:  [NUM_LAYERS]Layer_Weights_Q8_View,
	codebook:          [16]f32,
	head:              Head_View,
}

@(private)
tag_eq :: proc(tag: [8]u8, s: string) -> bool {
	if len(s) > 8 do return false
	for i := 0; i < len(s); i += 1 {
		if tag[i] != s[i] do return false
	}
	for i := len(s); i < 8; i += 1 {
		if tag[i] != 0 do return false
	}
	return true
}

@(private)
take_f32 :: proc(buf: []f32, off: ^int, n: int) -> []f32 {
	res := buf[off^:off^ + n]
	off^ += n
	return res
}

// Compute payload BLAKE3 via pharos_substrate.blake3_hash and stamp it into the GRBIN01 file on disk.
stamp_grbin01_blake3 :: proc(path: string, allocator := context.allocator) -> ([32]u8, bool) {
	context.allocator = allocator
	zero: [32]u8
	data, err := os.read_entire_file(path, allocator)
	if err != nil {
		fmt.eprintfln("crystallis-ner: failed reading %s for stamping", path)
		return zero, false
	}
	defer delete(data, allocator)
	if len(data) < GRBIN01_HEADER_BYTES + GRBIN01_TOC_COUNT * size_of(Toc_Entry) {
		return zero, false
	}
	hdr := cast(^GRBIN01_Header)raw_data(data)
	if string(hdr.magic[:]) != GRBIN01_MAGIC {
		return zero, false
	}
	digest := sub.blake3_hash(data[GRBIN01_PAYLOAD_START:])
	hdr.payload_blake3 = digest
	werr := os.write_entire_file(path, data)
	return digest, werr == nil
}

@(private)
Mapped_Crystal :: struct {
	h_file: win.HANDLE,
	h_map:  win.HANDLE,
	view:   rawptr,
	bytes:  []u8,
}

@(private)
map_crystal_readonly :: proc(path: string) -> (mc: Mapped_Crystal, ok: bool) {
	wpath := win.utf8_to_wstring(path, context.temp_allocator)
	hf := win.CreateFileW(wpath, win.GENERIC_READ, win.FILE_SHARE_READ, nil, win.OPEN_EXISTING, win.FILE_ATTRIBUTE_NORMAL, nil)
	if hf == win.INVALID_HANDLE_VALUE || hf == nil do return {}, false

	sz: win.LARGE_INTEGER
	if !win.GetFileSizeEx(hf, &sz) || sz <= 0 {
		win.CloseHandle(hf)
		return {}, false
	}
	hm := win.CreateFileMappingW(hf, nil, win.PAGE_READONLY, 0, 0, nil)
	if hm == nil {
		win.CloseHandle(hf)
		return {}, false
	}
	vp := win.MapViewOfFile(hm, win.FILE_MAP_READ, 0, 0, win.SIZE_T(sz))
	if vp == nil {
		win.CloseHandle(hm)
		win.CloseHandle(hf)
		return {}, false
	}
	return Mapped_Crystal{
		h_file = hf,
		h_map  = hm,
		view   = vp,
		bytes  = ([^]u8)(vp)[:int(sz)],
	}, true
}

@(private)
unmap_crystal_readonly :: proc(mc: ^Mapped_Crystal) {
	if mc.view != nil {
		_ = win.UnmapViewOfFile(mc.view)
	}
	if mc.h_map != nil {
		win.CloseHandle(mc.h_map)
	}
	if mc.h_file != nil && mc.h_file != win.INVALID_HANDLE_VALUE {
		win.CloseHandle(mc.h_file)
	}
	mc^ = {}
}

@(private)
find_toc_sec :: proc(tocs: []Toc_Entry, name: string) -> (Toc_Entry, bool) {
	for t in tocs {
		if tag_eq(t.tag, name) && t.size > 0 do return t, true
	}
	return {}, false
}

// Parse NORMS, BIASES, WEIGHTS, and HEAD slices from a byte span backing `[dev_start .. EOF)`.
@(private)
crystal_bind_device_sections :: proc(c: ^Crystal, tocs: []Toc_Entry, dev_buf: []u8, dev_start: u64) -> bool {
	is_q4 := (c.hdr.flags & FLAG_ENC_Q4) != 0
	is_q8 := (c.hdr.flags & FLAG_ENC_Q8) != 0

	// 3. NORMS
	if t, found := find_toc_sec(tocs, "NORMS"); found {
		rel := int(t.offset - dev_start)
		sb := ([^]f32)(&dev_buf[rel])[:t.size / 4]
		off := 0
		c.emb_ln_w = take_f32(sb, &off, HIDDEN_SIZE)
		c.emb_ln_b = take_f32(sb, &off, HIDDEN_SIZE)
		c.rel_emb_normed = take_f32(sb, &off, REL_POS_LEN * HIDDEN_SIZE)
		for l := 0; l < NUM_LAYERS; l += 1 {
			c.layer_norms[l].attn_ln_w = take_f32(sb, &off, HIDDEN_SIZE)
			c.layer_norms[l].attn_ln_b = take_f32(sb, &off, HIDDEN_SIZE)
			c.layer_norms[l].ffn_ln_w = take_f32(sb, &off, HIDDEN_SIZE)
			c.layer_norms[l].ffn_ln_b = take_f32(sb, &off, HIDDEN_SIZE)
		}
	} else {
		return false
	}

	// 4. BIASES
	if t, found := find_toc_sec(tocs, "BIASES"); found {
		rel := int(t.offset - dev_start)
		sb := ([^]f32)(&dev_buf[rel])[:t.size / 4]
		off := 0
		for l := 0; l < NUM_LAYERS; l += 1 {
			c.layer_biases[l].q_b = take_f32(sb, &off, HIDDEN_SIZE)
			c.layer_biases[l].k_b = take_f32(sb, &off, HIDDEN_SIZE)
			c.layer_biases[l].v_b = take_f32(sb, &off, HIDDEN_SIZE)
			c.layer_biases[l].o_b = take_f32(sb, &off, HIDDEN_SIZE)
			c.layer_biases[l].up_b = take_f32(sb, &off, INTERMEDIATE_SIZE)
			c.layer_biases[l].down_b = take_f32(sb, &off, HIDDEN_SIZE)
		}
	} else {
		return false
	}

	// 5. WEIGHTS (+ CODEBK / Q4SIGNS if Q4)
	if t, found := find_toc_sec(tocs, "WEIGHTS"); found {
		rel := int(t.offset - dev_start)
		wb := dev_buf[rel:rel + int(t.size)]
		if is_q4 {
			cb_sec, cb_ok := find_toc_sec(tocs, "CODEBK")
			sg_sec, sg_ok := find_toc_sec(tocs, "Q4SIGNS")
			if !cb_ok || !sg_ok do return false
			cb_ptr := ([^]f32)(&dev_buf[int(cb_sec.offset - dev_start)])[:16]
			copy(c.codebook[:], cb_ptr)
			sg_ptr := ([^]u32)(&dev_buf[int(sg_sec.offset - dev_start)])[:sg_sec.size / 4]

			mat_dims := [6][2]int{
				{HIDDEN_SIZE, HIDDEN_SIZE},
				{HIDDEN_SIZE, HIDDEN_SIZE},
				{HIDDEN_SIZE, HIDDEN_SIZE},
				{HIDDEN_SIZE, HIDDEN_SIZE},
				{INTERMEDIATE_SIZE, HIDDEN_SIZE},
				{HIDDEN_SIZE, INTERMEDIATE_SIZE},
			}
			w_off := 0
			s_off := 0
			for l := 0; l < NUM_LAYERS; l += 1 {
				for mi := 0; mi < 6; mi += 1 {
					od := mat_dims[mi][0]
					id := mat_dims[mi][1]
					ng := id / Q4_GROUP
					n_sc := od * ng
					n_pk := od * (id / 2)
					n_sg := id / 32
					c.layer_weights_q4[l].mats[mi] = Q4_Mat_View{
						out_dim = od,
						in_dim = id,
						scales = ([^]f32)(&wb[w_off])[:n_sc],
						packed = wb[w_off + n_sc * 4:w_off + n_sc * 4 + n_pk],
						sign_bits = sg_ptr[s_off:s_off + n_sg],
					}
					w_off += n_sc * 4 + n_pk
					s_off += n_sg
				}
			}
		} else if is_q8 {
			mat_dims := [6][2]int{
				{HIDDEN_SIZE, HIDDEN_SIZE},
				{HIDDEN_SIZE, HIDDEN_SIZE},
				{HIDDEN_SIZE, HIDDEN_SIZE},
				{HIDDEN_SIZE, HIDDEN_SIZE},
				{INTERMEDIATE_SIZE, HIDDEN_SIZE},
				{HIDDEN_SIZE, INTERMEDIATE_SIZE},
			}
			w_off := 0
			for l := 0; l < NUM_LAYERS; l += 1 {
				for mi := 0; mi < 6; mi += 1 {
					od := mat_dims[mi][0]
					id := mat_dims[mi][1]
					ng := id / Q4_GROUP
					n_sc := od * ng
					n_q8 := od * id
					c.layer_weights_q8[l].mats[mi] = Q8_Mat_View{
						out_dim = od,
						in_dim = id,
						scales = ([^]f32)(&wb[w_off])[:n_sc],
						weights = ([^]i8)(&wb[w_off + n_sc * 4])[:n_q8],
					}
					w_off += n_sc * 4 + n_q8
				}
			}
		} else {
			wh := ([^]u16)(raw_data(wb))[:len(wb) / 2]
			off := 0
			take_h :: proc(b: []u16, o: ^int, n: int) -> []u16 { r := b[o^:o^ + n]; o^ += n; return r }
			for l := 0; l < NUM_LAYERS; l += 1 {
				c.layer_weights_f16[l].q_w = take_h(wh, &off, HIDDEN_SIZE * HIDDEN_SIZE)
				c.layer_weights_f16[l].k_w = take_h(wh, &off, HIDDEN_SIZE * HIDDEN_SIZE)
				c.layer_weights_f16[l].v_w = take_h(wh, &off, HIDDEN_SIZE * HIDDEN_SIZE)
				c.layer_weights_f16[l].o_w = take_h(wh, &off, HIDDEN_SIZE * HIDDEN_SIZE)
				c.layer_weights_f16[l].up_w = take_h(wh, &off, INTERMEDIATE_SIZE * HIDDEN_SIZE)
				c.layer_weights_f16[l].down_w = take_h(wh, &off, HIDDEN_SIZE * INTERMEDIATE_SIZE)
			}
		}
	} else {
		return false
	}

	// 6. HEAD (FP32)
	if t, found := find_toc_sec(tocs, "HEAD"); found {
		n_f32 := int(t.extra) / 4
		if n_f32 == 0 do n_f32 = int(t.size) / 4
		rel := int(t.offset - dev_start)
		hb := ([^]f32)(&dev_buf[rel])[:n_f32]
		c.head.raw_f32 = hb
		off := 0
		h := &c.head
		h.bos_state = take_f32(hb, &off, 384)
		h.eos_state = take_f32(hb, &off, 384)
		h.left_w = take_f32(hb, &off, 128 * 384); h.left_b = take_f32(hb, &off, 128)
		h.right_w = take_f32(hb, &off, 128 * 384); h.right_b = take_f32(hb, &off, 128)
		h.out_w = take_f32(hb, &off, 128 * 256); h.out_b = take_f32(hb, &off, 128)
		h.ln_w = take_f32(hb, &off, 128); h.ln_b = take_f32(hb, &off, 128)
		for blk := 0; blk < 2; blk += 1 {
			h.attn_nw[blk] = take_f32(hb, &off, 128); h.attn_nb[blk] = take_f32(hb, &off, 128)
			h.attn_qkv_w[blk] = take_f32(hb, &off, 384 * 128); h.attn_qkv_b[blk] = take_f32(hb, &off, 384)
			h.attn_out_w[blk] = take_f32(hb, &off, 128 * 128); h.attn_out_b[blk] = take_f32(hb, &off, 128)
		}
		h.ref_nw = take_f32(hb, &off, 128); h.ref_nb = take_f32(hb, &off, 128)
		h.ref_in_w = take_f32(hb, &off, 512 * 128); h.ref_in_b = take_f32(hb, &off, 512)
		h.ref_out_w = take_f32(hb, &off, 128 * 256); h.ref_out_b = take_f32(hb, &off, 128)
		h.qh_sb_w = take_f32(hb, &off, 128 * 128); h.qh_sb_b = take_f32(hb, &off, 128)
		h.qh_sq_w = take_f32(hb, &off, 128 * 384); h.qh_sq_b = take_f32(hb, &off, 128)
		h.qh_eb_w = take_f32(hb, &off, 128 * 128); h.qh_eb_b = take_f32(hb, &off, 128)
		h.qh_eq_w = take_f32(hb, &off, 128 * 384); h.qh_eq_b = take_f32(hb, &off, 128)
		h.qh_it_w = take_f32(hb, &off, 128 * 384); h.qh_it_b = take_f32(hb, &off, 128)
		h.qh_iq_w = take_f32(hb, &off, 128 * 384); h.qh_iq_b = take_f32(hb, &off, 128)
		h.pb_s_w = take_f32(hb, &off, 128 * 128); h.pb_s_b = take_f32(hb, &off, 128)
		h.pb_e_w = take_f32(hb, &off, 128 * 128); h.pb_e_b = take_f32(hb, &off, 128)
		h.ps_s_w = take_f32(hb, &off, 128 * 128); h.ps_s_b = take_f32(hb, &off, 128)
		h.ps_e_w = take_f32(hb, &off, 128 * 128); h.ps_e_b = take_f32(hb, &off, 128)
		h.ps_len_w = take_f32(hb, &off, 128 * 3); h.ps_len_b = take_f32(hb, &off, 128)
		h.ps_pri_w = take_f32(hb, &off, 128 * 1); h.ps_pri_b = take_f32(hb, &off, 128)
		h.ps_cv_w = take_f32(hb, &off, 64 * 384); h.ps_cv_b = take_f32(hb, &off, 64)
		h.ps_cln_w = take_f32(hb, &off, 64); h.ps_cln_b = take_f32(hb, &off, 64)
		h.ps_cp_w = take_f32(hb, &off, 128 * 64); h.ps_cp_b = take_f32(hb, &off, 128)
		h.ps_cn_w = take_f32(hb, &off, 128); h.ps_cn_b = take_f32(hb, &off, 128)
		h.ps_q_w = take_f32(hb, &off, 128 * 384); h.ps_q_b = take_f32(hb, &off, 128)
		h.ps_film_w = take_f32(hb, &off, 256 * 128); h.ps_film_b = take_f32(hb, &off, 256)
		h.ps_fo0_w = take_f32(hb, &off, 64 * 128); h.ps_fo0_b = take_f32(hb, &off, 64)
		h.ps_fo3_w = take_f32(hb, &off, 1 * 64); h.ps_fo3_b = take_f32(hb, &off, 1)
		h.null_w = take_f32(hb, &off, 1 * 384); h.null_b = take_f32(hb, &off, 1)
	} else {
		return false
	}
	return true
}

@(private)
crystal_clear_device_views :: proc(c: ^Crystal) {
	c.emb_ln_w = nil; c.emb_ln_b = nil
	c.rel_emb_normed = nil
	c.layer_norms = {}
	c.layer_biases = {}
	c.layer_weights_f16 = {}
	c.layer_weights_q4 = {}
	c.layer_weights_q8 = {}
	c.head = {}
}

crystal_release_device_sections :: proc(c: ^Crystal, allocator := context.allocator) {
	crystal_clear_device_views(c)
	if len(c.dev_bytes) > 0 {
		delete(c.dev_bytes, allocator)
		c.dev_bytes = nil
	}
}

crystal_load :: proc(path: string, require_verified := true, keep_device_sections := true, allocator := context.allocator) -> (c: Crystal, ok: bool) {
	context.allocator = allocator
	mc, mok := map_crystal_readonly(path)
	if !mok {
		fmt.eprintfln("crystallis-ner: failed to map crystal %s", path)
		return {}, false
	}
	defer unmap_crystal_readonly(&mc)

	data := mc.bytes
	if len(data) < GRBIN01_HEADER_BYTES + GRBIN01_TOC_COUNT * size_of(Toc_Entry) {
		return {}, false
	}

	hdr_view := cast(^GRBIN01_Header)raw_data(data)
	if string(hdr_view.magic[:]) != GRBIN01_MAGIC || hdr_view.version != GRBIN01_VERSION {
		fmt.eprintln("crystallis-ner: bad GRBIN01 magic or version")
		return {}, false
	}
	if int(hdr_view.total_bytes) != len(data) {
		fmt.eprintfln("crystallis-ner: truncated GRBIN01 (%d != %d)", len(data), hdr_view.total_bytes)
		return {}, false
	}

	c.computed_blake3 = sub.blake3_hash(data[GRBIN01_PAYLOAD_START:])
	c.verified = slice.equal(c.computed_blake3[:], hdr_view.payload_blake3[:])
	if require_verified && !c.verified {
		fmt.eprintln("crystallis-ner: BLAKE3 payload verification FAILED")
		return {}, false
	}

	is_q4 := (hdr_view.flags & FLAG_ENC_Q4) != 0
	is_q8 := (hdr_view.flags & FLAG_ENC_Q8) != 0
	is_v8 := (hdr_view.flags & FLAG_VOCAB_Q8) != 0
	if is_q4 {
		c.mode = is_v8 ? .Q4_Q8Vocab : .Q4_F16Vocab
	} else if is_q8 {
		c.mode = .Q8_Q8Vocab
	} else {
		c.mode = .FP16
	}

	tocs := ([^]Toc_Entry)(&data[GRBIN01_HEADER_BYTES])[:GRBIN01_TOC_COUNT]
	tok_sec, tok_ok := find_toc_sec(tocs, "TOKBIN1")
	voc_sec, voc_ok := find_toc_sec(tocs, "VOCAB")
	if !tok_ok || !voc_ok {
		return {}, false
	}
	host_end := max(tok_sec.offset + tok_sec.size, voc_sec.offset + voc_sec.size)

	dev_start := u64(len(data))
	dev_tags := [6]string{"NORMS", "BIASES", "WEIGHTS", "CODEBK", "Q4SIGNS", "HEAD"}
	for tag in dev_tags {
		if ts, f := find_toc_sec(tocs, tag); f {
			if ts.offset < dev_start do dev_start = ts.offset
		}
	}
	if host_end > dev_start {
		fmt.eprintln("crystallis-ner: unexpected section overlap between host vocab and device weights")
		return {}, false
	}

	// Copy only host-resident header + TOC + TOKBIN1 + VOCAB (~52.4 MiB Q8 / ~98.8 MiB FP16)
	c.raw_bytes = make([]u8, int(host_end), allocator)
	copy(c.raw_bytes, data[:host_end])
	c.hdr = cast(^GRBIN01_Header)raw_data(c.raw_bytes)
	c.dev_start = dev_start
	c.source_path = strings.clone(path, allocator)

	// 1. TOKBIN1
	{
		sb := c.raw_bytes[tok_sec.offset:tok_sec.offset + tok_sec.size]
		c.tok.hdr = cast(^Tokbin_Header)raw_data(sb)
		if string(c.tok.hdr.magic[:]) != TOKBIN01_MAGIC {
			crystal_destroy(&c, allocator)
			return {}, false
		}
		pos := size_of(Tokbin_Header)
		vs := int(c.tok.hdr.vocab_size)
		nc := int(c.tok.hdr.node_count)
		ec := int(c.tok.hdr.edge_count)
		ac := int(c.tok.hdr.added_count)
		c.tok.scores = ([^]f32)(&sb[pos])[:vs]; pos += vs * size_of(f32)
		c.tok.nodes = ([^]Tok_Trie_Node)(&sb[pos])[:nc]; pos += nc * size_of(Tok_Trie_Node)
		c.tok.edge_bytes = sb[pos:pos + ec]; pos += ((ec + 3) / 4) * 4
		c.tok.edge_targets = ([^]u32)(&sb[pos])[:ec]; pos += ec * size_of(u32)
		c.tok.added = ([^]Tok_Added)(&sb[pos])[:ac]
	}

	// 2. VOCAB
	{
		sb := c.raw_bytes[voc_sec.offset:voc_sec.offset + voc_sec.size]
		if is_v8 {
			s_bytes := ((VOCAB_ROWS * size_of(f32) + 63) / 64) * 64
			c.vocab_q8_scales = ([^]f32)(raw_data(sb))[:VOCAB_ROWS]
			c.vocab_q8 = ([^]i8)(&sb[s_bytes])[:VOCAB_ROWS * HIDDEN_SIZE]
		} else {
			c.vocab_f16 = ([^]u16)(raw_data(sb))[:VOCAB_ROWS * HIDDEN_SIZE]
		}
	}

	if keep_device_sections {
		c.dev_bytes = make([]u8, len(data) - int(dev_start), allocator)
		copy(c.dev_bytes, data[dev_start:])
		if !crystal_bind_device_sections(&c, tocs, c.dev_bytes, dev_start) {
			crystal_destroy(&c, allocator)
			return {}, false
		}
	}

	return c, true
}

crystal_destroy :: proc(c: ^Crystal, allocator := context.allocator) {
	if len(c.source_path) > 0 {
		delete(c.source_path, allocator)
	}
	if len(c.dev_bytes) > 0 {
		delete(c.dev_bytes, allocator)
	}
	if len(c.raw_bytes) > 0 {
		delete(c.raw_bytes, allocator)
	}
	c^ = {}
}
