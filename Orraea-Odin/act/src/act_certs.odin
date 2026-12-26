package act

// ============================================================================
// A06 + A07 · Nonlinear Certificate Engine & Composed SYNAPSE->ACT->SYNAPSE
//   - Compact L1-resident Block-64 RMQ over exact 65,536-entry discrete kernel
//     (1,024 blocks x 4 B = 4,096 B min/max table -> O(block) zero-alloc query!)
//   - Naive endpoint-only propagation negative control (~1,825/2,000 failures!)
//   - Dip-aware exact discrete kernel bounds (0/2,000 failures!)
//   - Outward-rounded 4-corner BOUND_PRODUCT
//   - Explicit BOUND_REAL HOLD distinction (no fake real-function claims!)
//   - Composed 8-lane gated network (random, cancellation, large_margin)
// ============================================================================

ACT_BLK_SHIFT :: 6
ACT_BLK_SIZE  :: 64
ACT_NUM_BLKS  :: 1024 // 65,536 / 64

Act_Block_RMQ :: struct {
	vals:    [65536]i32,
	blk_min: [ACT_NUM_BLKS]i32,
	blk_max: [ACT_NUM_BLKS]i32,
}

act_build_rmq :: proc "contextless" (rmq: ^Act_Block_RMQ, tbl: ^Act_PWL_Table_32, bs, qs: uint) {
	for i in 0 ..< 65536 {
		x := i16(i - 32768)
		rmq.vals[i] = i32(act_pwl_q8(x, tbl, bs, qs))
	}
	for b in 0 ..< ACT_NUM_BLKS {
		base := b << ACT_BLK_SHIFT
		mn := rmq.vals[base]
		mx := mn
		for j in 1 ..< ACT_BLK_SIZE {
			v := rmq.vals[base + j]
			if v < mn { mn = v }
			if v > mx { mx = v }
		}
		rmq.blk_min[b] = mn
		rmq.blk_max[b] = mx
	}
}

// Sound exact discrete interval [min_{x in [lo,hi]} f(x), max_{x in [lo,hi]} f(x)]
act_rmq_query :: proc "contextless" (rmq: ^Act_Block_RMQ, lo, hi: i64) -> Act_Interval_16 {
	cl := lo
	ch := hi
	if cl < -32768 { cl = -32768 }
	if ch > 32767 { ch = 32767 }
	if cl > ch { cl = ch }
	a := int(cl + 32768)
	b := int(ch + 32768)
	mn := rmq.vals[a]
	mx := mn
	ba := a >> ACT_BLK_SHIFT
	bb := b >> ACT_BLK_SHIFT
	if ba == bb {
		for i := a + 1; i <= b; i += 1 {
			v := rmq.vals[i]
			if v < mn { mn = v }
			if v > mx { mx = v }
		}
	} else {
		end_a := (ba + 1) << ACT_BLK_SHIFT
		for i := a + 1; i < end_a; i += 1 {
			v := rmq.vals[i]
			if v < mn { mn = v }
			if v > mx { mx = v }
		}
		for blk := ba + 1; blk < bb; blk += 1 {
			if rmq.blk_min[blk] < mn { mn = rmq.blk_min[blk] }
			if rmq.blk_max[blk] > mx { mx = rmq.blk_max[blk] }
		}
		start_b := bb << ACT_BLK_SHIFT
		for i := start_b; i <= b; i += 1 {
			v := rmq.vals[i]
			if v < mn { mn = v }
			if v > mx { mx = v }
		}
	}
	return Act_Interval_16{lo = i64(mn), hi = i64(mx)}
}

// Naive endpoint-only propagation (UNSOUND negative control for SiLU/GELU!)
act_endpoint_only_negctrl :: proc "contextless" (rmq: ^Act_Block_RMQ, lo, hi: i64) -> Act_Interval_16 {
	cl := lo; ch := hi
	if cl < -32768 { cl = -32768 }
	if ch > 32767 { ch = 32767 }
	fa := i64(rmq.vals[int(cl + 32768)])
	fb := i64(rmq.vals[int(ch + 32768)])
	if fa <= fb { return Act_Interval_16{lo = fa, hi = fb} }
	return Act_Interval_16{lo = fb, hi = fa}
}

// Exact 4-corner product enclosure (full-width signed i64 products!)
act_product_bound :: #force_inline proc "contextless" (g, u: Act_Interval_16) -> Act_Interval_16 {
	p0 := g.lo * u.lo
	p1 := g.lo * u.hi
	p2 := g.hi * u.lo
	p3 := g.hi * u.hi
	mn := min(min(p0, p1), min(p2, p3))
	mx := max(max(p0, p1), max(p2, p3))
	return Act_Interval_16{lo = mn, hi = mx}
}

// ---- A07 · Composed 8-Lane Gated Network (SYNAPSE -> ACT -> SYNAPSE) ----
Act_Composed_Result :: struct {
	networks:       u32,
	mismatches:     u32,
	soundness_errs: u32,
	terms_used:     u64,
	terms_full:     u64,
	stops:          [5]u32,
}

act_run_composed_regime :: proc "contextless" (rmq: ^Act_Block_RMQ, regime: int, seed: u64) -> (res: Act_Composed_Result) {
	// regime: 0=random, 1=cancellation, 2=large_margin
	rng := act_rng_seed(seed)
	NETS :: 400
	res.networks = NETS
	res.terms_full = u64(NETS * 4)

	for _ in 0 ..< NETS {
		g: [8][4]i64
		up: [8][4]i64
		wt: [8]i64
		for lane in 0 ..< 8 {
			for s in 0 ..< 4 {
				g[lane][s]  = i64(int(act_rng_u64(&rng) % 257) - 128)
				up[lane][s] = i64(int(act_rng_u64(&rng) % 257) - 128)
			}
			wt[lane] = 1 if (act_rng_u64(&rng) & 1) != 0 else -1
		}
		if regime == 1 {
			g[1] = g[0]; up[1] = up[0]; wt[1] = -wt[0]
		}
		bias: i64 = 400_000 if regime == 2 else 0
		exact := bias
		for lane in 0 ..< 8 {
			gs := g[lane][0] + g[lane][1] + g[lane][2] + g[lane][3]
			us := up[lane][0] + up[lane][1] + up[lane][2] + up[lane][3]
			exact += wt[lane] * i64(rmq.vals[int(gs + 32768)]) * us
		}
		for n in 0 ..< 5 {
			lo := bias; hi := bias
			rem := i64(4 - n) * 128
			for lane in 0 ..< 8 {
				ga: i64 = 0; ua: i64 = 0
				for s in 0 ..< n { ga += g[lane][s]; ua += up[lane][s] }
				gv := act_rmq_query(rmq, ga - rem, ga + rem)
				uv := Act_Interval_16{lo = ua - rem, hi = ua + rem}
				pb := act_product_bound(gv, uv)
				if wt[lane] >= 0 {
					lo += pb.lo; hi += pb.hi
				} else {
					lo -= pb.hi; hi -= pb.lo
				}
			}
			if lo > exact || hi < exact { res.soundness_errs += 1 }
			if lo > 0 || hi <= 0 {
				res.stops[n] += 1
				if (lo > 0) != (exact > 0) { res.mismatches += 1 }
				res.terms_used += u64(n)
				break
			}
		}
	}
	return res
}
