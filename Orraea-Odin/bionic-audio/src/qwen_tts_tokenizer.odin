package bionic_audio

import "core:mem"
import "core:strings"
import "core:unicode/utf8"

// GGUF-native Qwen3 ByteLevel BPE tokenizer + exact ICL dual-track prompt builder
// (ported from qwentts.cpp/src/bpe.h + prompt-builder.h, zero mmap, zero external files).

QWEN_MAX_CTX        :: 1280
QWEN_HIDDEN         :: 1024
QWEN_TEXT_HIDDEN    :: 2048
QWEN_TEXT_VOCAB     :: 151936
QWEN_TALKER_VOCAB   :: 3072
QWEN_CP_VOCAB       :: 2048
QWEN_FFN            :: 3072
QWEN_HEADS          :: 16
QWEN_KV_HEADS       :: 8
QWEN_HEAD_DIM       :: 128
QWEN_TALKER_LAYERS  :: 28
QWEN_CP_LAYERS      :: 5
QWEN_NUM_ACOUSTIC   :: 15
QWEN_RMS_EPS        :: f32(1e-6)
QWEN_ROPE_THETA     :: f32(1_000_000.0)

Qwen_Specials :: struct {
	text_eos_id:      i32,
	im_start_id:      i32,
	im_end_id:        i32,
	tts_pad_id:       i32,
	tts_bos_id:       i32,
	tts_eos_id:       i32,
	codec_pad_id:     i32,
	codec_bos_id:     i32,
	codec_eos_id:     i32,
	codec_think_id:   i32,
	codec_nothink_id: i32,
	codec_tbos_id:    i32,
	codec_teos_id:    i32,
	lang_en_id:       i32,
	// Generation defaults from GGUF KV
	temperature:      f32,
	top_k:            i32,
	top_p:            f32,
	rep_penalty:      f32,
	sub_temperature:  f32,
	sub_top_k:        i32,
	sub_top_p:        f32,
	max_new_tokens:   i32,
}

@(private = "file")
Bpe_Vocab_Slot :: struct {
	hash: u64,
	off:  u32,
	len:  u16,
	id:   i32,
}

@(private = "file")
Bpe_Merge_Slot :: struct {
	key:       u64,
	rank:      u32, // 1-based (0 = empty)
	merged_id: u32,
}

@(private = "file")
Bpe_Special_Entry :: struct {
	text: string, // slice into vocab_blob or literal
	id:   i32,
}

Qwen_Tokenizer :: struct {
	allocator:     mem.Allocator,
	vocab_blob:    []u8,
	vocab_offs:    []u32,
	vocab_lens:    []u16,
	vocab_table:   []Bpe_Vocab_Slot,
	vocab_mask:    u64,
	merge_table:   []Bpe_Merge_Slot,
	merge_mask:    u64,
	specials_list: []Bpe_Special_Entry,
	vocab_count:   int,
	merge_count:   int,
	byte_utf8_len: [256]u8,
	byte_utf8_buf: [256][2]u8,
	cp_to_byte:    [512]i16,
	specials:      Qwen_Specials,
}

Qwen_Bpe_Scratch :: struct {
	ids:     [dynamic]i32,
	bl_buf:  [dynamic]u8,
	sym_ids: [dynamic]i32,
}

qwen_bpe_scratch_init :: proc(s: ^Qwen_Bpe_Scratch, cap := 2048, allocator := context.allocator) {
	s.ids = make([dynamic]i32, 0, cap, allocator)
	s.bl_buf = make([dynamic]u8, 0, 1024, allocator)
	s.sym_ids = make([dynamic]i32, 0, 256, allocator)
}

qwen_bpe_scratch_destroy :: proc(s: ^Qwen_Bpe_Scratch) {
	delete(s.ids)
	delete(s.bl_buf)
	delete(s.sym_ids)
	s^ = {}
}

@(private = "file")
fnv1a_64 :: #force_inline proc "contextless" (bytes: []u8) -> u64 {
	h := u64(0xcbf2_9ce4_8422_2325)
	for b in bytes {
		h ~= u64(b)
		h *= 0x100_0000_01b3
	}
	return h == 0 ? 1 : h
}

@(private = "file")
mix64 :: #force_inline proc "contextless" (x: u64) -> u64 {
	z := x + 0x9e37_79b9_7f4a_7c15
	z = (z ~ (z >> 30)) * 0xbf58_476d_1ce4_e5b9
	z = (z ~ (z >> 27)) * 0x94d0_49bb_1331_11eb
	return z ~ (z >> 31)
}

@(private = "file")
init_byte_lut :: proc(t: ^Qwen_Tokenizer) {
	for &v in t.cp_to_byte do v = -1
	extra := rune(256)
	for b in 0 ..< 256 {
		cp: rune
		if (b >= 33 && b <= 126) || (b >= 161 && b <= 172) || (b >= 174 && b <= 255) {
			cp = rune(b)
		} else {
			cp = extra
			extra += 1
		}
		bytes, n := utf8.encode_rune(cp)
		t.byte_utf8_len[b] = u8(n)
		for i in 0 ..< n do t.byte_utf8_buf[b][i] = bytes[i]
		if int(cp) < len(t.cp_to_byte) do t.cp_to_byte[cp] = i16(b)
	}
}

// Local positional reader helpers (zero mmap, reuses File_Reader / file_read_at_raw).
@(private = "file")
trd_bytes :: proc(r: ^File_Reader, dst: []u8) -> bool {
	need := len(dst)
	off := 0
	for off < need {
		avail := r.b_len - r.b_pos
		if avail == 0 {
			rem := r.size - r.pos
			if rem == 0 do return false
			want := min(u64(len(r.buf)), rem)
			if file_read_at_raw(r.handle, r.event, r.pos, raw_data(r.buf), want) != .None do return false
			r.pos += want
			r.b_pos = 0
			r.b_len = int(want)
			avail = r.b_len
		}
		take := min(need - off, avail)
		copy(dst[off : off + take], r.buf[r.b_pos : r.b_pos + take])
		r.b_pos += take
		off += take
	}
	return true
}

