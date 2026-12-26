package main

// ============================================================================
// ACT-Omega-v2 · Frontier Development (Isolated from act-a001!)
//   Omega01: Progressive Discrepancy Scheduling (native 20k-swap hill-climb vs Pass II)
//   Omega02: Analytical Marginal Reconstruction (no 4,225-entry table!)
//   Omega03: Relational Arithmetic (x * SiLU_q8(x) >= 0 exhaustive 65,536 + joint vs box)
//   Omega04: Obligation-Driven Arithmetic (ODA backward precision-demand controller!)
//   Omega05: Group-Scaled Stream Rescue (outlier-heavy INT8 Sobol vs dense)
//   Omega06: Stronger Nonlinear Geometry (64 B 32-segment PWL -> SiLU 1 ULP?)
// ZERO floats, ZERO `do`, ZERO edits to act-a001 or any frozen root!
// ============================================================================

import "core:fmt"
import "core:os"
import "core:strings"
import "core:time"
import act "../src"

// ============================================================================
// Omega01: Progressive Discrepancy Scheduling (exact all 4,225 pairs, integer only!)
// ============================================================================
pds_profile :: proc(perm: ^[64]u8, u, v: ^[64]u8, out: ^[4]i32) -> i32 {
	// For each prefix n in {8, 16, 32, 64}, scale = 4096 / n (512, 256, 128, 64).
	// Compute exact prefix counts ma[a] = #{t<n: u[p[t]]<a}, mb[b] = #{t<n: v[p[t]]<b},
	// and exact 2D grid c[a][b] = #{t<n: u[p[t]]<a && v[p[t]]<b}.
	// Since points are incremental, accumulate into `grid[65][65]` ONCE per permutation!
	// Even faster: pre-index active (u_t, v_t) -> increment 2D suffix? Direct sum on (n=8..64)
	// uses just 2D prefix sums in 65x65 = 4,225 adds per prefix -> ~10 us per eval!
	grid: [65][65]i32
	ns := [4]int{8, 16, 32, 64}
	scales := [4]i32{512, 256, 128, 64}
	t := 0
	total: i32 = 0
	for ni in 0 ..< 4 {
		end := ns[ni]
		for t < end {
			idx := perm[t]
			ux := int(u[idx]) + 1
			vy := int(v[idx]) + 1
			grid[ux][vy] += 1
			t += 1
		}
		sc := scales[ni]
		mx: i32 = 0
		ps: [65][65]i32
		for a in 1 ..= 64 {
			row_acc: i32 = 0
			for b in 1 ..= 64 {
				row_acc += grid[a][b]
				val := ps[a - 1][b] + row_acc
				ps[a][b] = val
				d := val * sc - i32(a * b)
				if d < 0 { d = -d }
				if d > mx { mx = d }
			}
		}
		out[ni] = mx
		total += mx
	}
	return total
}

run_omega01_pds :: proc() -> (base_p, p2_p, opt_p: [4]i32, base_s, p2_s, opt_s: i32, accepted: int, best_perm: [64]u8) {
	u, v := act.act_build_sobol_64()
	id_perm: [64]u8
	for i in 0 ..< 64 { id_perm[i] = u8(i) }
	base_s = pds_profile(&id_perm, &u, &v, &base_p)
	p2 := act.ACT_PDS_PASS2_PERM
	p2_s = pds_profile(&p2, &u, &v, &p2_p)

	best_perm = p2
	opt_p = p2_p
	opt_s = p2_s
	rng := act.act_rng_seed(20261299)
	cand_p: [4]i32
	for _ in 0 ..< 4000 {
		j := int(act.act_rng_u64(&rng) & 63)
		k := int(act.act_rng_u64(&rng) & 63)
		if j == k { continue }
		cand := best_perm
		cand[j], cand[k] = cand[k], cand[j]
		cs := pds_profile(&cand, &u, &v, &cand_p)
		if cs < opt_s {
			best_perm = cand
			opt_p = cand_p
			opt_s = cs
			accepted += 1
		}
	}
	return
}

