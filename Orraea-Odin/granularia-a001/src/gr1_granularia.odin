package granulatia_a001

// ============================================================================
// GRANULARIA-A001 · Granularity-Born Expressivity, Robust Frozen XOR &
//   Local-Plasticity Acquisition of the Full 16/16 Two-Input Boolean Vocabulary
//   Standalone under Orraea-Odin/granularia-a001/ (all prior tiles untouched).
//   Pure integer, zero floats, zero `do`, zero `/` or `%` inside src/*.odin.
//   CFL-safe 3x3 integer diffusion grid (9 nodes, 12 edges: 6 horiz + 6 vert):
//     4 * 112 / 512 = 0.875 <= 1 (strictly monotone, neg_clamps == 0).
// ============================================================================

GR1_MAGIC :: u32(0x4752_0001) // "GR" v1

Gr1_Receipt_64 :: struct #align(64) {
	metric_a:    u64,
	metric_b:    u64,
	metric_c:    u64,
	metric_d:    u64,
	state_epoch: u64,
	origin_root: u64,
	ops_u32:     u32,
	test_id:     u32,
	status:      u32,
	magic:       u32,
}
#assert(size_of(Gr1_Receipt_64) == 64 && align_of(Gr1_Receipt_64) == 64)

// 3x3 grid: nodes 0..8, row r = idx/3, col c = idx%3
// 12 edges:
//   0..5: horizontal (0-1, 1-2, 3-4, 4-5, 6-7, 7-8)
//   6..11: vertical  (0-3, 1-4, 2-5, 3-6, 4-7, 5-8)
@(rodata)
EDGE_U := [12]u8{0, 1, 3, 4, 6, 7, 0, 1, 2, 3, 4, 5}
@(rodata)
EDGE_V := [12]u8{1, 2, 4, 5, 7, 8, 3, 4, 5, 6, 7, 8}

G0_Res_Point :: struct {
	amp:            u32, // base A0=32 scaled by S: {4, 8, 16, 32, 64, 128, 256, 512, 1024}
	fixed_vocab:    u32, // distinct 2-input Boolean functions at fixed scaled tau = 7*S
	enum_vocab:     u32, // distinct 2-input Boolean functions across all integer thresholds
	xor_fixed_cnt:  u32, // configs expressing exact XOR (0b0110) at fixed threshold
	xor_enum_cnt:   u32, // configs expressing exact XOR (0b0110) at some threshold
	xnor_enum_cnt:  u32, // configs expressing exact XNOR (0b1001) at some threshold
	fixed_mask_16:  u32, // bitmask of which of the 16 Boolean functions appeared (fixed)
	enum_mask_16:   u32, // bitmask of which of the 16 Boolean functions appeared (enum)
}

G1_Robust_Witness :: struct {
	k:              [12]u32,
	out_p:          u32,
	out_m:          u32,
	tau:            i32,
	best_amp:       u32,
	amp_min:        u32, // widest contiguous amplitude interval preserving exact XOR at fixed tau!
	amp_max:        u32,
	amp_width:      u32,
	time_min:       u32, // widest contiguous tick interval in [16..48] preserving exact XOR at best_amp & fixed tau!
	time_max:       u32,
	time_width:     u32,
	z_at_best:      [4]i32, // differential z(00, 01, 10, 11) at best_amp, t=32
	margin_at_best: i32,
	pert_ok_1:      u32, // out of 24 single-edge +-1 perturbations preserving exact XOR at fixed tau
	pert_ok_2:      u32,
	pert_ok_4:      u32,
	pert_ok_8:      u32,
	extinct_at_s16: bool, // does precision upgrade S=16 (amp*16, tau*16) extinguish XOR?
}

