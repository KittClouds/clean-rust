package pharos_substrate

import "core:unicode"
import "core:unicode/utf8"

// ── Inline FNV-1a Hash & ASCII/UTF-8 Helpers (Zero Allocations) ──────────────

fnv1a_64 :: proc "contextless" (bytes: []u8) -> u64 {
	h: u64 = 0xcbf29ce484222325
	for b in bytes {
		h ~= u64(b)
		h *= 0x0100000001b3
	}
	return h
}

@(private)
is_ascii_ws :: #force_inline proc "contextless" (b: u8) -> bool {
	return b == ' ' || b == '\t' || b == '\n' || b == '\r' || b == 0x0B || b == 0x0C
}

@(private)
is_whitespace_rune :: #force_inline proc(r: rune) -> bool {
	return r == ' ' || r == '\t' || r == '\n' || r == '\r' || unicode.is_white_space(r)
}

@(private)
ascii_lower :: #force_inline proc "contextless" (b: u8) -> u8 {
	if b >= 'A' && b <= 'Z' do return b + 32
	return b
}

@(private)
trim_byte_range :: proc(bytes: []u8, start, end: u32) -> (u32, u32) {
	s := start
	e := end
	for s < e {
		if bytes[s] < 0x80 {
			if !is_ascii_ws(bytes[s]) do break
			s += 1
		} else {
			r, w := utf8.decode_rune_in_bytes(bytes[s:e])
			if w <= 0 || !is_whitespace_rune(r) do break
			s += u32(w)
		}
	}
	for e > s {
		if bytes[e - 1] < 0x80 {
			if !is_ascii_ws(bytes[e - 1]) do break
			e -= 1
		} else {
			// Walk back to UTF-8 lead byte
			pos := e - 1
			for pos > s && (bytes[pos] & 0xC0) == 0x80 {
				pos -= 1
			}
			r, w := utf8.decode_rune_in_bytes(bytes[pos:e])
			if w <= 0 || !is_whitespace_rune(r) do break
			e = pos
		}
	}
	return s, e
}

@(private)
is_word_byte_or_rune :: #force_inline proc(bytes: []u8, i: u32) -> (bool, u32) {
	b := bytes[i]
	if b < 0x80 {
		ok := (b >= 'a' && b <= 'z') || (b >= 'A' && b <= 'Z') || (b >= '0' && b <= '9') || b == '\'' || b == '-'
		return ok, 1
	}
	r, w := utf8.decode_rune_in_bytes(bytes[i:])
	if w <= 0 do return false, 1
	ok := unicode.is_letter(r) || unicode.is_number(r) || r == '\'' || r == '-' || r == '\u2019' || r == '\u2018' || r == '\u2013' || r == '\u2014'
	return ok, u32(w)
}

@(private)
count_tokens_fast :: proc(bytes: []u8) -> u32 {
	cnt: u32 = 0
	in_word := false
	i: u32 = 0
	n := u32(len(bytes))
	for i < n {
		b := bytes[i]
		if b < 0x80 {
			is_w := (b >= 'a' && b <= 'z') || (b >= 'A' && b <= 'Z') || (b >= '0' && b <= '9') || b == '\'' || b == '-'
			if is_w {
				if !in_word {
					cnt += 1
					in_word = true
				}
			} else {
				in_word = false
			}
			i += 1
		} else {
			is_w, w := is_word_byte_or_rune(bytes, i)
			if is_w {
				if !in_word {
					cnt += 1
					in_word = true
				}
			} else {
				in_word = false
			}
			i += w
		}
	}
	return cnt
}

// ── Inline Case-Insensitive Cue Check & Dialogue/Quality Classification ──────

@(private)
contains_ascii_ci :: proc "contextless" (hay: []u8, needle: []u8) -> bool {
	if len(needle) == 0 do return true
	if len(hay) < len(needle) do return false
	limit := len(hay) - len(needle)
	for i := 0; i <= limit; i += 1 {
		if ascii_lower(hay[i]) != needle[0] do continue
		ok := true
		for j := 1; j < len(needle); j += 1 {
			if ascii_lower(hay[i + j]) != needle[j] {
				ok = false
				break
			}
		}
		if ok do return true
	}
	return false
}

@(private)
has_terminal_punct :: proc(bytes: []u8) -> bool {
	e := u32(len(bytes))
	for e > 0 {
		// Trim whitespace or closing quotes/brackets: ", ', ), ], }, \u201d (E2 80 9D), \u2019 (E2 80 99)
		b := bytes[e - 1]
		if b < 0x80 {
			if is_ascii_ws(b) || b == '"' || b == '\'' || b == ')' || b == ']' || b == '}' {
				e -= 1
				continue
			}
			return b == '.' || b == '!' || b == '?'
		}
		if e >= 3 && bytes[e - 3] == 0xE2 && bytes[e - 2] == 0x80 && (bytes[e - 1] == 0x9D || bytes[e - 1] == 0x99) {
			e -= 3
			continue
		}
		break
	}
	return false
}

