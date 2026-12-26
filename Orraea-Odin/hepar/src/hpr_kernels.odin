package hepar

import "base:intrinsics"

// ---------------------------------------------------------------------------
// ZERO-FLOAT, ZERO-DIV-MOD (no `/` or `%`!) HOT HEPAR KERNELS
// ---------------------------------------------------------------------------

// Plane 1 · Structural Necessity: exact C_i = |R(S) \ R(S - i)| in bitwise ops!
hepar_structural_closure :: #force_inline proc "contextless" (w: ^Hpr_World, root_mask: u8) -> u16 {
	r := w.base
	for i in uint(0) ..< 3 {
		if ((root_mask >> i) & 1) != 0 {
			r |= u16(1) << uint(w.pairs[i][0])
			r |= u16(1) << uint(w.pairs[i][1])
		}
	}
	return r
}

hepar_echo_assay :: #force_inline proc "contextless" (w: ^Hpr_World) -> (losses: [3]u32, best_root: int) {
	all_r := hepar_structural_closure(w, 0b111)
	best_v: u32 = 0
	for i in 0 ..< 3 {
		sub := hepar_structural_closure(w, 0b111 ~ (u8(1) << uint(i)))
		l := u32(intrinsics.count_ones(all_r & (~sub)))
		losses[i] = l
		if l > best_v { best_v = l; best_root = i }
	}
	return losses, best_root
}

hepar_cheap_scan :: #force_inline proc "contextless" (w: ^Hpr_World) -> int {
	for i in 0 ..< 3 {
		m := (u16(1) << uint(w.pairs[i][0])) | (u16(1) << uint(w.pairs[i][1]))
		if (m & (~w.base)) != 0 { return i }
	}
	return 0
}

// Plane 3 · Developmental Insurance selector (exact cross-multiplied integer thresholds!)
// For twins costs: recycle=(190,588), shelf=(210,264), pin=(1066,218) -> 5/86 < p < 428/451
hepar_select_insurance_tier :: #force_inline proc "contextless" (p_num, p_den: u32) -> Hpr_Tier {
	if u64(p_num) * 86 <= u64(p_den) * 5 { return .Recycle }
	if u64(p_num) * 451 <= u64(p_den) * 428 { return .Archive_Recipe }
	return .Pin_Active
}

// Plane 2 · Economic Residency simulator (exact bit-for-bit match to HEPAR P02!)
hepar_run_policy :: proc "contextless" (w: ^Hpr_World, p: Hpr_Policy, fee: i32 = 24, restore: i32 = 16) -> (out: Hpr_Run_Out) {
	keep := -1
	archived := -1
	cost: i32 = 0
	wakes: i32 = 0
	rent: i32 = 0
	if p == .Echo {
		_, keep = hepar_echo_assay(w)
		cost += fee
	} else if p == .Blind {
		keep = 0
	} else if p == .Degree {
		keep = 0
		cost += 3
	} else if p == .Cheap || p == .Lease || p == .Shelf || p == .Guard || p == .Random_Shelf {
		keep = hepar_cheap_scan(w)
		cost += 6
		if p == .Random_Shelf { keep = 0 }
		if p == .Shelf || p == .Guard || p == .Random_Shelf {
			archived = keep; keep = -1; cost += 4
		}
	}

	live := [9]bool{true, true, true, false, false, false, false, false, false}
	live_t := [9]i32{-3, -2, -1, 0, 0, 0, 0, 0, 0}
	live_cnt := 3
	freq: [9]i32
	last := [9]i32{-999, -999, -999, -999, -999, -999, -999, -999, -999}
	harm: [9]i32
	births: i32 = 0; hits: i32 = 0; blocked: i32 = 0; retained: i32 = 0

	pick_victim :: proc "contextless" (live: ^[9]bool, live_t: ^[9]i32, freq: ^[9]i32, harm: ^[9]i32, keep: int, p: Hpr_Policy) -> int {
		best := -1
		for i in 0 ..< 9 {
			if !live[i] || i == keep { continue }
			if best == -1 { best = i; continue }
			if p == .Lfu {
				if freq[i] < freq[best] || (freq[i] == freq[best] && live_t[i] < live_t[best]) { best = i }
			} else if p == .Direct || p == .Blind || p == .Degree || p == .Echo || p == .Cheap || p == .Lease || p == .Shelf || p == .Guard || p == .Random_Shelf {
				hi := -harm[i]; hb := -harm[best]
				if hi < hb || (hi == hb && live_t[i] < live_t[best]) { best = i }
			} else {
				if live_t[i] < live_t[best] { best = i }
			}
		}
		return best
	}

	is_feasible :: proc "contextless" (w: ^Hpr_World, live: ^[9]bool, j: int) -> bool {
		if ((w.base >> uint(j)) & 1) != 0 { return true }
		for r in 0 ..< 3 {
			if live[r] && (int(w.pairs[r][0]) == j || int(w.pairs[r][1]) == j) { return true }
		}
		return false
	}

	for t in i32(0) ..< 80 {
		req := w.tr[t]
		j := int(req.id)
		cap := int(req.cap)
		h := i32(req.harm)
		if archived >= 0 && (t & 7) == 0 {
			rent += 1; cost += 1
		}
		if p == .Lease && keep >= 0 && live_cnt == cap && !live[j] && (t - last[j]) <= 4 && ((w.base >> uint(j)) & 1) != 0 {
			keep = -1
		}
		if live_cnt > cap {
			v := pick_victim(&live, &live_t, &freq, &harm, keep, p)
			live[v] = false; live_cnt -= 1; cost += 1
		}
		if t == 20 { retained = 1 if live[w.root] else 0 }
		seen := (t - last[j]) <= 12
		last[j] = t
		freq[j] += 1
		if live[j] {
			cost += 1 + h; hits += 1; live_t[j] = t; harm[j] = h
		} else {
			cost += 8
			feas := is_feasible(w, &live, j)
			if !feas { blocked += 1 }
			buy := false
			if p == .Lru || p == .Lfu { buy = true }
			else if p == .Second { buy = seen }
			else if p == .None { buy = false }
			else { buy = seen && harm[j] == 0 }
			if p == .Guard && !feas && (wakes >= 2 || cap < 3) { buy = false }
			if buy && !feas && archived >= 0 && (int(w.pairs[archived][0]) == j || int(w.pairs[archived][1]) == j) {
				cost += restore; wakes += 1; feas = true
			}
			if buy && feas {
				if live_cnt == cap {
					v := pick_victim(&live, &live_t, &freq, &harm, keep, p)
					live[v] = false; live_cnt -= 1; cost += 1
				}
				live[j] = true; live_cnt += 1; live_t[j] = t; births += 1; cost += 7
			}
		}
	}
	extra := wakes if (p == .Cheap || p == .Lease || p == .Shelf || p == .Guard || p == .Random_Shelf) else blocked
	return Hpr_Run_Out{cost = cost, retained = retained, births = births, hits = hits, extra = extra}
}