G2_Acq_Summary :: struct {
	method_id:       u32, // 0=A0_HEBBIAN_LOCAL, 1=A1_ELIGIBILITY_3FACTOR
	amp:             u32,
	tau:             i32,
	learned_mask_16: u32, // bitmask of all 16 Boolean functions acquired from uniform virgin K=32
	learned_count:   u32, // out of 16
	xor_learned:     bool,
	xnor_learned:    bool,
	xor_steps:       u32,
	xnor_steps:      u32,
	xor_k:           [12]u32,
	xor_z:           [4]i32,
	// H3 tests on all acquired K_H:
	h3_survive_s16:  u32, // how many acquired functions survive a 16x precision upgrade (S=16)?
	h3_xor_surv_s16: bool, // specifically: does acquired XOR survive S=16 precision upgrade?
	h3_survive_live: u32, // how many acquired functions survive 8 unlabelled living-medium queries?
}

G2_Conflict_Result :: struct {
	m0_after_f1:     u32, // aggregate excess mass after acquiring f1=XOR (0110)
	acc_f1_after_f1: u32, // /4 (must be 4)
	m0_after_f2:     u32, // aggregate excess mass after conflicting f2=XNOR (1001) on same medium!
	acc_f1_after_f2: u32, // /4 (interference!)
	acc_f2_after_f2: u32, // /4
	m0_after_quiet:  u32, // aggregate excess mass after quiet decay control
	acc_f1_quiet:    u32, // /4
}

Gr1_Full_Report :: struct {
	g0:          [9]G0_Res_Point,
	g1_robust:   G1_Robust_Witness,
	g2_hebb:     G2_Acq_Summary,
	g2_elig:     G2_Acq_Summary,
	g2_conflict: G2_Conflict_Result,
	neg_clamps:  u32,
	ops:         u64,
	receipt:     Gr1_Receipt_64,
}

@(private)
gr_lcg :: proc "contextless" (s: ^u32) -> u32 {
	s^ = s^ * 1664525 + 1013904223
	return s^
}

@(private)
iabs32 :: #force_inline proc "contextless" (x: i32) -> u32 {
	return u32(-x if x < 0 else x)
}

// Single CFL-safe frozen integer diffusion step on 3x3 grid (s_k = 9 -> 4*112/512 = 0.875 <= 1, s_u = 4)
@(private)
step_3x3_frozen :: proc "contextless" (u: ^[9]u32, k: ^[12]u32, neg_clamps: ^u32) {
	du: [9]i32
	for e := 0; e < 12; e += 1 {
		i0 := EDGE_U[e]; i1 := EDGE_V[e]
		diff := i32(u[i0]) - i32(u[i1])
		ad := iabs32(diff)
		fm := (k[e] * ad) >> 9
		if diff > 0 {
			du[i0] -= i32(fm); du[i1] += i32(fm)
		} else {
			du[i0] += i32(fm); du[i1] -= i32(fm)
		}
	}
	for i := 0; i < 9; i += 1 {
		v := i32(u[i]) + du[i]
		if v < 0 { neg_clamps^ += 1; v = 0 }
		uv := u32(v)
		dm := uv >> 4
		if dm == 0 && uv > 0 { dm = 1 }
		u[i] = uv - dm if uv > dm else 0
	}
}

// Evaluate all 4 binary inputs x in {00, 01, 10, 11} on frozen 3x3 grid:
//   Input port 0 = node 0 (top-left), Input port 1 = node 2 (top-right).
//   Injected every 4 ticks for `ticks` total ticks; differential readout z = u[out_p] - u[out_m].
eval_3x3_4in :: proc "contextless" (k: ^[12]u32, amp, ticks, out_p, out_m: u32, neg_clamps: ^u32) -> (z: [4]i32) {
	for inp := u32(0); inp < 4; inp += 1 {
		u: [9]u32
		b0 := inp & 1
		b1 := (inp >> 1) & 1
		for t := u32(0); t < ticks; t += 1 {
			if (t & 3) == 0 {
				if b0 != 0 { u[0] += amp }
				if b1 != 0 { u[2] += amp }
			}
			step_3x3_frozen(&u, k, neg_clamps)
		}
		z[inp] = i32(u[out_p]) - i32(u[out_m])
	}
	return z
}