@(private = "file")
trd_skip :: proc(r: ^File_Reader, n: u64) -> bool {
	avail := u64(r.b_len - r.b_pos)
	if n <= avail {
		r.b_pos += int(n)
		return true
	}
	left := n - avail
	if r.pos + left > r.size do return false
	r.pos += left
	r.b_pos = 0
	r.b_len = 0
	return true
}

@(private = "file")
trd_u32 :: proc(r: ^File_Reader) -> (u32, bool) { b: [4]u8; ok := trd_bytes(r, b[:]); return load_u32_le(b[:], 0), ok }
@(private = "file")
trd_f32 :: proc(r: ^File_Reader) -> (f32, bool) { u, ok := trd_u32(r); return transmute(f32)u, ok }
@(private = "file")
trd_u64 :: proc(r: ^File_Reader) -> (u64, bool) {
	b: [8]u8
	if !trd_bytes(r, b[:]) do return 0, false
	return u64(load_u32_le(b[:], 0)) | (u64(load_u32_le(b[:], 4)) << 32), true
}
@(private = "file")
trd_u8 :: proc(r: ^File_Reader) -> (u8, bool) { b: [1]u8; return b[0], trd_bytes(r, b[:]) }

@(private = "file")
trd_str_into :: proc(r: ^File_Reader, dst: ^[dynamic]u8) -> (off: u32, ln: u32, ok: bool) {
	n, nok := trd_u64(r)
	if !nok || n > 16 * 1024 * 1024 do return 0, 0, false
	off = u32(len(dst^))
	ln = u32(n)
	if n == 0 do return off, 0, true
	old := len(dst^)
	resize(dst, old + int(n))
	if !trd_bytes(r, dst^[old : old + int(n)]) do return 0, 0, false
	return off, ln, true
}

@(private = "file")
trd_scalar_sz :: proc "contextless" (vt: Gguf_Val_Type) -> u64 {
	#partial switch vt {
	case .U8, .I8, .Bool:   return 1
	case .U16, .I16:        return 2
	case .U32, .I32, .F32:  return 4
	case .U64, .I64, .F64:  return 8
	}
	return 0
}

@(private = "file")
trd_skip_val :: proc(r: ^File_Reader, vt: Gguf_Val_Type) -> bool {
	if sz := trd_scalar_sz(vt); sz > 0 do return trd_skip(r, sz)
	if vt == .String {
		n, ok := trd_u64(r)
		if !ok do return false
		return trd_skip(r, n)
	}
	if vt == .Array {
		et_u, ok1 := trd_u32(r)
		cnt, ok2 := trd_u64(r)
		if !ok1 || !ok2 do return false
		et := Gguf_Val_Type(et_u)
		if sz := trd_scalar_sz(et); sz > 0 do return trd_skip(r, sz * cnt)
		for _ in 0 ..< cnt {
			if !trd_skip_val(r, et) do return false
		}
		return true
	}
	return false
}

@(private = "file")
trd_as_i32 :: proc(r: ^File_Reader, vt: Gguf_Val_Type) -> (i32, bool) {
	#partial switch vt {
	case .U32: v, ok := trd_u32(r); return i32(v), ok
	case .I32: v, ok := trd_u32(r); return i32(v), ok
	case .U64: v, ok := trd_u64(r); return i32(v), ok
	case .I64: v, ok := trd_u64(r); return i32(v), ok
	}
	return 0, trd_skip_val(r, vt)
}

@(private = "file")
trd_as_f32 :: proc(r: ^File_Reader, vt: Gguf_Val_Type) -> (f32, bool) {
	#partial switch vt {
	case .F32: return trd_f32(r)
	case .F64:
		u, ok := trd_u64(r)
		return f32(transmute(f64)u), ok
	}
	return 0, trd_skip_val(r, vt)
}

@(private = "file")
vocab_lookup :: #force_inline proc "contextless" (t: ^Qwen_Tokenizer, bytes: []u8) -> (i32, bool) {
	#no_bounds_check {
		h := fnv1a_64(bytes)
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
merge_lookup :: #force_inline proc "contextless" (t: ^Qwen_Tokenizer, a, b: i32) -> (rank: u32, merged: i32, ok: bool) {
	#no_bounds_check {
		key := (u64(u32(a)) << 32) | u64(u32(b))
		slot := mix64(key) & t.merge_mask
		for {
			e := t.merge_table[slot]
			if e.rank == 0 do return 0, -1, false
			if e.key == key do return e.rank, i32(e.merged_id), true
			slot = (slot + 1) & t.merge_mask
		}
	}
}

