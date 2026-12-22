package fiber_ocellus

import "core:math"
import "core:mem"
import "core:testing"
import abi "../../ocellus_abi"

// Deterministic PRNG (xorshift64*) so every test and receipt is 100% reproducible.
rng_u64 :: proc "contextless" (state: ^u64) -> u64 {
	x := state^
	x ~= x >> 12
	x ~= x << 25
	x ~= x >> 27
	state^ = x
	return x * 0x2545_F491_4F6C_DD1D
}

rng_f64_unit :: proc "contextless" (state: ^u64) -> f64 {
	return f64(rng_u64(state) >> 11) * (1.0 / 9007199254740992.0)
}

rng_f64_range :: proc "contextless" (state: ^u64, lo, hi: f64) -> f64 {
	return lo + (hi - lo) * rng_f64_unit(state)
}

rng_normal :: proc "contextless" (state: ^u64) -> f64 {
	// Sum of 12 uniforms - 6 (zero libm sin/cos/log, clean bell distribution).
	s := 0.0
	for i := 0; i < 12; i += 1 {
		s += rng_f64_unit(state)
	}
	return s - 6.0
}

mat4_invert :: proc "contextless" (A: [FIBER_DIM][FIBER_DIM]f64) -> ([FIBER_DIM][FIBER_DIM]f64, bool) {
	aug: [FIBER_DIM][2 * FIBER_DIM]f64
	for i := 0; i < FIBER_DIM; i += 1 {
		for j := 0; j < FIBER_DIM; j += 1 {
			aug[i][j] = A[i][j]
			aug[i][FIBER_DIM + j] = 1.0 if i == j else 0.0
		}
	}
	for col := 0; col < FIBER_DIM; col += 1 {
		piv := col
		best := abs(aug[col][col])
		for r := col + 1; r < FIBER_DIM; r += 1 {
			if abs(aug[r][col]) > best {
				best = abs(aug[r][col])
				piv = r
			}
		}
		if best < 1e-12 {
			return {}, false
		}
		if piv != col {
			aug[col], aug[piv] = aug[piv], aug[col]
		}
		inv_p := 1.0 / aug[col][col]
		for j := 0; j < 2 * FIBER_DIM; j += 1 {
			aug[col][j] *= inv_p
		}
		for r := 0; r < FIBER_DIM; r += 1 {
			if r == col {
				continue
			}
			fac := aug[r][col]
			for j := 0; j < 2 * FIBER_DIM; j += 1 {
				aug[r][j] -= fac * aug[col][j]
			}
		}
	}
	out: [FIBER_DIM][FIBER_DIM]f64
	for i := 0; i < FIBER_DIM; i += 1 {
		for j := 0; j < FIBER_DIM; j += 1 {
			out[i][j] = aug[i][FIBER_DIM + j]
		}
	}
	return out, true
}

vec4_max_abs_diff :: proc "contextless" (a, b: [FIBER_DIM]f64) -> f64 {
	m := 0.0
	for i := 0; i < FIBER_DIM; i += 1 {
		d := abs(a[i] - b[i])
		if d > m {
			m = d
		}
	}
	return m
}

make_rand_leaf :: proc "contextless" (state: ^u64, consult_prob_pct: u64 = 8) -> Chrono_Node {
	n := Chrono_Node{
		min_slack  = i64(rng_u64(state) % 100),
		tick_count = 1,
		flags      = NODE_FLAG_VALID,
	}
	for i := 0; i < ROPE_STATES; i += 1 {
		for j := 0; j < ROPE_STATES; j += 1 {
			if i == j || (rng_u64(state) % 10) < 6 {
				n.trop[i][j] = i64(1 + (rng_u64(state) % 19))
			} else {
				n.trop[i][j] = TROP_INF
			}
		}
		n.trans_map[i] = u8(rng_u64(state) % ROPE_STATES)
		n.hazard_map[i] = u8(rng_u64(state) % 2)
		if n.hazard_map[i] != 0 {
			n.flags |= NODE_FLAG_CONTAINS_SCAR
		}
	}
	n.write_mask = rng_u64(state) & 0xFFFF
	if (rng_u64(state) % 100) < consult_prob_pct {
		n.consult_or = u64(1) << (rng_u64(state) % 32)
	}
	return n
}

