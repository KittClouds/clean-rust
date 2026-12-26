package zeta_tile

// Zero-allocation arithmetic fiber engine over up to 64 candidate origins (u64 bitmask).
// Combines quadratic character observations (ODD_PRIMES_64[0..23]) and capped valuations
// (VAL_PRIMES_16[0..11], capped at 7 to mirror Python Z03 exact tournament).

FIBER_CHI_COUNT :: 24
FIBER_VAL_COUNT :: 12
FIBER_FEAT_COUNT :: 36

Fiber_Obs_Kind :: enum u8 {
	Chi_Only = 0,
	Val_Only = 1,
	Mixed    = 2,
}

Fiber_Entry :: struct {
	origin: u64,
	chi:    Char_FP_16,
	val:    Val_Vec_32,
}

fiber_entry_build :: proc "contextless" (origin: u64) -> Fiber_Entry {
	return Fiber_Entry{
		origin = origin,
		chi    = char_fp_compute(origin),
		val    = val_vec_extract(origin),
	}
}

// Returns compact outcome code in [0..7] for feature f_idx in [0..35]:
//   0..23  => chi_{ODD_PRIMES_64[f_idx]} mapped as {-1 -> 0, 0 -> 1, +1 -> 2}
//   24..35 => min(val_{VAL_PRIMES_16[f_idx - 24]}, 7) in [0..7]
fiber_eval_feature :: proc "contextless" (e: Fiber_Entry, f_idx: int) -> int {
	if f_idx < FIBER_CHI_COUNT {
		c := char_fp_at(e.chi, f_idx)
		return int(c) + 1
	}
	vi := f_idx - FIBER_CHI_COUNT
	ev := int(e.val.exps[vi])
	if ev > 7 {
		return 7
	}
	return ev
}

fiber_feature_allowed :: proc "contextless" (f_idx: int, kind: Fiber_Obs_Kind) -> bool {
	switch kind {
	case .Chi_Only:
		return f_idx < FIBER_CHI_COUNT
	case .Val_Only:
		return f_idx >= FIBER_CHI_COUNT && f_idx < FIBER_FEAT_COUNT
	case .Mixed:
		return f_idx >= 0 && f_idx < FIBER_FEAT_COUNT
	}
	return false
}

// Zero-alloc u64 bitmask filter for a single observed feature outcome.
fiber_filter_mask_u64 :: proc "contextless" (entries: []Fiber_Entry, alive: u64, f_idx: int, target_code: int) -> u64 {
	m := alive
	next: u64 = 0
	for m != 0 {
		bit := m & (~m + 1)
		idx := 0
		tmp := bit
		for tmp > 1 {
			tmp >>= 1
			idx += 1
		}
		if fiber_eval_feature(entries[idx], f_idx) == target_code {
			next |= bit
		}
		m &= m - 1
	}
	return next
}

// Exact minimax active feature selector: picks unasked allowed feature minimizing
// worst-case residual bucket count across alive candidates (ties keep lowest index,
// matching Python Counter max-value scan).
fiber_select_minimax :: proc "contextless" (entries: []Fiber_Entry, alive: u64, asked_mask: u64, kind: Fiber_Obs_Kind) -> int {
	best_f := -1
	best_worst := 65
	for f := 0; f < FIBER_FEAT_COUNT; f += 1 {
		if !fiber_feature_allowed(f, kind) {
			continue
		}
		fbit := u64(1) << uint(f)
		if (asked_mask & fbit) != 0 {
			continue
		}
		buckets: [8]int
		m := alive
		for m != 0 {
			bit := m & (~m + 1)
			idx := 0
			tmp := bit
			for tmp > 1 {
				tmp >>= 1
				idx += 1
			}
			code := fiber_eval_feature(entries[idx], f)
			buckets[code] += 1
			m &= m - 1
		}
		worst := 0
		for b := 0; b < 8; b += 1 {
			if buckets[b] > worst {
				worst = buckets[b]
			}
		}
		if worst < best_worst {
			best_worst = worst
			best_f = f
		}
	}
	return best_f
}

popcount_u64 :: proc "contextless" (x: u64) -> int {
	v := x
	c := 0
	for v != 0 {
		v &= v - 1
		c += 1
	}
	return c
}

// Reconstruct true_idx within entries (len <= 64) using adaptive minimax queries.
// Returns (queries_used, remaining_fiber_size). Zero allocations.
fiber_reconstruct_minimax :: proc "contextless" (entries: []Fiber_Entry, true_idx: int, kind: Fiber_Obs_Kind) -> (queries: int, remaining: int) {
	n := len(entries)
	if n == 0 || n > 64 || true_idx < 0 || true_idx >= n {
		return 0, 0
	}
	alive: u64 = max(u64) if n == 64 else ((u64(1) << uint(n)) - 1)
	asked: u64 = 0
	q := 0
	for popcount_u64(alive) > 1 {
		f := fiber_select_minimax(entries, alive, asked, kind)
		if f < 0 {
			break
		}
		asked |= (u64(1) << uint(f))
		q += 1
		tv := fiber_eval_feature(entries[true_idx], f)
		alive = fiber_filter_mask_u64(entries, alive, f, tv)
	}
	return q, popcount_u64(alive)
}

// True if two entries are separated by the exact bounded cofactor field (e.g. x vs x * 317^2).
fiber_cofactor_distinguishes :: proc "contextless" (a, b: Fiber_Entry) -> bool {
	return a.val.cofactor != b.val.cofactor
}