// Loads Qwen3 BPE vocab, merges, token types, and TTS special token IDs directly from GGUF (zero mmap).
qwen_tokenizer_load_gguf :: proc(path: string, allocator := context.allocator) -> (tok: Qwen_Tokenizer, err: Audio_Error) {
	r, oerr := file_reader_open(path, 512 * 1024)
	if oerr != .None do return {}, oerr
	defer file_reader_close(&r)

	magic: [4]u8
	if !trd_bytes(&r, magic[:]) || string(magic[:]) != "GGUF" do return {}, .Bad_Gguf
	ver, ok_v := trd_u32(&r)
	if !ok_v || (ver != 2 && ver != 3) do return {}, .Bad_Gguf
	_, ok_t := trd_u64(&r)
	n_kv, ok_k := trd_u64(&r)
	if !ok_t || !ok_k || n_kv > 10_000 do return {}, .Bad_Gguf

	tok.allocator = allocator
	init_byte_lut(&tok)
	tok.specials = Qwen_Specials{
		text_eos_id      = -1,
		im_start_id      = -1,
		im_end_id        = -1,
		tts_pad_id       = -1,
		tts_bos_id       = -1,
		tts_eos_id       = -1,
		codec_pad_id     = -1,
		codec_bos_id     = -1,
		codec_eos_id     = -1,
		codec_think_id   = -1,
		codec_nothink_id = -1,
		codec_tbos_id    = -1,
		codec_teos_id    = -1,
		lang_en_id       = -1,
		temperature      = 0.9,
		top_k            = 50,
		top_p            = 1.0,
		rep_penalty      = 1.05,
		sub_temperature  = 0.9,
		sub_top_k        = 50,
		sub_top_p        = 1.0,
		max_new_tokens   = 8192,
	}

	raw_tok_blob := make([dynamic]u8, 0, 2 * 1024 * 1024, context.temp_allocator)
	raw_tok_offs := make([dynamic]u32, 0, 160_000, context.temp_allocator)
	raw_tok_lens := make([dynamic]u16, 0, 160_000, context.temp_allocator)
	tok_types := make([dynamic]i32, 0, 160_000, context.temp_allocator)

	merge_blob := make([dynamic]u8, 0, 3 * 1024 * 1024, context.temp_allocator)
	merge_offs := make([dynamic]u32, 0, 160_000, context.temp_allocator)
	merge_lens := make([dynamic]u32, 0, 160_000, context.temp_allocator)

	lang_names_blob := make([dynamic]u8, 0, 256, context.temp_allocator)
	lang_name_offs := make([dynamic]u32, 0, 16, context.temp_allocator)
	lang_name_lens := make([dynamic]u32, 0, 16, context.temp_allocator)
	lang_ids := make([dynamic]i32, 0, 16, context.temp_allocator)

	key_buf := make([dynamic]u8, 0, 128, context.temp_allocator)

	for _ in 0 ..< n_kv {
		clear(&key_buf)
		_, kln, kok := trd_str_into(&r, &key_buf)
		if !kok do return {}, .Bad_Gguf
		key := string(key_buf[:kln])
		vt_u, vok := trd_u32(&r)
		if !vok do return {}, .Bad_Gguf
		vt := Gguf_Val_Type(vt_u)

		switch key {
		case "tokenizer.ggml.tokens":
			if vt != .Array do return {}, .Bad_Gguf
			et_u, eok := trd_u32(&r)
			cnt, cok := trd_u64(&r)
			if !eok || !cok || Gguf_Val_Type(et_u) != .String || cnt > 300_000 do return {}, .Bad_Gguf
			reserve(&raw_tok_offs, int(cnt))
			reserve(&raw_tok_lens, int(cnt))
			for _ in 0 ..< cnt {
				off, ln, sok := trd_str_into(&r, &raw_tok_blob)
				if !sok do return {}, .Bad_Gguf
				append(&raw_tok_offs, off)
				append(&raw_tok_lens, u16(min(ln, 65535)))
			}
		case "tokenizer.ggml.token_type":
			if vt != .Array do return {}, .Bad_Gguf
			et_u, eok := trd_u32(&r)
			cnt, cok := trd_u64(&r)
			if !eok || !cok || cnt > 300_000 do return {}, .Bad_Gguf
			reserve(&tok_types, int(cnt))
			et := Gguf_Val_Type(et_u)
			for _ in 0 ..< cnt {
				v, iok := trd_as_i32(&r, et)
				if !iok do return {}, .Bad_Gguf
				append(&tok_types, v)
			}
		case "tokenizer.ggml.merges":
			if vt != .Array do return {}, .Bad_Gguf
			et_u, eok := trd_u32(&r)
			cnt, cok := trd_u64(&r)
			if !eok || !cok || Gguf_Val_Type(et_u) != .String || cnt > 500_000 do return {}, .Bad_Gguf
			reserve(&merge_offs, int(cnt))
			reserve(&merge_lens, int(cnt))
			for _ in 0 ..< cnt {
				off, ln, sok := trd_str_into(&r, &merge_blob)
				if !sok do return {}, .Bad_Gguf
				append(&merge_offs, off)
				append(&merge_lens, ln)
			}
		case "qwen3-tts.codec.language_names":
			if vt != .Array do return {}, .Bad_Gguf
			et_u, eok := trd_u32(&r)
			cnt, cok := trd_u64(&r)
			if !eok || !cok || Gguf_Val_Type(et_u) != .String do return {}, .Bad_Gguf
			for _ in 0 ..< cnt {
				off, ln, sok := trd_str_into(&r, &lang_names_blob)
				if !sok do return {}, .Bad_Gguf
				append(&lang_name_offs, off)
				append(&lang_name_lens, ln)
			}
		case "qwen3-tts.codec.language_ids":
			if vt != .Array do return {}, .Bad_Gguf
			et_u, eok := trd_u32(&r)
			cnt, cok := trd_u64(&r)
			if !eok || !cok do return {}, .Bad_Gguf
			et := Gguf_Val_Type(et_u)
			for _ in 0 ..< cnt {
				v, iok := trd_as_i32(&r, et)
				if !iok do return {}, .Bad_Gguf
				append(&lang_ids, v)
			}
		case "tokenizer.ggml.eos_token_id":       tok.specials.text_eos_id, ok_k = trd_as_i32(&r, vt); if !ok_k do return {}, .Bad_Gguf
		case "qwen3-tts.text.im_start_id":       tok.specials.im_start_id, ok_k = trd_as_i32(&r, vt); if !ok_k do return {}, .Bad_Gguf
		case "qwen3-tts.text.im_end_id":         tok.specials.im_end_id, ok_k = trd_as_i32(&r, vt); if !ok_k do return {}, .Bad_Gguf
		case "qwen3-tts.text.tts_pad_id":        tok.specials.tts_pad_id, ok_k = trd_as_i32(&r, vt); if !ok_k do return {}, .Bad_Gguf
		case "qwen3-tts.text.tts_bos_id":        tok.specials.tts_bos_id, ok_k = trd_as_i32(&r, vt); if !ok_k do return {}, .Bad_Gguf
		case "qwen3-tts.text.tts_eos_id":        tok.specials.tts_eos_id, ok_k = trd_as_i32(&r, vt); if !ok_k do return {}, .Bad_Gguf
		case "qwen3-tts.codec.pad_id":          tok.specials.codec_pad_id, ok_k = trd_as_i32(&r, vt); if !ok_k do return {}, .Bad_Gguf
		case "qwen3-tts.codec.bos_id":          tok.specials.codec_bos_id, ok_k = trd_as_i32(&r, vt); if !ok_k do return {}, .Bad_Gguf
		case "qwen3-tts.codec.eos_id":          tok.specials.codec_eos_id, ok_k = trd_as_i32(&r, vt); if !ok_k do return {}, .Bad_Gguf
		case "qwen3-tts.codec.think_id":        tok.specials.codec_think_id, ok_k = trd_as_i32(&r, vt); if !ok_k do return {}, .Bad_Gguf
		case "qwen3-tts.codec.nothink_id":      tok.specials.codec_nothink_id, ok_k = trd_as_i32(&r, vt); if !ok_k do return {}, .Bad_Gguf
		case "qwen3-tts.codec.think_bos_id":    tok.specials.codec_tbos_id, ok_k = trd_as_i32(&r, vt); if !ok_k do return {}, .Bad_Gguf
		case "qwen3-tts.codec.think_eos_id":    tok.specials.codec_teos_id, ok_k = trd_as_i32(&r, vt); if !ok_k do return {}, .Bad_Gguf
		case "generation.temperature":           tok.specials.temperature, ok_k = trd_as_f32(&r, vt); if !ok_k do return {}, .Bad_Gguf
		case "generation.top_k":                 tok.specials.top_k, ok_k = trd_as_i32(&r, vt); if !ok_k do return {}, .Bad_Gguf
		case "generation.top_p":                 tok.specials.top_p, ok_k = trd_as_f32(&r, vt); if !ok_k do return {}, .Bad_Gguf
		case "generation.repetition_penalty":    tok.specials.rep_penalty, ok_k = trd_as_f32(&r, vt); if !ok_k do return {}, .Bad_Gguf
		case "generation.subtalker_temperature": tok.specials.sub_temperature, ok_k = trd_as_f32(&r, vt); if !ok_k do return {}, .Bad_Gguf
		case "generation.subtalker_top_k":       tok.specials.sub_top_k, ok_k = trd_as_i32(&r, vt); if !ok_k do return {}, .Bad_Gguf
		case "generation.subtalker_top_p":       tok.specials.sub_top_p, ok_k = trd_as_f32(&r, vt); if !ok_k do return {}, .Bad_Gguf
		case "generation.max_new_tokens":        tok.specials.max_new_tokens, ok_k = trd_as_i32(&r, vt); if !ok_k do return {}, .Bad_Gguf
		case:
			if !trd_skip_val(&r, vt) do return {}, .Bad_Gguf
		}
	}

	// Resolve "english" codec language ID
	for i in 0 ..< min(len(lang_name_offs), len(lang_ids)) {
		nm := string(lang_names_blob[lang_name_offs[i] : lang_name_offs[i] + lang_name_lens[i]])
		if nm == "english" {
			tok.specials.lang_en_id = lang_ids[i]
			break
		}
	}

	vc := len(raw_tok_offs)
	if vc == 0 || len(merge_offs) == 0 do return {}, .Bad_Gguf
	if tok.specials.im_start_id < 0 || tok.specials.im_end_id < 0 ||
	   tok.specials.tts_pad_id < 0 || tok.specials.tts_bos_id < 0 || tok.specials.tts_eos_id < 0 ||
	   tok.specials.codec_pad_id < 0 || tok.specials.codec_bos_id < 0 || tok.specials.codec_eos_id < 0 ||
	   tok.specials.codec_think_id < 0 || tok.specials.codec_tbos_id < 0 || tok.specials.codec_teos_id < 0 ||
	   tok.specials.lang_en_id < 0 {
		return {}, .Bad_Gguf
	}

	tok.vocab_count = vc
	tok.vocab_blob = make([]u8, len(raw_tok_blob), allocator)
	copy(tok.vocab_blob, raw_tok_blob[:])
	tok.vocab_offs = make([]u32, vc, allocator)
	copy(tok.vocab_offs, raw_tok_offs[:])
	tok.vocab_lens = make([]u16, vc, allocator)
	copy(tok.vocab_lens, raw_tok_lens[:])

	v_cap := 1
	for v_cap < vc * 2 do v_cap <<= 1
	tok.vocab_table = make([]Bpe_Vocab_Slot, v_cap, allocator)
	tok.vocab_mask = u64(v_cap - 1)

	spec_dyn := make([dynamic]Bpe_Special_Entry, 0, 64, context.temp_allocator)
	for id in 0 ..< vc {
		off := int(tok.vocab_offs[id])
		ln := int(tok.vocab_lens[id])
		if ln == 0 do continue
		tb := tok.vocab_blob[off : off + ln]
		ts := string(tb)
		is_spec := (id < len(tok_types) && (tok_types[id] == 3 || tok_types[id] == 4)) ||
		           ts == "<|endoftext|>" || ts == "<|im_start|>" || ts == "<|im_end|>"
		if is_spec {
			append(&spec_dyn, Bpe_Special_Entry{text = ts, id = i32(id)})
		} else {
			h := fnv1a_64(tb)
			slot := h & tok.vocab_mask
			for tok.vocab_table[slot].hash != 0 do slot = (slot + 1) & tok.vocab_mask
			tok.vocab_table[slot] = Bpe_Vocab_Slot{hash = h, off = tok.vocab_offs[id], len = tok.vocab_lens[id], id = i32(id)}
		}
	}

	// Build merges hash table
	mc := len(merge_offs)
	m_cap := 1
	for m_cap < max(mc, 1) * 2 do m_cap <<= 1
	tok.merge_table = make([]Bpe_Merge_Slot, m_cap, allocator)
	tok.merge_mask = u64(m_cap - 1)
	mbuf := make([dynamic]u8, 0, 256, context.temp_allocator)
	rank: u32 = 0
	for i in 0 ..< mc {
		ms := string(merge_blob[merge_offs[i] : merge_offs[i] + merge_lens[i]])
		sp := strings.index_byte(ms, ' ')
		if sp <= 0 || sp + 1 >= len(ms) do continue
		ls := ms[:sp]
		rs := ms[sp + 1:]
		lid, lok := vocab_lookup(&tok, transmute([]u8)ls)
		rid, rok := vocab_lookup(&tok, transmute([]u8)rs)
		if !lok || !rok do continue
		clear(&mbuf)
		append(&mbuf, ..transmute([]u8)ls)
		append(&mbuf, ..transmute([]u8)rs)
		mid, mok := vocab_lookup(&tok, mbuf[:])
		if !mok do continue
		rank += 1
		key := (u64(u32(lid)) << 32) | u64(u32(rid))
		slot := mix64(key) & tok.merge_mask
		for tok.merge_table[slot].rank != 0 do slot = (slot + 1) & tok.merge_mask
		tok.merge_table[slot] = Bpe_Merge_Slot{key = key, rank = rank, merged_id = u32(mid)}
	}
	tok.merge_count = int(rank)

	// Sort specials longest-first
	tok.specials_list = make([]Bpe_Special_Entry, len(spec_dyn), allocator)
	copy(tok.specials_list, spec_dyn[:])
	for i := 0; i < len(tok.specials_list); i += 1 {
		for j := i + 1; j < len(tok.specials_list); j += 1 {
			if len(tok.specials_list[j].text) > len(tok.specials_list[i].text) {
				tok.specials_list[i], tok.specials_list[j] = tok.specials_list[j], tok.specials_list[i]
			}
		}
	}
	return tok, .None
}

