package bionic_audio

import "core:mem"
import "core:strings"
import "core:unicode/utf8"

// Exact zero-mmap pure-Odin port of breeze-native-20260906/source/src/tokenizer.cpp (breeze-bpe).
// Uses U+2581 space marker, <0x00>..<0xFF> byte fallback, longest-first special tokens
// ([S0]..[S9], <ins_bos>, <ins_eos>, <|AUDIO|>, <|audio_eos|>, <bos>, <eos>, <pad>, <unk>).

BREEZE_MAX_SEQ      :: 1024
BREEZE_TE_MAX_SEQ   :: 512
BREEZE_TE_LAYERS    :: 26
BREEZE_TE_HIDDEN    :: 1152
BREEZE_TE_FFN       :: 6912
BREEZE_TE_HEADS     :: 4
BREEZE_TE_KV_HEADS  :: 1
BREEZE_TE_HEAD_DIM  :: 256
BREEZE_TE_WINDOW    :: 512
BREEZE_TE_VOCAB     :: 262158
BREEZE_TE_RMS_EPS   :: f32(1e-6)
BREEZE_TE_EMB_SCALE :: f32(33.941124)
BREEZE_TE_ROPE_FULL :: f32(1_000_000.0)
BREEZE_TE_ROPE_SLID :: f32(10_000.0)
BREEZE_TE_FS_FULL   :: f32(0.125)

BREEZE_BB_LAYERS    :: 28
BREEZE_BB_HIDDEN    :: 2048
BREEZE_BB_FFN       :: 6144
BREEZE_BB_HEADS     :: 16
BREEZE_BB_KV_HEADS  :: 8
BREEZE_BB_HEAD_DIM  :: 128
BREEZE_BB_RMS_EPS   :: f32(1e-6)
BREEZE_BB_ROPE_BASE :: f32(1_000_000.0)

BREEZE_DD_LAYERS    :: 12
BREEZE_DD_HIDDEN    :: 1024
BREEZE_DD_FFN       :: 8192
BREEZE_DD_HEADS     :: 8
BREEZE_DD_KV_HEADS  :: 2
BREEZE_DD_HEAD_DIM  :: 128
BREEZE_DD_RMS_EPS   :: f32(1e-5)
BREEZE_DD_ROPE_BASE :: f32(500_000.0)
BREEZE_DD_ROPE_ORIG :: f32(16.0)
BREEZE_DD_ROPE_FAC  :: f32(32.0)
BREEZE_DD_ROPE_LOW  :: f32(0.001953125)
BREEZE_DD_ROPE_HIGH :: f32(0.0078125)

BREEZE_AUDIO_VOCAB  :: 2051
BREEZE_BB_VOCAB     :: 2052 // 2051 + backbone_eos (2051)
BREEZE_CB_CODEBOOK  :: 2048
BREEZE_CB_PAD       :: 2050
BREEZE_CB_EOS       :: 0
BREEZE_BB_EOS       :: 2051

BREEZE_TE_IS_FULL :: [BREEZE_TE_LAYERS]bool{
	false, false, false, false, false, true,
	false, false, false, false, false, true,
	false, false, false, false, false, true,
	false, false, false, false, false, true,
	false, false,
}

Breeze_Config :: struct {
	bos_id:      i32,
	eos_id:      i32,
	pad_id:      i32,
	unk_id:      i32,
	temperature: f32,
	top_k:       i32,
	top_p:       f32,
	rep_penalty: f32,
	dd_temp:     f32,
	dd_top_k:    i32,
	dd_top_p:    f32,
	max_tokens:  i32,
}

@(private = "file")
Brz_Vocab_Slot :: struct {
	hash: u64,
	off:  u32,
	len:  u16,
	id:   i32,
}

@(private = "file")
Brz_Merge_Slot :: struct {
	key:       u64,
	rank:      u32, // 1-based (0 = empty)
	merged_id: u32,
}

@(private = "file")
Brz_Special :: struct {
	text: string,
	id:   i32,
}

Breeze_Tokenizer :: struct {
	allocator:   mem.Allocator,
	vocab_blob:  []u8,
	vocab_offs:  []u32,
	vocab_lens:  []u16,
	vocab_table: []Brz_Vocab_Slot,
	vocab_mask:  u64,
	merge_table: []Brz_Merge_Slot,
	merge_mask:  u64,
	specials:    []Brz_Special,
	byte_to_id:  [256]i32,
	vocab_count: int,
	merge_count: int,
	cfg:         Breeze_Config,
}