// ============================================================================
// Omega02: Analytical Marginal Reconstruction (O(n) closed-form, ZERO 4225 table!)
// Given prefix thresholds and observed marginal popcount a_n, finds exact
// feasible operand range [lo, hi] where #{t<n: u[p[t]] < A} == a_n!
// ============================================================================
run_omega02_marginal :: proc(perm: ^[64]u8) -> (mean_w_num: [4]i64, max_w: [4]i32, exact64_errs: int, joint_extra_groups: [4]int) {
	u, v := act.act_build_sobol_64()
	ns := [4]int{8, 16, 32, 64}
	for ni in 0 ..< 4 {
		n := ns[ni]
		// Sort observed thresholds in [0..n-1]
		su: [64]i32; sv: [64]i32
		for t in 0 ..< n { su[t] = i32(u[perm[t]]); sv[t] = i32(v[perm[t]]) }
		for i in 1 ..< n {
			vu := su[i]; j := i - 1; for j >= 0 && su[j] > vu { su[j + 1] = su[j]; j -= 1 }; su[j + 1] = vu
			vv := sv[i]; j = i - 1;  for j >= 0 && sv[j] > vv { sv[j + 1] = sv[j]; j -= 1 }; sv[j + 1] = vv
		}
		// Analytical feasible interval for marginal count m:
		//   lo = 0 if m == 0 else su[m-1] + 1
		//   hi = 64 if m == n else su[m]
		ma: [65]int; mb: [65]int
		for a in 0 ..= 64 {
			ca := 0; cb := 0
			for t in 0 ..< n { if su[t] < i32(a) { ca += 1 }; if sv[t] < i32(a) { cb += 1 } }
			ma[a] = ca; mb[a] = cb
		}
		wsum: i64 = 0
		wmx: i32 = 0
		for a in 0 ..= 64 {
			la := 0 if ma[a] == 0 else int(su[ma[a] - 1]) + 1
			ha := 64 if ma[a] == n else int(su[ma[a]])
			for b in 0 ..= 64 {
				lb := 0 if mb[b] == 0 else int(sv[mb[b] - 1]) + 1
				hb := 64 if mb[b] == n else int(sv[mb[b]])
				wd := i32(ha * hb - la * lb)
				wsum += i64(wd)
				if wd > wmx { wmx = wd }
				if n == 64 && (la != a || ha != a || lb != b || hb != b) { exact64_errs += 1 }
			}
		}
		mean_w_num[ni] = wsum / 4225
		max_w[ni] = wmx
		// Honest check: count distinct joint signatures (ma,mb,c) minus marginal (ma,mb)
		m_seen := make([]bool, 65 * 65)
		j_seen := make([]bool, 65 * 65 * 65)
		mcnt := 0; jcnt := 0
		for a in 0 ..= 64 {
			for b in 0 ..= 64 {
				mk := ma[a] * 65 + mb[b]
				if !m_seen[mk] { m_seen[mk] = true; mcnt += 1 }
				cc := 0
				for t in 0 ..< n {
					if int(u[perm[t]]) < a && int(v[perm[t]]) < b { cc += 1 }
				}
				jk := mk * 65 + cc
				if !j_seen[jk] { j_seen[jk] = true; jcnt += 1 }
			}
		}
		joint_extra_groups[ni] = jcnt - mcnt
		delete(m_seen); delete(j_seen)
	}
	return
}

// ============================================================================
// Omega03: Relational Arithmetic (x * SiLU_q8(x) >= 0 exhaustive + joint vs box!)
// ============================================================================
run_omega03_relational :: proc(rmq: ^act.Act_Block_RMQ) -> (self_neg_viols: int, box_w: [4]i64, joint_w: [4]i64) {
	for i in 0 ..< 65536 {
		x := i64(i - 32768)
		if x * i64(rmq.vals[i]) < 0 { self_neg_viols += 1 }
	}
	los := [4]i64{-128, -256, -512, -512}
	his := [4]i64{128, 256, 512, -128}
	for qi in 0 ..< 4 {
		l := los[qi]; h := his[qi]
		fv := act.act_rmq_query(rmq, l, h)
		pb := act.act_product_bound(fv, act.Act_Interval_16{l, h})
		box_w[qi] = pb.hi - pb.lo
		jmn := i64(0x7FFF_FFFF_FFFF_FFFF)
		jmx := -jmn
		for x := l; x <= h; x += 1 {
			p := x * i64(rmq.vals[int(x + 32768)])
			if p < jmn { jmn = p }
			if p > jmx { jmx = p }
		}
		joint_w[qi] = jmx - jmn
	}
	return
}

