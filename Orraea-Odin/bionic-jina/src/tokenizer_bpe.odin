package bionic_jina

import "core:mem"
import "core:strings"
import "core:unicode"
import "core:unicode/utf8"

// Flat-arena zero-alloc GPT-4 / Llama-3 ByteLevel BPE tokenizer matching Jina-v5-Nano tokenizer.json.

Bpe_Vocab_Slot :: struct {
	hash: u64,
	off:  u32,
	len:  u16,
	id:   i32,
}

Bpe_Merge_Slot :: struct {
	key:       u64, // (u64(left_id) << 32) | u64(right_id); empty iff rank == 0
	rank:      u32, // 1-based rank (0 = empty)
	merged_id: u32,
}

Bpe_Added_Entry :: struct {
	text:   string, // slice into arena
	id:     i32,
	lstrip: bool,
	rstrip: bool,
}

Bpe_Tokenizer :: struct {
	allocator:      mem.Allocator,
	vocab_blob:     []u8, // owned slice of base vocab UTF-8 strings (128,000 entries)
	added_blob:     []u8, // owned slice of added token UTF-8 strings (256 entries)
	vocab_table:    []Bpe_Vocab_Slot, // power-of-2 open-addressed hash table
	vocab_mask:     u64,
	merge_table:    []Bpe_Merge_Slot, // power-of-2 open-addressed hash table
	merge_mask:     u64,
	added:          []Bpe_Added_Entry,
	vocab_count:    int,
	merge_count:    int,
	added_count:    int,
	byte_utf8_len:  [256]u8,
	byte_utf8_buf:  [256][2]u8,
}

Bpe_Scratch :: struct {
	ids:     [dynamic]i32,
	bl_buf:  [dynamic]u8,
	sym_ids: [dynamic]i32,
}

bpe_scratch_init :: proc(s: ^Bpe_Scratch, allocator := context.allocator) {
	s.ids = make([dynamic]i32, 0, MAX_SEQ_LEN + 16, allocator)
	s.bl_buf = make([dynamic]u8, 0, 1024, allocator)
	s.sym_ids = make([dynamic]i32, 0, 256, allocator)
}

bpe_scratch_destroy :: proc(s: ^Bpe_Scratch) {
	delete(s.ids)
	delete(s.bl_buf)
	delete(s.sym_ids)
	s^ = {}
}

@(private)
fnv1a_64 :: #force_inline proc "contextless" (bytes: []u8) -> u64 {
	h := u64(0xcbf2_9ce4_8422_2325)
	for b in bytes {
		h ~= u64(b)
		h *= 0x100_0000_01b3
	}
	return h == 0 ? 1 : h
}

@(private)
mix64 :: #force_inline proc "contextless" (x: u64) -> u64 {
	z := x + 0x9e37_79b9_7f4a_7c15
	z = (z ~ (z >> 30)) * 0xbf58_476d_1ce4_e5b9
	z = (z ~ (z >> 27)) * 0x94d0_49bb_1331_11eb
	return z ~ (z >> 31)
}

@(private)
init_byte_level_lut :: proc(t: ^Bpe_Tokenizer) {
	extra_cp := rune(256)
	for b in 0..<256 {
		cp: rune
		if (b >= 33 && b <= 126) || (b >= 161 && b <= 172) || (b >= 174 && b <= 255) {
			cp = rune(b)
		} else {
			cp = extra_cp
			extra_cp += 1
		}
		bytes, n := utf8.encode_rune(cp)
		t.byte_utf8_len[b] = u8(n)
		for i in 0..<n {
			t.byte_utf8_buf[b][i] = bytes[i]
		}
	}
}