@(test)
test_fi_g0_zero_warm_allocs_and_packing :: proc(t: ^testing.T) {
	// Tracking allocator check: 10,000 warm evaluations must make 0 allocations and 0 leaks.
	track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track, context.allocator)
	defer mem.tracking_allocator_destroy(&track)
	saved_alloc := context.allocator
	context.allocator = mem.tracking_allocator(&track)
	defer context.allocator = saved_alloc

	// Pre-build Aegis, Rope, CoW Rope, and Banach inputs outside warm loop.
	seed := u64(0xCAFE_BABE_1234_5678)
	corpus: [256][AEGIS_DIM]f64
	handles: [256]u64
	for i := 0; i < 256; i += 1 {
		norm2 := 0.0
		for d := 0; d < AEGIS_DIM; d += 1 {
			v := rng_normal(&seed)
			corpus[i][d] = v
			norm2 += v * v
		}
		inv := 1.0 / math.sqrt(norm2)
		for d := 0; d < AEGIS_DIM; d += 1 {
			corpus[i][d] *= inv
		}
		handles[i] = u64(1000 + i)
	}
	q0: [AEGIS_DIM]f64
	n0 := 0.0
	for d := 0; d < AEGIS_DIM; d += 1 {
		q0[d] = rng_normal(&seed)
		n0 += q0[d] * q0[d]
	}
	for d := 0; d < AEGIS_DIM; d += 1 {
		q0[d] /= math.sqrt(n0)
	}
	winners: [5]int
	aegis, ok_a := aegis_build(corpus[:], handles[:], q0, AEGIS_DIM, 5, 1, 0x01, 0x02, 0x04, winners[:])
	testing.expect(t, ok_a, "aegis_build should succeed")

	leaves: [ROPE_TICKS]Chrono_Node
	for i := 0; i < ROPE_TICKS; i += 1 {
		leaves[i] = make_rand_leaf(&seed)
	}
	arena := new(Cow_Chrono_Rope, saved_alloc)
	defer free(arena, saved_alloc)
	root, st := cow_build(arena, leaves[:])
	testing.expect(t, st == .Exact_Splice_Verified && root >= 0, "cow_build ok")

	costs := [4]i64{10, 22, 34, 48}
	rlo := [4]i64{1, -1, -2, 0}
	rhi := [4]i64{2, 0, -1, 1}
	M := [FIBER_DIM][FIBER_DIM]f64{
		{2.5, 0.1, 0.0, 0.0},
		{0.0, 2.5, 0.1, 0.0},
		{0.0, 0.0, 2.5, 0.1},
		{0.1, 0.0, 0.0, 2.5},
	}
	B, ok_inv := mat4_invert(M)
	testing.expect(t, ok_inv, "mat4_invert ok")
	b_vec := [FIBER_DIM]f64{1.0, -0.5, 0.7, 0.2}
	x0 := mat4_vec4_f64(B, b_vec)

	allocs_before := track.total_allocation_count
	sink := 0
	dq: [AEGIS_DIM]f64
	dq[0] = 0.0001
	for i := 0; i < 10_000; i += 1 {
		if aegis_certify_dq_simd(&aegis, dq) { sink += 1 }
		node, ok_q := cow_query(arena, root, i & 127, (i & 127) + 64)
		if ok_q && node.tick_count == 64 { sink += 1 }
		win := fate_cost_window(costs[:], rlo[:], rhi[:], u64(i))
		if fate_cost_eval_at(win, u64(i)) == .Valid_Window { sink += 1 }
		ly := lyapunov_horizon_certified(0.05, 1.0, 1.1, 0.01, 1000)
		if ly.status == .Finite_Horizon { sink += 1 }
		bc := banach_certify_nonlinear(M, B, b_vec, x0, 0.05, 1)
		if bc.status == .Certified { sink += 1 }
		qiv, qst := rat_to_q40(i128(i + 1) * 1000003, 7)
		if qst == .Exact_Rational && qiv.lo_q40 <= qiv.hi_q40 { sink += 1 }
	}
	testing.expect(t, sink > 0, "warm loop executed")
	testing.expect_value(t, track.total_allocation_count - allocs_before, 0)
	testing.expect_value(t, len(track.allocation_map), 0)
	testing.expect_value(t, len(track.bad_free_array), 0)
}

