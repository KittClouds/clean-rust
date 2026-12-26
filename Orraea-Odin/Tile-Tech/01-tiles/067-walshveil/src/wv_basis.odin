package walshveil

import "core:math/bits"

// ---- partitions ----

partition_even :: proc "contextless" (p: ^Wv_Partition, k, width: int) -> Wv_Status {
	p^ = {}
	if k < 1 || k > MAX_BLOCKS || width < 1 || width > MAX_DIM || k * width > MAX_DIM { return .REFUSED_CAPACITY }
	p.k = k
	for i in 0 ..= k { p.start[i] = u32(i * width) }
	return .CERTIFIED_EXACT
}

partition_check :: proc "contextless" (p: ^Wv_Partition, dim: int) -> Wv_Status {
	if p.k < 1 || p.k > MAX_BLOCKS || dim > MAX_DIM { return .REFUSED_CAPACITY }
	if p.start[0] != 0 || int(p.start[p.k]) != dim { return .REFUSED_OPERATOR_CONTRACT }
	for i in 0 ..< p.k {
		if p.start[i + 1] <= p.start[i] { return .REFUSED_OPERATOR_CONTRACT } // an empty block has no sign to flip
	}
	return .CERTIFIED_EXACT
}

partition_widths :: proc "contextless" (p: ^Wv_Partition, widths: []int) -> Wv_Status {
	p^ = {}
	if len(widths) < 1 || len(widths) > MAX_BLOCKS { return .REFUSED_CAPACITY }
	at := 0
	for w, i in widths {
		if w < 1 || w > MAX_DIM - at { return .REFUSED_CAPACITY }
		at += w
		p.start[i + 1] = u32(at)
	}
	p.k = len(widths)
	return partition_check(p, at)
}

// ---- labels ----

parity :: #force_inline proc "contextless" (x: u32) -> u32 {
	return u32(bits.count_ones(x)) & 1
}

walsh_sign :: #force_inline proc "contextless" (label, z: u32) -> i64 {
	return 1 - i64(parity(label & z)) << 1
}

// The 13 parity checks of EBCH(64,51,6), copied from paladin/src/bch64.odin (itself from exuvia) and verified
// again here by labels_rank and supports_vanishing.
@(rodata)
EBCH64_CHECKS := [13]u64 {
	0x7d59bb49c5e51841, 0x07eacdda4e2f28c2, 0x0fd59bb49c5e5184, 0x1fab376938bca308, 0x3f566ed271794610, 0x7eacdda4e2f28c20, 0x5e1756f0bab785d5,
	0x39fb11cfd88e7ec4, 0x34c941a64a0d3250, 0x6f0bab785d5bc2ea, 0x73f6239fb11cfd88, 0x6992834c941a64a0, 0xffffffffffffffff,
}

// Column j < 15 is (alpha^j, alpha^3j, 1) over GF(16) with x^4 + x + 1; column 15 is (0, 0, 1).
ebch16_label :: proc "contextless" (j: int) -> u16 {
	times_alpha :: proc "contextless" (a: u16) -> u16 {
		b := a << 1
		return b ~ 0x13 if b & 16 != 0 else b
	}
	if j == 15 { return 256 }
	a, c := u16(1), u16(1)
	for _ in 0 ..< j {
		a = times_alpha(a)
		c = times_alpha(times_alpha(times_alpha(c)))
	}
	return a | c << 4 | 256
}

labels_make :: proc "contextless" (s: ^Wv_Label_Schedule, family: Wv_Label_Family, k: int) -> Wv_Status {
	s^ = {}
	if k < 1 || k > MAX_BLOCKS { return .REFUSED_CAPACITY }
	s.k = k
	s.family = family
	switch family {
	case .STANDARD:
		s.m = next_log(k)
		for i in 0 ..< k { s.label[i] = u16(i) }
	case .NONZERO:
		s.m = next_log(k + 1)
		for i in 0 ..< k { s.label[i] = u16(i + 1) }
	case .ODD_PARITY:
		s.m = next_log(k) + 1 if k > 1 else 1
		for i in 0 ..< k { s.label[i] = u16(i) | u16(1 - parity(u32(i))) << (s.m - 1) }
	case .EXTENDED_HAMMING:
		s.m = next_log(k) + 1
		for i in 0 ..< k { s.label[i] = u16(i) << 1 | 1 }
	case .EBCH16:
		if k > 16 { return .REFUSED_CAPACITY }
		s.m = 9
		for i in 0 ..< k { s.label[i] = ebch16_label(i) }
	case .EBCH64:
		if k > 64 { return .REFUSED_CAPACITY }
		s.m = 13
		for i in 0 ..< k {
			for row, b in EBCH64_CHECKS { s.label[i] |= u16(row >> uint(i) & 1) << uint(b) }
		}
	case .INDEPENDENT:
		if k > MAX_LOG { return .REFUSED_CAPACITY }
		s.m = uint(k)
		for i in 0 ..< k { s.label[i] = u16(1) << uint(i) }
	case .COLORS, .CUSTOM:
		return .REFUSED_UNSUPPORTED // these come with their own labels: labels_from
	}
	return labels_finish(s)
}