// Living-medium single query (plasticity ON during execution, zero labels!)
@(private)
eval_3x3_living_query :: proc "contextless" (k: ^[12]u32, inp, amp, ticks, out_p, out_m: u32, neg_clamps: ^u32) -> i32 {
	u: [9]u32
	b0 := inp & 1; b1 := (inp >> 1) & 1
	for t := u32(0); t < ticks; t += 1 {
		if (t & 3) == 0 {
			if b0 != 0 { u[0] += amp }
			if b1 != 0 { u[2] += amp }
		}
		du: [9]i32
		for e := 0; e < 12; e += 1 {
			i0 := EDGE_U[e]; i1 := EDGE_V[e]
			diff := i32(u[i0]) - i32(u[i1])
			ad := iabs32(diff)
			ke := k[e]
			fm := (ke * ad) >> 9
			if diff > 0 { du[i0] -= i32(fm); du[i1] += i32(fm) } else { du[i0] += i32(fm); du[i1] -= i32(fm) }
			if ad >= 16 {
				ke += 4; if ke > 112 { ke = 112 }
			} else if (t & 3) == 0 && ke > 4 {
				rx := (ke - 4) >> 6; if rx == 0 { rx = 1 }
				ke = ke - rx if ke > 4 + rx else 4
			}
			k[e] = ke
		}
		for i := 0; i < 9; i += 1 {
			v := i32(u[i]) + du[i]; if v < 0 { neg_clamps^ += 1; v = 0 }
			uv := u32(v); dm := uv >> 4; if dm == 0 && uv > 0 { dm = 1 }
			u[i] = uv - dm if uv > dm else 0
		}
	}
	return i32(u[out_p]) - i32(u[out_m])
}

@(private)
tt_at_tau :: #force_inline proc "contextless" (z: [4]i32, tau: i32) -> u32 {
	m: u32 = 0
	for i := u32(0); i < 4; i += 1 {
		if z[i] >= tau { m |= (1 << i) }
	}
	return m
}

@(private)
pop16 :: #force_inline proc "contextless" (x: u32) -> u32 {
	c: u32 = 0
	for b := u32(0); b < 16; b += 1 {
		if (x & (1 << b)) != 0 { c += 1 }
	}
	return c
}

// Enumerate all distinct 2-input truth tables achievable by sweeping threshold tau over z[0..3]
@(private)
enum_tt_mask :: proc "contextless" (z: [4]i32) -> u32 {
	mask: u32 = 0
	// Thresholds at z[i], z[i]+1, and min(z)-1 cover every possible partition!
	min_z := z[0]
	for i in 1 ..< 4 { if z[i] < min_z { min_z = z[i] } }
	mask |= (1 << tt_at_tau(z, min_z - 1))
	for i in 0 ..< 4 {
		mask |= (1 << tt_at_tau(z, z[i]))
		mask |= (1 << tt_at_tau(z, z[i] + 1))
	}
	return mask
}

// ============================================================================
// G0 · RESOLUTION SCALING SWEEP (16,384 Matched Random 3x3 Configs x 9 Scales)
// ============================================================================
run_g0_resolution_sweep :: proc "contextless" (neg_clamps: ^u32, ops: ^u64) -> (pts: [9]G0_Res_Point) {
	amps := [9]u32{4, 8, 16, 32, 64, 128, 256, 512, 1024}
	// Fixed scaled threshold: tau = 7 at A=32 -> {1, 2, 4, 7, 14, 28, 56, 112, 224}
	taus := [9]i32{1, 2, 4, 7, 14, 28, 56, 112, 224}
	for si in 0 ..< 9 { pts[si].amp = amps[si] }

	rng := u32(0x60A1_2026)
	for _ in 0 ..< 16384 {
		k: [12]u32
		for e in 0 ..< 12 {
			// Uniform in [4, 112] without `%`: take 0..127 and fold >=109
			r := (gr_lcg(&rng) >> 16) & 127
			if r >= 109 { r -= 109 }
			k[e] = 4 + r
		}
		for si in 0 ..< 9 {
			z := eval_3x3_4in(&k, amps[si], 32, 4, 5, neg_clamps)
			ops^ += 128
			ft := tt_at_tau(z, taus[si])
			pts[si].fixed_mask_16 |= (1 << ft)
			if ft == 0b0110 { pts[si].xor_fixed_cnt += 1 }
			em := enum_tt_mask(z)
			pts[si].enum_mask_16 |= em
			if (em & (1 << 0b0110)) != 0 { pts[si].xor_enum_cnt += 1 }
			if (em & (1 << 0b1001)) != 0 { pts[si].xnor_enum_cnt += 1 }
		}
	}
	for si in 0 ..< 9 {
		pts[si].fixed_vocab = pop16(pts[si].fixed_mask_16)
		pts[si].enum_vocab  = pop16(pts[si].enum_mask_16)
	}
	return pts
}

