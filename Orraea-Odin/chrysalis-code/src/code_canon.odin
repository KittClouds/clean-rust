package chrysalis_code

import "core:math/bits"

MAX_CANON_LEN :: 128
MAX_QUERY_LEN :: 32

// Fast ASCII char -> 64-bit hash bit LUT (same low-collision layout as Chrysalis-X).
@(rodata)
CODE_HASH_BIT := [128]u8{
	// 0..31
	0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15,
	16, 17, 18, 19, 20, 21, 22, 23, 24, 25, 26, 27, 28, 29, 30, 31,
	// 32..47
	52, 53, 54, 55, 56, 57, 58, 59, 60, 61, 62, 63, 52, 53, 54, 55,
	// 48..57 ('0'..'9')
	52, 53, 54, 55, 56, 57, 58, 59, 60, 61,
	// 58..64 (':' = 62)
	62, 63, 62, 63, 62, 63, 63,
	// 65..90 ('A'..'Z' -> folded to same 0..25 bits as 'a'..'z'!)
	0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13,
	14, 15, 16, 17, 18, 19, 20, 21, 22, 23, 24, 25,
	// 91..96 ('_' = 63)
	52, 53, 54, 55, 63, 56,
	// 97..122 ('a'..'z' -> 0..25)
	0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13,
	14, 15, 16, 17, 18, 19, 20, 21, 22, 23, 24, 25,
	// 123..127
	57, 58, 59, 60, 61,
}

ascii_lower :: #force_inline proc "contextless" (b: u8) -> u8 {
	if b >= 'A' && b <= 'Z' { return b + 32 }
	return b
}

is_ascii_upper :: #force_inline proc "contextless" (b: u8) -> bool {
	return b >= 'A' && b <= 'Z'
}

is_ascii_lower :: #force_inline proc "contextless" (b: u8) -> bool {
	return b >= 'a' && b <= 'z'
}

is_ascii_alnum :: #force_inline proc "contextless" (b: u8) -> bool {
	return (b >= 'a' && b <= 'z') || (b >= 'A' && b <= 'Z') || (b >= '0' && b <= '9')
}

code_char_bit :: #force_inline proc "contextless" (b: u8) -> u64 {
	if b < 128 {
		return u64(1) << u64(CODE_HASH_BIT[b])
	}
	return u64(1) << u64((u32(b) * u32(0x9E37_79B1)) >> 26)
}

compute_bytes_mask :: proc "contextless" (bs: []u8) -> u64 {
	m := u64(0)
	for b in bs {
		m |= code_char_bit(b)
	}
	return m
}

// Result of canonicalizing a code symbol ONCE (eliminating 6x key amplification!).
Canonical_Symbol :: struct {
	canon_buf:     [MAX_CANON_LEN]u8, // Lowercase leaf with '_' stripped (e.g. "fastboundaryengine")
	canon_len:     u16,
	leaf_start:    u16,               // Byte offset of unqualified leaf in original qualified string
	char_mask:     u64,               // Full bitmask of canonical leaf chars
	hump_mask:     u64,               // Bitmask of CamelCase / '_' / '::' segment-start chars across full symbol
	boundary_bits: u32,               // Bit i set iff canon_buf[i] starts a word/camel segment (i < 32)
}