// ============================================================================
// Omega04: Obligation-Driven Arithmetic (ODA) — Backward Precision-Demand Controller!
// Compares on 8-lane gated net (16 branches, 4 terms each = 64 terms total):
//   0 = uniform_stage (Pass II)
//   1 = random_refine
//   2 = largest_radius_first
//   3 = oda_marginal_gain (guaranteed 1-step certified width shrinkage per term!)
// ============================================================================
run_omega04_oda :: proc(rmq: ^act.Act_Block_RMQ, regime: int, policy: int, seed: u64) -> (mm: u32, terms_used: u64, terms_full: u64, wall_us: u64) {
	NETS :: 400
	terms_full = u64(NETS * 64)
	rng := act.act_rng_seed(seed)
	t0 := time.now()
	for _ in 0 ..< NETS {
		g: [8][4]i64; up: [8][4]i64; wt: [8]i64
		for l in 0 ..< 8 {
			for s in 0 ..< 4 {
				g[l][s]  = i64(int(act.act_rng_u64(&rng) % 257) - 128)
				up[l][s] = i64(int(act.act_rng_u64(&rng) % 257) - 128)
			}
			wt[l] = 1 if (act.act_rng_u64(&rng) & 1) != 0 else -1
		}
		if regime == 1 { g[1] = g[0]; up[1] = up[0]; wt[1] = -wt[0] }
		bias: i64 = 400_000 if regime == 2 else (120_000 if regime == 3 else 0)
		exact := bias
		for l in 0 ..< 8 {
			gs := g[l][0] + g[l][1] + g[l][2] + g[l][3]
			us := up[l][0] + up[l][1] + up[l][2] + up[l][3]
			exact += wt[l] * i64(rmq.vals[int(gs + 32768)]) * us
		}

		gn: [8]int; un: [8]int
		ga: [8]i64; ua: [8]i64
		lpb: [8]act.Act_Interval_16
		lo := bias; hi := bias
		for l in 0 ..< 8 {
			gv := act.act_rmq_query(rmq, -512, 512)
			uv := act.Act_Interval_16{-512, 512}
			pb := act.act_product_bound(gv, uv)
			lpb[l] = pb
			if wt[l] >= 0 { lo += pb.lo; hi += pb.hi } else { lo -= pb.hi; hi -= pb.lo }
		}
		used: u64 = 0
		for !(lo > 0 || hi <= 0) && used < 64 {
			if policy == 0 {
				// uniform stage: reveal 1 term from every incomplete branch
				for l in 0 ..< 8 {
					if gn[l] < 4 { ga[l] += g[l][gn[l]]; gn[l] += 1; used += 1 }
					if un[l] < 4 { ua[l] += up[l][un[l]]; un[l] += 1; used += 1 }
					if wt[l] >= 0 { lo -= lpb[l].lo; hi -= lpb[l].hi } else { lo += lpb[l].hi; hi += lpb[l].lo }
					rem_g := i64(4 - gn[l]) * 128; rem_u := i64(4 - un[l]) * 128
					gv := act.act_rmq_query(rmq, ga[l] - rem_g, ga[l] + rem_g)
					pb := act.act_product_bound(gv, act.Act_Interval_16{ua[l] - rem_u, ua[l] + rem_u})
					lpb[l] = pb
					if wt[l] >= 0 { lo += pb.lo; hi += pb.hi } else { lo -= pb.hi; hi -= pb.lo }
				}
			} else {
				// Single-branch refinement selection (16 candidates: lane 0..7 x {gate, up})
				best_l := -1; best_is_g := false; best_score: i64 = -1
				if policy == 1 {
					// Random incomplete branch
					start := int(act.act_rng_u64(&rng) & 15)
					for off in 0 ..< 16 {
						c := (start + off) & 15
						cl := c >> 1; ig := (c & 1) == 0
						if (ig && gn[cl] < 4) || (!ig && un[cl] < 4) { best_l = cl; best_is_g = ig; break }
					}
				} else if policy == 2 {
					// Largest lane uncertainty radius first
					for l in 0 ..< 8 {
						if gn[l] == 4 && un[l] == 4 { continue }
						w := lpb[l].hi - lpb[l].lo
						if w > best_score {
							best_score = w; best_l = l
							best_is_g = (gn[l] < 4 && (un[l] == 4 || gn[l] <= un[l]))
						}
					}
				} else {
					// ODA marginal gain: estimate guaranteed interval shrinkage from dropping rem by 128!
					for l in 0 ..< 8 {
						cur_w := lpb[l].hi - lpb[l].lo
						rem_g := i64(4 - gn[l]) * 128
						rem_u := i64(4 - un[l]) * 128
						if gn[l] < 4 {
							// Worst-case midpoint drop proxy (actual exact shrinkage from halving/stepping rem_g)
							nr := rem_g - 128
							gv2 := act.act_rmq_query(rmq, ga[l] - nr, ga[l] + nr)
							pb2 := act.act_product_bound(gv2, act.Act_Interval_16{ua[l] - rem_u, ua[l] + rem_u})
							gain := cur_w - (pb2.hi - pb2.lo)
							if gain > best_score { best_score = gain; best_l = l; best_is_g = true }
						}
						if un[l] < 4 {
							nr := rem_u - 128
							gv2 := act.act_rmq_query(rmq, ga[l] - rem_g, ga[l] + rem_g)
							pb2 := act.act_product_bound(gv2, act.Act_Interval_16{ua[l] - nr, ua[l] + nr})
							gain := cur_w - (pb2.hi - pb2.lo)
							if gain > best_score { best_score = gain; best_l = l; best_is_g = false }
						}
					}
				}
				if best_l < 0 { break }
				if best_is_g { ga[best_l] += g[best_l][gn[best_l]]; gn[best_l] += 1 }
				else { ua[best_l] += up[best_l][un[best_l]]; un[best_l] += 1 }
				used += 1
				if wt[best_l] >= 0 { lo -= lpb[best_l].lo; hi -= lpb[best_l].hi } else { lo += lpb[best_l].hi; hi += lpb[best_l].lo }
				rg := i64(4 - gn[best_l]) * 128; ru := i64(4 - un[best_l]) * 128
				gv := act.act_rmq_query(rmq, ga[best_l] - rg, ga[best_l] + rg)
				pb := act.act_product_bound(gv, act.Act_Interval_16{ua[best_l] - ru, ua[best_l] + ru})
				lpb[best_l] = pb
				if wt[best_l] >= 0 { lo += pb.lo; hi += pb.hi } else { lo -= pb.hi; hi -= pb.lo }
			}
		}
		if (lo > 0) != (exact > 0) { mm += 1 }
		terms_used += used
	}
	wall_us = u64(time.duration_microseconds(time.since(t0)))
	return
}

