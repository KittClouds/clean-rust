package bionic_llm

import "core:mem"
import "core:strings"
import "core:unicode"
import "core:unicode/utf8"

// Flat-arena open-addressed ByteLevel BPE tokenizer loaded straight from GGUF metadata.
// Adapted from Orraea-Odin/bionic-jina/src/tokenizer_bpe.odin with full decode support.

Bpe_Vocab_Slot :: struct {
	hash: u64,
	off:  u32,
	len:  u16,
	id:   i32,
}

Bpe_Merge_Slot :: struct {
	key:       u64, // (u64(left_id) << 32) | u64(right_id)
	rank:      u32, // 1-based rank (0 = empty)
	merged_id: u32,
}

Bpe_Added_Entry :: struct {
	text: string,
	id:   i32,
}

Bpe_Tokenizer :: struct {
	allocator:      mem.Allocator,
	vocab_blob:     []u8,
	vocab_offs:     []u32,
	vocab_lens:     []u16,
	vocab_table:    []Bpe_Vocab_Slot,
	vocab_mask:     u64,
	merge_table:    []Bpe_Merge_Slot,
	merge_mask:     u64,
	added:          []Bpe_Added_Entry,
	vocab_count:    int,
	merge_count:    int,
	bos_id:         i32,
	eos_id:         i32,
	add_bos:        bool,
	byte_utf8_len:  [256]u8,
	byte_utf8_buf:  [256][2]u8,
	cp_to_byte:     [512]i16, // GPT-2 byte-level unicode codepoint (0..511) -> raw byte (0..255), or -1
}

Bpe_Scratch :: struct {
	ids:     [dynamic]i32,
	bl_buf:  [dynamic]u8,
	sym_ids: [dynamic]i32,
}

bpe_scratch_init :: proc(s: ^Bpe_Scratch, cap := 4096, allocator := context.allocator) {
	s.ids = make([dynamic]i32, 0, cap, allocator)
	s.bl_buf = make([dynamic]u8, 0, 1024, allocator)
	s.sym_ids = make([dynamic]i32, 0, 256, allocator)
}