@(private)
starts_with_quote_or_dash :: proc(line: []u8) -> (is_quote: bool, is_dash: bool) {
	s, e := trim_byte_range(line, 0, u32(len(line)))
	if s >= e do return false, false
	b := line[s]
	if b == '"' do return true, false
	if b == '-' do return false, true
	if s + 3 <= e && line[s] == 0xE2 && line[s + 1] == 0x80 {
		if line[s + 2] == 0x9C do return true, false // “
		if line[s + 2] == 0x93 || line[s + 2] == 0x94 do return false, true // – or —
	}
	return false, false
}

@(private)
ends_with_quote :: proc(bytes: []u8) -> bool {
	_, e := trim_byte_range(bytes, 0, u32(len(bytes)))
	if e == 0 do return false
	if bytes[e - 1] == '"' do return true
	if e >= 3 && bytes[e - 3] == 0xE2 && bytes[e - 2] == 0x80 && bytes[e - 1] == 0x9D {
		return true
	}
	return false
}

@(private)
classify_dialogue_hint :: proc(bytes: []u8) -> Dialogue_Boundary_Hint {
	s, e := trim_byte_range(bytes, 0, u32(len(bytes)))
	if s >= e do return .None
	sub := bytes[s:e]

	starts_q, starts_d := starts_with_quote_or_dash(sub)
	if !starts_q {
		// Check any internal line starting with quote
		i: u32 = 0
		for i < u32(len(sub)) {
			if sub[i] == '\n' {
				lq, _ := starts_with_quote_or_dash(sub[i + 1:])
				if lq {
					starts_q = true
					break
				}
			}
			i += 1
		}
	}
	ends_q := ends_with_quote(sub)

	if starts_q {
		return .Quoted_Sentence if ends_q else .Opens_Quote
	}
	if ends_q {
		return .Closes_Quote
	}
	if starts_d ||
	   contains_ascii_ci(sub, transmute([]u8)string(" said")) ||
	   contains_ascii_ci(sub, transmute([]u8)string(" asked")) ||
	   contains_ascii_ci(sub, transmute([]u8)string(" replied")) {
		return .Dialogue_Line
	}
	return .None
}

@(private)
classify_sentence_quality :: proc(bytes: []u8, token_count: u32, internal_terms: u32) -> Sentence_Quality {
	s, e := trim_byte_range(bytes, 0, u32(len(bytes)))
	if s >= e do return .Empty
	sub := bytes[s:e]
	term := has_terminal_punct(sub)
	if token_count <= 2 && !term do return .Fragment
	if !term do return .No_Terminal_Punctuation
	if token_count > 80 || internal_terms > 1 do return .Run_On
	return .Complete
}

// ── Chapter Heading Grammar (Matches structural.rs Verbatim) ─────────────────

@(private)
starts_with_chapter_ci :: proc "contextless" (b: []u8) -> bool {
	if len(b) < 8 do return false
	prefix := "chapter "
	for i in 0 ..< 8 {
		if ascii_lower(b[i]) != prefix[i] do return false
	}
	return true
}

@(private)
is_chapter_heading_slice :: proc(line: []u8) -> (is_heading: bool, title_off_in_line: u32, title_end_in_line: u32) {
	s, e := trim_byte_range(line, 0, u32(len(line)))
	if s >= e do return false, 0, 0
	trimmed := line[s:e]

	if trimmed[0] == '#' {
		lvl: u32 = 0
		for lvl < u32(len(trimmed)) && trimmed[lvl] == '#' {
			lvl += 1
		}
		if lvl == 0 || lvl > 6 || lvl >= u32(len(trimmed)) || trimmed[lvl] != ' ' {
			return false, 0, 0
		}
		ts, te := trim_byte_range(trimmed, lvl, u32(len(trimmed)))
		if !starts_with_chapter_ci(trimmed[ts:te]) do return false, 0, 0
		return true, s + ts, s + te
	}

	// Plain chapter heading
	if len(trimmed) > 160 || !starts_with_chapter_ci(trimmed) {
		return false, 0, 0
	}
	rest := trimmed[8:]
	dlen: u32 = 0
	for dlen < u32(len(rest)) {
		c := rest[dlen]
		up := c >= 'a' && c <= 'z' ? c - 32 : c
		if (c >= '0' && c <= '9') || up == 'I' || up == 'V' || up == 'X' || up == 'L' || up == 'C' || up == 'D' || up == 'M' {
			dlen += 1
		} else {
			break
		}
	}
	if dlen == 0 do return false, 0, 0
	ss, se := trim_byte_range(rest, dlen, u32(len(rest)))
	if ss == se do return true, s, e
	nx := rest[ss]
	if nx == ':' || nx == '-' {
		return true, s, e
	}
	if ss + 3 <= se && rest[ss] == 0xE2 && rest[ss + 1] == 0x80 && rest[ss + 2] == 0x94 {
		return true, s, e
	}
	return false, 0, 0
}

