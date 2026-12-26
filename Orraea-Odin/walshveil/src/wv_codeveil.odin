package walshveil

import "core:math/bits"

// One product term: each listed block contributes multiplicity factors, written to output block out (-1: a scalar).
Wv_Monomial :: struct {
	n:     int,
	block: [12]u16,
	times: [12]u8,
	out:   int,
}

Averaging :: enum u8 {
	INPUT_ONLY, // signs on the input; the output is averaged as it is
	OUTPUT_CONJUGATED, // the output block's sign is applied too
	SCALAR, // a single number comes out
}

// The blocks that count: those with odd multiplicity, and the output block joining or cancelling.
effective_support :: proc "contextless" (t: ^Wv_Monomial, mode: Averaging) -> (s: Block_Set) {
	for i in 0 ..< t.n {
		if t.times[i] & 1 == 1 { s[t.block[i] >> 6] ~= 1 << (t.block[i] & 63) }
	}
	if mode == .OUTPUT_CONJUGATED && t.out >= 0 { s[t.out >> 6] ~= 1 << uint(t.out & 63) }
	return
}

set_character :: proc "contextless" (s: ^Wv_Label_Schedule, set: Block_Set) -> (chi: u16) {
	for i in 0 ..< s.k { if set_has(set, i) { chi ~= s.label[i] } }
	return
}

// The term survives averaging in channel delta exactly when its character equals delta.
effective_character :: proc "contextless" (s: ^Wv_Label_Schedule, t: ^Wv_Monomial, mode: Averaging) -> u16 {
	return set_character(s, effective_support(t, mode))
}

// Counts the sets of exactly weight blocks whose labels cancel, and returns the first one. Terms with such a support
// leak completely. index_of is scratch: one entry per possible label.
supports_vanishing :: proc "contextless" (s: ^Wv_Label_Schedule, weight: int, index_of: []i16) -> (count: u64, witness: Block_Set, status: Wv_Status) {
	if weight < 1 || weight > 8 || len(index_of) < 1 << s.m { return 0, {}, .REFUSED_CAPACITY }
	if weight > s.k { return 0, {}, .CERTIFIED_EXACT }
	if !s.injective { return supports_slow(s, weight) }
	for &x in index_of[:1 << s.m] { x = -1 }
	for v, i in s.label[:s.k] { index_of[v] = i16(i) }
	// Choose the first weight - 1 blocks in rising order; the last one is then forced.
	pick: [8]int
	sum: [9]u16
	last := weight - 1
	depth := 0
	pick[0] = 0
	for depth >= 0 {
		if depth == last {
			j := index_of[sum[depth]]
			if int(j) > (pick[depth - 1] if depth > 0 else -1) {
				count += 1
				if count == 1 {
					set_put(&witness, int(j))
					for q in pick[:depth] { set_put(&witness, q) }
				}
			}
			depth -= 1
			if depth >= 0 { pick[depth] += 1 }
			continue
		}
		if pick[depth] >= s.k - (last - depth) {
			depth -= 1
			if depth >= 0 { pick[depth] += 1 }
			continue
		}
		sum[depth + 1] = sum[depth] ~ s.label[pick[depth]]
		pick[depth + 1] = pick[depth] + 1
		depth += 1
	}
	return count, witness, .CERTIFIED_EXACT
}

// Repeated labels: plain enumeration.
@(private)
supports_slow :: proc "contextless" (s: ^Wv_Label_Schedule, weight: int) -> (count: u64, witness: Block_Set, status: Wv_Status) {
	pick: [9]int
	sum: [9]u16
	depth := 0
	for depth >= 0 {
		if depth == weight {
			if sum[depth] == 0 {
				count += 1
				if count == 1 { for q in pick[:weight] { set_put(&witness, q) } }
			}
			depth -= 1
			pick[depth] += 1
			continue
		}
		if pick[depth] >= s.k {
			depth -= 1
			if depth >= 0 { pick[depth] += 1 }
			continue
		}
		sum[depth + 1] = sum[depth] ~ s.label[pick[depth]]
		pick[depth + 1] = pick[depth] + 1
		depth += 1
	}
	return count, witness, .CERTIFIED_EXACT
}

// The largest w so that no 1, 2, ... w labels cancel, searched up to limit. This is the shield a schedule offers.
shield_radius :: proc "contextless" (s: ^Wv_Label_Schedule, limit: int, index_of: []i16) -> (radius: int) {
	for w in 1 ..= min(limit, 8) {
		n, _, st := supports_vanishing(s, w, index_of)
		if st != .CERTIFIED_EXACT || n != 0 { break }
		radius = w
	}
	return
}

// The cheapest family here that shields every effective support of 1 ..= radius blocks, and its size.
shield_family :: proc "contextless" (k, radius: int) -> (family: Wv_Label_Family, m: uint, ok: bool) {
	switch {
	case k < 1 || k > MAX_BLOCKS || radius < 1:
		return
	case radius <= 2:
		family, m = .NONZERO, next_log(k + 1)
	case radius <= 3: // distinct odd labels: no single, pair or triple cancels
		family, m = .ODD_PARITY, next_log(k) + 1
	case radius <= 5 && k <= 16:
		family, m = .EBCH16, 9
	case radius <= 5 && k <= 64:
		family, m = .EBCH64, 13
	case:
		m = MAX_LOG + 1
	}
	if k <= MAX_LOG && uint(k) <= m { family, m = .INDEPENDENT, uint(k) } // shields everything
	return family, m, m <= MAX_LOG
}

labels_for_shield :: proc "contextless" (s: ^Wv_Label_Schedule, k, radius: int) -> Wv_Status {
	family, _, ok := shield_family(k, radius)
	if !ok {
		s^ = {}
		return .REFUSED_UNSUPPORTED
	}
	return labels_make(s, family, k)
}

// Shields a known list of terms instead of all supports up to a weight: gives each block in turn the first label that
// leaves every finished unwanted term with a nonzero character. unwanted holds effective supports.
labels_for_terms :: proc "contextless" (s: ^Wv_Label_Schedule, k: int, m: uint, unwanted: []Block_Set) -> Wv_Status {
	s^ = {}
	if k < 1 || k > MAX_BLOCKS || m > MAX_LOG { return .REFUSED_CAPACITY }
	s.k, s.m, s.family = k, m, .CUSTOM
	blocks: for i in 0 ..< k {
		labels: for v in 0 ..< 1 << m {
			s.label[i] = u16(v)
			for u in unwanted {
				top := -1
				for w, word in u { if w != 0 { top = word << 6 + int(63 - bits.count_leading_zeros(w)) } }
				if top == i && set_character(s, u) == 0 { continue labels }
			}
			continue blocks
		}
		return .REFUSED_BUDGET // no label left at this size
	}
	return labels_finish(s)
}