bpe_scratch_destroy :: proc(s: ^Bpe_Scratch) {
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
init_byte_level_lut :: proc(t: ^Bpe_Tokenizer) {
	for &v in t.cp_to_byte do v = -1
	extra_cp := rune(256)
	for b in 0 ..< 256 {
		cp: rune
		if (b >= 33 && b <= 126) || (b >= 161 && b <= 172) || (b >= 174 && b <= 255) {
			cp = rune(b)
		} else {
			cp = extra_cp
			extra_cp += 1
		}
		bytes, n := utf8.encode_rune(cp)
		t.byte_utf8_len[b] = u8(n)
		for i in 0 ..< n do t.byte_utf8_buf[b][i] = bytes[i]
		if int(cp) < len(t.cp_to_byte) do t.cp_to_byte[cp] = i16(b)
	}
}

bpe_tokenizer_from_gguf :: proc(m: ^Gguf_Model, allocator := context.allocator) -> (t: Bpe_Tokenizer, ok: bool) {
	vc := len(m.tok_data.tokens)
	if vc == 0 do return {}, false
	t.allocator = allocator
	t.vocab_count = vc
	t.bos_id = m.config.bos_token_id
	t.eos_id = m.config.eos_token_id
	t.add_bos = m.config.add_bos
	init_byte_level_lut(&t)

	total_blob := 0
	for s in m.tok_data.tokens do total_blob += len(s)
	t.vocab_blob = make([]u8, total_blob, allocator)
	t.vocab_offs = make([]u32, vc, allocator)
	t.vocab_lens = make([]u16, vc, allocator)

	v_cap := 1
	for v_cap < vc * 2 do v_cap <<= 1
	t.vocab_table = make([]Bpe_Vocab_Slot, v_cap, allocator)
	t.vocab_mask = u64(v_cap - 1)

	added_list := make([dynamic]Bpe_Added_Entry, 0, 64, context.temp_allocator)
	cur := 0
	for s, id in m.tok_data.tokens {
		ln := min(len(s), 65535)
		t.vocab_offs[id] = u32(cur)
		t.vocab_lens[id] = u16(ln)
		if ln > 0 do copy(t.vocab_blob[cur : cur + ln], s[:ln])
		tok_bytes := t.vocab_blob[cur : cur + ln]
		cur += ln

		// token_type == 3 (CONTROL) or 4 (USER_DEFINED) in GGUF are matched verbatim first
		is_special := id < len(m.tok_data.token_types) && (m.tok_data.token_types[id] == 3 || m.tok_data.token_types[id] == 4)
		if is_special && ln > 0 {
			append(&added_list, Bpe_Added_Entry{text = string(tok_bytes), id = i32(id)})
		} else if ln > 0 {
			h := fnv1a_64(tok_bytes)
			slot := h & t.vocab_mask
			for t.vocab_table[slot].hash != 0 do slot = (slot + 1) & t.vocab_mask
			t.vocab_table[slot] = Bpe_Vocab_Slot{hash = h, off = t.vocab_offs[id], len = u16(ln), id = i32(id)}
		}
	}

	// Build merge table from "left right" strings
	mc := len(m.tok_data.merges)
	m_cap := 1
	for m_cap < max(mc, 1) * 2 do m_cap <<= 1
	t.merge_table = make([]Bpe_Merge_Slot, m_cap, allocator)
	t.merge_mask = u64(m_cap - 1)
	merged_buf := make([dynamic]u8, 0, 256, context.temp_allocator)
	rank_idx: u32 = 0
	for ms in m.tok_data.merges {
		sp := strings.index_byte(ms, ' ')
		if sp <= 0 || sp + 1 >= len(ms) do continue
		left_s := ms[:sp]
		right_s := ms[sp + 1:]
		lid, lok := vocab_lookup(&t, transmute([]u8)left_s)
		rid, rok := vocab_lookup(&t, transmute([]u8)right_s)
		if !lok || !rok do continue
		clear(&merged_buf)
		append(&merged_buf, ..transmute([]u8)left_s)
		append(&merged_buf, ..transmute([]u8)right_s)
		mid, mok := vocab_lookup(&t, merged_buf[:])
		if !mok do continue
		rank_idx += 1
		key := (u64(u32(lid)) << 32) | u64(u32(rid))
		slot := mix64(key) & t.merge_mask
		for t.merge_table[slot].rank != 0 do slot = (slot + 1) & t.merge_mask
		t.merge_table[slot] = Bpe_Merge_Slot{key = key, rank = rank_idx, merged_id = u32(mid)}
	}
	t.merge_count = int(rank_idx)

	// Sort added tokens longest-first
	t.added = make([]Bpe_Added_Entry, len(added_list), allocator)
	copy(t.added, added_list[:])
	for i := 0; i < len(t.added); i += 1 {
		for j := i + 1; j < len(t.added); j += 1 {
			if len(t.added[j].text) > len(t.added[i].text) {
				t.added[i], t.added[j] = t.added[j], t.added[i]
			}
		}
	}
	return t, true
}

bpe_tokenizer_destroy :: proc(t: ^Bpe_Tokenizer) {
	a := t.allocator
	if len(t.vocab_blob) > 0 do delete(t.vocab_blob, a)
	if len(t.vocab_offs) > 0 do delete(t.vocab_offs, a)
	if len(t.vocab_lens) > 0 do delete(t.vocab_lens, a)
	if len(t.vocab_table) > 0 do delete(t.vocab_table, a)
	if len(t.merge_table) > 0 do delete(t.merge_table, a)
	if len(t.added) > 0 do delete(t.added, a)
	t^ = {}
}

@(private = "file")
vocab_lookup :: #force_inline proc "contextless" (t: ^Bpe_Tokenizer, bytes: []u8) -> (i32, bool) {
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
merge_lookup :: #force_inline proc "contextless" (t: ^Bpe_Tokenizer, a, b: i32) -> (rank: u32, merged: i32, ok: bool) {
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

@(private = "file")
match_contraction :: #force_inline proc "contextless" (s: string) -> int {
	if len(s) < 2 || s[0] != '\'' do return 0
	c1 := s[1] | 0x20
	if c1 == 's' || c1 == 't' || c1 == 'm' || c1 == 'd' do return 2
	if len(s) >= 3 {
		c2 := s[2] | 0x20
		if (c1 == 'r' && c2 == 'e') || (c1 == 'v' && c2 == 'e') || (c1 == 'l' && c2 == 'l') do return 3
	}
	return 0
}

