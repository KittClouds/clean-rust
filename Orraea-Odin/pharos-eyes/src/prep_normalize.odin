package pharos_eyes

import "core:unicode"
import "core:unicode/utf8"
import sub "../../pharos-substrate/src"
import df2 "../../dragonfly-spanner/src"

// ── Exact 46-Word LEGACY_STOP_WORDS (from dragonfly-alex/src/lib.rs) ─────────

LEGACY_STOP_WORDS := [?]string{
	"mr", "mrs", "ms", "dr", "prof", "sir", "lady", "lord", "king", "queen", "the", "of", "and",
	"a", "an", "to", "in", "on", "for", "at", "by", "is", "it", "as", "be", "was", "are", "been",
	"with", "from", "into", "that", "this", "has", "have", "had", "his", "her", "its", "their",
	"chapter", "section", "profile", "profiles", "summary", "height", "species", "visuals", "vibe",
	"notes",
}

// ── Normalization Primitives ─────────────────────────────────────────────────

is_joiner_rune :: #force_inline proc "contextless" (r: rune) -> bool {
	switch r {
	case '\'', '\u2019', '\u2018', '-', '\u2013', '\u2014', '\u00B7', '.', '_', '/', '#', '&':
		return true
	}
	return false
}

map_norm_rune :: proc(r: rune, profile: Norm_Profile) -> (mapped: rune, keep: bool) {
	switch r {
	case '\u2019', '\u2018':
		return '\'', true
	case '\u2013', '\u2014':
		return '-', true
	}
	if r < 0x80 {
		b := u8(r)
		if b >= 'A' && b <= 'Z' do return rune(b + 32), true
		if (b >= 'a' && b <= 'z') || (b >= '0' && b <= '9') do return r, true
		if is_joiner_rune(r) do return r, true
		if b == ' ' || b == '\t' || b == '\n' || b == '\r' || b == 0x0B || b == 0x0C {
			return ' ', true
		}
		return 0, false
	}
	if r == '\u00A0' || unicode.is_white_space(r) {
		return ' ', true
	}
	if profile == .Alex_Surface_V1 {
		// Alex_Surface_V1 accepts only ASCII alphanumeric/ws + joiners (exact dragonfly-alex parity)
		return r, is_joiner_rune(r)
	}
	// Pharos_Unicode_V3 preserves Unicode alphanumeric scalars with explicit scalar lowercasing
	if is_joiner_rune(r) do return r, true
	if unicode.is_letter(r) || unicode.is_number(r) {
		return unicode.to_lower(r), true
	}
	return 0, false
}

@(private)
strip_possessive_bytes :: #force_inline proc "contextless" (tok: []u8) -> []u8 {
	n := len(tok)
	if n >= 2 && tok[n - 2] == '\'' && tok[n - 1] == 's' do return tok[:n - 2]
	if n >= 2 && tok[n - 2] == 's' && tok[n - 1] == '\'' do return tok[:n - 1]
	return tok
}

is_stop_word_bytes :: proc "contextless" (tok: []u8) -> bool {
	s := strip_possessive_bytes(tok)
	if len(s) == 0 do return false
	for sw in LEGACY_STOP_WORDS {
		if len(sw) != len(s) do continue
		sb := transmute([]u8)sw
		eq := true
		for i in 0 ..< len(s) {
			if s[i] != sb[i] { eq = false; break }
		}
		if eq do return true
	}
	return false
}

// ── Shared Preparation + Tight Parallel Raw Coordinate Map ───────────────────
// Kills dragonfly-alex's single-offset trailing whitespace/punctuation bleed bug!
// For any matched normalized span [n_s, n_e), exact raw UTF-8 slice is ALWAYS:
//   raw_start = prep.base_raw_byte + prep.norm_raw_start[n_s]
//   raw_end   = prep.base_raw_byte + prep.norm_raw_end[n_e - 1]

prepared_source_init :: proc() -> Prepared_Source {
	return Prepared_Source{
		norm_bytes     = make([dynamic]u8, 0, 8192),
		norm_raw_start = make([dynamic]u32, 0, 8192),
		norm_raw_end   = make([dynamic]u32, 0, 8192),
		tokens         = make([dynamic]Prepared_Token, 0, 1024),
		df2_tokens     = make([dynamic]df2.Token, 0, 1024),
		df2_regions    = make([dynamic]df2.Region, 0, 128),
	}
}