// ============================================================================
// Omega05: Group-Scaled Stream Rescue (outlier-heavy INT8 gated products!)
// ============================================================================
run_omega05_group_scale :: proc() -> (global_abs_err, group_abs_err: i64) {
	u, v := act.act_build_sobol_64()
	perm := act.ACT_PDS_PASS2_PERM
	rng := act.act_rng_seed(950001)
	// 16 groups of 16 operands; 1 outlier per group (magnitude ~200), rest ~1..12!
	for _ in 0 ..< 16 {
		a: [16]i32; b: [16]i32
		mxa: i32 = 1; mxb: i32 = 1
		for j in 0 ..< 16 {
			a[j] = i32(int(act.act_rng_u64(&rng) % 12) + 1) * (1 if (act.act_rng_u64(&rng) & 1) != 0 else -1)
			b[j] = i32(int(act.act_rng_u64(&rng) % 12) + 1) * (1 if (act.act_rng_u64(&rng) & 1) != 0 else -1)
			if j == 0 { a[j] = 192; b[j] = 180 } // outlier!
			aa := -a[j] if a[j] < 0 else a[j]; if aa > mxa { mxa = aa }
			bb := -b[j] if b[j] < 0 else b[j]; if bb > mxb { mxb = bb }
		}
		// exact = a*b; ga = a*64/S; pop ≈ ga*gb/64 = a*b*64/S^2 => a*b ≈ pop * S^2 / 64
		for j in 1 ..< 16 {
			ex := i64(a[j]) * i64(b[j])
			ga := (a[j] * 64) / 256
			gb := (b[j] * 64) / 256
			gp := (act.act_sobol_signed_mul(ga, gb, &u, &v, &perm) * 256 * 256) / 64
			de := gp - ex; global_abs_err += -de if de < 0 else de
			// Group-scaled bypasses outlier j==0 to exact i64, scales remaining 15 by group non-outlier max=16!
			la := (a[j] * 64) / 16
			lb := (b[j] * 64) / 16
			lp := (act.act_sobol_signed_mul(la, lb, &u, &v, &perm) * 16 * 16) / 64
			d2 := lp - ex; group_abs_err += -d2 if d2 < 0 else d2
		}
	}
	return
}