@(private = "file")
next_pretoken :: proc(s: string, pos: ^int) -> string {
	start := pos^
	if start >= len(s) do return ""
	rem := s[start:]
	if cl := match_contraction(rem); cl > 0 {
		pos^ = start + cl
		return rem[:cl]
	}
	r0, w0 := utf8.decode_rune_in_string(rem)
	if unicode.is_letter(r0) {
		end := w0
		for end < len(rem) {
			r, w := utf8.decode_rune_in_string(rem[end:])
			if !unicode.is_letter(r) do break
			end += w
		}
		pos^ = start + end
		return rem[:end]
	}
	if r0 != '\r' && r0 != '\n' && !unicode.is_number(r0) && w0 < len(rem) {
		r1, w1 := utf8.decode_rune_in_string(rem[w0:])
		if unicode.is_letter(r1) {
			end := w0 + w1
			for end < len(rem) {
				r, w := utf8.decode_rune_in_string(rem[end:])
				if !unicode.is_letter(r) do break
				end += w
			}
			pos^ = start + end
			return rem[:end]
		}
	}
	if unicode.is_number(r0) {
		end := w0
		cnt := 1
		for cnt < 3 && end < len(rem) {
			r, w := utf8.decode_rune_in_string(rem[end:])
			if !unicode.is_number(r) do break
			end += w
			cnt += 1
		}
		pos^ = start + end
		return rem[:end]
	}
	check_punct := false
	p_off := 0
	if r0 == ' ' && w0 < len(rem) {
		r1, _ := utf8.decode_rune_in_string(rem[w0:])
		if !unicode.is_white_space(r1) && !unicode.is_letter(r1) && !unicode.is_number(r1) {
			check_punct = true
			p_off = w0
		}
	} else if !unicode.is_white_space(r0) && !unicode.is_letter(r0) && !unicode.is_number(r0) {
		check_punct = true
		p_off = 0
	}
	if check_punct {
		end := p_off
		for end < len(rem) {
			r, w := utf8.decode_rune_in_string(rem[end:])
			if unicode.is_white_space(r) || unicode.is_letter(r) || unicode.is_number(r) do break
			end += w
		}
		for end < len(rem) && (rem[end] == '\r' || rem[end] == '\n') do end += 1
		pos^ = start + end
		return rem[:end]
	}
	if unicode.is_white_space(r0) {
		ws_end := w0
		last_nl_end := w0 if (r0 == '\r' || r0 == '\n') else 0
		last_ws_start := 0
		for ws_end < len(rem) {
			r, w := utf8.decode_rune_in_string(rem[ws_end:])
			if !unicode.is_white_space(r) do break
			last_ws_start = ws_end
			ws_end += w
			if r == '\r' || r == '\n' do last_nl_end = ws_end
		}
		if last_nl_end > 0 {
			pos^ = start + last_nl_end
			return rem[:last_nl_end]
		}
		if ws_end < len(rem) && last_ws_start > 0 {
			pos^ = start + last_ws_start
			return rem[:last_ws_start]
		}
		pos^ = start + ws_end
		return rem[:ws_end]
	}
	pos^ = start + w0
	return rem[:w0]
}

@(private = "file")
encode_pretoken :: proc(t: ^Bpe_Tokenizer, piece: string, s: ^Bpe_Scratch, max_out: int) {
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

bpe_encode :: proc(t: ^Bpe_Tokenizer, text: string, s: ^Bpe_Scratch, prepend_bos := false, max_out := 4096) -> []i32 {
	clear(&s.ids)
	if (prepend_bos || t.add_bos) && t.bos_id >= 0 && len(s.ids) < max_out {
		append(&s.ids, t.bos_id)
	}
	pos := 0
	for pos < len(text) && len(s.ids) < max_out {
		// Check added/special tokens at current position (longest first)
		hit_idx := -1
		for ae, ai in t.added {
			if len(ae.text) > 0 && strings.has_prefix(text[pos:], ae.text) {
				hit_idx = ai
				break
			}
		}
		if hit_idx >= 0 {
			ae := t.added[hit_idx]
			append(&s.ids, ae.id)
			pos += len(ae.text)
			continue
		}
		// Find next added token boundary
		end := len(text)
		for ae in t.added {
			if len(ae.text) == 0 do continue
			if j := strings.index(text[pos:end], ae.text); j >= 0 {
				end = pos + j
			}
		}
		seg := text[pos:end]
		sp := 0
		for sp < len(seg) && len(s.ids) < max_out {
			piece := next_pretoken(seg, &sp)
			if len(piece) == 0 do break
			encode_pretoken(t, piece, s, max_out)
		}
		pos = end
	}
	return s.ids[:]
}

bpe_decode_token :: proc(t: ^Bpe_Tokenizer, id: i32, out: ^[dynamic]u8) {
	if id < 0 || int(id) >= t.vocab_count do return
	off := int(t.vocab_offs[id])
	ln := int(t.vocab_lens[id])
	raw := string(t.vocab_blob[off : off + ln])
	i := 0
	for i < len(raw) {
		r, w := utf8.decode_rune_in_string(raw[i:])
		if int(r) < len(t.cp_to_byte) && t.cp_to_byte[r] >= 0 {
			append(out, u8(t.cp_to_byte[r]))
		} else {
			append(out, ..transmute([]u8)raw[i : i + w])
		}
		i += w
	}
}