prepared_source_clear :: proc(p: ^Prepared_Source) {
	clear(&p.norm_bytes)
	clear(&p.norm_raw_start)
	clear(&p.norm_raw_end)
	clear(&p.tokens)
	clear(&p.df2_tokens)
	clear(&p.df2_regions)
}

prepared_source_destroy :: proc(p: ^Prepared_Source) {
	delete(p.norm_bytes)
	delete(p.norm_raw_start)
	delete(p.norm_raw_end)
	delete(p.tokens)
	delete(p.df2_tokens)
	delete(p.df2_regions)
	p^ = {}
}

fnv1a_32_bytes :: #force_inline proc "contextless" (b: []u8) -> u32 {
	h: u32 = 0x811c9dc5
	for c in b {
		h ~= u32(c)
		h *= 0x01000193
	}
	return h
}

@(private)
detect_scope_class_bits :: proc "contextless" (raw_slice: []u8) -> u64 {
	cls: u64 = 0
	for b in raw_slice {
		switch b {
		case '(', '[', '{': cls |= u64(1) << CLASS_SCOPE_OPEN
		case ')', ']', '}': cls |= u64(1) << CLASS_SCOPE_CLOSE
		}
	}
	return cls
}

// Prepare raw UTF-8 slice into canonical norm_bytes + exact (norm_raw_start, norm_raw_end) +
// tokens[] + df2.Token[]/Region[]. Zero steady-state allocations once buffers are warm.
prepare_source :: proc(
	p: ^Prepared_Source,
	rev_id: sub.Rev_Id,
	base_raw_byte: u32,
	raw_bytes: []u8,
	profile: Norm_Profile,
	sub_opt: ^sub.Structural_Substrate = nil,
	core_lo: u32 = 0,
	core_hi: u32 = max(u32),
) {
	prepared_source_clear(p)
	p.rev_id = rev_id
	p.base_raw_byte = base_raw_byte
	p.profile = profile

	n := u32(len(raw_bytes))
	if n == 0 do return

	last_was_space := true
	i: u32 = 0
	for i < n {
		r_s := i
		r: rune
		r_len: u32
		if raw_bytes[i] < 0x80 {
			r = rune(raw_bytes[i])
			r_len = 1
		} else {
			dec, w := utf8.decode_rune_in_bytes(raw_bytes[i:])
			if w <= 0 {
				r = 0xFFFD
				r_len = 1
			} else {
				r = dec
				r_len = u32(w)
			}
		}
		r_e := r_s + r_len
		i = r_e

		mapped, keep := map_norm_rune(r, profile)
		if keep {
			if mapped == ' ' {
				if !last_was_space {
					append(&p.norm_bytes, ' ')
					append(&p.norm_raw_start, r_s)
					append(&p.norm_raw_end, r_e)
					last_was_space = true
				}
			} else if mapped < 0x80 {
				append(&p.norm_bytes, u8(mapped))
				append(&p.norm_raw_start, r_s)
				append(&p.norm_raw_end, r_e)
				last_was_space = false
			} else {
				encoded, enc_len := utf8.encode_rune(mapped)
				for k in 0 ..< enc_len {
					append(&p.norm_bytes, encoded[k])
					append(&p.norm_raw_start, r_s)
					append(&p.norm_raw_end, r_e)
				}
				last_was_space = false
			}
		} else if !last_was_space {
			append(&p.norm_bytes, ' ')
			append(&p.norm_raw_start, r_s)
			append(&p.norm_raw_end, r_e)
			last_was_space = true
		}
	}

	// Trim trailing collapsed space identically on norm_bytes & both raw coordinate arrays
	for len(p.norm_bytes) > 0 && p.norm_bytes[len(p.norm_bytes) - 1] == ' ' {
		pop(&p.norm_bytes)
		pop(&p.norm_raw_start)
		pop(&p.norm_raw_end)
	}

	// Extract tokens (whitespace-delimited in norm_bytes) & tight raw coordinates
	m := u32(len(p.norm_bytes))
	pos: u32 = 0
	for pos < m {
		for pos < m && p.norm_bytes[pos] == ' ' do pos += 1
		if pos >= m do break
		ts := pos
		for pos < m && p.norm_bytes[pos] != ' ' do pos += 1
		te := pos

		raw_s := base_raw_byte + p.norm_raw_start[ts]
		raw_e := base_raw_byte + p.norm_raw_end[te - 1]
		tok_norm := p.norm_bytes[ts:te]
		stop_w := is_stop_word_bytes(tok_norm)
		tok_id := fnv1a_32_bytes(tok_norm)

		// Detect VPA open/close delimiters right inside the raw token byte neighborhood
		rel_s := raw_s - base_raw_byte
		rel_e := raw_e - base_raw_byte
		cls := detect_scope_class_bits(raw_bytes[rel_s:rel_e])
		// Check adjacent non-space stripped punctuation inside raw slice just before/after token
		if rel_s > 0 {
			prev_c := raw_bytes[rel_s - 1]
			if prev_c == '(' || prev_c == '[' || prev_c == '{' do cls |= u64(1) << CLASS_SCOPE_OPEN
			else if prev_c == ')' || prev_c == ']' || prev_c == '}' do cls |= u64(1) << CLASS_SCOPE_CLOSE
		}
		if rel_e < n {
			next_c := raw_bytes[rel_e]
			if next_c == '(' || next_c == '[' || next_c == '{' do cls |= u64(1) << CLASS_SCOPE_OPEN
			else if next_c == ')' || next_c == ']' || next_c == '}' do cls |= u64(1) << CLASS_SCOPE_CLOSE
		}

		df2_t := df2.Token{
			id      = tok_id,
			start   = raw_s,
			end     = raw_e,
			classes = cls,
		}
		append(&p.tokens, Prepared_Token{
			tok          = df2_t,
			norm_start   = ts,
			norm_end     = te,
			is_stop_word = stop_w,
		})
		append(&p.df2_tokens, df2_t)
	}

	// Build contiguous non-empty regions for dragonfly-spanner (from substrate sentences/paragraphs or 1 region)
	nt := u32(len(p.tokens))
	if nt == 0 do return
	if sub_opt != nil && len(sub_opt.sentences) > 0 {
		// Partition p.tokens strictly according to sentence boundaries inside [base_raw_byte .. base_raw_byte + n)
		slice_abs_end := base_raw_byte + n
		_ = core_lo; _ = core_hi
		first_tok: u32 = 0
		n_sent := len(sub_opt.sentences)
		s_idx := 0
		for s_idx < n_sent && sub_opt.sentences[s_idx].handle.end_byte <= p.tokens[0].tok.start {
			s_idx += 1
		}
		for s_idx < n_sent && first_tok < nt {
			sh := sub_opt.sentences[s_idx].handle
			if sh.start_byte >= slice_abs_end do break
			cur_end := first_tok
			for cur_end < nt && p.tokens[cur_end].tok.end <= sh.end_byte {
				cur_end += 1
			}
			if cur_end > first_tok {
				append(&p.df2_regions, df2.Region{first = first_tok, end = cur_end})
				first_tok = cur_end
			}
			s_idx += 1
		}
		if first_tok < nt {
			append(&p.df2_regions, df2.Region{first = first_tok, end = nt})
		}
	} else {
		append(&p.df2_regions, df2.Region{first = 0, end = nt})
	}
}