// ---------------------------------------------------------------------------
// Section VII · REAL 3-Way Regeneration Kernels (8-pin 256-bit parity organs!)
//   - State archive   : 32 B exact [4]u64 truth table
//   - Recipe archive  :  4 B canonical sorted (a,b,c) + dep_id (8x denser!)
//   - Exp archive     : 24 B (24 x 1-bit witness samples in u8 inputs)
//   Survives destruction + S_8 frame permutation + optional dependency severance!
// ---------------------------------------------------------------------------
hepar_parity3_eval :: #force_inline proc "contextless" (x: u8, a, b, c: u8) -> u8 {
	return (((x >> a) ~ (x >> b) ~ (x >> c)) & 1)
}

hepar_parity3_lut256 :: proc "contextless" (a, b, c: u8) -> (lut: [4]u64) {
	for x in uint(0) ..< 256 {
		if hepar_parity3_eval(u8(x), a, b, c) != 0 {
			lut[x >> 6] |= u64(1) << (x & 63)
		}
	}
	return lut
}

hepar_lut256_equal :: #force_inline proc "contextless" (a, b: [4]u64) -> bool {
	return a[0] == b[0] && a[1] == b[1] && a[2] == b[2] && a[3] == b[3]
}

// Permute a 256-bit LUT under an 8-pin coordinate-frame bijection perm[old] -> new
hepar_lut256_permute_pins :: proc "contextless" (src: [4]u64, perm: [8]u8) -> (dst: [4]u64) {
	for x_old in uint(0) ..< 256 {
		if ((src[x_old >> 6] >> (x_old & 63)) & 1) == 0 { continue }
		x_new: uint = 0
		for p in uint(0) ..< 8 {
			if ((x_old >> p) & 1) != 0 { x_new |= uint(1) << uint(perm[p]) }
		}
		dst[x_new >> 6] |= u64(1) << (x_new & 63)
	}
	return dst
}

// Rediscover a 3-of-8 parity organ purely from observed (x, y) witness bytes!
// Returns exact unique candidate (count == 1) OR abstains (count != 1)!
hepar_regen_from_exp :: proc "contextless" (xs: []u8, ys: []u8) -> (lut: [4]u64, found_a, found_b, found_c: u8, n_matches: u32) {
	for a in u8(0) ..< 8 {
		for b in (a + 1) ..< 8 {
			for c in (b + 1) ..< 8 {
				ok := true
				for i in 0 ..< len(xs) {
					if hepar_parity3_eval(xs[i], a, b, c) != ys[i] { ok = false; break }
				}
				if ok {
					n_matches += 1
					if n_matches == 1 { found_a = a; found_b = b; found_c = c }
				}
			}
		}
	}
	if n_matches == 1 { lut = hepar_parity3_lut256(found_a, found_b, found_c) }
	return lut, found_a, found_b, found_c, n_matches
}

// Zero-div integer multiplicative-weights / softmax helper (Tile 10 POW2 table!)
@(rodata)
HPR_POW2_BASE_Q16 := [16]u32{65536, 62757, 60097, 57549, 55109, 52773, 50535, 48393, 46341, 44376, 42495, 40693, 38968, 37316, 35734, 34219}
@(rodata)
HPR_POW2_SLOPE_Q16 := [16]u32{2779, 2660, 2548, 2440, 2336, 2238, 2142, 2052, 1965, 1881, 1802, 1725, 1652, 1582, 1515, 1451}

hepar_pow2_neg_q16 :: #force_inline proc "contextless" (delta_q12: i32) -> u32 {
	if delta_q12 <= 0 { return 65536 }
	q := u32(delta_q12) >> 12
	if q >= 17 { return 0 }
	f := u32(delta_q12) & 4095
	idx := f >> 8
	rem := f & 255
	mant := HPR_POW2_BASE_Q16[idx] - ((HPR_POW2_SLOPE_Q16[idx] * rem + 128) >> 8)
	return mant if q == 0 else ((mant + (u32(1) << (q - 1))) >> q)
}