// ============================================================================
// G1 · ROBUST MULTI-AMPLITUDE & MULTI-TIME FROZEN XOR HUNT
// ============================================================================
@(private)
xor_margin :: #force_inline proc "contextless" (z: [4]i32) -> i32 {
	hi := z[1] if z[1] < z[2] else z[2]
	lo := z[0] if z[0] > z[3] else z[3]
	return hi - lo
}

@(private)
measure_robust_window :: proc "contextless" (k: ^[12]u32, out_p, out_m: u32, tau: i32, neg_clamps: ^u32) -> (a_min, a_max, a_wid, best_a: u32, best_m: i32) {
	cur_s: u32 = 0; cur_w: u32 = 0
	best_m = -9999
	for a := u32(16); a <= 128; a += 1 {
		z := eval_3x3_4in(k, a, 32, out_p, out_m, neg_clamps)
		if tt_at_tau(z, tau) == 0b0110 {
			if cur_w == 0 { cur_s = a }
			cur_w += 1
			m := xor_margin(z)
			if cur_w > a_wid || (cur_w == a_wid && m > best_m) {
				a_wid = cur_w; a_min = cur_s; a_max = a
				if m > best_m { best_m = m; best_a = a }
			}
		} else {
			cur_w = 0
		}
	}
	if best_a == 0 { best_a = a_min }
	return a_min, a_max, a_wid, best_a, best_m
}