bpe_tokenizer_init :: proc(t: ^Bpe_Tokenizer, raw_bpe: []u8, allocator := context.allocator) -> bool {
	if len(raw_bpe) < size_of(Bpe_Section_Header) do return false
	hdr := (^Bpe_Section_Header)(raw_data(raw_bpe))^
	vc := int(hdr.vocab_count)
	mc := int(hdr.merge_count)
	ac := int(hdr.added_count)
	v_blob_len := int(hdr.vocab_blob_bytes)
	a_blob_len := int(hdr.added_blob_bytes)

	pos := size_of(Bpe_Section_Header)
	v_off_bytes := vc * 4
	v_len_bytes := vc * 2
	m_bytes := mc * size_of(Bpe_Merge_Record)
	a_rec_bytes := ac * size_of(Bpe_Added_Record)
	needed := pos + v_off_bytes + v_len_bytes + v_blob_len + m_bytes + a_rec_bytes + a_blob_len
	if len(raw_bpe) != needed do return false

	v_offs := ([^]u32)(&raw_bpe[pos])[:vc]; pos += v_off_bytes
	v_lens := ([^]u16)(&raw_bpe[pos])[:vc]; pos += v_len_bytes
	v_blob_src := raw_bpe[pos : pos + v_blob_len]; pos += v_blob_len
	m_recs := ([^]Bpe_Merge_Record)(&raw_bpe[pos])[:mc]; pos += m_bytes
	a_recs := ([^]Bpe_Added_Record)(&raw_bpe[pos])[:ac]; pos += a_rec_bytes
	a_blob_src := raw_bpe[pos : pos + a_blob_len]

	t^ = Bpe_Tokenizer{
		allocator   = allocator,
		vocab_count = vc,
		merge_count = mc,
		added_count = ac,
	}
	init_byte_level_lut(t)

	t.vocab_blob = make([]u8, v_blob_len, allocator)
	copy(t.vocab_blob, v_blob_src)
	t.added_blob = make([]u8, a_blob_len, allocator)
	copy(t.added_blob, a_blob_src)

	// Size open-addressed hash tables to ~2x capacity power of 2
	v_cap := 1
	for v_cap < vc * 2 do v_cap <<= 1
	t.vocab_table = make([]Bpe_Vocab_Slot, v_cap, allocator)
	t.vocab_mask = u64(v_cap - 1)
	for id in 0..<vc {
		off := int(v_offs[id])
		ln := int(v_lens[id])
		tok_s := t.vocab_blob[off : off + ln]
		h := fnv1a_64(tok_s)
		slot := h & t.vocab_mask
		for t.vocab_table[slot].hash != 0 {
			slot = (slot + 1) & t.vocab_mask
		}
		t.vocab_table[slot] = Bpe_Vocab_Slot{
			hash = h,
			off  = u32(off),
			len  = u16(ln),
			id   = i32(id),
		}
	}

	m_cap := 1
	for m_cap < mc * 2 do m_cap <<= 1
	t.merge_table = make([]Bpe_Merge_Slot, m_cap, allocator)
	t.merge_mask = u64(m_cap - 1)
	for i in 0..<mc {
		r := m_recs[i]
		key := (u64(r.left_id) << 32) | u64(r.right_id)
		slot := mix64(key) & t.merge_mask
		for t.merge_table[slot].rank != 0 {
			slot = (slot + 1) & t.merge_mask
		}
		t.merge_table[slot] = Bpe_Merge_Slot{
			key       = key,
			rank      = u32(i + 1),
			merged_id = r.merged_id,
		}
	}

	t.added = make([]Bpe_Added_Entry, ac, allocator)
	for i in 0..<ac {
		r := a_recs[i]
		s := int(r.str_off)
		e := s + int(r.str_len)
		t.added[i] = Bpe_Added_Entry{
			text   = string(t.added_blob[s:e]),
			id     = i32(r.id),
			lstrip = (r.flags & 1) != 0,
			rstrip = (r.flags & 2) != 0,
		}
	}
	// Put longer added tokens first so longest match wins
	for i := 0; i < ac; i += 1 {
		for j := i + 1; j < ac; j += 1 {
			if len(t.added[j].text) > len(t.added[i].text) {
				tmp := t.added[i]
				t.added[i] = t.added[j]
				t.added[j] = tmp
			}
		}
	}

	return true
}

bpe_tokenizer_destroy :: proc(t: ^Bpe_Tokenizer) {
	a := t.allocator
	if len(t.vocab_blob) > 0 do delete(t.vocab_blob, a)
	if len(t.added_blob) > 0 do delete(t.added_blob, a)
	if len(t.vocab_table) > 0 do delete(t.vocab_table, a)
	if len(t.merge_table) > 0 do delete(t.merge_table, a)
	if len(t.added) > 0 do delete(t.added, a)
	t^ = {}
}

@(private)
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

@(private)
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