@(test)
test_fi_g1_inertia_and_banach_shield :: proc(t: ^testing.T) {
	// Cave-of-Twins identical base mean p0 = 0.5, distinct fiber inertia (1,1) vs (10,10).
	ta, ok1 := inertia_from_counts(1, 1)
	tb, ok2 := inertia_from_counts(10, 10)
	testing.expect(t, ok1 && ok2, "inertia triplets valid")
	same_base, split, ok3 := inertia_split_twins(ta, tb)
	testing.expect(t, ok3 && same_base && split, "Cave of Twins must share base mean yet split on fiber")
	testing.expect(t, (ta.p1 - ta.p0_prime) > (tb.p1 - tb.p0_prime), "inertia gap shrinks with evidence mass")

	// 1,000 chained 10-step SM + nonlinear phi(x) trials comparing polish=0 vs polish=1 (Rung H2).
	seed := u64(4242)
	cert_0, cert_1, ref_0, viol_0, viol_1 := 0, 0, 0, 0, 0
	for trial := 0; trial < 1000; trial += 1 {
		A0: [FIBER_DIM][FIBER_DIM]f64
		for i := 0; i < FIBER_DIM; i += 1 {
			for j := 0; j < FIBER_DIM; j += 1 {
				A0[i][j] = (2.5 if i == j else 0.0) + rng_f64_range(&seed, -0.35, 0.35)
			}
		}
		B, ok_inv := mat4_invert(A0)
		testing.expect(t, ok_inv, "A0 invertible")
		M := A0
		ok_sm := true
		for s := 0; s < 10; s += 1 {
			u, v: [FIBER_DIM]f64
			for i := 0; i < FIBER_DIM; i += 1 {
				u[i] = rng_f64_range(&seed, -0.2, 0.2)
				v[i] = rng_f64_range(&seed, -0.2, 0.2)
			}
			for i := 0; i < FIBER_DIM; i += 1 {
				for j := 0; j < FIBER_DIM; j += 1 {
					M[i][j] += u[i] * v[j]
				}
			}
			B_next, ok_u := sm_rank1_update(B, u, v, 0.05)
			if !ok_u {
				ok_sm = false
				break
			}
			B = B_next
		}
		if !ok_sm {
			ref_0 += 1
			continue
		}
		M_true := M
		for i := 0; i < FIBER_DIM; i += 1 {
			for j := 0; j < FIBER_DIM; j += 1 {
				M_true[i][j] += rng_f64_range(&seed, -0.08, 0.08)
			}
		}
		alpha := 4.0 if (trial % 4 == 0) else 0.08
		b: [FIBER_DIM]f64
		for i := 0; i < FIBER_DIM; i += 1 {
			b[i] = rng_f64_range(&seed, -1.5, 1.5)
		}
		x_tilde := mat4_vec4_f64(B, b)

		c0 := banach_certify_nonlinear(M_true, B, b, x_tilde, alpha, 0)
		c1 := banach_certify_nonlinear(M_true, B, b, x_tilde, alpha, 1)
		testing.expect(t, c0.status == c1.status, "polish must preserve certify/refuse decision")
		if c0.status != .Certified {
			testing.expect(t, c0.status == .Reconstitute_From_H, "must fire Reconstitute_From_H")
			ref_0 += 1
			continue
		}
		// Solve true fixed point independently via 100 contractions.
		x_star := x_tilde
		for it := 0; it < 100; it += 1 {
			mx := mat4_vec4_f64(M_true, x_star)
			r: [FIBER_DIM]f64
			for i := 0; i < FIBER_DIM; i += 1 {
				r[i] = b[i] - (mx[i] + phi_eval_f64(x_star[i], alpha))
			}
			corr := mat4_vec4_f64(B, r)
			for i := 0; i < FIBER_DIM; i += 1 {
				x_star[i] += corr[i]
			}
		}
		cert_0 += 1
		cert_1 += 1
		if vec4_max_abs_diff(x_star, c0.x_hat) > c0.rho_hi {
			viol_0 += 1
		}
		if vec4_max_abs_diff(x_star, c1.x_hat) > c1.rho_hi {
			viol_1 += 1
		}
		testing.expect(t, c1.rho_hi <= c0.rho_hi + 1e-15, "polish tightens or preserves radius")
	}
	testing.expect(t, cert_0 >= 600 && ref_0 >= 200, "both certified and refused regimes exercised")
	testing.expect_value(t, viol_0, 0)
	testing.expect_value(t, viol_1, 0)
	// Near-singular Sherman-Morrison denominator must fail closed.
	I4 := [FIBER_DIM][FIBER_DIM]f64{{1, 0, 0, 0}, {0, 1, 0, 0}, {0, 0, 1, 0}, {0, 0, 0, 1}}
	_, ok_sing := sm_rank1_update(I4, [FIBER_DIM]f64{1, 0, 0, 0}, [FIBER_DIM]f64{-0.99, 0, 0, 0}, 0.05)
	testing.expect(t, !ok_sing, "near-singular SM must refuse")
}