labels_from :: proc "contextless" (s: ^Wv_Label_Schedule, family: Wv_Label_Family, labels: []u16, m: uint) -> Wv_Status {
	s^ = {}
	if len(labels) < 1 || len(labels) > MAX_BLOCKS || m > MAX_LOG { return .REFUSED_CAPACITY }
	s.k, s.m, s.family = len(labels), m, family
	copy(s.label[:], labels)
	return labels_finish(s)
}

// Builds everything that follows from the labels: bit planes, distinctness, digest.
labels_finish :: proc "contextless" (s: ^Wv_Label_Schedule) -> Wv_Status {
	if s.k < 1 || s.k > MAX_BLOCKS || s.m > MAX_LOG { return .REFUSED_CAPACITY }
	s.plane = {}
	s.injective = true
	seen: [128]u64
	h := absorb(u64(s.k), u64(s.m))
	for v, i in s.label[:s.k] {
		if v >> s.m != 0 { return .REFUSED_CAPACITY }
		if seen[v >> 6] >> (v & 63) & 1 == 1 { s.injective = false }
		seen[v >> 6] |= 1 << (v & 63)
		for b in 0 ..< s.m {
			if v >> b & 1 == 1 { set_put(&s.plane[b], i) }
		}
		h = absorb(h, u64(v))
	}
	s.digest = h
	return .CERTIFIED_EXACT
}

// The blocks whose sign is -1 at probe z.
negated_blocks :: #force_inline proc "contextless" (s: ^Wv_Label_Schedule, z: u32) -> (neg: Block_Set) {
	for rest := z; rest != 0; rest &= rest - 1 { neg ~= s.plane[bits.count_trailing_zeros(rest)] }
	return
}

// The same set when the previous probe was z - 1: on average two plane updates.
negated_step :: #force_inline proc "contextless" (s: ^Wv_Label_Schedule, neg: ^Block_Set, z: u32) {
	for rest := z ~ (z - 1); rest != 0; rest &= rest - 1 { neg^ ~= s.plane[bits.count_trailing_zeros(rest)] }
}

// out = x with whole blocks negated. The caller has checked that x holds no most-negative number.
modulate :: proc "contextless" (p: ^Wv_Partition, neg: Block_Set, x, out: []i64) {
	for i in 0 ..< p.k {
		a, b := int(p.start[i]), int(p.start[i + 1])
		s := -i64(neg[i >> 6] >> uint(i & 63) & 1)
		from := x[a:b]
		for &o, j in out[a:b] { o = (from[j] ~ s) - s }
	}
}

// acc += y with whole blocks negated.
accumulate :: proc "contextless" (p: ^Wv_Partition, neg: Block_Set, y, acc: []i64) {
	for i in 0 ..< p.k {
		a, b := int(p.start[i]), int(p.start[i + 1])
		s := -i64(neg[i >> 6] >> uint(i & 63) & 1)
		from := y[a:b]
		for &o, j in acc[a:b] { o += (from[j] ~ s) - s }
	}
}

// Rank over GF(2): the number of independent sign directions the labels really use.
labels_rank :: proc "contextless" (s: ^Wv_Label_Schedule) -> (rank: int) {
	basis: [16]u16
	for v in s.label[:s.k] {
		x := v
		for b := 15; b >= 0 && x != 0; b -= 1 {
			if x >> uint(b) & 1 == 0 { continue }
			if basis[b] == 0 {
				basis[b] = x
				rank += 1
				break
			}
			x ~= basis[b]
		}
	}
	return
}