// ── Inline Sentence Guard Check (Zero Heap Allocations) ──────────────────────

@(private)
SENTENCE_GUARDS := [?][]u8{
	{'m','r'}, {'m','r','s'}, {'m','s'}, {'d','r'},
	{'p','r','o','f'}, {'s','r'}, {'j','r'}, {'s','t'},
	{'v','s'}, {'e','t','c'}, {'e','.','g'}, {'i','.','e'},
}

@(private)
is_sentence_guard_slice :: proc "contextless" (raw: []u8) -> bool {
	buf: [16]u8
	out_len := 0
	last_space := true
	i := 0
	for i < len(raw) {
		b := raw[i]
		if b < 0x80 {
			c := ascii_lower(b)
			is_j := c == '\'' || c == '-' || c == '.' || c == '_' || c == '/' || c == '#' || c == '&'
			if (c >= 'a' && c <= 'z') || (c >= '0' && c <= '9') || is_j {
				if out_len >= len(buf) do return false
				buf[out_len] = c
				out_len += 1
				last_space = false
			} else if is_ascii_ws(c) {
				if !last_space {
					if out_len >= len(buf) do return false
					buf[out_len] = ' '
					out_len += 1
					last_space = true
				}
			} else if !last_space {
				if out_len >= len(buf) do return false
				buf[out_len] = ' '
				out_len += 1
				last_space = true
			}
			i += 1
		} else {
			r, w := utf8.decode_rune_in_bytes(raw[i:])
			if w <= 0 { i += 1; continue }
			if r == '\u2019' || r == '\u2018' || r == '\u2013' || r == '\u2014' || r == '\u00B7' {
				if out_len >= len(buf) do return false
				buf[out_len] = '\'' if (r == '\u2019' || r == '\u2018') else ('-' if (r == '\u2013' || r == '\u2014') else '.')
				out_len += 1
				last_space = false
			} else if !last_space {
				if out_len >= len(buf) do return false
				buf[out_len] = ' '
				out_len += 1
				last_space = true
			}
			i += w
		}
	}
	for out_len > 0 && buf[out_len - 1] == ' ' {
		out_len -= 1
	}
	trimmed_len := out_len
	for trimmed_len > 0 && buf[trimmed_len - 1] == '.' {
		trimmed_len -= 1
	}
	if trimmed_len <= 1 do return true
	if out_len <= 3 {
		for g in SENTENCE_GUARDS {
			if len(g) == trimmed_len {
				eq := true
				for k in 0 ..< trimmed_len {
					if buf[k] != g[k] {
						eq = false
						break
					}
				}
				if eq do return true
			}
		}
	}
	return false
}

// ── Scratch & Substrate Memory Lifecycle ─────────────────────────────────────

substrate_scratch_init :: proc() -> Substrate_Scratch {
	return Substrate_Scratch{
		para_starts    = make([dynamic]u32, 0, 128),
		para_ends      = make([dynamic]u32, 0, 128),
		para_chap      = make([dynamic]u32, 0, 128),
		chap_starts    = make([dynamic]u32, 0, 32),
		chap_ends      = make([dynamic]u32, 0, 32),
		chap_tstarts   = make([dynamic]u32, 0, 32),
		chap_tends     = make([dynamic]u32, 0, 32),
		sent_cues      = make([dynamic]Sentence_Cue_Mask, 0, 512),
		sent_mentions  = make([dynamic]u32, 0, 512),
		sent_ext_cues  = make([dynamic]u32, 0, 512),
		sent_ext_hints = make([dynamic]u32, 0, 256),
		seen_drafts    = make(map[Draft_Key]u32, 512),
		seen_stamp     = 1,
		tmp_triggers   = make([dynamic]u16, 0, 32),
		tmp_mentions   = make([dynamic]u64, 0, 32),
		tmp_cues       = make([dynamic]u32, 0, 32),
		tmp_hints      = make([dynamic]u32, 0, 32),
	}
}

