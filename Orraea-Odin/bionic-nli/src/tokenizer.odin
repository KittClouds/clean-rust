package bionic_nli

import "core:mem"
import "core:strings"
import "core:unicode"
import "core:unicode/utf8"

// Self-contained pure-Odin flat-arena GPT-2 ByteLevel BPE tokenizer loaded from UBRT01 TOK section.
// Matches tasksource/UltraBERT-150M-nli:
//   - ignore_merges = false
//   - GPT-2 regex: (?:'s|'t|'re|'ve|'m|'ll|'d)| ?\p{L}+| ?\p{N}+| ?[^\s\p{L}\p{N}]+|\s+(?!\S)|\s+
//   - AddedTokens (17 entries, incl. <|endoftext|>=0, <|sep|>=15, <|mask|>=16 lstrip=true)
//   - Pair template: [<|endoftext|>(0)] + A + [<|sep|>(15)] + B (NO trailing <|sep|>!)

Tok_Vocab_Slot :: struct {
	hash: u64,
	off:  u32,
	len:  u16,
	id:   i32,
}

Tok_Merge_Slot :: struct {
	key:       u64,
	rank:      u32, // 1-based (0 = empty)
	merged_id: u32,
}

Tok_Added_Entry :: struct {
	text:   string,
	id:     i32,
	lstrip: bool,
	rstrip: bool,
}

Nli_Tokenizer :: struct {
	allocator:     mem.Allocator,
	vocab_blob:    []u8,
	added_blob:    []u8,
	vocab_table:   []Tok_Vocab_Slot,
	vocab_mask:    u64,
	merge_table:   []Tok_Merge_Slot,
	merge_mask:    u64,
	added:         []Tok_Added_Entry,
	vocab_count:   int,
	merge_count:   int,
	added_count:   int,
	byte_utf8_len: [256]u8,
	byte_utf8_buf: [256][2]u8,
}

Tok_Scratch :: struct {
	bl_buf:  [dynamic]u8,
	sym_ids: [dynamic]i32,
	a_ids:   [dynamic]i32,
	b_ids:   [dynamic]i32,
}

tok_scratch_init :: proc(s: ^Tok_Scratch, allocator := context.allocator) {
	s.bl_buf = make([dynamic]u8, 0, 1024, allocator)
	s.sym_ids = make([dynamic]i32, 0, 256, allocator)
	s.a_ids = make([dynamic]i32, 0, NLI_MAX_POSITIONS, allocator)
	s.b_ids = make([dynamic]i32, 0, NLI_MAX_POSITIONS, allocator)
}

tok_scratch_destroy :: proc(s: ^Tok_Scratch) {
	delete(s.bl_buf)
	delete(s.sym_ids)
	delete(s.a_ids)
	delete(s.b_ids)
	s^ = {}
}

@(private = "file")
t_fnv1a :: #force_inline proc "contextless" (b: []u8) -> u64 {
	h := u64(0xcbf2_9ce4_8422_2325)
	for x in b { h ~= u64(x); h *= 0x100_0000_01b3 }
	return h == 0 ? 1 : h
}

@(private = "file")
t_mix64 :: #force_inline proc "contextless" (x: u64) -> u64 {
	z := x + 0x9e37_79b9_7f4a_7c15
	z = (z ~ (z >> 30)) * 0xbf58_476d_1ce4_e5b9
	z = (z ~ (z >> 27)) * 0x94d0_49bb_1331_11eb
	return z ~ (z >> 31)
}

@(private = "file")
init_byte_lut :: proc(t: ^Nli_Tokenizer) {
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
	}
}