// Contraction matcher: (?i:'s|'t|'re|'ve|'m|'ll|'d)
@(private)
match_contraction :: #force_inline proc "contextless" (s: string) -> int {
	if len(s) < 2 || s[0] != '\'' do return 0
	c1 := s[1] | 0x20
	if c1 == 's' || c1 == 't' || c1 == 'm' || c1 == 'd' do return 2
	if len(s) >= 3 {
		c2 := s[2] | 0x20
		if (c1 == 'r' && c2 == 'e') || (c1 == 'v' && c2 == 'e') || (c1 == 'l' && c2 == 'l') {
			return 3
		}
	}
	return 0
}

@(private)
is_ws_rune :: #force_inline proc(r: rune) -> bool {
	return unicode.is_white_space(r)
}

@(private)
is_letter_rune :: #force_inline proc(r: rune) -> bool {
	return unicode.is_letter(r)
}

@(private)
is_number_rune :: #force_inline proc(r: rune) -> bool {
	return unicode.is_number(r)
}

// Consumes next GPT-4 / Llama-3 regex match from s[*pos:]:
// (?i:'s|'t|'re|'ve|'m|'ll|'d)|[^\r\n\p{L}\p{N}]?\p{L}+|\p{N}{1,3}| ?[^\s\p{L}\p{N}]+[\r\n]*|\s*[\r\n]+|\s+(?!\S)|\s+
@(private)
next_pretoken :: proc(s: string, pos: ^int) -> string {
	start := pos^
	n := len(s)
	if start >= n do return ""
	rem := s[start:]

	// 1. (?i:'s|'t|'re|'ve|'m|'ll|'d)
	if cl := match_contraction(rem); cl > 0 {
		pos^ = start + cl
		return rem[:cl]
	}

	r0, w0 := utf8.decode_rune_in_string(rem)

	// 2. [^\r\n\p{L}\p{N}]?\p{L}+
	if is_letter_rune(r0) {
		end := w0
		for end < len(rem) {
			r, w := utf8.decode_rune_in_string(rem[end:])
			if !is_letter_rune(r) do break
			end += w
		}
		pos^ = start + end
		return rem[:end]
	}
	if r0 != '\r' && r0 != '\n' && !is_number_rune(r0) && w0 < len(rem) {
		r1, w1 := utf8.decode_rune_in_string(rem[w0:])
		if is_letter_rune(r1) {
			end := w0 + w1
			for end < len(rem) {
				r, w := utf8.decode_rune_in_string(rem[end:])
				if !is_letter_rune(r) do break
				end += w
			}
			pos^ = start + end
			return rem[:end]
		}
	}

	// 3. \p{N}{1,3}
	if is_number_rune(r0) {
		end := w0
		cnt := 1
		for cnt < 3 && end < len(rem) {
			r, w := utf8.decode_rune_in_string(rem[end:])
			if !is_number_rune(r) do break
			end += w
			cnt += 1
		}
		pos^ = start + end
		return rem[:end]
	}

	// 4. [ ]?[^\s\p{L}\p{N}]+[\r\n]*
	check_punct := false
	p_off := 0
	if r0 == ' ' && w0 < len(rem) {
		r1, _ := utf8.decode_rune_in_string(rem[w0:])
		if !is_ws_rune(r1) && !is_letter_rune(r1) && !is_number_rune(r1) {
			check_punct = true
			p_off = w0
		}
	} else if !is_ws_rune(r0) && !is_letter_rune(r0) && !is_number_rune(r0) {
		check_punct = true
		p_off = 0
	}
	if check_punct {
		end := p_off
		for end < len(rem) {
			r, w := utf8.decode_rune_in_string(rem[end:])
			if is_ws_rune(r) || is_letter_rune(r) || is_number_rune(r) do break
			end += w
		}
		for end < len(rem) && (rem[end] == '\r' || rem[end] == '\n') {
			end += 1
		}
		pos^ = start + end
		return rem[:end]
	}

	// 5/6/7. \s*[\r\n]+ | \s+(?!\S) | \s+
	if is_ws_rune(r0) {
		ws_end := w0
		last_nl_end := w0 if (r0 == '\r' || r0 == '\n') else 0
		last_ws_start := 0
		for ws_end < len(rem) {
			r, w := utf8.decode_rune_in_string(rem[ws_end:])
			if !is_ws_rune(r) do break
			last_ws_start = ws_end
			ws_end += w
			if r == '\r' || r == '\n' {
				last_nl_end = ws_end
			}
		}
		// 5. \s*[\r\n]+
		if last_nl_end > 0 {
			pos^ = start + last_nl_end
			return rem[:last_nl_end]
		}
		// 6. \s+(?!\S) : if not at EOF, drop the last whitespace rune so \s+(?!\S) leaves one space before \S
		if ws_end < len(rem) && last_ws_start > 0 {
			pos^ = start + last_ws_start
			return rem[:last_ws_start]
		}
		// 7. \s+
		pos^ = start + ws_end
		return rem[:ws_end]
	}

	// Unreachable fallback: advance 1 rune
	pos^ = start + w0
	return rem[:w0]
}