@(private = "file")
b_fnv1a :: #force_inline proc "contextless" (b: []u8) -> u64 {
	h := u64(0xcbf2_9ce4_8422_2325)
	for x in b {
		h ~= u64(x)
		h *= 0x100_0000_01b3
	}
	return h == 0 ? 1 : h
}

@(private = "file")
b_mix64 :: #force_inline proc "contextless" (x: u64) -> u64 {
	z := x + 0x9e37_79b9_7f4a_7c15
	z = (z ~ (z >> 30)) * 0xbf58_476d_1ce4_e5b9
	z = (z ~ (z >> 27)) * 0x94d0_49bb_1331_11eb
	return z ~ (z >> 31)
}

@(private = "file")
b_rd_bytes :: proc(r: ^File_Reader, dst: []u8) -> bool {
	need := len(dst); off := 0
	for off < need {
		avail := r.b_len - r.b_pos
		if avail == 0 {
			rem := r.size - r.pos
			if rem == 0 do return false
			want := min(u64(len(r.buf)), rem)
			if file_read_at_raw(r.handle, r.event, r.pos, raw_data(r.buf), want) != .None do return false
			r.pos += want; r.b_pos = 0; r.b_len = int(want); avail = r.b_len
		}
		take := min(need - off, avail)
		copy(dst[off : off + take], r.buf[r.b_pos : r.b_pos + take])
		r.b_pos += take; off += take
	}
	return true
}

@(private = "file")
b_rd_skip :: proc(r: ^File_Reader, n: u64) -> bool {
	avail := u64(r.b_len - r.b_pos)
	if n <= avail { r.b_pos += int(n); return true }
	left := n - avail
	if r.pos + left > r.size do return false
	r.pos += left; r.b_pos = 0; r.b_len = 0
	return true
}

@(private = "file")
b_rd_u32 :: proc(r: ^File_Reader) -> (u32, bool) { b: [4]u8; ok := b_rd_bytes(r, b[:]); return load_u32_le(b[:], 0), ok }
@(private = "file")
b_rd_f32 :: proc(r: ^File_Reader) -> (f32, bool) { u, ok := b_rd_u32(r); return transmute(f32)u, ok }
@(private = "file")
b_rd_u64 :: proc(r: ^File_Reader) -> (u64, bool) {
	b: [8]u8
	if !b_rd_bytes(r, b[:]) do return 0, false
	return u64(load_u32_le(b[:], 0)) | (u64(load_u32_le(b[:], 4)) << 32), true
}

@(private = "file")
b_rd_str_into :: proc(r: ^File_Reader, dst: ^[dynamic]u8) -> (off, ln: u32, ok: bool) {
	n, nok := b_rd_u64(r)
	if !nok || n > 16 * 1024 * 1024 do return 0, 0, false
	off = u32(len(dst^)); ln = u32(n)
	if n == 0 do return off, 0, true
	old := len(dst^)
	resize(dst, old + int(n))
	if !b_rd_bytes(r, dst^[old : old + int(n)]) do return 0, 0, false
	return off, ln, true
}

@(private = "file")
b_scalar_sz :: proc "contextless" (vt: Gguf_Val_Type) -> u64 {
	#partial switch vt {
	case .U8, .I8, .Bool:   return 1
	case .U16, .I16:        return 2
	case .U32, .I32, .F32:  return 4
	case .U64, .I64, .F64:  return 8
	}
	return 0
}

@(private = "file")
b_skip_val :: proc(r: ^File_Reader, vt: Gguf_Val_Type) -> bool {
	if sz := b_scalar_sz(vt); sz > 0 do return b_rd_skip(r, sz)
	if vt == .String {
		n, ok := b_rd_u64(r); if !ok do return false
		return b_rd_skip(r, n)
	}
	if vt == .Array {
		et_u, ok1 := b_rd_u32(r); cnt, ok2 := b_rd_u64(r)
		if !ok1 || !ok2 do return false
		et := Gguf_Val_Type(et_u)
		if sz := b_scalar_sz(et); sz > 0 do return b_rd_skip(r, sz * cnt)
		for _ in 0 ..< cnt {
			if !b_skip_val(r, et) do return false
		}
		return true
	}
	return false
}