qwen_tokenizer_destroy :: proc(t: ^Qwen_Tokenizer) {
	a := t.allocator
	if len(t.vocab_blob) > 0 do delete(t.vocab_blob, a)
	if len(t.vocab_offs) > 0 do delete(t.vocab_offs, a)
	if len(t.vocab_lens) > 0 do delete(t.vocab_lens, a)
	if len(t.vocab_table) > 0 do delete(t.vocab_table, a)
	if len(t.merge_table) > 0 do delete(t.merge_table, a)
	if len(t.specials_list) > 0 do delete(t.specials_list, a)
	t^ = {}
}

// GPT-2/Qwen3 Unicode category helpers matching qwentts.cpp/src/bpe.h verbatim.
@(private = "file")
is_bpe_letter :: #force_inline proc "contextless" (cp: rune) -> bool {
	if (cp >= 'A' && cp <= 'Z') || (cp >= 'a' && cp <= 'z') do return true
	if cp < 0x80 do return false
	if cp >= 0xC0 && cp <= 0x024F && cp != 0xD7 && cp != 0xF7 do return true
	if cp >= 0x0370 && cp <= 0x1FFF do return true
	if cp >= 0x2C00 && cp <= 0x2DFF do return true
	if cp >= 0x3040 && cp <= 0x9FFF do return true
	if cp >= 0xAC00 && cp <= 0xD7AF do return true
	if cp >= 0xF900 && cp <= 0xFAFF do return true
	if cp >= 0x10000 do return true
	return false
}