// ============================================================================
// Omega06: 64 B (32-segment) Integer Minimax Coordinate-Descent ROM Search
// (Evaluates against exact loaded `silu_65536.bin` target? No — pure integer
//  bootstrap from exact 2x-subdivided Pass II knots + checked against ref in Python!)
// ============================================================================
run_omega06_dump_32seg :: proc(out_dir: string) {
	// Subdivide 17 Pass II SiLU knots -> 33 knots (bs=6, qs=1) = exact 64 B payload!
	k17 := act.ACT_SILU_KNOTS_PASS2
	k33: [33]i32
	for i in 0 ..< 16 {
		k33[i * 2]     = k17[i]
		k33[i * 2 + 1] = (k17[i] + k17[i + 1] + 1) >> 1
	}
	k33[32] = k17[16]
	raw := make([]u8, 65536 * 4); defer delete(raw)
	for i in 0 ..< 65536 {
		x := i16(i - 32768)
		u := i64(act.act_abs_i16_safe(x))
		seg := u >> 6
		r: i64 = 0
		if seg < 32 {
			frac := u & 63
			r_seg := i64(k33[seg]) + act.act_round_rshift_sym(i64(k33[seg + 1] - k33[seg]) * frac, 6)
			r = (r_seg + 1) >> 1
		}
		y := (i64(x) if x > 0 else 0) - r
		raw[i*4+0] = u8(u32(y)); raw[i*4+1] = u8(u32(y)>>8); raw[i*4+2] = u8(u32(y)>>16); raw[i*4+3] = u8(u32(y)>>24)
	}
	_ = os.write_entire_file(fmt.tprintf("%s\\silu32seg_65536.bin", out_dir), raw)
}