@(private = "file")
b_as_i32 :: proc(r: ^File_Reader, vt: Gguf_Val_Type) -> (i32, bool) {
	#partial switch vt {
	case .U32, .I32: v, ok := b_rd_u32(r); return i32(v), ok
	case .U64, .I64: v, ok := b_rd_u64(r); return i32(v), ok
	}
	return 0, b_skip_val(r, vt)
}

@(private = "file")
b_as_f32 :: proc(r: ^File_Reader, vt: Gguf_Val_Type) -> (f32, bool) {
	#partial switch vt {
	case .F32: return b_rd_f32(r)
	case .F64: u, ok := b_rd_u64(r); return f32(transmute(f64)u), ok
	}
	return 0, b_skip_val(r, vt)
}

@(private = "file")
hex_nibble :: #force_inline proc "contextless" (c: u8) -> (i32, bool) {
	if c >= '0' && c <= '9' do return i32(c - '0'), true
	if c >= 'A' && c <= 'F' do return i32(c - 'A' + 10), true
	if c >= 'a' && c <= 'f' do return i32(c - 'a' + 10), true
	return 0, false
}

@(private = "file")
brz_vocab_lookup :: #force_inline proc "contextless" (t: ^Breeze_Tokenizer, bytes: []u8) -> (i32, bool) {
	#no_bounds_check {
		h := b_fnv1a(bytes)
		slot := h & t.vocab_mask
		for {
			e := t.vocab_table[slot]
			if e.hash == 0 do return -1, false
			if e.hash == h && int(e.len) == len(bytes) {
				s := int(e.off)
				cand := t.vocab_blob[s : s + len(bytes)]
				eq := true
				for k := 0; k < len(bytes); k += 1 {
					if cand[k] != bytes[k] { eq = false; break }
				}
				if eq do return e.id, true
			}
			slot = (slot + 1) & t.vocab_mask
		}
	}
}

@(private = "file")
brz_merge_lookup :: #force_inline proc "contextless" (t: ^Breeze_Tokenizer, a, b: i32) -> (rank: u32, merged: i32, ok: bool) {
	#no_bounds_check {
		key := (u64(u32(a)) << 32) | u64(u32(b))
		slot := b_mix64(key) & t.merge_mask
		for {
			e := t.merge_table[slot]
			if e.rank == 0 do return 0, -1, false
			if e.key == key do return e.rank, i32(e.merged_id), true
			slot = (slot + 1) & t.merge_mask
		}
	}
}