@(private)
encode_pretoken :: proc(t: ^Bpe_Tokenizer, piece: string, s: ^Bpe_Scratch, max_out: int) {
	if len(s.ids) >= max_out do return
	clear(&s.bl_buf)
	for i := 0; i < len(piece); i += 1 {
		b := piece[i]
		ln := int(t.byte_utf8_len[b])
		append(&s.bl_buf, ..t.byte_utf8_buf[b][:ln])
	}

	// ignore_merges = true fast path: verbatim vocab match
	if id, ok := vocab_lookup(t, s.bl_buf[:]); ok {
		append(&s.ids, id)
		return
	}

	// Split ByteLevel string into single-ByteLevel-rune token IDs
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

@(private)
encode_plain_segment :: proc(t: ^Bpe_Tokenizer, seg: string, s: ^Bpe_Scratch, max_out: int) {
	pos := 0
	for pos < len(seg) && len(s.ids) < max_out {
		piece := next_pretoken(seg, &pos)
		if len(piece) == 0 do break
		encode_pretoken(t, piece, s, max_out)
	}
}

// Encodes `text` with exact HF tokenizers parity:
// - AddedTokens handling (including lstrip on <|mask|>)
// - Right-truncation to `max_len - 1` followed by EOS_TOKEN_ID (128001) when add_special_tokens == true.
bpe_encode :: proc(
	t: ^Bpe_Tokenizer,
	text: string,
	s: ^Bpe_Scratch,
	max_len := MAX_SEQ_LEN,
	add_special_tokens := true,
) -> []i32 {
	clear(&s.ids)
	max_body := max_len - 1 if (add_special_tokens && max_len > 0) else max_len

	if len(text) > 0 && max_body > 0 {
		if !strings.contains(text, "<|") {
			encode_plain_segment(t, text, s, max_body)
		} else {
			cur := 0
			for cur < len(text) && len(s.ids) < max_body {
				rel := strings.index(text[cur:], "<|")
				if rel < 0 {
					encode_plain_segment(t, text[cur:], s, max_body)
					break
				}
				cand_pos := cur + rel
				matched := Bpe_Added_Entry{}
				found := false
				for a in t.added {
					if cand_pos + len(a.text) <= len(text) && text[cand_pos : cand_pos + len(a.text)] == a.text {
						matched = a
						found = true
						break
					}
				}
				if !found {
					encode_plain_segment(t, text[cur : cand_pos + 2], s, max_body)
					cur = cand_pos + 2
					continue
				}
				seg_end := cand_pos
				if matched.lstrip {
					for seg_end > cur {
						r, w := utf8.decode_last_rune_in_string(text[cur:seg_end])
						if !is_ws_rune(r) do break
						seg_end -= w
					}
				}
				if seg_end > cur {
					encode_plain_segment(t, text[cur:seg_end], s, max_body)
				}
				if len(s.ids) < max_body {
					append(&s.ids, matched.id)
				}
				cur = cand_pos + len(matched.text)
				if matched.rstrip {
					for cur < len(text) {
						r, w := utf8.decode_rune_in_string(text[cur:])
						if !is_ws_rune(r) do break
						cur += w
					}
				}
			}
		}
	}

	if len(s.ids) > max_body {
		resize(&s.ids, max_body)
	}
	if add_special_tokens {
		append(&s.ids, EOS_TOKEN_ID)
	}
	return s.ids[:]
}