@(private = "file")
is_bpe_digit :: #force_inline proc "contextless" (cp: rune) -> bool {
	return cp >= '0' && cp <= '9'
}

@(private = "file")
is_bpe_ws :: #force_inline proc "contextless" (cp: rune) -> bool {
	return cp == ' ' || cp == '\t' || cp == '\n' || cp == '\r' || cp == 0x0B || cp == 0x0C ||
	       cp == 0xA0 || cp == 0x2000 || cp == 0x2001 || cp == 0x2002 || cp == 0x200B
}

@(private = "file")
is_bpe_nl :: #force_inline proc "contextless" (cp: rune) -> bool {
	return cp == '\n' || cp == '\r'
}

@(private = "file")
match_bpe_contraction :: proc "contextless" (s: string) -> int {
	if len(s) == 0 do return 0
	r0, w0 := utf8.decode_rune_in_string(s)
	if r0 != '\'' && r0 != 0x2019 do return 0
	rest := s[w0:]
	if len(rest) == 0 do return 0
	c0 := rest[0]
	if c0 >= 'A' && c0 <= 'Z' do c0 += 32
	if len(rest) >= 2 {
		c1 := rest[1]
		if c1 >= 'A' && c1 <= 'Z' do c1 += 32
		is_2 := (c0 == 'l' && c1 == 'l') || (c0 == 'r' && c1 == 'e') || (c0 == 'v' && c1 == 'e')
		if is_2 {
			if len(rest) == 2 do return w0 + 2
			r_next, _ := utf8.decode_rune_in_string(rest[2:])
			if !is_bpe_letter(r_next) do return w0 + 2
		}
	}
	if c0 == 's' || c0 == 't' || c0 == 'm' || c0 == 'd' {
		if len(rest) == 1 do return w0 + 1
		r_next, _ := utf8.decode_rune_in_string(rest[1:])
		if !is_bpe_letter(r_next) do return w0 + 1
	}
	return 0
}