@(test)
test_fi_g2_chrono_aegis_segments_and_ray :: proc(t: ^testing.T) {
	seed := u64(20261220)
	corpus: [256][AEGIS_DIM]f64
	handles: [256]u64
	for i := 0; i < 256; i += 1 {
		n2 := 0.0
		for d := 0; d < AEGIS_DIM; d += 1 {
			v := rng_normal(&seed)
			corpus[i][d] = v
			n2 += v * v
		}
		inv := 1.0 / math.sqrt(n2)
		for d := 0; d < AEGIS_DIM; d += 1 {
			corpus[i][d] *= inv
		}
		handles[i] = u64(5000 + i * 7)
	}
	q0: [AEGIS_DIM]f64
	n0 := 0.0
	for d := 0; d < AEGIS_DIM; d += 1 {
		q0[d] = rng_normal(&seed)
		n0 += q0[d] * q0[d]
	}
	for d := 0; d < AEGIS_DIM; d += 1 {
		q0[d] /= math.sqrt(n0)
	}
	winners: [5]int
	aegis, ok := aegis_build(corpus[:], handles[:], q0, AEGIS_DIM, 5, 1, 0x1, 0x2, 0x4, winners[:])
	testing.expect(t, ok, "aegis_build succeeds")
	testing.expect(t, aegis.r_rest_lo >= 3.0 * aegis.r_classic_lo, "facet peeling dramatically expands fallback radius")

	is_same_topk :: proc(corpus: [][AEGIS_DIM]f64, q: [AEGIS_DIM]f64, w0: [5]int) -> bool {
		// Every winner must strictly beat every outsider? Check top-5 set equality.
		min_w := f64(1e300)
		in_w: [256]bool
		for wi in w0 {
			in_w[wi] = true
			s := 0.0
			for d := 0; d < AEGIS_DIM; d += 1 {
				s += corpus[wi][d] * q[d]
			}
			if s < min_w {
				min_w = s
			}
		}
		for i := 0; i < 256; i += 1 {
			if in_w[i] {
				continue
			}
			s := 0.0
			for d := 0; d < AEGIS_DIM; d += 1 {
				s += corpus[i][d] * q[d]
			}
			if s >= min_w {
				return false
			}
		}
		return true
	}

	classic_hits, simd_hits, scalar_mismatch, false_certs := 0, 0, 0, 0
	ray_impacts, ray_horizons, ray_errors := 0, 0, 0
	for s := 0; s < 10_000; s += 1 {
		v: [AEGIS_DIM]f64
		vn := 0.0
		for d := 0; d < AEGIS_DIM; d += 1 {
			v[d] = rng_normal(&seed)
			vn += v[d] * v[d]
		}
		inv := 1.0 / math.sqrt(vn)
		for d := 0; d < AEGIS_DIM; d += 1 {
			v[d] *= inv
		}
		step := rng_f64_range(&seed, 0.2 * aegis.r_classic_lo, 1.3 * aegis.r_rest_lo)
		dq, q1: [AEGIS_DIM]f64
		for d := 0; d < AEGIS_DIM; d += 1 {
			dq[d] = step * v[d]
			q1[d] = q0[d] + dq[d]
		}
		c_cl := aegis_certify_classic_dq(&aegis, dq)
		c_sc := aegis_certify_dq_scalar(&aegis, dq)
		c_sm := aegis_certify_dq_simd(&aegis, dq)
		if c_sc != c_sm {
			scalar_mismatch += 1
		}
		if c_cl {
			classic_hits += 1
		}
		if c_sm {
			simd_hits += 1
			if !is_same_topk(corpus[:], q1, winners) {
				false_certs += 1
			}
		}
		if s < 1000 {
			rr := aegis_chrono_ray(&aegis, v)
			switch rr.status {
			case .Active_Facet_Impact:
				ray_impacts += 1
				qb, qa: [AEGIS_DIM]f64
				for d := 0; d < AEGIS_DIM; d += 1 {
					qb[d] = q0[d] + (0.999 * rr.t_impact_lo) * v[d]
					qa[d] = q0[d] + (1.001 * rr.t_impact_lo) * v[d]
				}
				if !is_same_topk(corpus[:], qb, winners) {
					ray_errors += 1
				}
				// Find raw indices for winner/chall handle
				wi_idx, ch_idx := -1, -1
				for i := 0; i < 256; i += 1 {
					if handles[i] == rr.winner { wi_idx = i }
					if handles[i] == rr.chall { ch_idx = i }
				}
				if wi_idx < 0 || ch_idx < 0 {
					ray_errors += 1
				} else {
					sw, sc_c := 0.0, 0.0
					for d := 0; d < AEGIS_DIM; d += 1 {
						sw += corpus[wi_idx][d] * qa[d]
						sc_c += corpus[ch_idx][d] * qa[d]
					}
					if !(sc_c > sw) {
						ray_errors += 1
					}
				}
			case .Horizon_Sphere_Reached:
				ray_horizons += 1
				if rr.winner != 0 || rr.chall != 0 {
					ray_errors += 1
				}
				qb: [AEGIS_DIM]f64
				for d := 0; d < AEGIS_DIM; d += 1 {
					qb[d] = q0[d] + (0.999 * rr.t_impact_lo) * v[d]
				}
				if !is_same_topk(corpus[:], qb, winners) {
					ray_errors += 1
				}
			case .Refused_Invalid_Ray:
				ray_errors += 1
			}
		}
	}
	testing.expect_value(t, scalar_mismatch, 0)
	testing.expect_value(t, false_certs, 0)
	testing.expect_value(t, ray_errors, 0)
	testing.expect(t, f64(simd_hits) >= 3.0 * f64(max(1, classic_hits)), "facet peeling >= 3.0x hit boost")
	testing.expect(t, ray_impacts > 0 && ray_horizons > 0, "both ray outcomes observed")

	// Razor-edge -1e-15 boundary control MUST be rejected.
	razor_docs: [2][AEGIS_DIM]f64
	razor_docs[0][0] = 1.0
	razor_docs[0][1] = -1.0
	razor_docs[0][2] = 0.5
	razor_docs[0][3] = 0.25
	razor_h := [2]u64{10, 20}
	rq0: [AEGIS_DIM]f64
	rq0[0] = 1.0
	rw: [1]int
	raegis, rok := aegis_build(razor_docs[:], razor_h[:], rq0, 4, 1, 1, 0, 0, 0, rw[:])
	testing.expect(t, rok, "razor aegis built")
	dq_bad: [AEGIS_DIM]f64
	dq_bad[0] = -1.0 - 1e-15
	testing.expect(t, !aegis_certify_dq_simd(&raegis, dq_bad), "razor-edge -1e-15 MUST be rejected")

	// Convex Segment Invariance & Multi-Segment Path Certification (500+ segments x 5 midpoints).
	seg_cnt, seg_viol := 0, 0
	for s := 0; s < 2500 && seg_cnt < 550; s += 1 {
		qa, qb: [AEGIS_DIM]f64
		na, nb := 0.0, 0.0
		for d := 0; d < AEGIS_DIM; d += 1 {
			qa[d] = rng_normal(&seed)
			qb[d] = rng_normal(&seed)
			na += qa[d] * qa[d]
			nb += qb[d] * qb[d]
		}
		sa := rng_f64_range(&seed, 0.0, 0.99 * aegis.r_rest_lo) / math.sqrt(na)
		sb := rng_f64_range(&seed, 0.0, 0.99 * aegis.r_rest_lo) / math.sqrt(nb)
		for d := 0; d < AEGIS_DIM; d += 1 {
			qa[d] = q0[d] + sa * qa[d]
			qb[d] = q0[d] + sb * qb[d]
		}
		if aegis_certify_segment(&aegis, qa, qb) {
			seg_cnt += 1
			wps := [2][AEGIS_DIM]f64{qa, qb}
			pok, _ := aegis_certify_path(&aegis, wps[:])
			testing.expect(t, pok, "piecewise path agrees with segment")
			for th in ([5]f64{0.1, 0.25, 0.5, 0.75, 0.9}) {
				qm: [AEGIS_DIM]f64
				for d := 0; d < AEGIS_DIM; d += 1 {
					qm[d] = (1.0 - th) * qa[d] + th * qb[d]
				}
				if !is_same_topk(corpus[:], qm, winners) {
					seg_viol += 1
				}
			}
		}
	}
	testing.expect(t, seg_cnt >= 500, "at least 500 certified segments checked")
	testing.expect_value(t, seg_viol, 0)
}