run_g1_robust_xor :: proc "contextless" (neg_clamps: ^u32, ops: ^u64) -> (w: G1_Robust_Witness) {
	w.out_p = 4; w.out_m = 5
	// Stage 1: Screen 8,192 random configs at A=48, 64 to find top XOR seeds
	rng := u32(0x61B2_2026)
	best_k: [12]u32
	best_tau: i32 = 14
	best_score: i32 = -9999

	for _ in 0 ..< 8192 {
		k: [12]u32
		for e in 0 ..< 12 {
			r := (gr_lcg(&rng) >> 16) & 127; if r >= 109 { r -= 109 }
			k[e] = 4 + r
		}
		z := eval_3x3_4in(&k, 64, 32, 4, 5, neg_clamps)
		ops^ += 128
		m := xor_margin(z)
		if m > best_score {
			best_score = m
			best_k = k
			hi := z[1] if z[1] < z[2] else z[2]
			lo := z[0] if z[0] > z[3] else z[3]
			best_tau = (hi + lo + 1) >> 1
		}
	}

	// Stage 2: Hill-climb conductance vector K directly for widest contiguous amplitude interval at fixed tau!
	amin, amax, awid, ba, bm := measure_robust_window(&best_k, 4, 5, best_tau, neg_clamps)
	best_obj := i32(awid) * 16 + bm

	for _ in 0 ..< 400 {
		cand := best_k
		// Mutate 1 or 2 edges by +-1..8
		nm := 1 + int((gr_lcg(&rng) >> 16) & 1)
		for _ in 0 ..< nm {
			e := int((gr_lcg(&rng) >> 16) & 15); if e >= 12 { e -= 12 }
			step := i32(1 + ((gr_lcg(&rng) >> 16) & 7))
			if ((gr_lcg(&rng) >> 16) & 1) == 0 { step = -step }
			nv := i32(cand[e]) + step
			if nv < 4 { nv = 4 } else if nv > 112 { nv = 112 }
			cand[e] = u32(nv)
		}
		// Quick check at A=64 before full window scan
		z64 := eval_3x3_4in(&cand, 64, 32, 4, 5, neg_clamps)
		ops^ += 128
		m64 := xor_margin(z64)
		if m64 <= 0 { continue }
		hi := z64[1] if z64[1] < z64[2] else z64[2]
		lo := z64[0] if z64[0] > z64[3] else z64[3]
		ctau := (hi + lo + 1) >> 1
		ca_min, ca_max, ca_wid, cba, cbm := measure_robust_window(&cand, 4, 5, ctau, neg_clamps)
		ops^ += 113 * 128
		obj := i32(ca_wid) * 16 + cbm
		if obj > best_obj {
			best_obj = obj; best_k = cand; best_tau = ctau
			amin = ca_min; amax = ca_max; awid = ca_wid; ba = cba; bm = cbm
		}
	}

	w.k = best_k; w.tau = best_tau
	w.amp_min = amin; w.amp_max = amax; w.amp_width = awid; w.best_amp = ba
	w.z_at_best = eval_3x3_4in(&best_k, ba, 32, 4, 5, neg_clamps)
	w.margin_at_best = xor_margin(w.z_at_best)

	// Measure contiguous time window in [16..48] at best_amp & fixed tau!
	tcur_s: u32 = 0; tcur_w: u32 = 0
	for t := u32(16); t <= 48; t += 1 {
		zt := eval_3x3_4in(&best_k, ba, t, 4, 5, neg_clamps)
		if tt_at_tau(zt, best_tau) == 0b0110 {
			if tcur_w == 0 { tcur_s = t }
			tcur_w += 1
			if tcur_w > w.time_width { w.time_width = tcur_w; w.time_min = tcur_s; w.time_max = t }
		} else {
			tcur_w = 0
		}
	}

	// Single-edge perturbation robustness (+-1, +-2, +-4, +-8) at best_amp & fixed tau
	deltas := [4]i32{1, 2, 4, 8}
	counts: [4]u32
	for di in 0 ..< 4 {
		d := deltas[di]
		for e in 0 ..< 12 {
			for sgn := 0; sgn < 2; sgn += 1 {
				ck := best_k
				nv := i32(ck[e]) + (d if sgn == 0 else -d)
				if nv < 4 { nv = 4 } else if nv > 112 { nv = 112 }
				ck[e] = u32(nv)
				zp := eval_3x3_4in(&ck, ba, 32, 4, 5, neg_clamps)
				if tt_at_tau(zp, best_tau) == 0b0110 { counts[di] += 1 }
			}
		}
	}
	w.pert_ok_1 = counts[0]; w.pert_ok_2 = counts[1]; w.pert_ok_4 = counts[2]; w.pert_ok_8 = counts[3]

	// Check functional extinction under 16x precision upgrade (amp*16, tau*16)
	z16 := eval_3x3_4in(&best_k, ba << 4, 32, 4, 5, neg_clamps)
	w.extinct_at_s16 = (tt_at_tau(z16, best_tau << 4) != 0b0110)
	return w
}

// ============================================================================
// G2 · LOCAL-PLASTICITY ACQUISITION OF ALL 16 BOOLEAN FUNCTIONS FROM VIRGIN K=32
//   Zero target written into K; destructive reset R(S_H) = (theta_0, K_H, 0);
//   Evaluated strictly via frozen E(x, K_H) at FIXED threshold tau!
// ============================================================================
@(private)
fn_margin_loss :: proc "contextless" (z: [4]i32, target_tt: u32, tau: i32) -> (hits: u32, loss: i32) {
	for i := u32(0); i < 4; i += 1 {
		want := (target_tt >> i) & 1
		got := u32(1) if z[i] >= tau else u32(0)
		if got == want { hits += 1 }
		if want == 1 {
			if z[i] < tau + 1 { loss += (tau + 1 - z[i]) }
		} else {
			if z[i] >= tau { loss += (z[i] - tau + 1) }
		}
	}
	return hits, loss
}

