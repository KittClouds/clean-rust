package pantheon_r5

// ============================================================================
// Long-Period Rhythm Discovery via frozen ntt.auto_linear_conv_signed
// Window W = 2048, search lo = 65..hi = 256, max lag 3*hi = 768 < W.
// Zero binary-real, zero loop-control keyword, zero division or remainder.
// ============================================================================

import ntt "../../../../ntt/src"

R5_W         :: 2048
R5_CONV_LEN  :: 2 * R5_W - 1 // 4095
R5_LONG_LO   :: 65
R5_LONG_HI   :: 256
R5_TOP_PEAKS :: 24

R5_Discover_Scratch :: struct {
	rev_x:    [R5_W]i64,
	conv_out: [R5_CONV_LEN]i128,
}

R5_Discover_Result :: struct {
	found:          bool,
	period:         u16,
	offset:         u16, // phase in 0..<period relative to window index 0
	hits:           u16,
	second_hits:    u16,
	slots:          u16,
	h_even:         u16,
	h_odd:          u16,
	alias_rejected: bool,
	work_ops:       u32,
}

// Peel one discovered (period, offset) out of a 2048-tick binary slice (zero allocations).
r5_peel_residual :: proc "contextless" (res: []i64, period, offset: u16) {
	if period == 0 { return }
	p := int(period)
	for t := int(offset); t < len(res); t += p {
		res[t] = 0
	}
}

r5_fold_hist :: proc "contextless" (res: []i64, p: int, hist: ^[R5_LONG_HI]u16) -> (best_r, hits, second_hits: int) {
	for i in 0 ..< p { hist[i] = 0 }
	ph := 0
	for t in 0 ..< len(res) {
		if res[t] != 0 {
			hist[ph] += 1
		}
		ph += 1
		if ph == p { ph = 0 }
	}
	for r in 0 ..< p {
		h := int(hist[r])
		if h > hits {
			second_hits = hits
			hits = h
			best_r = r
		} else if h > second_hits {
			second_hits = h
		}
	}
	return best_r, hits, second_hits
}

r5_count_grid_halves :: proc "contextless" (res: []i64, p, best_r: int) -> (slots, h_even, h_odd: int) {
	even := true
	for t := best_r; t < len(res); t += p {
		slots += 1
		if res[t] != 0 {
			if even { h_even += 1 } else { h_odd += 1 }
		}
		even = !even
	}
	return slots, h_even, h_odd
}

// Exact integer long-period discovery over res_x[0..2048] (0/1 values).
// Zero allocations (caller provides ntt.Ctx logn>=12 and R5_Discover_Scratch).
r5_ntt_discover_2048 :: proc "contextless" (
	ctx: ^ntt.Ctx,
	scr: ^R5_Discover_Scratch,
	res_x: []i64,
) -> (out: R5_Discover_Result) {
	if len(res_x) != R5_W { return out }
	for i in 0 ..< R5_W {
		scr.rev_x[i] = res_x[R5_W - 1 - i]
	}
	rcpt := ntt.auto_linear_conv_signed(ctx, scr.conv_out[:], res_x, scr.rev_x[:])
	out.work_ops = rcpt.field_muls_u32
	if !ntt.is_ok(rcpt.status) { return out }

	// Multi-harmonic comb S[p] = R[p] + R[2p] + R[3p] ranked by S[p] * p
	cand_p: [R5_TOP_PEAKS * 2]int
	cand_sc: [R5_TOP_PEAKS]i64
	top_p: [R5_TOP_PEAKS]int
	for i in 0 ..< R5_TOP_PEAKS { cand_sc[i] = -1 }

	for p in R5_LONG_LO ..= R5_LONG_HI {
		r1 := i64(scr.conv_out[R5_W - 1 + p])
		r2 := i64(scr.conv_out[R5_W - 1 + (p << 1)])
		r3 := i64(scr.conv_out[R5_W - 1 + (p << 1) + p])
		sc := (r1 + r2 + r3) * i64(p)
		if sc > cand_sc[R5_TOP_PEAKS - 1] {
			cand_sc[R5_TOP_PEAKS - 1] = sc
			top_p[R5_TOP_PEAKS - 1] = p
			for k := R5_TOP_PEAKS - 1; k > 0 && cand_sc[k] > cand_sc[k - 1]; k -= 1 {
				cand_sc[k], cand_sc[k - 1] = cand_sc[k - 1], cand_sc[k]
				top_p[k], top_p[k - 1] = top_p[k - 1], top_p[k]
			}
		}
	}

	// Build candidate list: top 24 peaks + even half-periods (p >> 1 >= R5_LONG_LO)
	n_cand := 0
	seen: [R5_LONG_HI + 1]bool
	for i in 0 ..< R5_TOP_PEAKS {
		p := top_p[i]
		if p >= R5_LONG_LO && p <= R5_LONG_HI && !seen[p] {
			seen[p] = true
			cand_p[n_cand] = p
			n_cand += 1
		}
		hp := p >> 1
		if (p & 1) == 0 && hp >= R5_LONG_LO && !seen[hp] {
			seen[hp] = true
			cand_p[n_cand] = hp
			n_cand += 1
		}
	}

	hist: [R5_LONG_HI]u16
	best_p := 0
	best_r := 0
	best_hits := 0
	best_sec := 0
	best_slots := 0
	best_he := 0
	best_ho := 0

	for ci in 0 ..< n_cand {
		p := cand_p[ci]
		br, h, sec := r5_fold_hist(res_x, p, &hist)
		if h < 5 || (h - sec) < 3 { continue }
		slots, he, ho := r5_count_grid_halves(res_x, p, br)
		// >= 62.5% slot occupancy (handles 20% dropout + 160-tick blackouts)
		if h * 16 < 10 * slots { continue }
		// Always-on ent_grid half-beat guard (kills 2g/3g AND p=380 -> 190 aliases!)
		mn := he if he < ho else ho
		mx := he if he > ho else ho
		if he == 0 || ho == 0 || (mn <= 1 && mx >= 4) {
			out.alias_rejected = true
			continue
		}
		// Exact cross-multiply tie-breaker: prefer higher rate; within 5% prefer smaller fundamental p
		better := false
		if best_p == 0 {
			better = true
		} else if h * best_slots * 20 > best_hits * slots * 21 {
			better = true
		} else if h * best_slots * 21 >= best_hits * slots * 20 && p < best_p {
			better = true
		}
		if better {
			best_p = p; best_r = br; best_hits = h; best_sec = sec
			best_slots = slots; best_he = he; best_ho = ho
		}
	}

	if best_p > 0 {
		out.found = true
		out.period = u16(best_p)
		out.offset = u16(best_r)
		out.hits = u16(best_hits)
		out.second_hits = u16(best_sec)
		out.slots = u16(best_slots)
		out.h_even = u16(best_he)
		out.h_odd = u16(best_ho)
	}
	return out
}