// Legacy helper returning normalized slice into caller buffer (no heap allocs needed for admission)
normalize_into :: proc(raw: []u8, profile: Norm_Profile, out: ^[dynamic]u8) {
	clear(out)
	last_was_space := true
	i := 0
	n := len(raw)
	for i < n {
		r: rune
		r_len: int
		if raw[i] < 0x80 {
			r = rune(raw[i])
			r_len = 1
		} else {
			dec, w := utf8.decode_rune_in_bytes(raw[i:])
			if w <= 0 { dec = 0xFFFD; w = 1 }
			r = dec
			r_len = w
		}
		i += r_len
		mapped, keep := map_norm_rune(r, profile)
		if keep {
			if mapped == ' ' {
				if !last_was_space {
					append(out, ' ')
					last_was_space = true
				}
			} else if mapped < 0x80 {
				append(out, u8(mapped))
				last_was_space = false
			} else {
				encoded, enc_len := utf8.encode_rune(mapped)
				append(out, ..encoded[:enc_len])
				last_was_space = false
			}
		} else if !last_was_space {
			append(out, ' ')
			last_was_space = true
		}
	}
	for len(out^) > 0 && out^[len(out^) - 1] == ' ' {
		pop(out)
	}
}

// Exact admission contract matching dragonfly-alex::admit (and Pharos_Unicode_V3 removing 4-token cap)
admit_surface :: proc(
	surface: string,
	profile: Norm_Profile,
	out_pattern: ^[dynamic]u8,
	out_phrase_key: ^[dynamic]u8,
) -> Surface_Refusal {
	clear(out_pattern)
	clear(out_phrase_key)
	normalize_into(transmute([]u8)surface, profile, out_pattern)
	if len(out_pattern^) == 0 {
		return .Empty
	}

	// Build meaningful tokens joined by '\x01'
	n := len(out_pattern^)
	tok_cnt := 0
	pos := 0
	for pos < n {
		for pos < n && out_pattern^[pos] == ' ' do pos += 1
		if pos >= n do break
		ts := pos
		for pos < n && out_pattern^[pos] != ' ' do pos += 1
		te := pos
		tok := out_pattern^[ts:te]
		if !is_stop_word_bytes(tok) {
			if tok_cnt > 0 {
				append(out_phrase_key, 0x01)
			}
			append(out_phrase_key, ..tok)
			tok_cnt += 1
		}
	}

	if tok_cnt == 0 {
		return .No_Meaningful_Token
	}
	if profile == .Alex_Surface_V1 && tok_cnt > MAX_PHRASE_TOKENS_V1 {
		return .Too_Many_Tokens
	}
	if len(out_pattern^) > MAX_SURFACE_BYTES {
		return .Too_Long
	}
	return .None
}