// Single-step GPT-2/Qwen3 pre-tokenizer matching qwentts.cpp/src/bpe.h (incl. single-digit \p{N}).
@(private = "file")
next_qwen_pretoken :: proc "contextless" (s: string, pos: ^int) -> string {
	start := pos^
	if start >= len(s) do return ""
	rem := s[start:]
	if cl := match_bpe_contraction(rem); cl > 0 {
		pos^ = start + cl
		return rem[:cl]
	}
	cp, adv := utf8.decode_rune_in_string(rem)
	if adv <= 0 do adv = 1

	// Rule 2: letters or non-ws/non-nl/non-digit prefix + letters
	if is_bpe_letter(cp) {
		end := adv
		for end < len(rem) {
			cp2, a2 := utf8.decode_rune_in_string(rem[end:])
			if !is_bpe_letter(cp2) do break
			end += a2
		}
		pos^ = start + end
		return rem[:end]
	}
	if !is_bpe_nl(cp) && !is_bpe_letter(cp) && !is_bpe_digit(cp) && !is_bpe_ws(cp) && adv < len(rem) {
		cp2, a2 := utf8.decode_rune_in_string(rem[adv:])
		if is_bpe_letter(cp2) {
			end := adv + a2
			for end < len(rem) {
				cp3, a3 := utf8.decode_rune_in_string(rem[end:])
				if !is_bpe_letter(cp3) do break
				end += a3
			}
			pos^ = start + end
			return rem[:end]
		}
	}
	// Rule 3: single digit (\p{N})
	if is_bpe_digit(cp) {
		pos^ = start + adv
		return rem[:adv]
	}
	// Rule 5: newlines
	if is_bpe_nl(cp) {
		end := adv
		for end < len(rem) && (rem[end] == '\n' || rem[end] == '\r') do end += 1
		pos^ = start + end
		return rem[:end]
	}
	// Rule 6: whitespace
	if is_bpe_ws(cp) {
		ws_end := adv
		for ws_end < len(rem) {
			cp2, a2 := utf8.decode_rune_in_string(rem[ws_end:])
			if !is_bpe_ws(cp2) || is_bpe_nl(cp2) do break
			ws_end += a2
		}
		followed_by_non_ws := false
		if ws_end < len(rem) {
			cp_f, _ := utf8.decode_rune_in_string(rem[ws_end:])
			followed_by_non_ws = !is_bpe_ws(cp_f) && !is_bpe_nl(cp_f)
		}
		if followed_by_non_ws && ws_end > 1 {
			pos^ = start + ws_end - 1
			return rem[:ws_end - 1]
		}
		if adv < len(rem) {
			cp2, a2 := utf8.decode_rune_in_string(rem[adv:])
			if is_bpe_letter(cp2) {
				end := adv + a2
				for end < len(rem) {
					cp3, a3 := utf8.decode_rune_in_string(rem[end:])
					if !is_bpe_letter(cp3) do break
					end += a3
				}
				pos^ = start + end
				return rem[:end]
			}
			if is_bpe_digit(cp2) {
				pos^ = start + adv
				return rem[:adv]
			}
			if !is_bpe_ws(cp2) && !is_bpe_nl(cp2) {
				end := adv
				for end < len(rem) {
					cp3, a3 := utf8.decode_rune_in_string(rem[end:])
					if is_bpe_ws(cp3) || is_bpe_letter(cp3) || is_bpe_digit(cp3) do break
					end += a3
				}
				for end < len(rem) && (rem[end] == '\n' || rem[end] == '\r') do end += 1
				pos^ = start + end
				return rem[:end]
			}
		}
		end := ws_end
		for end < len(rem) {
			cp2, a2 := utf8.decode_rune_in_string(rem[end:])
			if !is_bpe_ws(cp2) do break
			end += a2
		}
		pos^ = start + end
		return rem[:end]
	}
	// Rule 4: punctuation/symbols + trailing newlines
	end := adv
	for end < len(rem) {
		cp2, a2 := utf8.decode_rune_in_string(rem[end:])
		if is_bpe_ws(cp2) || is_bpe_letter(cp2) || is_bpe_digit(cp2) || is_bpe_nl(cp2) do break
		end += a2
	}
	for end < len(rem) && (rem[end] == '\n' || rem[end] == '\r') do end += 1
	pos^ = start + end
	return rem[:end]
}

@(private = "file")
encode_pretoken :: proc(t: ^Qwen_Tokenizer, piece: string, s: ^Qwen_Bpe_Scratch, max_out: int) {
	if len(s.ids) >= max_out do return
	clear(&s.bl_buf)
	for i := 0; i < len(piece); i += 1 {
		b := piece[i]
		ln := int(t.byte_utf8_len[b])
		append(&s.bl_buf, ..t.byte_utf8_buf[b][:ln])
	}
	clear(&s.sym_ids)
	i := 0
	for i < len(s.bl_buf) {
		_, w := utf8.decode_rune_in_bytes(s.bl_buf[i:])
		if w <= 0 do w = 1
		if sym_id, ok := vocab_lookup(t, s.bl_buf[i : i + w]); ok {
			append(&s.sym_ids, sym_id)
		}
		i += w
	}
	for len(s.sym_ids) >= 2 {
		best_rank := max(u32)
		best_idx := -1
		best_merged := i32(0)
		for idx := 0; idx + 1 < len(s.sym_ids); idx += 1 {
			if rank, merged, ok := merge_lookup(t, s.sym_ids[idx], s.sym_ids[idx + 1]); ok {
				if rank < best_rank {
					best_rank = rank
					best_idx = idx
					best_merged = merged
				}
			}
		}
		if best_idx < 0 do break
		s.sym_ids[best_idx] = best_merged
		ordered_remove(&s.sym_ids, best_idx + 1)
	}
	for sym in s.sym_ids {
		if len(s.ids) >= max_out do break
		append(&s.ids, sym)
	}
}

qwen_bpe_encode :: proc(t: ^Qwen_Tokenizer, text: string, s: ^Qwen_Bpe_Scratch, max_out := 2048) -> []i32 {
	clear(&s.ids)
	pos := 0
	for pos < len(text) && len(s.ids) < max_out {
		hit_idx := -1
		for ae, ai in t.specials_list {
			if len(ae.text) > 0 && strings.has_prefix(text[pos:], ae.text) {
				hit_idx = ai
				break
			}
		}
		if hit_idx >= 0 {
			ae := t.specials_list[hit_idx]
			append(&s.ids, ae.id)
			pos += len(ae.text)
			continue
		}
		end := len(text)
		for ae in t.specials_list {
			if len(ae.text) == 0 do continue
			if j := strings.index(text[pos:end], ae.text); j >= 0 {
				end = pos + j
			}
		}
		seg := text[pos:end]
		sp := 0
		for sp < len(seg) && len(s.ids) < max_out {
			piece := next_qwen_pretoken(seg, &sp)
			if len(piece) == 0 do break
			encode_pretoken(t, piece, s, max_out)
		}
		pos = end
	}
	return s.ids[:]
}