@(test)
test_fi_g3_chrono_rope_cow_splicer_and_frontier :: proc(t: ^testing.T) {
	seed := u64(7777)
	leaves: [ROPE_TICKS]Chrono_Node
	for i := 0; i < ROPE_TICKS; i += 1 {
		leaves[i] = make_rand_leaf(&seed)
	}
	rope: Chrono_Rope
	testing.expect(t, rope_build(&rope, leaves[:]) == .Exact_Splice_Verified, "rope_build ok")
	arena := new(Cow_Chrono_Rope)
	defer free(arena)
	root0, cst := cow_build(arena, leaves[:])
	testing.expect(t, cst == .Exact_Splice_Verified, "cow_build ok")
	initial_used := arena.used
	testing.expect_value(t, initial_used, i32(511))

	// Negative Lawvere toll MUST be refused.
	bad_leaf := leaves[0]
	bad_leaf.trop[0][1] = -3
	testing.expect(t, rope_splice(&rope, 5, bad_leaf) == .Err_Negative_Lawvere_Toll, "negative toll refused")
	// TROP_INF saturating addition never wraps i64.
	inf_a := chrono_identity()
	inf_b := chrono_identity()
	inf_a.trop[0][1] = TROP_INF - 5
	inf_b.trop[1][2] = 100
	inf_c := chrono_mul(inf_a, inf_b)
	testing.expect(t, inf_c.trop[0][2] == TROP_INF, "saturating TROP_INF add never wraps")
	// Intermediate irreversible hazard NEVER canceled even when endpoints return to start state!
	h1 := chrono_identity()
	h1.trans_map = {1, 0, 2, 3}
	h1.hazard_map = {1, 0, 0, 0}
	h2 := chrono_identity()
	h2.trans_map = {1, 0, 2, 3}
	h2.hazard_map = {0, 0, 0, 0}
	h12 := chrono_mul(h1, h2)
	testing.expect(t, h12.trans_map[0] == 0 && h12.hazard_map[0] == 1, "intermediate hazard preserved")

	// 500 slices + 50 splices vs linear exact replay + persistent CoW snapshot immutability!
	old_snap_node, _ := cow_query(arena, root0, 10, 120)
	cur_root := root0
	rope_mismatch := 0
	for q := 0; q < 500; q += 1 {
		if q % 10 == 0 {
			idx := int(rng_u64(&seed) % ROPE_TICKS)
			nl := make_rand_leaf(&seed)
			leaves[idx] = nl
			testing.expect(t, rope_splice(&rope, idx, nl) == .Exact_Splice_Verified, "splice ok")
			nr, ok_s := cow_splice_rec(arena, cur_root, 0, ROPE_TICKS, idx, nl)
			testing.expect(t, ok_s, "cow_splice_rec ok")
			cur_root = nr
		}
		l := int(rng_u64(&seed) % ROPE_TICKS)
		r := l + 1 + int(rng_u64(&seed) % u64(ROPE_TICKS - l))
		got, ok_q := rope_query(&rope, l, r)
		got_cow, ok_c := cow_query(arena, cur_root, l, r)
		testing.expect(t, ok_q && ok_c, "query ok")
		ref := leaves[l]
		for k := l + 1; k < r; k += 1 {
			ref = chrono_mul(ref, leaves[k])
		}
		if !chrono_node_equal(got, ref) || !chrono_node_equal(got_cow, ref) {
			rope_mismatch += 1
		}
	}
	testing.expect_value(t, rope_mismatch, 0)
	// Verify CoW memory economy (50 splices * 9 nodes = 450 -> total 961 vs 51 * 511 = 26,061!)
	testing.expect_value(t, arena.used, i32(511 + 50 * 9))
	// Historical As_Of(event_t, knowledge_old) remains 100% immutable!
	recheck_old, _ := cow_query(arena, root0, 10, 120)
	testing.expect(t, chrono_node_equal(old_snap_node, recheck_old), "root0 immutable after 50 CoW splices")

	// 2,000 O(log N) causal-splice descents matching exhaustive linear scan.
	div_mismatch, exact_splices, reforks := 0, 0, 0
	for i := 0; i < 2000; i += 1 {
		t_edit := int(rng_u64(&seed) % (ROPE_TICKS - 1))
		delta := (u64(1) << (rng_u64(&seed) % 32)) | (u64(1) << (rng_u64(&seed) % 32))
		got_d := rope_find_first_divergence(&rope, t_edit + 1, delta)
		got_dc := cow_find_first_divergence(arena, cur_root, t_edit + 1, delta)
		ref_d := -1
		for k := t_edit + 1; k < ROPE_TICKS; k += 1 {
			if (leaves[k].consult_or & delta) != 0 {
				ref_d = k
				break
			}
		}
		if got_d != ref_d || got_dc != ref_d {
			div_mismatch += 1
		}
		if got_d == -1 { exact_splices += 1 } else { reforks += 1 }
	}
	testing.expect_value(t, div_mismatch, 0)
	testing.expect(t, exact_splices > 0 && reforks > 0, "both exact splice and butterfly refork hit")

	// Birth-pinned zero-rot frontier across 100 sparse unrelated edits + Two-Sided Lens_Fence fail-closed.
	pf := Proof_Frontier{
		birth_epoch = 1,
		hub_mask    = u64(1) << 63,
		fence       = Lens_Fence{guard_mask = u64(1) << 40, collapsed_mask = u64(1) << 41, authority_mark = 0xAA},
		r_birth_lo  = 0.05,
		valid       = true,
	}
	for e := 0; e < 100; e += 1 {
		testing.expect(t, frontier_check_edit(&pf, u64(1) << u64(e % 32), 0), "unrelated sparse edit causes 0 rot")
	}
	testing.expect_value(t, pf.r_birth_lo, 0.05)
	testing.expect(t, !frontier_check_edit(&pf, u64(1) << 40, 0), "guard_mask violation fails closed")
	testing.expect(t, !frontier_check_edit(&pf, u64(1) << 41, 0), "collapsed_mask violation fails closed")
	testing.expect(t, !frontier_check_edit(&pf, 0, u64(1) << 63), "hub_mask violation fails closed")
	pf.fence.authority_mark = 0
	testing.expect(t, !frontier_check_edit(&pf, 0, 0), "zero authority_mark fails closed")
}