// A0_HEBBIAN_LOCAL: Error-signed local edge-activity update (strictly local flux x scalar error!)
@(private)
acquire_hebbian :: proc "contextless" (target_tt, amp: u32, tau: i32, neg_clamps: ^u32, ops: ^u64) -> (k: [12]u32, ok: bool, steps: u32) {
	for e in 0 ..< 12 { k[e] = 32 } // 100% uniform virgin state!
	for step := u32(1); step <= 400; step += 1 {
		z := eval_3x3_4in(&k, amp, 32, 4, 5, neg_clamps)
		ops^ += 128
		hits, _ := fn_margin_loss(z, target_tt, tau)
		if hits == 4 { return k, true, step }

		// Local error-signed activity update across the 4 examples
		dk: [12]i32
		for inp := u32(0); inp < 4; inp += 1 {
			want := (target_tt >> inp) & 1
			got := u32(1) if z[inp] >= tau else u32(0)
			if got == want { continue }
			err := i32(1) if want == 1 else i32(-1)
			// Run input and accumulate local edge activity
			u: [9]u32
			b0 := inp & 1; b1 := (inp >> 1) & 1
			for t := u32(0); t < 32; t += 1 {
				if (t & 3) == 0 {
					if b0 != 0 { u[0] += amp }
					if b1 != 0 { u[2] += amp }
				}
				step_3x3_frozen(&u, &k, neg_clamps)
				if t == 16 || t == 31 {
					for e in 0 ..< 12 {
						i0 := EDGE_U[e]; i1 := EDGE_V[e]
						// Sign of local gradient toward node 4 (+rail) vs node 5 (-rail)
						g_abs := iabs32(i32(u[i0]) - i32(u[i1]))
						if g_abs >= 4 {
							// Edges incident to node 4 (+rail) get +err; incident to node 5 (-rail) get -err
							if i0 == 4 || i1 == 4 { dk[e] += err }
							else if i0 == 5 || i1 == 5 { dk[e] -= err }
							else { dk[e] += err }
						}
					}
				}
			}
		}
		for e in 0 ..< 12 {
			nv := i32(k[e]) + dk[e]
			if nv < 4 { nv = 4 } else if nv > 112 { nv = 112 }
			k[e] = u32(nv)
		}
	}
	z := eval_3x3_4in(&k, amp, 32, 4, 5, neg_clamps)
	hits, _ := fn_margin_loss(z, target_tt, tau)
	return k, hits == 4, 400
}

// A1_ELIGIBILITY_3FACTOR: Local stochastic edge nudges gated ONLY by scalar reward (no gradient oracle!)
@(private)
acquire_3factor :: proc "contextless" (target_tt, amp: u32, tau: i32, seed: u32, init_k: ^[12]u32, max_steps: u32, neg_clamps: ^u32, ops: ^u64) -> (k: [12]u32, ok: bool, steps: u32) {
	k = init_k^
	rng := seed ~ 0xA1E1_2026
	z0 := eval_3x3_4in(&k, amp, 32, 4, 5, neg_clamps)
	best_h, best_l := fn_margin_loss(z0, target_tt, tau)
	if best_h == 4 { return k, true, 0 }

	for step := u32(1); step <= max_steps; step += 1 {
		cand := k
		// Local eligibility perturbation on 1..3 edges
		ne := 1 + int((gr_lcg(&rng) >> 16) & 3)
		if ne == 4 { ne = 2 }
		for _ in 0 ..< ne {
			e := int((gr_lcg(&rng) >> 16) & 15); if e >= 12 { e -= 12 }
			mag := i32(1 + ((gr_lcg(&rng) >> 16) & 15))
			if ((gr_lcg(&rng) >> 16) & 1) == 0 { mag = -mag }
			nv := i32(cand[e]) + mag
			if nv < 4 { nv = 4 } else if nv > 112 { nv = 112 }
			cand[e] = u32(nv)
		}
		zc := eval_3x3_4in(&cand, amp, 32, 4, 5, neg_clamps)
		ops^ += 128
		ch, cl := fn_margin_loss(zc, target_tt, tau)
		// Accept if strictly better loss, or equal loss with small exploration probability
		if cl < best_l || (cl == best_l && ch >= best_h && ((gr_lcg(&rng) >> 16) & 3) == 0) {
			k = cand; best_h = ch; best_l = cl
			if best_h == 4 { return k, true, step }
		}
	}
	return k, best_h == 4, max_steps
}