breeze_tokenizer_load_gguf :: proc(path: string, allocator := context.allocator) -> (tok: Breeze_Tokenizer, err: Audio_Error) {
	r, oerr := file_reader_open(path, 512 * 1024)
	if oerr != .None do return {}, oerr
	defer file_reader_close(&r)

	magic: [4]u8
	if !b_rd_bytes(&r, magic[:]) || string(magic[:]) != "GGUF" do return {}, .Bad_Gguf
	ver, ok_v := b_rd_u32(&r)
	if !ok_v || (ver != 2 && ver != 3) do return {}, .Bad_Gguf
	_, ok_t := b_rd_u64(&r)
	n_kv, ok_k := b_rd_u64(&r)
	if !ok_t || !ok_k || n_kv > 10_000 do return {}, .Bad_Gguf

	tok.allocator = allocator
	for &v in tok.byte_to_id do v = -1
	tok.cfg = Breeze_Config{
		bos_id      = 2,
		eos_id      = 1,
		pad_id      = 0,
		unk_id      = 3,
		temperature = 0.9,
		top_k       = 50,
		top_p       = 1.0,
		rep_penalty = 1.1,
		dd_temp     = 0.9,
		dd_top_k    = 50,
		dd_top_p    = 1.0,
		max_tokens  = 750,
	}

	raw_tok_blob := make([dynamic]u8, 0, 4 * 1024 * 1024, context.temp_allocator)
	raw_tok_offs := make([dynamic]u32, 0, 270_000, context.temp_allocator)
	raw_tok_lens := make([dynamic]u16, 0, 270_000, context.temp_allocator)
	tok_types := make([dynamic]i32, 0, 270_000, context.temp_allocator)
	merge_blob := make([dynamic]u8, 0, 12 * 1024 * 1024, context.temp_allocator)
	merge_offs := make([dynamic]u32, 0, 520_000, context.temp_allocator)
	merge_lens := make([dynamic]u32, 0, 520_000, context.temp_allocator)
	key_buf := make([dynamic]u8, 0, 128, context.temp_allocator)

	for _ in 0 ..< n_kv {
		clear(&key_buf)
		_, kln, kok := b_rd_str_into(&r, &key_buf)
		if !kok do return {}, .Bad_Gguf
		key := string(key_buf[:kln])
		vt_u, vok := b_rd_u32(&r)
		if !vok do return {}, .Bad_Gguf
		vt := Gguf_Val_Type(vt_u)

		switch key {
		case "tokenizer.ggml.tokens":
			if vt != .Array do return {}, .Bad_Gguf
			et_u, eok := b_rd_u32(&r); cnt, cok := b_rd_u64(&r)
			if !eok || !cok || Gguf_Val_Type(et_u) != .String || cnt > 400_000 do return {}, .Bad_Gguf
			reserve(&raw_tok_offs, int(cnt)); reserve(&raw_tok_lens, int(cnt))
			for _ in 0 ..< cnt {
				off, ln, sok := b_rd_str_into(&r, &raw_tok_blob)
				if !sok do return {}, .Bad_Gguf
				append(&raw_tok_offs, off); append(&raw_tok_lens, u16(min(ln, 65535)))
			}
		case "tokenizer.ggml.token_type":
			if vt != .Array do return {}, .Bad_Gguf
			et_u, eok := b_rd_u32(&r); cnt, cok := b_rd_u64(&r)
			if !eok || !cok || cnt > 400_000 do return {}, .Bad_Gguf
			et := Gguf_Val_Type(et_u)
			reserve(&tok_types, int(cnt))
			for _ in 0 ..< cnt {
				v, iok := b_as_i32(&r, et)
				if !iok do return {}, .Bad_Gguf
				append(&tok_types, v)
			}
		case "tokenizer.ggml.merges":
			if vt != .Array do return {}, .Bad_Gguf
			et_u, eok := b_rd_u32(&r); cnt, cok := b_rd_u64(&r)
			if !eok || !cok || Gguf_Val_Type(et_u) != .String || cnt > 800_000 do return {}, .Bad_Gguf
			reserve(&merge_offs, int(cnt)); reserve(&merge_lens, int(cnt))
			for _ in 0 ..< cnt {
				off, ln, sok := b_rd_str_into(&r, &merge_blob)
				if !sok do return {}, .Bad_Gguf
				append(&merge_offs, off); append(&merge_lens, ln)
			}
		case "tokenizer.ggml.bos_token_id":     tok.cfg.bos_id, ok_k = b_as_i32(&r, vt); if !ok_k do return {}, .Bad_Gguf
		case "tokenizer.ggml.eos_token_id":     tok.cfg.eos_id, ok_k = b_as_i32(&r, vt); if !ok_k do return {}, .Bad_Gguf
		case "tokenizer.ggml.padding_token_id": tok.cfg.pad_id, ok_k = b_as_i32(&r, vt); if !ok_k do return {}, .Bad_Gguf
		case "tokenizer.ggml.unknown_token_id": tok.cfg.unk_id, ok_k = b_as_i32(&r, vt); if !ok_k do return {}, .Bad_Gguf
		case "breeze.temperature":              tok.cfg.temperature, ok_k = b_as_f32(&r, vt); if !ok_k do return {}, .Bad_Gguf
		case "breeze.top_k":                    tok.cfg.top_k, ok_k = b_as_i32(&r, vt); if !ok_k do return {}, .Bad_Gguf
		case "breeze.top_p":                    tok.cfg.top_p, ok_k = b_as_f32(&r, vt); if !ok_k do return {}, .Bad_Gguf
		case "breeze.repetition_penalty":       tok.cfg.rep_penalty, ok_k = b_as_f32(&r, vt); if !ok_k do return {}, .Bad_Gguf
		case "breeze.depth_temperature":        tok.cfg.dd_temp, ok_k = b_as_f32(&r, vt); if !ok_k do return {}, .Bad_Gguf
		case "breeze.depth_top_k":              tok.cfg.dd_top_k, ok_k = b_as_i32(&r, vt); if !ok_k do return {}, .Bad_Gguf
		case "breeze.depth_top_p":              tok.cfg.dd_top_p, ok_k = b_as_f32(&r, vt); if !ok_k do return {}, .Bad_Gguf
		case "breeze.max_new_tokens":           tok.cfg.max_tokens, ok_k = b_as_i32(&r, vt); if !ok_k do return {}, .Bad_Gguf
		case:
			if !b_skip_val(&r, vt) do return {}, .Bad_Gguf
		}
	}

	vc := len(raw_tok_offs)
	if vc == 0 || len(merge_offs) == 0 do return {}, .Bad_Gguf

	tok.vocab_count = vc
	tok.vocab_blob = make([]u8, len(raw_tok_blob), allocator); copy(tok.vocab_blob, raw_tok_blob[:])
	tok.vocab_offs = make([]u32, vc, allocator); copy(tok.vocab_offs, raw_tok_offs[:])
	tok.vocab_lens = make([]u16, vc, allocator); copy(tok.vocab_lens, raw_tok_lens[:])

	v_cap := 1
	for v_cap < vc * 2 do v_cap <<= 1
	tok.vocab_table = make([]Brz_Vocab_Slot, v_cap, allocator)
	tok.vocab_mask = u64(v_cap - 1)

	spec_dyn := make([dynamic]Brz_Special, 0, 64, context.temp_allocator)
	for id in 0 ..< vc {
		off := int(tok.vocab_offs[id]); ln := int(tok.vocab_lens[id])
		if ln == 0 do continue
		tb := tok.vocab_blob[off : off + ln]
		ts := string(tb)
		if ln == 6 && ts[0] == '<' && ts[1] == '0' && ts[2] == 'x' && ts[5] == '>' {
			hi, ok1 := hex_nibble(ts[3]); lo, ok2 := hex_nibble(ts[4])
			if ok1 && ok2 do tok.byte_to_id[(hi << 4) | lo] = i32(id)
		}
		if id < len(tok_types) && (tok_types[id] == 3 || tok_types[id] == 4) {
			append(&spec_dyn, Brz_Special{text = ts, id = i32(id)})
		}
		// Insert every token into vocab_table (matching tokenizer.cpp line 24).
		h := b_fnv1a(tb)
		slot := h & tok.vocab_mask
		for tok.vocab_table[slot].hash != 0 do slot = (slot + 1) & tok.vocab_mask
		tok.vocab_table[slot] = Brz_Vocab_Slot{hash = h, off = tok.vocab_offs[id], len = tok.vocab_lens[id], id = i32(id)}
	}

	mc := len(merge_offs)
	m_cap := 1
	for m_cap < max(mc, 1) * 2 do m_cap <<= 1
	tok.merge_table = make([]Brz_Merge_Slot, m_cap, allocator)
	tok.merge_mask = u64(m_cap - 1)
	mbuf := make([dynamic]u8, 0, 512, context.temp_allocator)
	rank: u32 = 0
	for i in 0 ..< mc {
		ms := string(merge_blob[merge_offs[i] : merge_offs[i] + merge_lens[i]])
		sp := strings.index_byte(ms, ' ')
		if sp <= 0 || sp + 1 >= len(ms) do continue
		ls := ms[:sp]; rs := ms[sp + 1:]
		lid, lok := brz_vocab_lookup(&tok, transmute([]u8)ls)
		rid, rok := brz_vocab_lookup(&tok, transmute([]u8)rs)
		if !lok || !rok do continue
		clear(&mbuf)
		append(&mbuf, ..transmute([]u8)ls)
		append(&mbuf, ..transmute([]u8)rs)
		mid, mok := brz_vocab_lookup(&tok, mbuf[:])
		if !mok do continue
		rank += 1
		key := (u64(u32(lid)) << 32) | u64(u32(rid))
		slot := b_mix64(key) & tok.merge_mask
		for tok.merge_table[slot].rank != 0 do slot = (slot + 1) & tok.merge_mask
		tok.merge_table[slot] = Brz_Merge_Slot{key = key, rank = rank, merged_id = u32(mid)}
	}
	tok.merge_count = int(rank)

	// Sort specials longest-first
	tok.specials = make([]Brz_Special, len(spec_dyn), allocator)
	copy(tok.specials, spec_dyn[:])
	for i := 0; i < len(tok.specials); i += 1 {
		for j := i + 1; j < len(tok.specials); j += 1 {
			if len(tok.specials[j].text) > len(tok.specials[i].text) {
				tok.specials[i], tok.specials[j] = tok.specials[j], tok.specials[i]
			}
		}
	}
	return tok, .None
}