nli_tokenizer_init :: proc(t: ^Nli_Tokenizer, raw: []u8, allocator := context.allocator) -> bool {
	if len(raw) < size_of(Tok_Section_Header) do return false
	hdr := (^Tok_Section_Header)(raw_data(raw))^
	vc := int(hdr.vocab_count); mc := int(hdr.merge_count); ac := int(hdr.added_count)
	vb := int(hdr.vocab_blob_bytes); ab := int(hdr.added_blob_bytes)
	pos := size_of(Tok_Section_Header)
	needed := pos + vc * 4 + vc * 2 + vb + mc * size_of(Tok_Merge_Record) + ac * size_of(Tok_Added_Record) + ab
	if len(raw) != needed do return false

	v_offs := ([^]u32)(&raw[pos])[:vc]; pos += vc * 4
	v_lens := ([^]u16)(&raw[pos])[:vc]; pos += vc * 2
	v_src  := raw[pos : pos + vb]; pos += vb
	m_recs := ([^]Tok_Merge_Record)(&raw[pos])[:mc]; pos += mc * size_of(Tok_Merge_Record)
	a_recs := ([^]Tok_Added_Record)(&raw[pos])[:ac]; pos += ac * size_of(Tok_Added_Record)
	a_src  := raw[pos : pos + ab]

	t^ = Nli_Tokenizer{allocator = allocator, vocab_count = vc, merge_count = mc, added_count = ac}
	init_byte_lut(t)

	t.vocab_blob = make([]u8, vb, allocator); copy(t.vocab_blob, v_src)
	t.added_blob = make([]u8, ab, allocator); copy(t.added_blob, a_src)

	vcap := 1; for vcap < vc * 2 do vcap <<= 1
	t.vocab_table = make([]Tok_Vocab_Slot, vcap, allocator)
	t.vocab_mask = u64(vcap - 1)
	for id in 0 ..< vc {
		off := int(v_offs[id]); ln := int(v_lens[id])
		h := t_fnv1a(t.vocab_blob[off : off + ln])
		slot := h & t.vocab_mask
		for t.vocab_table[slot].hash != 0 do slot = (slot + 1) & t.vocab_mask
		t.vocab_table[slot] = Tok_Vocab_Slot{hash = h, off = u32(off), len = u16(ln), id = i32(id)}
	}

	mcap := 1; for mcap < max(mc, 1) * 2 do mcap <<= 1
	t.merge_table = make([]Tok_Merge_Slot, mcap, allocator)
	t.merge_mask = u64(mcap - 1)
	for i in 0 ..< mc {
		r := m_recs[i]
		key := (u64(r.left_id) << 32) | u64(r.right_id)
		slot := t_mix64(key) & t.merge_mask
		for t.merge_table[slot].rank != 0 do slot = (slot + 1) & t.merge_mask
		t.merge_table[slot] = Tok_Merge_Slot{key = key, rank = u32(i + 1), merged_id = r.merged_id}
	}

	t.added = make([]Tok_Added_Entry, ac, allocator)
	for i in 0 ..< ac {
		r := a_recs[i]
		t.added[i] = Tok_Added_Entry{
			text   = string(t.added_blob[int(r.str_off) : int(r.str_off) + int(r.str_len)]),
			id     = i32(r.id),
			lstrip = (r.flags & 1) != 0,
			rstrip = (r.flags & 2) != 0,
		}
	}
	// Longest added token first
	for i := 0; i < ac; i += 1 {
		for j := i + 1; j < ac; j += 1 {
			if len(t.added[j].text) > len(t.added[i].text) {
				t.added[i], t.added[j] = t.added[j], t.added[i]
			}
		}
	}
	return true
}

nli_tokenizer_destroy :: proc(t: ^Nli_Tokenizer) {
	a := t.allocator
	if len(t.vocab_blob) > 0  do delete(t.vocab_blob, a)
	if len(t.added_blob) > 0  do delete(t.added_blob, a)
	if len(t.vocab_table) > 0 do delete(t.vocab_table, a)
	if len(t.merge_table) > 0 do delete(t.merge_table, a)
	if len(t.added) > 0       do delete(t.added, a)
	t^ = {}
}

@(private = "file")
t_vocab_lookup :: #force_inline proc "contextless" (t: ^Nli_Tokenizer, bytes: []u8) -> (i32, bool) {
	#no_bounds_check {
		h := t_fnv1a(bytes)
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
t_merge_lookup :: #force_inline proc "contextless" (t: ^Nli_Tokenizer, a, b: i32) -> (rank: u32, merged: i32, ok: bool) {
	#no_bounds_check {
		key := (u64(u32(a)) << 32) | u64(u32(b))
		slot := t_mix64(key) & t.merge_mask
		for {
			e := t.merge_table[slot]
			if e.rank == 0 do return 0, -1, false
			if e.key == key do return e.rank, i32(e.merged_id), true
			slot = (slot + 1) & t.merge_mask
		}
	}
}