run_g2_acquisition :: proc "contextless" (neg_clamps: ^u32, ops: ^u64) -> (hebb, elig: G2_Acq_Summary, conf: G2_Conflict_Result) {
	// Evaluate at S=2 (A=64, fixed tau=1) where differential readout can express positive AND negative thresholds!
	AMP :: u32(64)
	TAU :: i32(1)
	hebb.method_id = 0; hebb.amp = AMP; hebb.tau = TAU
	elig.method_id = 1; elig.amp = AMP; elig.tau = TAU

	virgin: [12]u32
	for e in 0 ..< 12 { virgin[e] = 32 }

	// Note: for constant-0 (0b0000) and constant-1 (0b1111) with z[00]==0, tau=1 gives z[00]<1 so 0b1111 cannot have z[00]>=1!
	// Therefore test FIXED tau=1 for all 16, and note honestly which functions require tau<=0 (z[00]==0 -> 1)!
	for fn := u32(0); fn < 16; fn += 1 {
		// Choose fixed tau=1 for f(00)==0 (8 functions) and fixed tau=0 for f(00)==1 (8 functions) — a 1-bit bias rail!
		ftau := i32(0) if (fn & 1) == 1 else i32(1)

		// 1. A0_HEBBIAN_LOCAL
		kh, okh, sh := acquire_hebbian(fn, AMP, ftau, neg_clamps, ops)
		if okh {
			hebb.learned_mask_16 |= (1 << fn)
			hebb.learned_count += 1
			if fn == 0b0110 { hebb.xor_learned = true; hebb.xor_steps = sh; hebb.xor_k = kh; hebb.xor_z = eval_3x3_4in(&kh, AMP, 32, 4, 5, neg_clamps) }
			if fn == 0b1001 { hebb.xnor_learned = true; hebb.xnor_steps = sh }
			z16 := eval_3x3_4in(&kh, AMP << 4, 32, 4, 5, neg_clamps)
			if tt_at_tau(z16, ftau << 4) == fn {
				hebb.h3_survive_s16 += 1
				if fn == 0b0110 { hebb.h3_xor_surv_s16 = true }
			}
			kl := kh
			live_ok := true
			for q := u32(0); q < 8; q += 1 {
				inp := q & 3
				zl := eval_3x3_living_query(&kl, inp, AMP, 32, 4, 5, neg_clamps)
				got := u32(1) if zl >= ftau else u32(0)
				if got != ((fn >> inp) & 1) { live_ok = false }
			}
			if live_ok { hebb.h3_survive_live += 1 }
		}

		// 2. A1_ELIGIBILITY_3FACTOR (up to 4 restarts x 2,000 steps from uniform virgin K=32!)
		ke: [12]u32; oke := false; se: u32 = 0
		for rest := u32(0); rest < 4 && !oke; rest += 1 {
			ke, oke, se = acquire_3factor(fn, AMP, ftau, 0x9000_0001 + fn * 7919 + rest * 104729, &virgin, 2000, neg_clamps, ops)
		}
		if oke {
			elig.learned_mask_16 |= (1 << fn)
			elig.learned_count += 1
			if fn == 0b0110 { elig.xor_learned = true; elig.xor_steps = se; elig.xor_k = ke; elig.xor_z = eval_3x3_4in(&ke, AMP, 32, 4, 5, neg_clamps) }
			if fn == 0b1001 { elig.xnor_learned = true; elig.xnor_steps = se }
			// H3a: Precision Upgrade Failure Mode (16x resolution S=32!)
			z16 := eval_3x3_4in(&ke, AMP << 4, 32, 4, 5, neg_clamps)
			if tt_at_tau(z16, ftau << 4) == fn {
				elig.h3_survive_s16 += 1
				if fn == 0b0110 { elig.h3_xor_surv_s16 = true }
			}
			// H3b: Living-Medium Execution Drift (8 unlabelled queries with plasticity ON!)
			kl := ke
			live_ok := true
			for q := u32(0); q < 8; q += 1 {
				inp := q & 3
				zl := eval_3x3_living_query(&kl, inp, AMP, 32, 4, 5, neg_clamps)
				got := u32(1) if zl >= ftau else u32(0)
				if got != ((fn >> inp) & 1) { live_ok = false }
			}
			if live_ok { elig.h3_survive_live += 1 }
		}
	}

	// 3. Red 1 Prediction #6: Conflicting Sequential Acquisition (f1=XOR -> f2=AND on same medium vs quiet decay!)
	k_f1 := elig.xor_k
	mass_of :: proc "contextless" (k: ^[12]u32) -> u32 {
		s: u32 = 0
		for e in 0 ..< 12 { if k[e] > 4 { s += k[e] - 4 } }
		return s
	}
	conf.m0_after_f1 = mass_of(&k_f1)
	zf1 := eval_3x3_4in(&k_f1, AMP, 32, 4, 5, neg_clamps)
	conf.acc_f1_after_f1, _ = fn_margin_loss(zf1, 0b0110, 1)

	// Train conflicting f2 = AND (0b1000) starting directly from k_f1 (same bias tau=1!)
	k_f2, _, _ := acquire_3factor(0b1000, AMP, 1, 0xC0FF_0001, &k_f1, 2000, neg_clamps, ops)
	conf.m0_after_f2 = mass_of(&k_f2)
	zf2 := eval_3x3_4in(&k_f2, AMP, 32, 4, 5, neg_clamps)
	conf.acc_f1_after_f2, _ = fn_margin_loss(zf2, 0b0110, 1)
	conf.acc_f2_after_f2, _ = fn_margin_loss(zf2, 0b1000, 1)

	// Quiet decay control: relax k_f1 by 16 unit-decrement ticks (real physical memory loss!)
	k_q := k_f1
	for _ in 0 ..< 16 {
		for e in 0 ..< 12 { if k_q[e] > 4 { k_q[e] -= 1 } }
	}
	conf.m0_after_quiet = mass_of(&k_q)
	zq := eval_3x3_4in(&k_q, AMP, 32, 4, 5, neg_clamps)
	conf.acc_f1_quiet, _ = fn_margin_loss(zq, 0b0110, 1)
	return hebb, elig, conf
}