qwen_bpe_decode :: proc(t: ^Qwen_Tokenizer, ids: []i32, out: ^[dynamic]u8) {
	clear(out)
	for id in ids {
		if id < 0 || int(id) >= t.vocab_count do continue
		// Emit specials verbatim
		is_spec := false
		for se in t.specials_list {
			if se.id == id {
				append(out, ..transmute([]u8)se.text)
				is_spec = true
				break
			}
		}
		if is_spec do continue
		off := int(t.vocab_offs[id])
		ln := int(t.vocab_lens[id])
		raw := string(t.vocab_blob[off : off + ln])
		i := 0
		for i < len(raw) {
			r, w := utf8.decode_rune_in_string(raw[i:])
			if w <= 0 do w = 1
			if int(r) < len(t.cp_to_byte) && t.cp_to_byte[r] >= 0 {
				append(out, u8(t.cp_to_byte[r]))
			} else {
				append(out, ..transmute([]u8)raw[i : i + w])
			}
			i += w
		}
	}
}

// Reads and dequantizes selected Q8_0 rows from a GGUF matrix [cols, vocab] via OVERLAPPED ReadFile.
// Keeps the 330.6 MB talker.text_embd.weight table completely off VRAM.
gguf_read_q8_0_rows_f32 :: proc(
	r: ^File_Reader,
	tensor_file_off: u64,
	cols: int,
	vocab: int,
	ids: []i32,
	dst_f32: []f32,
) -> Audio_Error {
	if (cols % 32) != 0 do return .Invalid_Arg
	if len(dst_f32) < len(ids) * cols do return .Invalid_Arg
	nb := cols / 32
	row_bytes := u64(nb) * 34
	row_buf := make([]u8, int(row_bytes), context.temp_allocator)
	for id, ri in ids {
		if id < 0 || int(id) >= vocab do return .Invalid_Arg
		if err := file_read_at_raw(r.handle, r.event, tensor_file_off + u64(id) * row_bytes, raw_data(row_buf), row_bytes); err != .None {
			return err
		}
		out := dst_f32[ri * cols : (ri + 1) * cols]
		for b in 0 ..< nb {
			boff := b * 34
			d := f16_to_f32(load_u16_le(row_buf, boff))
			for j in 0 ..< 32 {
				out[b * 32 + j] = d * f32(i8(row_buf[boff + 2 + j]))
			}
		}
	}
	return .None
}

// Assembled ICL dual-track prompt ready for Talker prefill.
Qwen_ICL_Prompt :: struct {
	input_embed:          []f32, // [t_ctx * 1024]
	t_ctx:                int,
	trailing_text_hidden: []f32, // [t_trailing * 1024]
	t_trailing:           int,
	tts_pad_embed:        []f32, // [1024]
	n_ref_text:           int,
	n_target_text:        int,
	ref_frames:           int,
}

qwen_icl_prompt_destroy :: proc(p: ^Qwen_ICL_Prompt) {
	if len(p.input_embed) > 0 do delete(p.input_embed)
	if len(p.trailing_text_hidden) > 0 do delete(p.trailing_text_hidden)
	if len(p.tts_pad_embed) > 0 do delete(p.tts_pad_embed)
	p^ = {}
}

// Callback signatures so prompt builder works identically with GPU or CPU projection paths.
Text_Proj_Proc :: proc(ud: rawptr, text_ids: []i32, out_f32: []f32) -> Audio_Error
Codec_Emb_Proc :: proc(ud: rawptr, table_idx: int, id: i32, out_f32: []f32) -> Audio_Error