// Single-pass canonicalizer:
//   - Finds last '::', '.', or '/' to locate unqualified leaf name (`leaf_start`).
//   - Extracts `hump_mask` across qualifier segments AND leaf humps so both `FBE` and `auth::open` prune in 1 instruction!
//   - Folds leaf to lowercase without '_' (so `FastBoundaryEngine` == `fast_boundary_engine`) and records `boundary_bits`.
canonicalize_symbol :: proc "contextless" (orig: string) -> Canonical_Symbol {
	res: Canonical_Symbol
	n := len(orig)
	if n == 0 { return res }

	// 1. Locate start of unqualified leaf name (after last "::", ".", or "/")
	leaf_start := 0
	for i := 0; i < n; i += 1 {
		b := orig[i]
		if b == ':' && i + 1 < n && orig[i + 1] == ':' {
			leaf_start = i + 2
			i += 1
		} else if b == '.' || b == '/' {
			leaf_start = i + 1
		}
	}
	res.leaf_start = u16(leaf_start)

	// 2. Record hump_mask bits from qualifier segments (first char of each segment + camel humps)
	prev_sep := true
	prev_lower := false
	for i := 0; i < leaf_start; i += 1 {
		b := orig[i]
		if !is_ascii_alnum(b) {
			prev_sep = true
			prev_lower = false
			continue
		}
		if prev_sep || (is_ascii_upper(b) && prev_lower) {
			res.hump_mask |= code_char_bit(ascii_lower(b))
		}
		prev_sep = false
		prev_lower = is_ascii_lower(b)
	}

	// 3. Canonicalize leaf (lowercase, strip '_') and mark exact CamelCase / '_' segment boundaries!
	out_i := 0
	prev_sep = true
	prev_lower = false
	for i := leaf_start; i < n && out_i < MAX_CANON_LEN; i += 1 {
		b := orig[i]
		if b == '_' {
			prev_sep = true
			prev_lower = false
			continue
		}
		lb := ascii_lower(b)
		is_boundary := prev_sep || (is_ascii_upper(b) && prev_lower)
		if !is_boundary && is_ascii_upper(b) && i + 1 < n && is_ascii_lower(orig[i + 1]) {
			// Acronym boundary like "HTTPServer" -> 'S' starts "Server"
			is_boundary = true
		}
		res.canon_buf[out_i] = lb
		res.char_mask |= code_char_bit(lb)
		if is_boundary {
			res.hump_mask |= code_char_bit(lb)
			if out_i < 32 {
				res.boundary_bits |= u32(1) << uint(out_i)
			}
		}
		out_i += 1
		prev_sep = false
		prev_lower = is_ascii_lower(b)
	}
	res.canon_len = u16(out_i)
	return res
}

// Canonicalize a query segment (lowercase, strip '_').
canonicalize_query_seg :: proc "contextless" (seg: string, dst: []u8) -> int {
	w := 0
	for i in 0..<len(seg) {
		b := seg[i]
		if b == '_' { continue }
		if w >= len(dst) { break }
		dst[w] = ascii_lower(b)
		w += 1
	}
	return w
}

// Checks whether `q_canon` matches `sym_canon` as a CamelCase/word-boundary acronym or prefix-of-segments subsequence.
// Returns (matched, score_bonus): higher bonus when every query char lands on a segment boundary (`boundary_bits`).
match_camel_hump :: proc "contextless" (q_canon, sym_canon: []u8, boundary_bits: u32) -> (ok: bool, boundary_hits: u16) {
	qn := len(q_canon)
	sn := len(sym_canon)
	if qn == 0 || qn > sn { return false, 0 }

	// Fast path: match first char at position 0 (must anchor at start of symbol for crisp code acronym matching)
	if sym_canon[0] != q_canon[0] { return false, 0 }
	qi := 1
	bh := u16(1)
	si := 1

	// Greedily prefer boundary hits, allowing intra-segment continuation (e.g. "FastB" or "FBE")
	for qi < qn && si < sn {
		qc := q_canon[qi]
		// First try jumping to next matching segment boundary if one exists
		found_b := false
		if si < 32 {
			rem := boundary_bits >> uint(si)
			for rem != 0 {
				off := int(bits.trailing_zeros(rem))
				pos := si + off
				if pos >= sn { break }
				if sym_canon[pos] == qc {
					si = pos + 1
					qi += 1
					bh += 1
					found_b = true
					break
				}
				rem &= rem - 1
			}
		}
		if found_b { continue }

		// Otherwise allow contiguous character continuation inside current segment
		if sym_canon[si] == qc {
			si += 1
			qi += 1
			continue
		}

		// Or scan forward for any boundary >= 32
		found_late := false
		for p := max(si, 32); p < sn; p += 1 {
			if sym_canon[p] == qc {
				si = p + 1
				qi += 1
				found_late = true
				break
			}
		}
		if !found_late { return false, 0 }
	}
	return qi == qn, bh
}