@(test)
test_fi_g4_fate_cost_lyapunov_and_q40 :: proc(t: ^testing.T) {
	// Survival vs Cost split counterexample.
	s0 := Survival_Class{class_id = 1, is_viable = true, cost_at_t0 = 10, rate = 2}
	s1 := Survival_Class{class_id = 1, is_viable = true, cost_at_t0 = 34, rate = -1}
	same_s, cost_sp := survival_vs_cost_split_check(s0, s1)
	testing.expect(t, same_s && cost_sp, "survival-lumpable classes split on directed cost")
	c_pair := [2]i64{10, 34}
	rl_pair := [2]i64{2, -1}
	rh_pair := [2]i64{2, -1}
	w_pair := fate_cost_window(c_pair[:], rl_pair[:], rh_pair[:], 0)
	testing.expect(t, w_pair.status == .Valid_Window && w_pair.next_change_lo == 8, "10+2t vs 34-t breaks at t=8")
	testing.expect(t, fate_cost_eval_at(w_pair, 7) == .Valid_Window, "t=7 valid")
	testing.expect(t, fate_cost_eval_at(w_pair, 8) == .Cost_Quotient_Tick_Stale, "t=8 stale")

	// Confirmed_Tie at t0 (no raw-handle tiebreak).
	ct := [3]i64{10, 10, 20}
	rt := [3]i64{0, 0, 0}
	wt := fate_cost_window(ct[:], rt[:], rt[:], 5)
	testing.expect(t, wt.status == .Confirmed_Tie && wt.next_change_lo == 5 && wt.winner_idx == -1, "tie refused at t0")

	// 1,000 multi-route interval-rate races.
	seed := u64(999111)
	fc_err := 0
	for tr := 0; tr < 1000; tr += 1 {
		m := 2 + int(rng_u64(&seed) % 6)
		costs: [8]i64
		rlo: [8]i64
		rhi: [8]i64
		for k := 0; k < m; k += 1 {
			costs[k] = i64(rng_u64(&seed) % 100)
			rlo[k] = i64(rng_u64(&seed) % 10) - 5
			rhi[k] = rlo[k] + i64(rng_u64(&seed) % 4)
		}
		t0 := u64(10)
		w := fate_cost_window(costs[:m], rlo[:m], rhi[:m], t0)
		if w.status == .Confirmed_Tie {
			continue
		}
		if w.status != .Valid_Window {
			fc_err += 1
			continue
		}
		opt := int(w.winner_idx)
		limit := u64(200) if w.next_change_lo == max(u64) else (w.next_change_lo - t0)
		for dt := u64(0); dt < limit; dt += 1 {
			c_opt := i128(costs[opt]) + i128(rhi[opt]) * i128(dt)
			for k := 0; k < m; k += 1 {
				if k == opt { continue }
				if c_opt >= i128(costs[k]) + i128(rlo[k]) * i128(dt) {
					fc_err += 1
				}
			}
		}
		if w.next_change_lo != max(u64) {
			dt := w.next_change_lo - t0
			c_opt := i128(costs[opt]) + i128(rhi[opt]) * i128(dt)
			crossed := false
			for k := 0; k < m; k += 1 {
				if k == opt { continue }
				if c_opt >= i128(costs[k]) + i128(rlo[k]) * i128(dt) {
					crossed = true
				}
			}
			if !crossed {
				fc_err += 1
			}
		}
	}
	testing.expect_value(t, fc_err, 0)

	// Lyapunov edge cases: Infinite attractor, L=1+1e-12, broken now, negative input refusal.
	la := lyapunov_horizon_certified(0.05, 1.0, 0.5, 0.1, 10000)
	testing.expect(t, la.status == .Infinite_Attractor_Horizon, "attractor stays infinite")
	lb := lyapunov_horizon_certified(1.5, 1.0, 0.5, 0.0, 10000)
	testing.expect(t, lb.status == .Broken_Now, "e0 > gamma breaks now")
	lc := lyapunov_horizon_certified(-0.1, 1.0, 0.5, 0.0, 10000)
	testing.expect(t, lc.status == .Refused_Invalid_Input, "negative e0 refused")
	ld := lyapunov_horizon_certified(0.5, 1.0, 1.0 + 1e-12, 0.01, 10000)
	testing.expect(t, ld.status == .Finite_Horizon && ld.h_safe_lo <= ld.h_break_hi, "L=1+1e-12 clean")

	// Q40 Rung H5b equivalence: fast path (den <= 2^87) == 40-step loop + extreme 124-bit denominators + overflow refusal.
	for i := 0; i < 1000; i += 1 {
		num := i128(rng_u64(&seed)) - i128(rng_u64(&seed))
		den := i128(1 + (rng_u64(&seed) % 1_000_000))
		a, sa := rat_to_q40(num, den)
		b, sb := rat_to_q40_loop(num, den)
		testing.expect(t, sa == sb && a.lo_q40 == b.lo_q40 && a.hi_q40 == b.hi_q40, "H5b fast == loop")
		testing.expect(t, a.hi_q40 - a.lo_q40 <= 1, "width <= 1 ULP_Q40")
	}
	big_den := (i128(1) << 123) + i128(123456789)
	big_num := (i128(1) << 124) + 777
	bq, bst := rat_to_q40(big_num, big_den)
	testing.expect(t, bst == .Outward_Q40 && bq.hi_q40 - bq.lo_q40 == 1, "124-bit den outward Q40 ok")
	_, ovf_st := rat_to_q40(i128(1) << 100, 1)
	testing.expect(t, ovf_st == .Q40_Range_Overflow, "range overflow refused")
	_, negd_st := rat_to_q40(1, -5)
	testing.expect(t, negd_st == .Refused_Zero_Or_Neg_Den, "negative den refused")
	_, zerod_st := rat_to_q40(1, 0)
	testing.expect(t, zerod_st == .Refused_Zero_Or_Neg_Den, "zero den refused")
}