// Exact GPT-2 regex contraction matcher (lowercase per GPT-2 ByteLevel regex)
@(private = "file")
match_gpt2_contraction :: #force_inline proc "contextless" (s: string) -> int {
	if len(s) < 2 || s[0] != '\'' do return 0
	c1 := s[1]
	if c1 == 's' || c1 == 't' || c1 == 'm' || c1 == 'd' do return 2
	if len(s) >= 3 {
		c2 := s[2]
		if (c1 == 'r' && c2 == 'e') || (c1 == 'v' && c2 == 'e') || (c1 == 'l' && c2 == 'l') do return 3
	}
	return 0
}

// Exact GPT-2 ByteLevel pre-tokenizer regex:
// 's|'t|'re|'ve|'m|'ll|'d| ?\p{L}+| ?\p{N}+| ?[^\s\p{L}\p{N}]+|\s+(?!\S)|\s+
@(private = "file")
next_gpt2_piece :: proc(s: string, pos: ^int) -> string {
	start := pos^
	if start >= len(s) do return ""
	rem := s[start:]

	if cl := match_gpt2_contraction(rem); cl > 0 {
		pos^ = start + cl
		return rem[:cl]
	}

	r0, w0 := utf8.decode_rune_in_string(rem)
	//  ?\p{L}+
	if unicode.is_letter(r0) {
		end := w0
		for end < len(rem) {
			r, w := utf8.decode_rune_in_string(rem[end:])
			if !unicode.is_letter(r) do break
			end += w
		}
		pos^ = start + end; return rem[:end]
	}
	if r0 == ' ' && w0 < len(rem) {
		r1, w1 := utf8.decode_rune_in_string(rem[w0:])
		if unicode.is_letter(r1) {
			end := w0 + w1
			for end < len(rem) {
				r, w := utf8.decode_rune_in_string(rem[end:])
				if !unicode.is_letter(r) do break
				end += w
			}
			pos^ = start + end; return rem[:end]
		}
		if unicode.is_number(r1) {
			end := w0 + w1
			for end < len(rem) {
				r, w := utf8.decode_rune_in_string(rem[end:])
				if !unicode.is_number(r) do break
				end += w
			}
			pos^ = start + end; return rem[:end]
		}
		if !unicode.is_white_space(r1) {
			end := w0 + w1
			for end < len(rem) {
				r, w := utf8.decode_rune_in_string(rem[end:])
				if unicode.is_white_space(r) || unicode.is_letter(r) || unicode.is_number(r) do break
				end += w
			}
			pos^ = start + end; return rem[:end]
		}
	}
	// \p{N}+
	if unicode.is_number(r0) {
		end := w0
		for end < len(rem) {
			r, w := utf8.decode_rune_in_string(rem[end:])
			if !unicode.is_number(r) do break
			end += w
		}
		pos^ = start + end; return rem[:end]
	}
	// [^\s\p{L}\p{N}]+
	if !unicode.is_white_space(r0) {
		end := w0
		for end < len(rem) {
			r, w := utf8.decode_rune_in_string(rem[end:])
			if unicode.is_white_space(r) || unicode.is_letter(r) || unicode.is_number(r) do break
			end += w
		}
		pos^ = start + end; return rem[:end]
	}
	// \s+(?!\S) | \s+
	ws_end := w0
	last_ws_start := 0
	for ws_end < len(rem) {
		r, w := utf8.decode_rune_in_string(rem[ws_end:])
		if !unicode.is_white_space(r) do break
		last_ws_start = ws_end
		ws_end += w
	}
	if ws_end < len(rem) && last_ws_start > 0 {
		pos^ = start + last_ws_start
		return rem[:last_ws_start]
	}
	pos^ = start + ws_end
	return rem[:ws_end]
}

