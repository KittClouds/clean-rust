package syve_weave

// Zero-allocation raw token extraction, COMPOUND_V02 whole-identifier canonicalizer,
// M04.2b protected-ID ASCII inflectional stemmer, and Structural_Cue classifier.

MAX_TOK_LEN :: 96

Raw_Token_Span :: struct {
	start: int,
	end:   int,
}

@(private)
is_ascii_alpha :: #force_inline proc "contextless" (b: u8) -> bool {
	return (b >= 'a' && b <= 'z') || (b >= 'A' && b <= 'Z')
}

@(private)
is_ascii_upper :: #force_inline proc "contextless" (b: u8) -> bool {
	return b >= 'A' && b <= 'Z'
}

@(private)
is_ascii_lower :: #force_inline proc "contextless" (b: u8) -> bool {
	return b >= 'a' && b <= 'z'
}

@(private)
is_ascii_digit :: #force_inline proc "contextless" (b: u8) -> bool {
	return b >= '0' && b <= '9'
}

@(private)
is_core_tok_byte :: #force_inline proc "contextless" (b: u8) -> bool {
	return is_ascii_alpha(b) || is_ascii_digit(b) || b == '_' || b >= 0x80
}

@(private)
to_lower_ascii :: #force_inline proc "contextless" (b: u8) -> u8 {
	return b + 32 if is_ascii_upper(b) else b
}

// Namespaced 64-bit FNV-1a hash: guaranteed distinct across namespaces 0x00..0x03.
ns_hash64 :: proc "contextless" (ns: u8, key: []u8) -> u64 {
	h: u64 = 14695981039346656037
	h ~= u64(ns)
	h *= 1099511628211
	h ~= u64(0xFF)
	h *= 1099511628211
	for b in key {
		h ~= u64(b)
		h *= 1099511628211
	}
	if h == 0 do h = 1
	return h
}

// Advance one whole token span in `text` starting at `pos^`.
// Preserves internal '-' when bounded on both sides by core token bytes (for kebab-case identifiers & hyphenated prose);
// splits cleanly on '.', ':', '/', whitespace, and punctuation so filenames (REPORT.md) and method calls (idx.search) are never glued!
next_raw_token :: proc "contextless" (text: string, pos: ^int) -> (span: Raw_Token_Span, ok: bool) {
	n := len(text)
	i := pos^
	for i < n && !is_core_tok_byte(text[i]) {
		i += 1
	}
	if i >= n {
		pos^ = n
		return {}, false
	}
	start := i
	for i < n {
		b := text[i]
		if is_core_tok_byte(b) {
			i += 1
			continue
		}
		// Internal '-' bounded by core token byte on right (kebab-case IDs like mesh-relay-z0, prose like real-time)
		if b == '-' && i + 1 < n && is_core_tok_byte(text[i + 1]) {
			i += 1
			continue
		}
		break
	}
	pos^ = i
	return Raw_Token_Span{start = start, end = i}, true
}

// Classify whether a raw token is a compound / identifier (COMPOUND_V02).
// True iff token contains '_', '-', '.', ':', any digit, or CamelCase transition.
is_compound_identifier :: proc "contextless" (raw: string) -> bool {
	has_lower := false
	has_upper := false
	for i in 0 ..< len(raw) {
		b := raw[i]
		if b == '_' || b == '-' || b == '.' || b == ':' || is_ascii_digit(b) {
			return true
		}
		if is_ascii_lower(b) do has_lower = true
		if is_ascii_upper(b) {
			if has_lower do return true // camelCase or PascalCase second word (aB)
			if has_upper && i + 1 < len(raw) && is_ascii_lower(raw[i + 1]) {
				return true // AcronymPrefix like HTMLParser
			}
			has_upper = true
		}
	}
	return false
}

// True iff token contains an internal '-' separator.
has_internal_hyphen :: proc "contextless" (raw: string) -> bool {
	for i in 0 ..< len(raw) {
		if raw[i] == '-' do return true
	}
	return false
}

// True iff token contains '-' and every non-hyphen byte is pure ASCII alphabetic (for DIAGNOSTIC_ONLY R2-H).
is_pure_alpha_hyphen :: proc "contextless" (raw: string) -> bool {
	has_hyphen := false
	has_alpha  := false
	for i in 0 ..< len(raw) {
		b := raw[i]
		if b == '-' {
			has_hyphen = true
		} else if is_ascii_alpha(b) {
			has_alpha = true
		} else {
			return false
		}
	}
	return has_hyphen && has_alpha
}

// Lowercase raw token into buf (clamped to MAX_TOK_LEN).
write_lowercased :: proc "contextless" (raw: string, buf: ^[MAX_TOK_LEN]u8) -> int {
	lim := min(len(raw), MAX_TOK_LEN)
	for i in 0 ..< lim {
		buf[i] = to_lower_ascii(raw[i])
	}
	return lim
}

// COMPOUND_V02 Key 2 (0x02): Separator-normalized whole-identifier canonical form.
// Splits on '_', '-', '.', '::', and CamelCase transitions, joining lowercased segments with '_'.
// FastBoundaryEngine / fast-boundary-engine / fast_boundary_engine -> "fast_boundary_engine".
write_sep_normalized :: proc "contextless" (raw: string, buf: ^[MAX_TOK_LEN]u8) -> int {
	w := 0
	prev_sep := true
	n := len(raw)
	for i := 0; i < n && w < MAX_TOK_LEN; i += 1 {
		b := raw[i]
		if b == '_' || b == '-' || b == '.' || b == ':' {
			if !prev_sep && w < MAX_TOK_LEN {
				buf[w] = '_'
				w += 1
				prev_sep = true
			}
			continue
		}
		// CamelCase boundary detection: lower -> Upper, or Upper -> Upper followed by lower (HTMLParser -> html_parser)
		if !prev_sep && is_ascii_upper(b) && i > 0 {
			prev := raw[i - 1]
			camel_split := is_ascii_lower(prev) || (is_ascii_upper(prev) && i + 1 < n && is_ascii_lower(raw[i + 1]))
			if camel_split && w < MAX_TOK_LEN {
				buf[w] = '_'
				w += 1
			}
		}
		if w < MAX_TOK_LEN {
			buf[w] = to_lower_ascii(b)
			w += 1
			prev_sep = false
		}
	}
	for w > 0 && buf[w - 1] == '_' {
		w -= 1
	}
	return w
}