@(test)
test_fi_g5_spider_dialect_and_nb2_g1 :: proc(t: ^testing.T) {
	pos_inf := f64_pos_inf()
	neg_inf := -pos_inf
	c_ok := abi.Causal_Stamp{source_epoch = 10, available_epoch = 12, origin_root = 0xDEAD}
	c_bad := abi.Causal_Stamp{source_epoch = 15, available_epoch = 12, origin_root = 0xDEAD}

	// Layered +-Inf and NaN guard.
	r_inf, ok_inf := emit_fiber_receipt(1, 2, 0.0, pos_inf, c_ok, 0x123, .True, .Confirmed_Distinct, 5, 1)
	testing.expect(t, !ok_inf && r_inf.identity == .Refused_Fail_Closed, "+Inf rejected")
	_, ok_ninf := emit_fiber_receipt(1, 2, neg_inf, 1.0, c_ok, 0x123, .True, .Confirmed_Distinct, 5, 1)
	testing.expect(t, !ok_ninf, "-Inf rejected")
	_, ok_nan := emit_fiber_receipt(1, 2, f64_nan(), 1.0, c_ok, 0x123, .True, .Confirmed_Distinct, 5, 1)
	testing.expect(t, !ok_nan, "NaN rejected")
	_, ok_causal := emit_fiber_receipt(1, 2, 0.1, 0.2, c_bad, 0x123, .True, .Confirmed_Distinct, 5, 1)
	testing.expect(t, !ok_causal, "future source_epoch rejected")

	// Belnap Contested join.
	testing.expect(t, abi.belnap_join(.True, .False) == .Contested, "Belnap True|False = Contested")

	// NB2-G1 S_256 + epoch_offset = 4096 invariance on Confirmed_Tie and Confirmed_Distinct.
	r1, ok1 := emit_fiber_pair_receipt(17, 1.25, 1.25, 99, 1.25, 1.25, c_ok, 0, 7, 3)
	r2, ok2 := emit_fiber_pair_receipt(4096 + 201, 1.25, 1.25, 4096 + 3, 1.25, 1.25, c_ok, 0, 7, 3)
	testing.expect(t, ok1 && ok2 && r1.ocellus == .Fiber_Time && r1.identity == .Confirmed_Tie, "Confirmed_Tie emitted")
	testing.expect(t, abi.ocellus_epistemic_equal(r1, r2), "NB2-G1 invariant under permutation + epoch_offset=4096")

	// Delivery layer tie-break lives strictly outside Eye.
	w, resolved := abi.delivery_break_tie(r1, .Refuse_Ambiguous)
	testing.expect(t, !resolved && w == 0, "Refuse_Ambiguous returns unresolved")
	w2, resolved2 := abi.delivery_break_tie(r1, .Lower_Handle_First)
	testing.expect(t, resolved2 && w2 == 17, "explicit delivery layer breaks tie")

	d1, okd1 := emit_fiber_pair_receipt(17, 1.0, 1.1, 99, 2.0, 2.1, c_ok, 0x9999, 7, 3)
	d2, okd2 := emit_fiber_pair_receipt(4096 + 201, 1.0, 1.1, 4096 + 3, 2.0, 2.1, c_ok, 0x9999, 7, 3)
	testing.expect(t, okd1 && okd2 && d1.identity == .Confirmed_Distinct, "Confirmed_Distinct with split_witness_hash")
	testing.expect(t, abi.ocellus_epistemic_equal(d1, d2), "NB2-G1 invariant on distinct receipt")
}
