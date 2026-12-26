package palindromia

import "core:math/bits"

// Which origins could have led to a world of which some cells were not seen?

MAX_ERASED :: 14

Retrodiction :: struct {
	receipt:   Palindromia_Receipt_64,
	origin:    Planes,             // set only when exactly one origin survives
	erased:    int,
	positions: [MAX_ERASED]u16,    // plane*64 + bit of each erased cell; bit j of a completion fills positions[j]
	ones:      [MAX_ERASED]u32,    // how many surviving completions have position j live
}

query_mask :: #force_inline proc "contextless" (query: u16) -> (p: Planes) {
	p[query >> 6] = u64(1) << (query & 63)
	return p
}

// Fills in an observation. Only the low `erased` bits of `completion` are used.
complete :: #force_inline proc "contextless" (known: Planes, positions: ^[MAX_ERASED]u16, erased: int, completion: u32) -> Planes {
	p := known
	for j in 0 ..< erased { p[positions[j] >> 6] |= u64((completion >> uint(j)) & 1) << (positions[j] & 63) }
	return p
}

// `seen` is the world at tick `horizon`; cells in `erased` are unknown and ignored. The origin lay inside
// `vault_mask` with `mass` live cells at tick 0. Every completion that fits is run back and kept only if it does.
// Survivors go to `fiber` as completion words, as many as fit; the counts are exact whatever its size.
// best_query_bit is the cell whose answer leaves the smaller worst case. That is the best next question,
// not a proof of the shortest whole series of questions.
pal_retrodict :: proc "contextless" (seen, erased, vault_mask: Planes, mass: u16, mode: Rule_Mode, horizon: u32, fiber: []u16 = nil) -> (out: Retrodiction) {
	known := seen & ~erased
	out.erased = popcount(erased)
	out.receipt = receipt_describe(known, seen, mode, u64(horizon))
	r := &out.receipt
	if out.erased > MAX_ERASED {
		r.status = .REFUSED_FIBER_OPEN
		r.flags |= FLAG_NOT_ENUMERATED
		receipt_seal(r, 0)
		return out
	}
	n := 0
	for k in 0 ..< 4 {
		for left := erased[k]; left != 0; left &= left - 1 {
			out.positions[n] = u16(k * 64) + u16(bits.count_trailing_zeros(left))
			n += 1
		}
	}

	// A rule that conserves mass fixes how many erased cells were live; the others need every completion.
	limit := u32(1) << uint(n)
	completion, live := u32(0), 0
	contract := RULE_CONTRACT[mode]
	fixed := contract & (CONTRACT_MASS_STEP | CONTRACT_MASS_EVEN_T) != 0
	if fixed {
		final := int(mass)
		if contract & CONTRACT_MASS_STEP == 0 && horizon & 1 == 1 { final = 256 - final }
		live = final - popcount(known)
		if live < 0 || live > n { completion = limit } else { completion = (u32(1) << uint(live)) - 1 }
	}

	count, tried: u32
	for completion < limit {
		origin := reverse_planes(mode, complete(known, &out.positions, n, completion), u64(horizon), horizon)
		tried += 1
		if origin & ~vault_mask == {} && popcount(origin) == int(mass) {
			if int(count) < len(fiber) { fiber[count] = u16(completion) }
			count += 1
			out.origin = origin
			for j in 0 ..< n { out.ones[j] += (completion >> uint(j)) & 1 }
		}
		if !fixed { completion += 1 } else if live == 0 { break } else { completion = next_same_weight(completion) }
	}

	switch count {
	case 0:
		r.status = .REFUSED_CORRUPTED
	case 1:
		r^ = receipt_describe(out.origin, seen, mode, 0)
		r.status = .OK_REVERSED
		r.origin_index, _ = planes_to_origin_index(out.origin)
	case:
		out.origin = {}
		r.status = .REFUSED_FIBER_OPEN
		best := count + 1
		for j in 0 ..< n {
			worst := max(out.ones[j], count - out.ones[j])
			if worst < best { best, r.best_query_bit = worst, out.positions[j] }
		}
	}
	r.fiber_count = count
	r.eval_cost = tried * horizon
	receipt_seal(r, 0)
	return out
}