breeze_tokenizer_destroy :: proc(t: ^Breeze_Tokenizer) {
	a := t.allocator
	if len(t.vocab_blob) > 0 do delete(t.vocab_blob, a)
	if len(t.vocab_offs) > 0 do delete(t.vocab_offs, a)
	if len(t.vocab_lens) > 0 do delete(t.vocab_lens, a)
	if len(t.vocab_table) > 0 do delete(t.vocab_table, a)
	if len(t.merge_table) > 0 do delete(t.merge_table, a)
	if len(t.specials) > 0 do delete(t.specials, a)
	t^ = {}
}

@(private = "file")
brz_bpe_segment :: proc(t: ^Breeze_Tokenizer, norm_seg: []u8, out: ^[dynamic]i32) {
	if len(norm_seg) == 0 do return
	syms := make([dynamic]i32, 0, len(norm_seg), context.temp_allocator)
	i := 0
	for i < len(norm_seg) {
		_, w := utf8.decode_rune_in_bytes(norm_seg[i:])
		if w <= 0 do w = 1
		ch := norm_seg[i : i + w]
		if id, ok := brz_vocab_lookup(t, ch); ok {
			append(&syms, id)
		} else {
			for b in ch {
				bid := t.byte_to_id[b]
				append(&syms, bid >= 0 ? bid : t.cfg.unk_id)
			}
		}
		i += w
	}
	for len(syms) > 1 {
		best_rank := max(u32)
		best_i := -1
		best_mid := i32(0)
		for k := 0; k + 1 < len(syms); k += 1 {
			if rk, mid, ok := brz_merge_lookup(t, syms[k], syms[k + 1]); ok {
				if rk < best_rank {
					best_rank = rk; best_i = k; best_mid = mid
				}
			}
		}
		if best_i < 0 do break
		syms[best_i] = best_mid
		ordered_remove(&syms, best_i + 1)
	}
	append(out, ..syms[:])
}

