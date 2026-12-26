package svs_a001

// ============================================================================
// SPIDER vs SERPENT · Combinatorix a001 · Creatures & 6 Habitats
//
// Hard controlled-experiment invariant:
//   - IDENTICAL 4 organs {o[0], o[1], o[2], o[3]} (same Svs_Creature struct!)
//   - IDENTICAL memory footprint (size_of(Svs_Creature) identical for both!)
//   - IDENTICAL observations (a, b, y_obs) on paired seeds!
//   - IDENTICAL message budget: 6 edge messages per tick!
//       SPIDER:  6 symmetric mesh edges (4 perimeter + 2 diagonals)
//       SERPENT: 3 forward spine (A->B->C->D) + 2 inner loop (C<->B) + 1 outer loop (D->A)
//   - ZERO floats, ZERO `do`, ZERO `/` or `%` inside src/*.odin!
// ============================================================================

import cap "../../cap-frozen/src"
import crd "../../credit/src"

Svs_Creature :: struct {
	topo:         Svs_Topology,
	_pad0:        [3]u8,
	organs:       [4]Svs_Organ,
	w_q8:         [4]i32, // online learned organ reliability weights in [16..256]
	outer_d_ctx:  i32,    // SERPENT D->A slow outer feedback state (unused=0 in SPIDER)
	d_err_ewma:   i32,    // SERPENT D rolling residual error (Q4)
	c_err_ewma:   i32,    // SERPENT C rolling local residual error (Q4)
	msgs_sent:    u64,    // verified == 6 per tick for BOTH topologies!
}

Svs_Run_Metrics :: struct {
	exact_ok:    u64,
	near_ok:     u64, // |y_hat - y_clean| <= 1
	total:       u64,
	abs_err_sum: u64,
	ret_ok:      u64, // return-to-A accuracy on H2_NOISY_SHIFT
	ret_tot:     u64,
	msgs_sent:   u64,
}

Svs_Env_Spec :: struct {
	r1_fac:  cap.Cap_Factor,
	xor_lut: [16]i8,
	cir_lut: [16]i8,
	ygg_lut: [5]i8,
	q_exc:   [4]i8,
}

svs_rand_sign :: #force_inline proc "contextless" (rng: ^u64) -> i8 {
	return 1 if (svs_sm64(rng) & 1) == 0 else -1
}

svs_build_env :: proc "contextless" (rng: ^u64) -> (ev: Svs_Env_Spec) {
	ub: u16 = 0; vb: u16 = 0
	for i in 0 ..< SVS_N {
		if (svs_sm64(rng) & 1) == 0 { ub |= u16(1) << uint(i) }
		if (svs_sm64(rng) & 1) == 0 { vb |= u16(1) << uint(i) }
	}
	ev.r1_fac = cap.Cap_Factor{u_bits = ub, v_bits = vb, u_mask = 0xFFFF, v_mask = 0xFFFF, scale = 3}
	for i in 0 ..< 16 { ev.xor_lut[i] = i8(1 + (svs_sm64(rng) & 3)) * svs_rand_sign(rng) }
	for i in 0 ..< 16 { ev.cir_lut[i] = i8(1 + (svs_sm64(rng) & 3)) * svs_rand_sign(rng) }
	b2 := [5]i8{-3, 2, -4, 3, 4}
	fl := svs_rand_sign(rng)
	for i in 0 ..< 5 { ev.ygg_lut[i] = fl * b2[i] }
	for i in 0 ..< 4 { ev.q_exc[i] = i8(2 + (svs_sm64(rng) & 3)) * svs_rand_sign(rng) }
	return
}

svs_creature_init :: proc "contextless" (c: ^Svs_Creature, topo: Svs_Topology, kinds: [4]Svs_Organ_Kind) {
	c^ = {}
	c.topo = topo
	for i in 0 ..< 4 {
		svs_organ_init(&c.organs[i], kinds[i])
		c.w_q8[i] = 128
	}
	c.d_err_ewma = 64
	c.c_err_ewma = 64
}