substrate_scratch_destroy :: proc(sc: ^Substrate_Scratch) {
	delete(sc.para_starts)
	delete(sc.para_ends)
	delete(sc.para_chap)
	delete(sc.chap_starts)
	delete(sc.chap_ends)
	delete(sc.chap_tstarts)
	delete(sc.chap_tends)
	delete(sc.sent_cues)
	delete(sc.sent_mentions)
	delete(sc.sent_ext_cues)
	delete(sc.sent_ext_hints)
	delete(sc.seen_drafts)
	delete(sc.tmp_triggers)
	delete(sc.tmp_mentions)
	delete(sc.tmp_cues)
	delete(sc.tmp_hints)
	sc^ = {}
}

structural_substrate_init :: proc() -> Structural_Substrate {
	return Structural_Substrate{
		base_chunks = make(#soa[dynamic]Base_Chunk, 0, 128),
		sentences   = make(#soa[dynamic]Sentence_Span, 0, 512),
		paragraphs  = make(#soa[dynamic]Paragraph_Span, 0, 128),
		chapters    = make(#soa[dynamic]Chapter_Span, 0, 16),
	}
}

structural_substrate_clear :: proc(sub: ^Structural_Substrate) {
	clear(&sub.base_chunks)
	clear(&sub.sentences)
	clear(&sub.paragraphs)
	clear(&sub.chapters)
	sub.rev_id = 0
	sub.byte_len = 0
	sub.uncovered_bytes = 0
}

structural_substrate_destroy :: proc(sub: ^Structural_Substrate) {
	delete(sub.base_chunks)
	delete(sub.sentences)
	delete(sub.paragraphs)
	delete(sub.chapters)
	sub^ = {}
}

// ── Single-Pass Structural Parser ────────────────────────────────────────────

@(private)
split_sentences_in_range :: proc(
	rev_id: Rev_Id,
	bytes: []u8,
	r_start: u32,
	r_end: u32,
	para_idx: u32,
	chap_idx: u32,
	sub: ^Structural_Substrate,
) {
	if r_start >= r_end do return
	// Skip leading ASCII whitespace
	s := r_start
	for s < r_end && is_ascii_ws(bytes[s]) {
		s += 1
	}

	i := s
	for i < r_end {
		b := bytes[i]
		if b != '.' && b != '!' && b != '?' {
			i += 1
			continue
		}

		tok_s := i
		for tok_s > s {
			pb := bytes[tok_s - 1]
			if (pb >= 'a' && pb <= 'z') || (pb >= 'A' && pb <= 'Z') || (pb >= '0' && pb <= '9') || pb == '\'' || pb == '-' {
				tok_s -= 1
			} else {
				break
			}
		}

		end := i + 1
		for end < r_end && (bytes[end] == '.' || bytes[end] == '!' || bytes[end] == '?') {
			end += 1
		}

		if is_sentence_guard_slice(bytes[tok_s:end]) {
			i = end
			continue
		}

		if end > s {
			slice_b := bytes[s:end]
			tok_cnt := count_tokens_fast(slice_b)
			qual := classify_sentence_quality(slice_b, tok_cnt, 1)
			dh := classify_dialogue_hint(slice_b)
			chash := fnv1a_64(slice_b)
			append(&sub.sentences, Sentence_Span{
				handle          = Text_Handle{rev_id = rev_id, start_byte = s, end_byte = end},
				paragraph_index = para_idx,
				chapter_index   = chap_idx,
				token_count     = tok_cnt,
				content_hash    = chash,
				quality         = qual,
				dialogue_hint   = dh,
			})
		}

		s = end
		for s < r_end && is_ascii_ws(bytes[s]) {
			s += 1
		}
		i = s
	}

	if s < r_end {
		// Trim trailing whitespace if any
		_, trimmed_e := trim_byte_range(bytes, s, r_end)
		if trimmed_e > s {
			slice_b := bytes[s:trimmed_e]
			tok_cnt := count_tokens_fast(slice_b)
			qual := classify_sentence_quality(slice_b, tok_cnt, 1)
			dh := classify_dialogue_hint(slice_b)
			chash := fnv1a_64(slice_b)
			append(&sub.sentences, Sentence_Span{
				handle          = Text_Handle{rev_id = rev_id, start_byte = s, end_byte = trimmed_e},
				paragraph_index = para_idx,
				chapter_index   = chap_idx,
				token_count     = tok_cnt,
				content_hash    = chash,
				quality         = qual,
				dialogue_hint   = dh,
			})
		}
	}
}

@(private)
pack_base_chunks :: proc(
	rev_id: Rev_Id,
	bytes: []u8,
	cfg: Chunker_Config,
	sub: ^Structural_Substrate,
) {
	n_sent := u32(len(sub.sentences))
	if n_sent == 0 do return

	emit_chunk :: proc(
		rev_id: Rev_Id,
		bytes: []u8,
		sub: ^Structural_Substrate,
		w_s, w_e: u32,
	) {
		if w_s >= w_e do return
		b_start := sub.sentences[w_s].handle.start_byte
		b_end := sub.sentences[w_e - 1].handle.end_byte
		p_start := sub.sentences[w_s].paragraph_index
		p_end := sub.sentences[w_e - 1].paragraph_index + 1
		chap := i32(sub.sentences[w_s].chapter_index)
		slice_b := bytes[b_start:b_end]
		tok_cnt := count_tokens_fast(slice_b)
		dh := classify_dialogue_hint(slice_b)
		chash := fnv1a_64(slice_b)

		append(&sub.base_chunks, Base_Chunk{
			handle          = Text_Handle{rev_id = rev_id, start_byte = b_start, end_byte = b_end},
			sentence_start  = w_s,
			sentence_end    = w_e,
			paragraph_start = p_start,
			paragraph_end   = p_end,
			chapter_index   = chap,
			token_count     = tok_cnt,
			content_hash    = chash,
			dialogue_hint   = dh,
		})
	}

	w_start: u32 = 0
	w_end: u32 = 0
	cur_bytes: u32 = 0

	for idx in u32(0) ..< n_sent {
		s_len := sub.sentences[idx].handle.end_byte - sub.sentences[idx].handle.start_byte
		if cur_bytes > 0 && cur_bytes + s_len > cfg.chunk_size {
			emit_chunk(rev_id, bytes, sub, w_start, w_end)
			// Rewind from w_end for overlap
			ov_bytes: u32 = 0
			new_start := w_end
			for new_start > w_start {
				prev_len := sub.sentences[new_start - 1].handle.end_byte - sub.sentences[new_start - 1].handle.start_byte
				if ov_bytes + prev_len > cfg.overlap do break
				ov_bytes += prev_len
				new_start -= 1
			}
			w_start = new_start
			cur_bytes = ov_bytes
		}
		w_end = idx + 1
		cur_bytes += s_len
	}
	emit_chunk(rev_id, bytes, sub, w_start, w_end)

	// Measure uncovered bytes in base_chunks explicitly
	if len(sub.base_chunks) > 0 {
		covered: u32 = 0
		cur_s := sub.base_chunks[0].handle.start_byte
		cur_e := sub.base_chunks[0].handle.end_byte
		for c_idx in 1 ..< len(sub.base_chunks) {
			cs := sub.base_chunks[c_idx].handle.start_byte
			ce := sub.base_chunks[c_idx].handle.end_byte
			if cs <= cur_e {
				if ce > cur_e do cur_e = ce
			} else {
				covered += cur_e - cur_s
				cur_s = cs
				cur_e = ce
			}
		}
		covered += cur_e - cur_s
		if sub.byte_len >= covered {
			sub.uncovered_bytes = sub.byte_len - covered
		}
	} else {
		sub.uncovered_bytes = sub.byte_len
	}
}

// Parse UTF-8 source bytes in a single structural pass into #soa Structural_Substrate.
// Reusable across invocations with 0 steady-state heap allocations once warmed.
parse_structural_substrate :: proc(
	st: ^Source_Table,
	rev_id: Rev_Id,
	cfg: Chunker_Config = DEFAULT_CHUNKER_CONFIG,
	sc: ^Substrate_Scratch,
	out: ^Structural_Substrate,
) -> Resolve_Status {
	bytes, ok := source_get_bytes(st, rev_id)
	if !ok do return .Unbound

	structural_substrate_clear(out)
	out.rev_id = rev_id
	out.byte_len = u32(len(bytes))

	doc_s, doc_e := trim_byte_range(bytes, 0, u32(len(bytes)))
	if doc_s >= doc_e {
		return .Ok
	}

	clear(&sc.para_starts)
	clear(&sc.para_ends)
	clear(&sc.para_chap)
	clear(&sc.chap_starts)
	clear(&sc.chap_ends)
	clear(&sc.chap_tstarts)
	clear(&sc.chap_tends)

	// Pass 1: single linear line walk capturing BOTH chapters AND paragraphs simultaneously!
	n := u32(len(bytes))
	offset: u32 = 0
	in_para := false
	cur_p_start: u32 = 0

	for offset < n {
		line_start := offset
		nl_pos := line_start
		for nl_pos < n && bytes[nl_pos] != '\n' {
			nl_pos += 1
		}
		line_end := nl_pos + 1 if nl_pos < n else n
		content_end := nl_pos
		if content_end > line_start && bytes[content_end - 1] == '\r' {
			content_end -= 1
		}
		offset = line_end

		line_slice := bytes[line_start:content_end]
		ls, le := trim_byte_range(line_slice, 0, u32(len(line_slice)))
		if ls >= le {
			if in_para {
				ps, pe := trim_byte_range(bytes, cur_p_start, line_start)
				if ps < pe {
					chap_idx := u32(len(sc.chap_starts)) - 1 if len(sc.chap_starts) > 0 else 0
					append(&sc.para_starts, ps)
					append(&sc.para_ends, pe)
					append(&sc.para_chap, chap_idx)
				}
				in_para = false
			}
			continue
		}

		// Non-empty line: check chapter heading grammar
		is_h, h_ts, h_te := is_chapter_heading_slice(line_slice)
		if is_h {
			// Close open paragraph if one was open right above
			if in_para {
				ps, pe := trim_byte_range(bytes, cur_p_start, line_start)
				if ps < pe {
					chap_idx := u32(len(sc.chap_starts)) - 1 if len(sc.chap_starts) > 0 else 0
					append(&sc.para_starts, ps)
					append(&sc.para_ends, pe)
					append(&sc.para_chap, chap_idx)
				}
				in_para = false
			}
			// Finalize previous chapter end
			if len(sc.chap_starts) > 0 {
				prev_c := len(sc.chap_starts) - 1
				cs, ce := trim_byte_range(bytes, sc.chap_starts[prev_c], line_start + ls)
				sc.chap_starts[prev_c] = cs
				sc.chap_ends[prev_c] = ce
			}
			append(&sc.chap_starts, line_start + ls)
			append(&sc.chap_ends, n)
			append(&sc.chap_tstarts, line_start + h_ts)
			append(&sc.chap_tends, line_start + h_te)
			in_para = true
			cur_p_start = line_start
			continue
		}

		if !in_para {
			in_para = true
			cur_p_start = line_start
		}
	}

	if in_para {
		ps, pe := trim_byte_range(bytes, cur_p_start, n)
		if ps < pe {
			chap_idx := u32(len(sc.chap_starts)) - 1 if len(sc.chap_starts) > 0 else 0
			append(&sc.para_starts, ps)
			append(&sc.para_ends, pe)
			append(&sc.para_chap, chap_idx)
		}
	}

	// Default synthetic document chapter when no chapter heading exists
	if len(sc.chap_starts) == 0 {
		append(&sc.chap_starts, doc_s)
		append(&sc.chap_ends, doc_e)
		append(&sc.chap_tstarts, doc_s)
		append(&sc.chap_tends, doc_s)
	} else {
		last_c := len(sc.chap_starts) - 1
		cs, ce := trim_byte_range(bytes, sc.chap_starts[last_c], n)
		sc.chap_starts[last_c] = cs
		sc.chap_ends[last_c] = ce
	}

	// Pass 2: emit paragraphs + sentences strictly in O(N) without secondary lookups
	num_paras := len(sc.para_starts)
	num_chaps := len(sc.chap_starts)

	// Track per-chapter para/sent ranges
	resize(&out.chapters, num_chaps)
	for c in 0 ..< num_chaps {
		cs := sc.chap_starts[c]
		ce := sc.chap_ends[c]
		slice_c := bytes[cs:ce]
		out.chapters[c] = Chapter_Span{
			handle          = Text_Handle{rev_id = rev_id, start_byte = cs, end_byte = ce},
			title_handle    = Text_Handle{rev_id = rev_id, start_byte = sc.chap_tstarts[c], end_byte = sc.chap_tends[c]},
			paragraph_start = max(u32),
			paragraph_end   = 0,
			sentence_start  = max(u32),
			sentence_end    = 0,
			token_count     = count_tokens_fast(slice_c),
			content_hash    = fnv1a_64(slice_c),
		}
	}

	for p_idx in 0 ..< num_paras {
		ps := sc.para_starts[p_idx]
		pe := sc.para_ends[p_idx]
		c_idx := sc.para_chap[p_idx]

		s_start := u32(len(out.sentences))
		split_sentences_in_range(rev_id, bytes, ps, pe, u32(p_idx), c_idx, out)
		s_end := u32(len(out.sentences))

		slice_p := bytes[ps:pe]
		append(&out.paragraphs, Paragraph_Span{
			handle         = Text_Handle{rev_id = rev_id, start_byte = ps, end_byte = pe},
			chapter_index  = c_idx,
			sentence_start = s_start,
			sentence_end   = s_end,
			token_count    = count_tokens_fast(slice_p),
			content_hash   = fnv1a_64(slice_p),
			dialogue_hint  = classify_dialogue_hint(slice_p),
		})

		ch := &out.chapters[c_idx]
		if u32(p_idx) < ch.paragraph_start do ch.paragraph_start = u32(p_idx)
		ch.paragraph_end = u32(p_idx) + 1
		if s_start < s_end {
			if s_start < ch.sentence_start do ch.sentence_start = s_start
			ch.sentence_end = s_end
		}
	}

	for c in 0 ..< num_chaps {
		ch := &out.chapters[c]
		if ch.paragraph_start == max(u32) {
			ch.paragraph_start = u32(num_paras)
			ch.paragraph_end = u32(num_paras)
		}
		if ch.sentence_start == max(u32) {
			ch.sentence_start = u32(len(out.sentences))
			ch.sentence_end = u32(len(out.sentences))
		}
	}

	// Pass 3: Base_Chunks over sentence ranges
	pack_base_chunks(rev_id, bytes, cfg, out)

	return .Ok
}

// ── Local-Edit Incremental Convergence ───────────────────────────────────────
// When an edit occurs inside [edit_start, edit_old_end) yielding new_rev_id,
// reuses unchanged prefix/suffix sentences & paragraphs when boundary topology
// outside the localized envelope is preserved, and otherwise converges identically
// to a full single-pass parse.

local_edit_converge :: proc(
	st: ^Source_Table,
	prev_sub: ^Structural_Substrate,
	new_rev: Rev_Id,
	edit_start: u32,
	edit_old_end: u32,
	edit_new_len: u32,
	cfg: Chunker_Config = DEFAULT_CHUNKER_CONFIG,
	sc: ^Substrate_Scratch,
	out: ^Structural_Substrate,
) -> (status: Resolve_Status, reused_prefix: u32, reused_suffix: u32) {
	new_bytes, ok := source_get_bytes(st, new_rev)
	if !ok do return .Unbound, 0, 0
	prev_bytes, pok := source_get_bytes(st, prev_sub.rev_id)
	if !pok || len(prev_sub.chapters) > 1 || len(prev_sub.paragraphs) < 4 {
		return parse_structural_substrate(st, new_rev, cfg, sc, out), 0, 0
	}

	// Check if edit itself touches a chapter heading or creates a chapter break; if so full parse
	old_len_edit := edit_old_end - edit_start
	delta := i64(edit_new_len) - i64(old_len_edit)
	edit_new_end := u32(i64(edit_start) + i64(edit_new_len))
	if contains_ascii_ci(new_bytes[edit_start:edit_new_end], transmute([]u8)string("chapter ")) ||
	   contains_ascii_ci(prev_bytes[edit_start:edit_old_end], transmute([]u8)string("chapter ")) {
		return parse_structural_substrate(st, new_rev, cfg, sc, out), 0, 0
	}

	// Locate paragraph envelope strictly bounding [edit_start, edit_old_end) with 1-para safety margin
	n_p := len(prev_sub.paragraphs)
	first_aff := 0
	for first_aff < n_p && prev_sub.paragraphs[first_aff].handle.end_byte <= edit_start {
		first_aff += 1
	}
	if first_aff > 0 do first_aff -= 1

	last_aff := first_aff
	for last_aff + 1 < n_p && prev_sub.paragraphs[last_aff].handle.start_byte < edit_old_end {
		last_aff += 1
	}
	if last_aff + 1 < n_p do last_aff += 1

	// Must stay cleanly inside paragraph boundary (edits spanning into 0 or end fall back cleanly)
	if first_aff <= 0 || last_aff >= n_p - 1 {
		return parse_structural_substrate(st, new_rev, cfg, sc, out), 0, 0
	}

	env_old_start := prev_sub.paragraphs[first_aff].handle.start_byte
	env_old_end := prev_sub.paragraphs[last_aff].handle.end_byte
	env_new_end := u32(i64(env_old_end) + delta)

	// Verify blank lines bordering the envelope remain intact in new_bytes
	if env_old_start > 0 && new_bytes[env_old_start - 1] != '\n' {
		return parse_structural_substrate(st, new_rev, cfg, sc, out), 0, 0
	}
	if int(env_new_end) < len(new_bytes) && new_bytes[env_new_end] != '\n' && new_bytes[env_new_end] != '\r' {
		return parse_structural_substrate(st, new_rev, cfg, sc, out), 0, 0
	}

	structural_substrate_clear(out)
	out.rev_id = new_rev
	out.byte_len = u32(len(new_bytes))

	// 1. Copy untouched prefix paragraphs & sentences
	prefix_para_cnt := u32(first_aff)
	for p in 0 ..< prefix_para_cnt {
		sp := prev_sub.paragraphs[p]
		sp.handle.rev_id = new_rev
		append(&out.paragraphs, sp)
	}
	prefix_sent_cnt := prev_sub.paragraphs[first_aff].sentence_start
	for s in 0 ..< prefix_sent_cnt {
		ss := prev_sub.sentences[s]
		ss.handle.rev_id = new_rev
		append(&out.sentences, ss)
	}

	// 2. Parse ONLY the local modified envelope [env_old_start .. env_new_end)
	mid_sub := structural_substrate_init()
	defer structural_substrate_destroy(&mid_sub)
	// Parse slice using local temp sub-revision or directly parse paragraphs/sentences inside [env_old_start .. env_new_end)
	// Even cleaner: scan lines inside [env_old_start .. env_new_end) directly into out!
	p_cur_start := env_old_start
	p_in := false
	pos := env_old_start
	for pos < env_new_end {
		ls := pos
		nl := ls
		for nl < env_new_end && new_bytes[nl] != '\n' do nl += 1
		le := nl + 1 if nl < env_new_end else env_new_end
		ce := nl
		if ce > ls && new_bytes[ce - 1] == '\r' do ce -= 1
		pos = le

		t_s, t_e := trim_byte_range(new_bytes[ls:ce], 0, ce - ls)
		if t_s >= t_e {
			if p_in {
				ps, pe := trim_byte_range(new_bytes, p_cur_start, ls)
				if ps < pe {
					p_idx := u32(len(out.paragraphs))
					s_s := u32(len(out.sentences))
					split_sentences_in_range(new_rev, new_bytes, ps, pe, p_idx, 0, out)
					s_e := u32(len(out.sentences))
					slice_p := new_bytes[ps:pe]
					append(&out.paragraphs, Paragraph_Span{
						handle = Text_Handle{rev_id = new_rev, start_byte = ps, end_byte = pe},
						chapter_index = 0, sentence_start = s_s, sentence_end = s_e,
						token_count = count_tokens_fast(slice_p),
						content_hash = fnv1a_64(slice_p),
						dialogue_hint = classify_dialogue_hint(slice_p),
					})
				}
				p_in = false
			}
			continue
		}
		if !p_in {
			p_in = true
			p_cur_start = ls
		}
	}
	if p_in {
		ps, pe := trim_byte_range(new_bytes, p_cur_start, env_new_end)
		if ps < pe {
			p_idx := u32(len(out.paragraphs))
			s_s := u32(len(out.sentences))
			split_sentences_in_range(new_rev, new_bytes, ps, pe, p_idx, 0, out)
			s_e := u32(len(out.sentences))
			slice_p := new_bytes[ps:pe]
			append(&out.paragraphs, Paragraph_Span{
				handle = Text_Handle{rev_id = new_rev, start_byte = ps, end_byte = pe},
				chapter_index = 0, sentence_start = s_s, sentence_end = s_e,
				token_count = count_tokens_fast(slice_p),
				content_hash = fnv1a_64(slice_p),
				dialogue_hint = classify_dialogue_hint(slice_p),
			})
		}
	}

	// 3. Copy & offset-shift untouched suffix paragraphs & sentences (ZERO byte re-parsing!)
	suf_p_start := last_aff + 1
	suf_s_base := prev_sub.paragraphs[suf_p_start].sentence_start
	sent_delta := i64(len(out.sentences)) - i64(suf_s_base)
	para_delta := i64(len(out.paragraphs)) - i64(suf_p_start)

	for s in suf_s_base ..< u32(len(prev_sub.sentences)) {
		ss := prev_sub.sentences[s]
		ss.handle.rev_id = new_rev
		ss.handle.start_byte = u32(i64(ss.handle.start_byte) + delta)
		ss.handle.end_byte = u32(i64(ss.handle.end_byte) + delta)
		ss.paragraph_index = u32(i64(ss.paragraph_index) + para_delta)
		append(&out.sentences, ss)
	}
	for p in suf_p_start ..< n_p {
		sp := prev_sub.paragraphs[p]
		sp.handle.rev_id = new_rev
		sp.handle.start_byte = u32(i64(sp.handle.start_byte) + delta)
		sp.handle.end_byte = u32(i64(sp.handle.end_byte) + delta)
		sp.sentence_start = u32(i64(sp.sentence_start) + sent_delta)
		sp.sentence_end = u32(i64(sp.sentence_end) + sent_delta)
		append(&out.paragraphs, sp)
	}

	// Single chapter update
	ds, de := trim_byte_range(new_bytes, 0, u32(len(new_bytes)))
	append(&out.chapters, Chapter_Span{
		handle          = Text_Handle{rev_id = new_rev, start_byte = ds, end_byte = de},
		title_handle    = Text_Handle{rev_id = new_rev, start_byte = ds, end_byte = ds},
		paragraph_start = 0,
		paragraph_end   = u32(len(out.paragraphs)),
		sentence_start  = 0,
		sentence_end    = u32(len(out.sentences)),
		token_count     = count_tokens_fast(new_bytes[ds:de]),
		content_hash    = fnv1a_64(new_bytes[ds:de]),
	})

	pack_base_chunks(new_rev, new_bytes, cfg, out)
	suf_reused := u32(len(prev_sub.sentences)) - suf_s_base
	return .Ok, prefix_sent_cnt, suf_reused
}