// COMPOUND_V02 Key 3 (0x03): Separator-stripped fused whole-identifier canonical alias.
// mesh_relay_z0 / mesh-relay-z0 / MeshRelayZ0 -> "meshrelayz0".
write_fused_canonical :: proc "contextless" (raw: string, buf: ^[MAX_TOK_LEN]u8) -> int {
	w := 0
	for i := 0; i < len(raw) && w < MAX_TOK_LEN; i += 1 {
		b := raw[i]
		if b == '_' || b == '-' || b == '.' || b == ':' do continue
		buf[w] = to_lower_ascii(b)
		w += 1
	}
	return w
}

// Protected-ID check for M04.2b: bypass identifiers, digits, CamelCase, ALL-CAPS, non-ASCII, or len < 4.
is_stem_eligible :: proc "contextless" (raw: string) -> bool {
	if len(raw) < 4 || len(raw) > MAX_TOK_LEN do return false
	all_upper := true
	for i in 0 ..< len(raw) {
		b := raw[i]
		if !is_ascii_alpha(b) do return false
		if is_ascii_lower(b) do all_upper = false
	}
	if all_upper do return false
	if is_compound_identifier(raw) do return false
	return true
}

@(private)
is_vowel :: #force_inline proc "contextless" (b: u8) -> bool {
	return b == 'a' || b == 'e' || b == 'i' || b == 'o' || b == 'u'
}

@(private)
ends_with :: #force_inline proc "contextless" (buf: []u8, suf: string) -> bool {
	if len(buf) < len(suf) do return false
	off := len(buf) - len(suf)
	for i in 0 ..< len(suf) {
		if buf[off + i] != suf[i] do return false
	}
	return true
}

@(private)
collapse_double_consonant :: proc "contextless" (buf: []u8, n: int) -> int {
	if n >= 4 && buf[n - 1] == buf[n - 2] {
		c := buf[n - 1]
		if c == 'b' || c == 'd' || c == 'g' || c == 'm' || c == 'n' || c == 'p' || c == 'r' || c == 't' {
			return n - 1
		}
	}
	return n
}

// Zero-alloc M04.2b ASCII inflectional stemmer (runs strictly inside namespace 0x01).
// Guarantees bidirectional conflation (e.g., cache/caches/cached/caching -> "cach",
// verify/verifies/verified/verifying -> "verify", node/nodes -> "node", index/indexes/indexed/indexing -> "index").
stem_ascii_inflection :: proc "contextless" (raw: string, out_buf: ^[MAX_TOK_LEN]u8) -> (out_len: int, eligible: bool) {
	if !is_stem_eligible(raw) do return 0, false
	n := write_lowercased(raw, out_buf)
	if n < 4 do return 0, false

	// 1. Plurals / 3rd-person singular
	if n >= 5 && ends_with(out_buf[:n], "ies") {
		out_buf[n - 3] = 'y'
		n -= 2
	} else if n >= 6 && (ends_with(out_buf[:n], "sses") || ends_with(out_buf[:n], "shes") ||
		ends_with(out_buf[:n], "xes") || ends_with(out_buf[:n], "zes") || ends_with(out_buf[:n], "tches")) {
		n -= 2
	} else if n >= 4 && out_buf[n - 1] == 's' &&
		!ends_with(out_buf[:n], "ss") && !ends_with(out_buf[:n], "us") && !ends_with(out_buf[:n], "is") {
		n -= 1
	}

	// 2. Past / progressive (-ied, -ed, -ing)
	if n >= 5 && ends_with(out_buf[:n], "ied") {
		out_buf[n - 3] = 'y'
		n -= 2
	} else if n >= 6 && ends_with(out_buf[:n], "ing") {
		n -= 3
		n = collapse_double_consonant(out_buf[:], n)
	} else if n >= 5 && ends_with(out_buf[:n], "ed") && !ends_with(out_buf[:n], "eed") {
		n -= 2
		n = collapse_double_consonant(out_buf[:], n)
	}

	// 3. Trailing silent '-e' canonicalization inside namespace 0x01 for len >= 5
	// Unifies cache/caches/cached/caching -> "cach" and parse/parses/parsed/parsing -> "pars"
	// while keeping 4-letter words (node, code, file) intact!
	if n >= 5 && out_buf[n - 1] == 'e' && !is_vowel(out_buf[n - 2]) {
		n -= 1
	}

	if n < 3 do return 0, false
	return n, true
}

// Decoupled structural cue classifier: preserves negation/copula/preposition/temporal operators
// inside Query_Plan with Group_Role.Structural_Cue for downstream Ring 3 (dragonfly-spanner).
is_structural_cue :: proc "contextless" (lower: string) -> bool {
	switch lower {
	case "not", "no", "never", "without", "unless", "except",
	     "by", "was", "were", "is", "are", "be", "been",
	     "before", "after", "during", "until", "since",
	     "only", "than", "between", "from", "to":
		return true
	}
	return false
}
