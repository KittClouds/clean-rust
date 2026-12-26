// Laws, and the group of relations between laws of one grammar. A relation either keeps or turns the sign of the output
// parameters before it moves them, so the order of two relations matters.
package holo_law

PARAM_CEIL :: i32(1 << 14) // no parameter of a relation may be larger than this

in_range :: #force_inline proc "contextless" (v, lo, hi: i32) -> bool {return v >= lo && v <= hi}

validate_law :: proc "contextless" (l: Law_Atom) -> bool {
	if l.feat > 1 || l.pad != {} {return false}
	a, b, c, d := i32(l.p[0]), i32(l.p[1]), i32(l.p[2]), i32(l.p[3])
	line := in_range(c, -32, 32) && in_range(d, -64, 64) && (c != 0 || d != 0)
	switch l.gram {
	case GRAM_C0_HALFSPACE:
		return in_range(a, 0, 1) && in_range(b, -16, 16) && line
	case GRAM_C1_INTERVAL:
		return a >= -16 && b <= 16 && a < b && in_range(c, -64, 64) && c != 0 && d == 0
	case GRAM_C2_PARITY:
		return in_range(a, 1, 15) && in_range(b, 0, 1) && line
	}
	return false
}

eval_law :: proc "contextless" (l: Law_Atom, x0, x1: i32, ctx: u8) -> i64 {
	x := i64(x0 if l.feat == 0 else x1)
	on: bool
	switch l.gram {
	case GRAM_C0_HALFSPACE:
		on = (x < i64(l.p[1])) == (l.p[0] == 1)
	case GRAM_C1_INTERVAL:
		return i64(l.p[2]) if i64(l.p[0]) <= x && x < i64(l.p[1]) else 0
	case GRAM_C2_PARITY:
		on = i8(ones(u64(ctx & u8(l.p[0]))) & 1) == l.p[1]
	}
	return i64(l.p[2]) * x + i64(l.p[3]) if on else 0
}

pack_law :: proc "contextless" (l: Law_Atom) -> u64 {return transmute(u64)l}
law_hash :: proc "contextless" (l: Law_Atom) -> u64 {return mix64(pack_law(l))}

// Whether a parameter is combined by XOR instead of addition. Parameter 0, the feature, always is.
region_is_bits :: #force_inline proc "contextless" (gram: u8, k: int) -> bool {
	return k == 0 || gram == GRAM_C2_PARITY && k <= 2 || gram == GRAM_C0_HALFSPACE && k == 1
}

validate_morphism :: proc "contextless" (m: Morph_Atom) -> bool {
	if m.gram > 2 || m.flip > 1 || m.gram == GRAM_C1_INTERVAL && m.p[4] != 0 {return false}
	for v, k in m.p {
		if !in_range(i32(v), -PARAM_CEIL, PARAM_CEIL) {return false}
		if region_is_bits(m.gram, k) && !in_range(i32(v), 0, 15 if m.gram == GRAM_C2_PARITY && k == 1 else 1) {return false}
	}
	return true
}

// A relation between two valid laws fits into 8 bytes, which is what the storage account charges.
pack_morphism :: proc "contextless" (m: Morph_Atom) -> (packed: u64, ok: bool) {
	if !validate_morphism(m) || !in_range(i32(m.p[1]), -127, 127) || !in_range(i32(m.p[2]), -127, 127) {return 0, false}
	packed = u64(m.gram) | u64(m.flip) << 8 | u64(u8(m.p[0])) << 9 | u64(u8(m.p[1])) << 16 | u64(u8(m.p[2])) << 24
	return packed | u64(u16(m.p[3])) << 32 | u64(u16(m.p[4])) << 48, true
}
unpack_morphism :: proc "contextless" (v: u64) -> Morph_Atom {
	return {gram = u8(v), flip = u8(v >> 8) & 1, p = {i16(u8(v >> 9) & 1), i16(i8(u8(v >> 16))), i16(i8(u8(v >> 24))), i16(u16(v >> 32)), i16(u16(v >> 48))}}
}

// Both relations that carry src to dst: moving the output (0), or turning its sign and then moving it (1).
extract_all_morphisms :: proc "contextless" (src, dst: Law_Atom) -> (m: [2]Morph_Atom, status: Status) {
	if !validate_law(src) || !validate_law(dst) {return {}, .REFUSED_DOMAIN_INVALID}
	if src.gram != dst.gram {return {}, .REFUSED_GRAMMAR_MISMATCH}
	for &r, flip in m {
		r = {gram = src.gram, flip = u8(flip)}
		r.p[0] = i16(src.feat ~ dst.feat)
		for k in 0 ..< 2 {
			r.p[k + 1] = i16(src.p[k] ~ dst.p[k]) if region_is_bits(src.gram, k + 1) else i16(dst.p[k]) - i16(src.p[k])
		}
		for k in 2 ..< 4 {r.p[k + 1] = i16(dst.p[k]) + i16(src.p[k]) if flip == 1 else i16(dst.p[k]) - i16(src.p[k])}
	}
	return m, .OK
}