// Exact Qwen3-TTS Base ICL dual-track prompt builder mirroring qwentts.cpp/src/prompt-builder.h.
// Fails closed if t_ctx > max_ctx (1280) or if speaker_dim != 1024.
qwen_build_icl_prompt :: proc(
	tok: ^Qwen_Tokenizer,
	target_text: string,
	voice: ^Voice_Asset,
	ud: rawptr,
	proj_text: Text_Proj_Proc,
	get_codec_emb: Codec_Emb_Proc,
	max_ctx := QWEN_MAX_CTX,
) -> (out: Qwen_ICL_Prompt, err: Audio_Error) {
	if tok == nil || voice == nil || voice.engine != .Qwen_QWNV || voice.speaker_dim != QWEN_HIDDEN {
		return {}, .Invalid_Arg
	}
	ref_text := voice_transcript(voice)
	ref_T := voice.frames
	if len(strings.trim_space(ref_text)) == 0 || len(strings.trim_space(target_text)) == 0 || ref_T <= 0 {
		return {}, .Invalid_Arg
	}

	scr: Qwen_Bpe_Scratch
	qwen_bpe_scratch_init(&scr, 1024, context.temp_allocator)

	// Wrap both target and ref texts in chat template and slice [3 : len - 5].
	tgt_wrap := strings.concatenate({"<|im_start|>assistant\n", target_text, "<|im_end|>\n<|im_start|>assistant\n"}, context.temp_allocator)
	tgt_raw := qwen_bpe_encode(tok, tgt_wrap, &scr, 2048)
	if len(tgt_raw) < 9 do return {}, .Invalid_Arg
	tgt_ids := make([]i32, len(tgt_raw), context.temp_allocator)
	copy(tgt_ids, tgt_raw)
	n_tgt := len(tgt_ids) - 8

	ref_wrap := strings.concatenate({"<|im_start|>assistant\n", ref_text, "<|im_end|>\n<|im_start|>assistant\n"}, context.temp_allocator)
	ref_raw := qwen_bpe_encode(tok, ref_wrap, &scr, 2048)
	if len(ref_raw) < 9 do return {}, .Invalid_Arg
	ref_ids := make([]i32, len(ref_raw), context.temp_allocator)
	copy(ref_ids, ref_raw)
	n_ref := len(ref_ids) - 8

	// ICL geometry (exact match to prompt-builder.h lines 569-578):
	//   role (3) + codec_left (6: think, tbos, en, teos, speaker_emb, pad) + T_icl (1 + ref_T)
	t_icl := 1 + ref_T
	text_lens_icl := n_ref + n_tgt + 1
	t_ctx := 3 + 6 + t_icl
	if t_ctx > max_ctx do return {}, .Invalid_Arg

	out.t_ctx = t_ctx
	out.n_ref_text = n_ref
	out.n_target_text = n_tgt
	out.ref_frames = ref_T
	out.input_embed = make([]f32, t_ctx * QWEN_HIDDEN)
	out.tts_pad_embed = make([]f32, QWEN_HIDDEN)
	defer if err != .None do qwen_icl_prompt_destroy(&out)

	// Project special text tokens [tts_bos, tts_eos, tts_pad] in one call
	sp_ids := [3]i32{tok.specials.tts_bos_id, tok.specials.tts_eos_id, tok.specials.tts_pad_id}
	sp_emb := make([]f32, 3 * QWEN_HIDDEN, context.temp_allocator)
	if err = proj_text(ud, sp_ids[:], sp_emb); err != .None do return out, err
	tts_bos_e := sp_emb[0 : QWEN_HIDDEN]
	tts_eos_e := sp_emb[QWEN_HIDDEN : 2 * QWEN_HIDDEN]
	tts_pad_e := sp_emb[2 * QWEN_HIDDEN : 3 * QWEN_HIDDEN]
	copy(out.tts_pad_embed, tts_pad_e)

	// Codec specials
	codec_pad_e := make([]f32, QWEN_HIDDEN, context.temp_allocator)
	codec_bos_e := make([]f32, QWEN_HIDDEN, context.temp_allocator)
	if err = get_codec_emb(ud, 0, tok.specials.codec_pad_id, codec_pad_e); err != .None do return out, err
	if err = get_codec_emb(ud, 0, tok.specials.codec_bos_id, codec_bos_e); err != .None do return out, err

	// Rows 0..2: role = text_proj(tgt_ids[0:3])
	if err = proj_text(ud, tgt_ids[0:3], out.input_embed[0 : 3 * QWEN_HIDDEN]); err != .None do return out, err

	// Rows 3..8: codec_left (6 rows)
	codec_left := [6]i32{
		tok.specials.codec_think_id,
		tok.specials.codec_tbos_id,
		tok.specials.lang_en_id,
		tok.specials.codec_teos_id,
		-2, // sentinel: direct copy of voice speaker embedding
		tok.specials.codec_pad_id,
	}
	spk := voice_speaker_f32(voice)
	ce_tmp := make([]f32, QWEN_HIDDEN, context.temp_allocator)
	for i in 0 ..< 6 {
		dst := out.input_embed[(3 + i) * QWEN_HIDDEN : (4 + i) * QWEN_HIDDEN]
		tvec := tts_bos_e if i == 5 else tts_pad_e
		copy(dst, tvec)
		if codec_left[i] == -2 {
			for d in 0 ..< QWEN_HIDDEN do dst[d] += spk[d]
		} else {
			if err = get_codec_emb(ud, 0, codec_left[i], ce_tmp); err != .None do return out, err
			for d in 0 ..< QWEN_HIDDEN do dst[d] += ce_tmp[d]
		}
	}

	// Build text_stream [text_lens_icl, 1024] = text_proj([ref_body ; tgt_body]) ++ [tts_eos]
	body_ids := make([]i32, n_ref + n_tgt, context.temp_allocator)
	copy(body_ids[0:n_ref], ref_ids[3 : 3 + n_ref])
	copy(body_ids[n_ref : n_ref + n_tgt], tgt_ids[3 : 3 + n_tgt])
	text_stream := make([]f32, text_lens_icl * QWEN_HIDDEN, context.temp_allocator)
	if err = proj_text(ud, body_ids, text_stream[:(n_ref + n_tgt) * QWEN_HIDDEN]); err != .None do return out, err
	copy(text_stream[(text_lens_icl - 1) * QWEN_HIDDEN : text_lens_icl * QWEN_HIDDEN], tts_eos_e)

	// Align text_stream to t_icl; leftovers go into trailing_text_hidden
	base_row := 9
	if text_lens_icl >= t_icl {
		copy(out.input_embed[base_row * QWEN_HIDDEN : (base_row + t_icl) * QWEN_HIDDEN], text_stream[:t_icl * QWEN_HIDDEN])
		tr_n := text_lens_icl - t_icl
		if tr_n > 0 {
			out.t_trailing = tr_n
			out.trailing_text_hidden = make([]f32, tr_n * QWEN_HIDDEN)
			copy(out.trailing_text_hidden, text_stream[t_icl * QWEN_HIDDEN : text_lens_icl * QWEN_HIDDEN])
		} else {
			out.t_trailing = 1
			out.trailing_text_hidden = make([]f32, QWEN_HIDDEN)
			copy(out.trailing_text_hidden, tts_pad_e)
		}
	} else {
		copy(out.input_embed[base_row * QWEN_HIDDEN : (base_row + text_lens_icl) * QWEN_HIDDEN], text_stream[:text_lens_icl * QWEN_HIDDEN])
		for i in text_lens_icl ..< t_icl {
			copy(out.input_embed[(base_row + i) * QWEN_HIDDEN : (base_row + i + 1) * QWEN_HIDDEN], tts_pad_e)
		}
		out.t_trailing = 1
		out.trailing_text_hidden = make([]f32, QWEN_HIDDEN)
		copy(out.trailing_text_hidden, tts_pad_e)
	}

	// Add codec_stream onto rows [9 .. 9 + t_icl): row 0 = codec_bos, rows 1..ref_T = sum of 16 books
	r0 := out.input_embed[base_row * QWEN_HIDDEN : (base_row + 1) * QWEN_HIDDEN]
	for d in 0 ..< QWEN_HIDDEN do r0[d] += codec_bos_e[d]

	ref_codes := make([]i32, ref_T * NUM_CODEBOOKS, context.temp_allocator)
	_ = voice_to_canonical_frame_major(voice, ref_codes, ref_T)
	for f in 0 ..< ref_T {
		dst := out.input_embed[(base_row + 1 + f) * QWEN_HIDDEN : (base_row + 2 + f) * QWEN_HIDDEN]
		for k in 0 ..< NUM_CODEBOOKS {
			cid := ref_codes[f * NUM_CODEBOOKS + k]
			if err = get_codec_emb(ud, k, cid, ce_tmp); err != .None do return out, err
			for d in 0 ..< QWEN_HIDDEN do dst[d] += ce_tmp[d]
		}
	}

	return out, .None
}