// Zero-overhead CamelHump matcher directly on an already-sliced leaf string (avoids 256B Canonical_Symbol struct init).
match_camel_hump_leaf :: #force_inline proc "contextless" (q_canon: []u8, orig_leaf: string, boundary_bits: u32) -> (ok: bool, boundary_hits: u16) {
	if len(q_canon) == 0 || len(orig_leaf) == 0 { return false, 0 }
	buf: [MAX_CANON_LEN]u8
	w := 0
	for i in 0..<len(orig_leaf) {
		b := orig_leaf[i]
		if b == '_' { continue }
		if w >= MAX_CANON_LEN { break }
		buf[w] = ascii_lower(b)
		w += 1
	}
	return match_camel_hump(q_canon, buf[:w], boundary_bits)
}

// Matches a multi-segment qualified query like "auth::open" or "f::a::FBE" against `orig` (e.g. "foundry::authority::FastBoundaryEngine::open").
// Each query segment (split on "::", ".", or "/") must match an ordered qualifier/leaf segment in `orig`
// via case-insensitive prefix or CamelHump subsequence!
match_qualified_segments :: proc "contextless" (query: string, orig: string) -> (ok: bool, exact_segs: u16) {
	// Parse query segments into stack slices (max 8 segments)
	Seg :: struct { start, end: int }
	q_segs: [8]Seg
	qn := 0
	i := 0
	for i < len(query) && qn < 8 {
		for i < len(query) && (query[i] == ':' || query[i] == '.' || query[i] == '/') { i += 1 }
		if i >= len(query) { break }
		s := i
		for i < len(query) && query[i] != ':' && query[i] != '.' && query[i] != '/' { i += 1 }
		q_segs[qn] = Seg{s, i}
		qn += 1
	}
	if qn == 0 { return false, 0 }

	o_segs: [16]Seg
	on := 0
	i = 0
	for i < len(orig) && on < 16 {
		for i < len(orig) && (orig[i] == ':' || orig[i] == '.' || orig[i] == '/') { i += 1 }
		if i >= len(orig) { break }
		s := i
		for i < len(orig) && orig[i] != ':' && orig[i] != '.' && orig[i] != '/' { i += 1 }
		o_segs[on] = Seg{s, i}
		on += 1
	}
	if qn > on { return false, 0 }

	// Match last query segment strictly against last (leaf) segment of `orig`, then match preceding query segments in order!
	seg_matches :: proc "contextless" (qs, os: string) -> (matched: bool, exact: bool) {
		qbuf: [64]u8
		ql := canonicalize_query_seg(qs, qbuf[:])
		if ql == 0 { return false, false }
		cs := canonicalize_symbol(os)
		cl := int(cs.canon_len)
		if ql > cl { return false, false }
		// Prefix match on canonicalized segment
		is_pfx := true
		for k in 0..<ql {
			if qbuf[k] != cs.canon_buf[k] { is_pfx = false; break }
		}
		if is_pfx {
			return true, ql == cl
		}
		// CamelHump match on segment
		cm, _ := match_camel_hump(qbuf[:ql], cs.canon_buf[:cl], cs.boundary_bits)
		return cm, false
	}

	last_ok, last_ex := seg_matches(query[q_segs[qn - 1].start : q_segs[qn - 1].end], orig[o_segs[on - 1].start : o_segs[on - 1].end])
	if !last_ok { return false, 0 }
	if last_ex { exact_segs += 1 }

	oi := 0
	for qi in 0..<qn - 1 {
		qs := query[q_segs[qi].start : q_segs[qi].end]
		found := false
		for oi < on - 1 {
			os := orig[o_segs[oi].start : o_segs[oi].end]
			oi += 1
			mok, mex := seg_matches(qs, os)
			if mok {
				if mex { exact_segs += 1 }
				found = true
				break
			}
		}
		if !found { return false, 0 }
	}
	return true, exact_segs
}