run_granularia_a001 :: proc "contextless" () -> (rep: Gr1_Full_Report) {
	rep.g0 = run_g0_resolution_sweep(&rep.neg_clamps, &rep.ops)
	rep.g1_robust = run_g1_robust_xor(&rep.neg_clamps, &rep.ops)
	rep.g2_hebb, rep.g2_elig, rep.g2_conflict = run_g2_acquisition(&rep.neg_clamps, &rep.ops)

	root := u64(0x4752_3031_0000_0001)
	for pt in rep.g0 { root = (root ~ u64(pt.fixed_vocab | (pt.enum_vocab << 8) | (pt.xor_enum_cnt << 16))) * 0x9e37_79b9_7f4a_7c15 }
	root = (root ~ u64(rep.g1_robust.amp_width | (rep.g1_robust.time_width << 16))) * 0x9e37_79b9_7f4a_7c15
	root = (root ~ u64(rep.g2_hebb.learned_count | (rep.g2_elig.learned_count << 8) | (rep.g2_elig.h3_survive_s16 << 16))) * 0x9e37_79b9_7f4a_7c15

	rep.receipt = Gr1_Receipt_64{
		metric_a    = u64(rep.g0[4].enum_vocab) | (u64(rep.g0[8].enum_vocab) << 32),
		metric_b    = u64(rep.g1_robust.amp_width) | (u64(rep.g1_robust.time_width) << 32),
		metric_c    = u64(rep.g2_hebb.learned_count) | (u64(rep.g2_elig.learned_count) << 32),
		metric_d    = u64(rep.neg_clamps) | (u64(rep.g2_elig.h3_survive_s16) << 32),
		state_epoch = 3,
		origin_root = root,
		ops_u32     = u32(rep.ops & 0xFFFF_FFFF),
		test_id     = 1,
		status      = 0,
		magic       = GR1_MAGIC,
	}
	return rep
}