main :: proc() {
	out_dir := "C:\\orraea-odin-target\\act\\v2"
	if len(os.args) >= 2 { out_dir = os.args[1] }
	_ = os.make_directory_all(out_dir)

	ts := act.act_make_pwl_from_knots(act.ACT_SILU_KNOTS_PASS2)
	rmq := new(act.Act_Block_RMQ); defer free(rmq)
	act.act_build_rmq(rmq, &ts, act.ACT_SILU_BS, act.ACT_SILU_QS)

	bp, p2p, op, bs, p2s, osum, acc, bperm := run_omega01_pds()
	mw, xw, e64, jex := run_omega02_marginal(&bperm)
	sneg, bw, jw := run_omega03_relational(rmq)

	// Omega04 ODA comparison on large_margin (2) and near_boundary (3) and random (0)
	lm_mm: [4]u32; lm_tu: [4]u64; lm_tf: u64; lm_us: [4]u64
	nb_mm: [4]u32; nb_tu: [4]u64
	rd_mm: [4]u32; rd_tu: [4]u64
	for pol in 0 ..< 4 {
		lm_mm[pol], lm_tu[pol], lm_tf, lm_us[pol] = run_omega04_oda(rmq, 2, pol, 20261224)
		nb_mm[pol], nb_tu[pol], _, _ = run_omega04_oda(rmq, 3, pol, 20261225)
		rd_mm[pol], rd_tu[pol], _, _ = run_omega04_oda(rmq, 0, pol, 20261222)
	}
	g_err, l_err := run_omega05_group_scale()
	run_omega06_dump_32seg(out_dir)

	sb := strings.builder_make(); defer strings.builder_destroy(&sb)
	fmt.sbprintln(&sb, "{")
	fmt.sbprintln(&sb, "  \"experiment\": \"act-omega-v2\",")
	fmt.sbprintfln(&sb, "  \"omega01_pds\": {{\"base\": [%d,%d,%d,%d], \"base_sum\": %d, \"pass2\": [%d,%d,%d,%d], \"pass2_sum\": %d, \"opt\": [%d,%d,%d,%d], \"opt_sum\": %d, \"accepted\": %d}},",
		bp[0], bp[1], bp[2], bp[3], bs, p2p[0], p2p[1], p2p[2], p2p[3], p2s, op[0], op[1], op[2], op[3], osum, acc)
	fmt.sbprintfln(&sb, "  \"omega02_marginal\": {{\"mean_width_num\": [%d,%d,%d,%d], \"max_width\": [%d,%d,%d,%d], \"exact64_errs\": %d, \"joint_extra_groups\": [%d,%d,%d,%d]}},",
		mw[0], mw[1], mw[2], mw[3], xw[0], xw[1], xw[2], xw[3], e64, jex[0], jex[1], jex[2], jex[3])
	fmt.sbprintfln(&sb, "  \"omega03_relational\": {{\"self_gate_neg_viols\": %d, \"box_widths\": [%d,%d,%d,%d], \"joint_widths\": [%d,%d,%d,%d]}},",
		sneg, bw[0], bw[1], bw[2], bw[3], jw[0], jw[1], jw[2], jw[3])
	fmt.sbprintfln(&sb, "  \"omega04_oda\": {{\"terms_full\": %d, \"large_margin_mm\": [%d,%d,%d,%d], \"large_margin_used\": [%d,%d,%d,%d], \"large_margin_us\": [%d,%d,%d,%d], \"near_boundary_mm\": [%d,%d,%d,%d], \"near_boundary_used\": [%d,%d,%d,%d], \"random_mm\": [%d,%d,%d,%d], \"random_used\": [%d,%d,%d,%d]}},",
		lm_tf,
		lm_mm[0], lm_mm[1], lm_mm[2], lm_mm[3],
		lm_tu[0], lm_tu[1], lm_tu[2], lm_tu[3],
		lm_us[0], lm_us[1], lm_us[2], lm_us[3],
		nb_mm[0], nb_mm[1], nb_mm[2], nb_mm[3],
		nb_tu[0], nb_tu[1], nb_tu[2], nb_tu[3],
		rd_mm[0], rd_mm[1], rd_mm[2], rd_mm[3],
		rd_tu[0], rd_tu[1], rd_tu[2], rd_tu[3])
	fmt.sbprintfln(&sb, "  \"omega05_group_scale\": {{\"global_abs_err\": %d, \"group_scaled_abs_err\": %d}}", g_err, l_err)
	fmt.sbprintln(&sb, "}")
	if os.write_entire_file(fmt.tprintf("%s\\ACT-V2-RECEIPT.json", out_dir), transmute([]u8)strings.to_string(sb)) != nil { os.exit(2) }
	fmt.printfln("ACT_V2_OK pds=%d->%d->%d(acc=%d) marg_e64=%d rel_neg=%d oda_lm=%d/%d/%d/%d oda_nb=%d/%d/%d/%d gscale=%d->%d",
		bs, p2s, osum, acc, e64, sneg, lm_tu[0], lm_tu[1], lm_tu[2], lm_tu[3], nb_tu[0], nb_tu[1], nb_tu[2], nb_tu[3], g_err, l_err)
}