// One strictly prequential step: returns `y_hat` BEFORE seeing `y_obs`, then updates from `y_obs`!
// BOTH topologies exchange EXACTLY 6 directed/peer messages per tick!
svs_step :: proc "contextless" (
	c: ^Svs_Creature,
	hb: ^Svs_Holo_Basis,
	a, b: int,
	y_obs: i32,
) -> (y_hat: i32) {
	if c.topo == .SPIDER {
		// ---- SPIDER (Spatial Recurrence: 6 symmetric mesh edges: 0-1, 1-3, 3-2, 2-0, 0-3, 1-2) ----
		p1: [4]i32
		cf1: [4]i32
		for i in 0 ..< 4 { p1[i], cf1[i] = svs_organ_predict(&c.organs[i], hb, a, b, 0) }

		// Symmetric peer relaxation across all 6 mesh edges!
		peer_sum: [4]i32
		total_w1: i32 = 0
		for i in 0 ..< 4 { total_w1 += (c.w_q8[i] * p1[i]) >> 8 }
		for i in 0 ..< 4 { peer_sum[i] = total_w1 - ((c.w_q8[i] * p1[i]) >> 8) }
		c.msgs_sent += 6 // 6 symmetric pairwise edges (4 perimeter + 2 diagonals)

		p2: [4]i32
		contrib: [4]i32
		sum_c: i32 = 0
		for i in 0 ..< 4 {
			p2[i], _ = svs_organ_predict(&c.organs[i], hb, a, b, peer_sum[i])
			contrib[i] = (c.w_q8[i] * p2[i]) >> 8
			sum_c += contrib[i]
		}
		y_hat = crd.crd_clamp(sum_c, -12, 12)

		// Online parallel update strictly AFTER prediction!
		full_err := svs_abs(y_obs - y_hat)
		// Symmetric peer-disagreement energy across mesh (damps outlier spikes when peers agree!)
		disagree: i32 = 0
		for i in 0 ..< 4 {
			for j in i + 1 ..< 4 { disagree += svs_abs(p1[i] - p1[j]) }
		}
		// Compute next weights symmetrically before updating organs (guarantees 100% permutation invariance!)
		next_w: [4]i32
		for i in 0 ..< 4 {
			without_i := crd.crd_clamp(sum_c - contrib[i], -12, 12)
			err_no_i := svs_abs(y_obs - without_i)
			// Did organ i help reduce error? Update reliability weight symmetrically!
			dw: i32 = 8 if full_err < err_no_i else (-6 if full_err > err_no_i else 0)
			if svs_abs(y_obs - p2[i]) <= 1 { dw += 4 }
			next_w[i] = crd.crd_clamp(c.w_q8[i] + dw, 16, 256)
		}
		gate: i32 = 160 if (full_err >= 6 && disagree <= 6) else 224
		for i in 0 ..< 4 {
			lat_res := crd.crd_clamp(y_obs - (sum_c - contrib[i]), -12, 12)
			svs_organ_update(&c.organs[i], hb, a, b, lat_res, peer_sum[i], gate)
			c.w_q8[i] = next_w[i]
		}
		return y_hat
	}

	// ---- SERPENT (Sequential Recurrence: A->B->C->D + C<->B inner loop + D->A outer loop = 6 edges) ----
	// Stage A (0): receives slow outer feedback D->A from previous tick!
	p0, _ := svs_organ_predict(&c.organs[0], hb, a, b, c.outer_d_ctx)
	c0 := (c.w_q8[0] * p0) >> 8

	// Edge 1 (A->B): Stage B receives A's prediction as context
	p1, _ := svs_organ_predict(&c.organs[1], hb, a, b, c0)
	c1 := (c.w_q8[1] * p1) >> 8

	// Edge 2 (B->C): Stage C receives A+B
	p2, cf2 := svs_organ_predict(&c.organs[2], hb, a, b, c0 + c1)

	// Edges 3 & 4 (Inner loop C->B + B->C): C feeds local confidence/residual state back to B, B refines!
	inner_ctx := p2 if (c.c_err_ewma >= 48 || cf2 >= 10) else 0
	p1_ref, _ := svs_organ_predict(&c.organs[1], hb, a, b, c0 + inner_ctx)
	c1_ref := (c.w_q8[1] * p1_ref) >> 8
	p2_ref, _ := svs_organ_predict(&c.organs[2], hb, a, b, c0 + c1_ref)
	c2_ref := (c.w_q8[2] * p2_ref) >> 8

	// Edge 5 (C->D): Stage D receives refined A+B'+C' and consolidates!
	p3, _ := svs_organ_predict(&c.organs[3], hb, a, b, c0 + c1_ref + c2_ref)
	c3 := (c.w_q8[3] * p3) >> 8

	// Edge 6 (D->A): updated after observation below!
	c.msgs_sent += 6

	sum_s := c0 + c1_ref + c2_ref + c3
	y_hat = crd.crd_clamp(sum_s, -12, 12)

	// Staged residual updates + two-timescale feedback!
	e_all := svs_abs(y_obs - y_hat)
	e_after_c := svs_abs(y_obs - crd.crd_clamp(c0 + c1_ref + c2_ref, -12, 12))
	c.c_err_ewma = c.c_err_ewma - (c.c_err_ewma >> 4) + (min(e_after_c, 12) << 1)
	c.d_err_ewma = c.d_err_ewma - (c.d_err_ewma >> 4) + (min(e_all, 12) << 1)

	// Update weights by staged contribution
	contribs := [4]i32{c0, c1_ref, c2_ref, c3}
	preds := [4]i32{p0, p1_ref, p2_ref, p3}
	for i in 0 ..< 4 {
		without_i := crd.crd_clamp(sum_s - contribs[i], -12, 12)
		err_no_i := svs_abs(y_obs - without_i)
		dw: i32 = 8 if e_all < err_no_i else (-6 if e_all > err_no_i else 0)
		if svs_abs(y_obs - preds[i]) <= 1 { dw += 4 }
		c.w_q8[i] = crd.crd_clamp(c.w_q8[i] + dw, 16, 256)
	}

	// Two-timescale plasticity gates:
	//   A gets SLOW outer gate D->A (shielded when D is happy; wide open when D detects regime shift!)
	//   B gets FAST inner gate C->B (amplified when C sees local residual error!)
	gate_a: i32 = 256 if c.d_err_ewma >= 40 else 96
	gate_b: i32 = 256 if c.c_err_ewma >= 36 else 160
	gate_c: i32 = 224
	gate_d: i32 = 224

	// Staged residual peeling A -> B -> C -> D!
	svs_organ_update(&c.organs[0], hb, a, b, y_obs, c.outer_d_ctx, gate_a)
	r_b := crd.crd_clamp(y_obs - c0, -12, 12)
	svs_organ_update(&c.organs[1], hb, a, b, r_b, c0 + inner_ctx, gate_b)
	r_c := crd.crd_clamp(y_obs - (c0 + c1_ref), -12, 12)
	svs_organ_update(&c.organs[2], hb, a, b, r_c, c0 + c1_ref, gate_c)
	r_d := crd.crd_clamp(y_obs - (c0 + c1_ref + c2_ref), -12, 12)
	svs_organ_update(&c.organs[3], hb, a, b, r_d, c0 + c1_ref + c2_ref, gate_d)

	// Outer feedback D->A for next tick!
	c.outer_d_ctx = p3
	return y_hat
}