// Port of dragonfly-alex generate_auto_aliases
generate_auto_aliases :: proc(label: string, kind: Entity_Kind, profile: Norm_Profile = .Alex_Surface_V1) -> [dynamic]string {
	norm := make([dynamic]u8, 0, len(label), context.temp_allocator)
	normalize_into(transmute([]u8)label, profile, &norm)

	// Extract meaningful tokens
	toks := make([dynamic]string, 0, 8, context.temp_allocator)
	pos := 0
	n := len(norm)
	for pos < n {
		for pos < n && norm[pos] == ' ' do pos += 1
		if pos >= n do break
		ts := pos
		for pos < n && norm[pos] != ' ' do pos += 1
		te := pos
		t := norm[ts:te]
		if !is_stop_word_bytes(t) {
			append(&toks, string(t))
		}
	}

	aliases := make([dynamic]string, 0, 4, context.temp_allocator)
	if len(toks) <= 1 do return aliases

	first := toks[0]
	last := toks[len(toks) - 1]
	add_unique :: proc(list: ^[dynamic]string, val: string) {
		for existing in list^ {
			if existing == val do return
		}
		append(list, val)
	}

	if kind == .Character || kind == .Npc {
		if len(last) >= 3 do add_unique(&aliases, last)
		if len(toks) >= 3 && first != last {
			buf := make([]u8, len(first) + 1 + len(last), context.temp_allocator)
			copy(buf, first)
			buf[len(first)] = ' '
			copy(buf[len(first) + 1:], last)
			add_unique(&aliases, string(buf))
		}
		if len(first) >= 4 && first != last do add_unique(&aliases, first)
	}
	if kind == .Faction || kind == .Organization {
		acro := make([]u8, len(toks), context.temp_allocator)
		ai := 0
		for t in toks {
			if len(t) > 0 {
				acro[ai] = t[0]
				ai += 1
			}
		}
		if ai >= 2 && ai <= 5 do add_unique(&aliases, string(acro[:ai]))
		if len(last) >= 4 do add_unique(&aliases, last)
	}
	if kind == .Location && len(first) >= 4 {
		add_unique(&aliases, first)
	}
	return aliases
}

// ── Tight UTF-8 Half-Open Byte Mapper ────────────────────────────────────────

map_norm_span_to_raw :: #force_inline proc "contextless" (p: ^Prepared_Source, n_s, n_e: u32) -> (raw_s, raw_e: u32) {
	if n_s >= n_e || int(n_e) > len(p.norm_raw_end) {
		return p.base_raw_byte, p.base_raw_byte
	}
	return p.base_raw_byte + p.norm_raw_start[n_s], p.base_raw_byte + p.norm_raw_end[n_e - 1]
}