// The one that moves less, for writing a relation down; the plain one when both move alike. Never for deciding which
// relation was meant. (The reference adds 1 to the reflection's size. The two sizes always differ by an even number, so
// that decides nothing.)
extract_compact_morphism :: proc "contextless" (src, dst: Law_Atom) -> (m: Morph_Atom, status: Status) {
	both, st := extract_all_morphisms(src, dst)
	if st != .OK {return {}, st}
	size :: proc "contextless" (r: Morph_Atom) -> i64 {return abs64(i64(r.p[3])) + abs64(i64(r.p[4]))}
	return both[1] if size(both[1]) < size(both[0]) else both[0], .OK
}

apply_morphism_checked :: proc "contextless" (src: Law_Atom, m: Morph_Atom) -> (dst: Law_Atom, status: Status) {
	if !validate_morphism(m) || !validate_law(src) {return {}, .REFUSED_DOMAIN_INVALID}
	if src.gram != m.gram {return {}, .REFUSED_GRAMMAR_MISMATCH}
	dst = {gram = src.gram, feat = src.feat ~ u8(m.p[0])}
	for k in 0 ..< 4 {
		v := i32(src.p[k])
		if k < 2 && region_is_bits(src.gram, k + 1) {
			v ~= i32(m.p[k + 1])
		} else {
			v = (-v if k >= 2 && m.flip == 1 else v) + i32(m.p[k + 1])
		}
		if !in_range(v, -127, 127) {return {}, .REFUSED_DOMAIN_INVALID}
		dst.p[k] = i8(v)
	}
	if !validate_law(dst) {return {}, .REFUSED_DOMAIN_INVALID}
	return dst, .OK
}

invert_morphism_checked :: proc "contextless" (m: Morph_Atom) -> (inv: Morph_Atom, status: Status) {
	if !validate_morphism(m) {return {}, .REFUSED_DOMAIN_INVALID}
	inv = m
	for k in 1 ..< 5 {
		if !region_is_bits(m.gram, k) && !(k >= 3 && m.flip == 1) {inv.p[k] = -m.p[k]}
	}
	return inv, .OK
}

// First m1, then m2.
compose_morphism_checked :: proc "contextless" (m1, m2: Morph_Atom) -> (m: Morph_Atom, status: Status) {
	if !validate_morphism(m1) || !validate_morphism(m2) {return {}, .REFUSED_DOMAIN_INVALID}
	if m1.gram != m2.gram {return {}, .REFUSED_GRAMMAR_MISMATCH}
	m = {gram = m1.gram, flip = m1.flip ~ m2.flip}
	for k in 0 ..< 5 {
		if region_is_bits(m1.gram, k) {
			m.p[k] = m1.p[k] ~ m2.p[k]
			continue
		}
		v := i32(m1.p[k])
		v = (-v if k >= 3 && m2.flip == 1 else v) + i32(m2.p[k])
		if !in_range(v, -PARAM_CEIL, PARAM_CEIL) {return {}, .REFUSED_DOMAIN_INVALID}
		m.p[k] = i16(v)
	}
	return m, .OK
}

belnap_of :: proc "contextless" (s: Status) -> Belnap {
	switch s {
	case .OK, .RESURRECTED_INDEP, .RESURRECTED_DERIVED, .RESURRECTED_UNMASKED, .ANALOGY_CERTIFIED:
		return .TRUE
	case .AMBIGUOUS_MORPHISM, .CONTESTED_PLURALITY, .CONTESTED_SHARED_ROOT, .CONTESTED_TIE, .REFUSED_NON_DISCRIM, .OBS_EQUIVALENT:
		return .CONTESTED
	case .ORPHAN_UNRECOVERABLE, .REFUSED_VACUOUS_PROBES, .REFUSED_INACTIVE_PROBES:
		return .UNKNOWN
	case .REFUSED_CIRCULAR, .REFUSED_GRAMMAR_MISMATCH, .REFUSED_DOMAIN_INVALID, .REFUSED_CONTRADICTION, .REFUSED_CROSS_WORLD:
		return .FALSE
	}
	return .UNKNOWN
}

morphism_receipt :: proc "contextless" (l: ^Ledger, src: Law_Atom, m: Morph_Atom) -> (dst: Law_Atom, r: Holo_Law_Receipt_64) {
	st: Status
	dst, st = apply_morphism_checked(src, m)
	r = {organ = .MORPH_ALGEBRA, status_u8 = st, belnap_u8 = belnap_of(st), gram_u8 = src.gram, ops_u32 = 5}
	if st == .OK {r.result_u64 = law_hash(dst)}
	r.aux_u64, _ = pack_morphism(m)
	return dst, seal(l, r)
}