// Run one paired creature across `n_seeds` on habitat `hab` (strictly identical observations!).
svs_eval_creature :: proc "contextless" (
	hb: ^Svs_Holo_Basis,
	topo: Svs_Topology,
	kinds: [4]Svs_Organ_Kind,
	hab: Svs_Habitat,
	n_seeds: int,
	salt: u64,
) -> (m: Svs_Run_Metrics) {
	TICKS :: 320 // 4 epochs x 80 ticks (plenty for CAP>=96 crystallization & shifts!)
	for si in 0 ..< n_seeds {
		rng := salt + u64(hab) * 0x100000 + u64(si) * 0x9E37_79B9
		ev := svs_build_env(&rng)
		cr: Svs_Creature
		svs_creature_init(&cr, topo, kinds)

		for t in 0 ..< TICKS {
			a := int(svs_sm64(&rng) & 15)
			b := int(svs_sm64(&rng) & 15)
			r1 := cap.cap_factor_eval(&ev.r1_fac, a, b)
			xo := i32(ev.xor_lut[(a ~ b) & 15])
			ci := i32(ev.cir_lut[(a - b) & 15])
			yg := i32(ev.ygg_lut[svs_ygg_depth(a, b)])

			y_clean: i32 = 0
			is_ret := false
			switch hab {
			case .H1_CHIMERA_SIM:
				y_clean = r1 if ((a ~ b) & 1) == 0 else xo
			case .H2_NOISY_SHIFT:
				if t < 80 { y_clean = r1 }
				else if t < 160 { y_clean = xo }
				else if t < 240 { y_clean = yg }
				else { y_clean = r1; is_ret = true }
			case .H3_COMP_RESIDUAL:
				y_clean = crd.crd_clamp(r1 + xo + yg, -12, 12)
			case .H4_DEEP_CASCADE:
				y_clean = xo if r1 >= 0 else crd.crd_clamp(-xo + yg, -12, 12)
			case .H5_LOCAL_DRIFT:
				// Global stable RANK1 + quadrant/circulant local drift flipping every 80 ticks!
				phase := (t >> 6) & 3
				loc := ci if ((a >> 3) == (phase & 1)) else i32(ev.q_exc[phase])
				y_clean = crd.crd_clamp(r1 + loc, -12, 12)
			case .H6_PURE_NOISE:
				y_clean = i32((svs_sm64(&rng) & 7)) - 4
			}

			y_obs := y_clean
			if hab == .H2_NOISY_SHIFT && (svs_sm64(&rng) & 7) == 0 {
				y_obs = crd.crd_clamp(-y_clean + i32(svs_rand_sign(&rng)) * 5, -12, 12)
			}

			y_hat := svs_step(&cr, hb, a, b, y_obs)
			ae := svs_abs(y_hat - y_clean)
			if ae == 0 { m.exact_ok += 1 }
			if ae <= 1 { m.near_ok += 1 }
			m.abs_err_sum += u64(ae)
			m.total += 1
			if is_ret {
				if ae <= 1 { m.ret_ok += 1 }
				m.ret_tot += 1
			}
		}
		m.msgs_sent += cr.msgs_sent
	}
	return
}