@(private = "file")
encode_piece_bpe :: proc(t: ^Nli_Tokenizer, piece: string, s: ^Tok_Scratch, out: ^[dynamic]i32) {
	clear(&s.bl_buf)
	for i := 0; i < len(piece); i += 1 {
		b := piece[i]
		ln := int(t.byte_utf8_len[b])
		append(&s.bl_buf, ..t.byte_utf8_buf[b][:ln])
	}
	// ignore_merges = false -> always split into single-rune ByteLevel symbols & merge!
	clear(&s.sym_ids)
	i := 0
	for i < len(s.bl_buf) {
		_, w := utf8.decode_rune_in_bytes(s.bl_buf[i:])
		if w <= 0 do w = 1
		if sid, ok := t_vocab_lookup(t, s.bl_buf[i : i + w]); ok {
			append(&s.sym_ids, sid)
		}
		i += w
	}
	for len(s.sym_ids) >= 2 {
		best_rank := max(u32)
		best_idx := -1
		best_mid := i32(0)
		for idx := 0; idx + 1 < len(s.sym_ids); idx += 1 {
			if rk, mid, ok := t_merge_lookup(t, s.sym_ids[idx], s.sym_ids[idx + 1]); ok && rk < best_rank {
				best_rank = rk; best_idx = idx; best_mid = mid
			}
		}
		if best_idx < 0 do break
		s.sym_ids[best_idx] = best_mid
		ordered_remove(&s.sym_ids, best_idx + 1)
	}
	append(out, ..s.sym_ids[:])
}

@(private = "file")
encode_plain :: proc(t: ^Nli_Tokenizer, seg: string, s: ^Tok_Scratch, out: ^[dynamic]i32) {
	pos := 0
	for pos < len(seg) {
		piece := next_gpt2_piece(seg, &pos)
		if len(piece) == 0 do break
		encode_piece_bpe(t, piece, s, out)
	}
}

@(private = "file")
encode_raw :: proc(t: ^Nli_Tokenizer, text: string, s: ^Tok_Scratch, out: ^[dynamic]i32) {
	clear(out)
	if len(text) == 0 do return
	pos := 0
	if strings.index_byte(text, '<') < 0 {
		encode_plain(t, text, s, out)
		return
	}
	for pos < len(text) {
		best_pos := len(text)
		best_idx := -1
		for a, ai in t.added {
			if len(a.text) == 0 do continue
			rel := strings.index(text[pos:], a.text)
			if rel >= 0 && pos + rel < best_pos {
				best_pos = pos + rel
				best_idx = ai
			}
		}
		if best_idx < 0 {
			encode_plain(t, text[pos:], s, out)
			break
		}
		a := t.added[best_idx]
		seg_end := best_pos
		if a.lstrip {
			for seg_end > pos {
				r, w := utf8.decode_last_rune_in_string(text[pos:seg_end])
				if !unicode.is_white_space(r) do break
				seg_end -= w
			}
		}
		if seg_end > pos do encode_plain(t, text[pos:seg_end], s, out)
		append(out, a.id)
		pos = best_pos + len(a.text)
		if a.rstrip {
			for pos < len(text) {
				r, w := utf8.decode_rune_in_string(text[pos:])
				if !unicode.is_white_space(r) do break
				pos += w
			}
		}
	}
}

// Encodes (premise, hypothesis) with exact UltraBERT-150M-nli pair template:
//   [<|endoftext|>(0)] + A + [<|sep|>(15)] + B
// Truncates to max_seq_len if needed (preserving CLS + SEP).
nli_encode_pair :: proc(t: ^Nli_Tokenizer, premise, hypothesis: string, s: ^Tok_Scratch, out: ^[dynamic]i32, max_seq_len := NLI_MAX_POSITIONS) {
	clear(out)
	encode_raw(t, premise, s, &s.a_ids)
	encode_raw(t, hypothesis, s, &s.b_ids)
	budget := max(max_seq_len - 2, 0)
	la := len(s.a_ids)
	lb := len(s.b_ids)
	if la + lb > budget {
		// Standard right-truncation matching compile_ubrt01.py (preserve hypothesis when possible, else truncate tail)
		if lb >= budget {
			la = 0; lb = budget
		} else {
			la = budget - lb
		}
	}
	append(out, NLI_CLS_TOKEN_ID)
	append(out, ..s.a_ids[:la])
	append(out, NLI_SEP_TOKEN_ID)
	append(out, ..s.b_ids[:lb])
}