// Exact match to breeze-native-20260906/source/src/tokenizer.cpp::encode(text, add_bos).
breeze_bpe_encode :: proc(t: ^Breeze_Tokenizer, text: string, out: ^[dynamic]i32, add_bos := true) {
	clear(out)
	if add_bos do append(out, t.cfg.bos_id)
	norm := make([dynamic]u8, 0, len(text) + 32, context.temp_allocator)
	flush :: proc(t: ^Breeze_Tokenizer, norm: ^[dynamic]u8, out: ^[dynamic]i32) {
		if len(norm^) == 0 do return
		brz_bpe_segment(t, norm^[:], out)
		clear(norm)
	}
	pos := 0
	for pos < len(text) {
		hit := -1
		for sp, si in t.specials {
			if len(sp.text) > 0 && strings.has_prefix(text[pos:], sp.text) {
				hit = si; break
			}
		}
		if hit >= 0 {
			flush(t, &norm, out)
			append(out, t.specials[hit].id)
			pos += len(t.specials[hit].text)
			continue
		}
		b := text[pos]
		if b == ' ' {
			append(&norm, 0xE2, 0x96, 0x81) // U+2581
		} else {
			append(&norm, b)
		}
		pos += 1
	}
	flush(t, &norm, out)
}

breeze_bpe_decode :: proc(t: ^Breeze_Tokenizer, ids: []i32, out: ^[dynamic]u8) {
	clear(out)
	for id in ids {
		if id < 0 || int(id) >= t.vocab_count do continue
		off := int(t.vocab_offs[id]); ln := int(t.vocab_lens[id])
		ts := string(t.vocab_blob[off : off + ln])
		if ln == 6 && ts[0] == '<' && ts[1] == '0' && ts[2] == 'x' && ts[5] == '>' {
			hi, ok1 := hex_nibble(ts[3]); lo, ok2 := hex_nibble(ts[4])
			if ok1 && ok2 {
				append(out, u8((hi << 4) | lo))
				continue
			}
		}
		i := 0
		for i < ln {
			if i + 2 < ln && ts[i] == 0xE2 && ts[i + 1] == 0x96 && ts[i + 2] == 0x81 {
				append(out, ' ')
				i += 3
			} else {
				append(out, ts[i])
				i += 1
			}
		}
	}
}