// Enumerate all 35 = C(7, 4) distinct 4-organ quartets in canonical order (0 <= i < j < k < l < 7).
svs_all_quartets :: proc "contextless" () -> (qs: [SVS_N_QUARTS][4]Svs_Organ_Kind) {
	idx := 0
	for a in 0 ..< SVS_N_ORGANS {
		for b in a + 1 ..< SVS_N_ORGANS {
			for c in b + 1 ..< SVS_N_ORGANS {
				for d in c + 1 ..< SVS_N_ORGANS {
					qs[idx] = {Svs_Organ_Kind(a), Svs_Organ_Kind(b), Svs_Organ_Kind(c), Svs_Organ_Kind(d)}
					idx += 1
				}
			}
		}
	}
	return
}

// Enumerate all 4! = 24 permutations of a 4-organ quartet.
svs_all_perms4 :: proc "contextless" (q: [4]Svs_Organ_Kind) -> (ps: [24][4]Svs_Organ_Kind) {
	idx := 0
	for i in 0 ..< 4 {
		for j in 0 ..< 4 {
			if j == i { continue }
			for k in 0 ..< 4 {
				if k == i || k == j { continue }
				l := 6 - i - j - k
				ps[idx] = {q[i], q[j], q[k], q[l]}
				idx += 1
			}
		}
	}
	return
}
