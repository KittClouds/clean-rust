package main

import "core:fmt"
import "core:math"
import "core:os"
import "core:strconv"
import "core:strings"
import "core:time"
import fi "../src"
import abi "../../ocellus_abi"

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
	s := 0.0
	for i := 0; i < 12; i += 1 {
		s += rng_f64_unit(state)
	}
	return s - 6.0
}

mat4_invert :: proc "contextless" (A: [fi.FIBER_DIM][fi.FIBER_DIM]f64) -> ([fi.FIBER_DIM][fi.FIBER_DIM]f64, bool) {
	aug: [fi.FIBER_DIM][2 * fi.FIBER_DIM]f64
	for i := 0; i < fi.FIBER_DIM; i += 1 {
		for j := 0; j < fi.FIBER_DIM; j += 1 {
			aug[i][j] = A[i][j]
			aug[i][fi.FIBER_DIM + j] = 1.0 if i == j else 0.0
		}
	}
	for col := 0; col < fi.FIBER_DIM; col += 1 {
		piv := col
		best := abs(aug[col][col])
		for r := col + 1; r < fi.FIBER_DIM; r += 1 {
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
		for j := 0; j < 2 * fi.FIBER_DIM; j += 1 {
			aug[col][j] *= inv_p
		}
		for r := 0; r < fi.FIBER_DIM; r += 1 {
			if r == col { continue }
			fac := aug[r][col]
			for j := 0; j < 2 * fi.FIBER_DIM; j += 1 {
				aug[r][j] -= fac * aug[col][j]
			}
		}
	}
	out: [fi.FIBER_DIM][fi.FIBER_DIM]f64
	for i := 0; i < fi.FIBER_DIM; i += 1 {
		for j := 0; j < fi.FIBER_DIM; j += 1 {
			out[i][j] = aug[i][fi.FIBER_DIM + j]
		}
	}
	return out, true
}

vec4_max_abs_diff :: proc "contextless" (a, b: [fi.FIBER_DIM]f64) -> f64 {
	m := 0.0
	for i := 0; i < fi.FIBER_DIM; i += 1 {
		d := abs(a[i] - b[i])
		if d > m { m = d }
	}
	return m
}

sort_f64 :: proc(a: []f64) {
	for i := 1; i < len(a); i += 1 {
		key := a[i]
		j := i - 1
		for j >= 0 && a[j] > key {
			a[j + 1] = a[j]
			j -= 1
		}
		a[j + 1] = key
	}
}

write_i128_dec :: proc(b: ^strings.Builder, v: i128) {
	if v == 0 {
		strings.write_byte(b, '0')
		return
	}
	neg := v < 0
	u := u128(v)
	if neg {
		u = ~u + 1
		strings.write_byte(b, '-')
	}
	buf: [48]u8
	pos := len(buf)
	for u > 0 {
		pos -= 1
		buf[pos] = u8('0' + (u % 10))
		u /= 10
	}
	strings.write_bytes(b, buf[pos:])
}

write_f64_exact :: proc(b: ^strings.Builder, x: f64) {
	fmt.sbprintf(b, "%.17g", x)
}

write_mat4_json :: proc(b: ^strings.Builder, M: [fi.FIBER_DIM][fi.FIBER_DIM]f64) {
	strings.write_byte(b, '[')
	for i := 0; i < fi.FIBER_DIM; i += 1 {
		if i > 0 { strings.write_byte(b, ',') }
		strings.write_byte(b, '[')
		for j := 0; j < fi.FIBER_DIM; j += 1 {
			if j > 0 { strings.write_byte(b, ',') }
			write_f64_exact(b, M[i][j])
		}
		strings.write_byte(b, ']')
	}
	strings.write_byte(b, ']')
}

write_vec4_json :: proc(b: ^strings.Builder, v: [fi.FIBER_DIM]f64) {
	strings.write_byte(b, '[')
	for i := 0; i < fi.FIBER_DIM; i += 1 {
		if i > 0 { strings.write_byte(b, ',') }
		write_f64_exact(b, v[i])
	}
	strings.write_byte(b, ']')
}

make_rand_leaf :: proc "contextless" (state: ^u64) -> fi.Chrono_Node {
	n := fi.Chrono_Node{
		min_slack  = i64(rng_u64(state) % 100),
		tick_count = 1,
		flags      = fi.NODE_FLAG_VALID,
	}
	for i := 0; i < fi.ROPE_STATES; i += 1 {
		for j := 0; j < fi.ROPE_STATES; j += 1 {
			if i == j || (rng_u64(state) % 10) < 6 {
				n.trop[i][j] = i64(1 + (rng_u64(state) % 19))
			} else {
				n.trop[i][j] = fi.TROP_INF
			}
		}
		n.trans_map[i] = u8(rng_u64(state) % fi.ROPE_STATES)
		n.hazard_map[i] = u8(rng_u64(state) % 2)
		if n.hazard_map[i] != 0 {
			n.flags |= fi.NODE_FLAG_CONTAINS_SCAR
		}
	}
	n.write_mask = rng_u64(state) & 0xFFFF
	if (rng_u64(state) % 100) < 8 {
		n.consult_or = u64(1) << (rng_u64(state) % 32)
	}
	return n
}

write_node_json :: proc(b: ^strings.Builder, n: fi.Chrono_Node) {
	strings.write_string(b, "{\"trop\":[")
	for i := 0; i < fi.ROPE_STATES; i += 1 {
		if i > 0 { strings.write_byte(b, ',') }
		strings.write_byte(b, '[')
		for j := 0; j < fi.ROPE_STATES; j += 1 {
			if j > 0 { strings.write_byte(b, ',') }
			fmt.sbprintf(b, "%d", n.trop[i][j])
		}
		strings.write_byte(b, ']')
	}
	fmt.sbprintf(b, "],\"trans\":[%d,%d,%d,%d],\"haz\":[%d,%d,%d,%d],\"w\":%d,\"c\":%d,\"ms\":%d,\"tc\":%d,\"fl\":%d}}",
		n.trans_map[0], n.trans_map[1], n.trans_map[2], n.trans_map[3],
		n.hazard_map[0], n.hazard_map[1], n.hazard_map[2], n.hazard_map[3],
		n.write_mask, n.consult_or, n.min_slack, n.tick_count, n.flags)
}

run_functional :: proc(out_path: string) -> int {
	b: strings.Builder
	strings.builder_init(&b, 0, 1 << 20)
	defer strings.builder_destroy(&b)

	strings.write_string(&b, "{\n")
	strings.write_string(&b, "  \"schema\": \"FIBER-OCELLUS-A001-FUNCTIONAL-RECEIPT-V01\",\n")
	strings.write_string(&b, "  \"campaign\": \"ginger-kitsune-odin-lab-v01\",\n")
	strings.write_string(&b, "  \"attempt\": \"fiber-ocellus-a001\",\n")
	strings.write_string(&b, "  \"ocellus_kind\": \"Fiber_Time\",\n")
	strings.write_string(&b, "  \"ocellus_kind_id\": 5,\n")
	strings.write_string(&b, "  \"authority\": \"proposed\",\n")
	strings.write_string(&b, "  \"qualification\": \"HOLD\",\n")
	strings.write_string(&b, "  \"predecessor_abi_sha256\": \"7b82d1728c725ad6e62cedcd62208454f14d751a07af3cc8766099a192a492c7\",\n")

	// H1 Struct packing
	fmt.sbprintf(&b,
		"  \"structs\": {{\"chrono_node_bytes\": %d, \"chrono_node_align\": %d, \"cow_children_bytes\": %d, \"proof_frontier_bytes\": %d, \"fate_window_bytes\": %d, \"q40_interval_bytes\": %d, \"ocellus_receipt_bytes\": %d}},\n",
		size_of(fi.Chrono_Node), align_of(fi.Chrono_Node), size_of(fi.Cow_Children),
		size_of(fi.Proof_Frontier), size_of(fi.Fate_Cost_Window), size_of(fi.Q40_Interval), size_of(abi.Ocellus_Receipt))

	// FI-G1 · Banach + Rung H2 iterative-refinement polish comparison (0 vs 1 vs 2 steps)
	seed_b := u64(4242)
	b_cert, b_ref, b_viol0, b_viol1, b_viol2 := 0, 0, 0, 0, 0
	rho0_list := make([dynamic]f64, 0, 1000)
	rho1_list := make([dynamic]f64, 0, 1000)
	rho2_list := make([dynamic]f64, 0, 1000)
	defer delete(rho0_list)
	defer delete(rho1_list)
	defer delete(rho2_list)

	banach_samples: strings.Builder
	strings.builder_init(&banach_samples, 0, 1 << 16)
	defer strings.builder_destroy(&banach_samples)
	exported_b := 0

	for trial := 0; trial < 1000; trial += 1 {
		A0: [fi.FIBER_DIM][fi.FIBER_DIM]f64
		for i := 0; i < fi.FIBER_DIM; i += 1 {
			for j := 0; j < fi.FIBER_DIM; j += 1 {
				A0[i][j] = (2.5 if i == j else 0.0) + rng_f64_range(&seed_b, -0.35, 0.35)
			}
		}
		B, ok_inv := mat4_invert(A0)
		if !ok_inv { b_ref += 1; continue }
		M := A0
		ok_sm := true
		for s := 0; s < 10; s += 1 {
			u, v: [fi.FIBER_DIM]f64
			for i := 0; i < fi.FIBER_DIM; i += 1 {
				u[i] = rng_f64_range(&seed_b, -0.2, 0.2)
				v[i] = rng_f64_range(&seed_b, -0.2, 0.2)
			}
			for i := 0; i < fi.FIBER_DIM; i += 1 {
				for j := 0; j < fi.FIBER_DIM; j += 1 {
					M[i][j] += u[i] * v[j]
				}
			}
			Bn, ok_u := fi.sm_rank1_update(B, u, v, 0.05)
			if !ok_u { ok_sm = false; break }
			B = Bn
		}
		if !ok_sm { b_ref += 1; continue }
		M_true := M
		for i := 0; i < fi.FIBER_DIM; i += 1 {
			for j := 0; j < fi.FIBER_DIM; j += 1 {
				M_true[i][j] += rng_f64_range(&seed_b, -0.08, 0.08)
			}
		}
		alpha := 4.0 if (trial % 4 == 0) else 0.08
		bv: [fi.FIBER_DIM]f64
		for i := 0; i < fi.FIBER_DIM; i += 1 {
			bv[i] = rng_f64_range(&seed_b, -1.5, 1.5)
		}
		x_tilde := fi.mat4_vec4_f64(B, bv)
		c0 := fi.banach_certify_nonlinear(M_true, B, bv, x_tilde, alpha, 0)
		c1 := fi.banach_certify_nonlinear(M_true, B, bv, x_tilde, alpha, 1)
		c2 := fi.banach_certify_nonlinear(M_true, B, bv, x_tilde, alpha, 2)
		if c0.status != .Certified {
			b_ref += 1
			continue
		}
		x_star := x_tilde
		for it := 0; it < 100; it += 1 {
			mx := fi.mat4_vec4_f64(M_true, x_star)
			r: [fi.FIBER_DIM]f64
			for i := 0; i < fi.FIBER_DIM; i += 1 {
				r[i] = bv[i] - (mx[i] + fi.phi_eval_f64(x_star[i], alpha))
			}
			corr := fi.mat4_vec4_f64(B, r)
			for i := 0; i < fi.FIBER_DIM; i += 1 {
				x_star[i] += corr[i]
			}
		}
		b_cert += 1
		if vec4_max_abs_diff(x_star, c0.x_hat) > c0.rho_hi { b_viol0 += 1 }
		if vec4_max_abs_diff(x_star, c1.x_hat) > c1.rho_hi { b_viol1 += 1 }
		if vec4_max_abs_diff(x_star, c2.x_hat) > c2.rho_hi { b_viol2 += 1 }
		append(&rho0_list, c0.rho_hi)
		append(&rho1_list, c1.rho_hi)
		append(&rho2_list, c2.rho_hi)
		if exported_b < 200 {
			if exported_b > 0 { strings.write_string(&banach_samples, ",") }
			strings.write_string(&banach_samples, "{\"M\":")
			write_mat4_json(&banach_samples, M_true)
			strings.write_string(&banach_samples, ",\"B\":")
			write_mat4_json(&banach_samples, B)
			strings.write_string(&banach_samples, ",\"b\":")
			write_vec4_json(&banach_samples, bv)
			strings.write_string(&banach_samples, ",\"alpha\":")
			write_f64_exact(&banach_samples, alpha)
			strings.write_string(&banach_samples, ",\"x0\":")
			write_vec4_json(&banach_samples, c0.x_hat)
			strings.write_string(&banach_samples, ",\"rho0\":")
			write_f64_exact(&banach_samples, c0.rho_hi)
			strings.write_string(&banach_samples, ",\"x1\":")
			write_vec4_json(&banach_samples, c1.x_hat)
			strings.write_string(&banach_samples, ",\"rho1\":")
			write_f64_exact(&banach_samples, c1.rho_hi)
			strings.write_string(&banach_samples, ",\"q\":")
			write_f64_exact(&banach_samples, c1.q_hi)
			strings.write_byte(&banach_samples, '}')
			exported_b += 1
		}
	}
	sort_f64(rho0_list[:])
	sort_f64(rho1_list[:])
	sort_f64(rho2_list[:])
	med0 := rho0_list[len(rho0_list) / 2]
	med1 := rho1_list[len(rho1_list) / 2]
	med2 := rho2_list[len(rho2_list) / 2]

	ta, _ := fi.inertia_from_counts(1, 1)
	tb, _ := fi.inertia_from_counts(10, 10)
	sb, sp, _ := fi.inertia_split_twins(ta, tb)

	fmt.sbprintf(&b,
		"  \"fi_g1_banach\": {{\"cave_of_twins_same_base\": %v, \"cave_of_twins_split\": %v, \"trials\": 1000, \"certified\": %d, \"refused\": %d, \"viol_p0\": %d, \"viol_p1\": %d, \"viol_p2\": %d, \"median_rho_p0\": %.17g, \"median_rho_p1\": %.17g, \"median_rho_p2\": %.17g, \"p1_tightening_factor\": %.6f, \"p2_tightening_factor\": %.6f, \"samples\": [%s]}},\n",
		sb, sp, b_cert, b_ref, b_viol0, b_viol1, b_viol2,
		med0, med1, med2, med0 / max(med1, 1e-300), med0 / max(med2, 1e-300),
		strings.to_string(banach_samples))

	// FI-G2 · Chrono-Aegis, Segments, Multi-Segment Path & Ray
	seed_a := u64(20261220)
	corpus: [256][fi.AEGIS_DIM]f64
	handles: [256]u64
	for i := 0; i < 256; i += 1 {
		n2 := 0.0
		for d := 0; d < fi.AEGIS_DIM; d += 1 {
			v := rng_normal(&seed_a)
			corpus[i][d] = v
			n2 += v * v
		}
		inv := 1.0 / math.sqrt(n2)
		for d := 0; d < fi.AEGIS_DIM; d += 1 { corpus[i][d] *= inv }
		handles[i] = u64(5000 + i * 7)
	}
	q0: [fi.AEGIS_DIM]f64
	n0 := 0.0
	for d := 0; d < fi.AEGIS_DIM; d += 1 {
		q0[d] = rng_normal(&seed_a)
		n0 += q0[d] * q0[d]
	}
	for d := 0; d < fi.AEGIS_DIM; d += 1 { q0[d] /= math.sqrt(n0) }
	winners: [5]int
	aegis, ok_a := fi.aegis_build(corpus[:], handles[:], q0, fi.AEGIS_DIM, 5, 1, 0x1, 0x2, 0x4, winners[:])
	if !ok_a { os.exit(2) }

	is_same_topk :: proc(corpus: [][fi.AEGIS_DIM]f64, q: [fi.AEGIS_DIM]f64, w0: [5]int) -> bool {
		min_w := f64(1e300)
		in_w: [256]bool
		for wi in w0 {
			in_w[wi] = true
			s := 0.0
			for d := 0; d < fi.AEGIS_DIM; d += 1 { s += corpus[wi][d] * q[d] }
			if s < min_w { min_w = s }
		}
		for i := 0; i < 256; i += 1 {
			if in_w[i] { continue }
			s := 0.0
			for d := 0; d < fi.AEGIS_DIM; d += 1 { s += corpus[i][d] * q[d] }
			if s >= min_w { return false }
		}
		return true
	}

	cl_hits, sc_hits, sm_hits, sc_sm_mm, false_certs := 0, 0, 0, 0, 0
	ray_imp, ray_hor, ray_err := 0, 0, 0
	for s := 0; s < 10_000; s += 1 {
		v: [fi.AEGIS_DIM]f64
		vn := 0.0
		for d := 0; d < fi.AEGIS_DIM; d += 1 {
			v[d] = rng_normal(&seed_a)
			vn += v[d] * v[d]
		}
		inv := 1.0 / math.sqrt(vn)
		for d := 0; d < fi.AEGIS_DIM; d += 1 { v[d] *= inv }
		step := rng_f64_range(&seed_a, 0.2 * aegis.r_classic_lo, 1.3 * aegis.r_rest_lo)
		dq, q1: [fi.AEGIS_DIM]f64
		for d := 0; d < fi.AEGIS_DIM; d += 1 {
			dq[d] = step * v[d]
			q1[d] = q0[d] + dq[d]
		}
		c_cl := fi.aegis_certify_classic_dq(&aegis, dq)
		c_sc := fi.aegis_certify_dq_scalar(&aegis, dq)
		c_sm := fi.aegis_certify_dq_simd(&aegis, dq)
		if c_sc != c_sm { sc_sm_mm += 1 }
		if c_cl { cl_hits += 1 }
		if c_sc { sc_hits += 1 }
		if c_sm {
			sm_hits += 1
			if !is_same_topk(corpus[:], q1, winners) { false_certs += 1 }
		}
		if s < 1000 {
			rr := fi.aegis_chrono_ray(&aegis, v)
			switch rr.status {
			case .Active_Facet_Impact:
				ray_imp += 1
				qb, qa: [fi.AEGIS_DIM]f64
				for d := 0; d < fi.AEGIS_DIM; d += 1 {
					qb[d] = q0[d] + (0.999 * rr.t_impact_lo) * v[d]
					qa[d] = q0[d] + (1.001 * rr.t_impact_lo) * v[d]
				}
				if !is_same_topk(corpus[:], qb, winners) { ray_err += 1 }
				wi_idx, ch_idx := -1, -1
				for i := 0; i < 256; i += 1 {
					if handles[i] == rr.winner { wi_idx = i }
					if handles[i] == rr.chall { ch_idx = i }
				}
				sw, sc_c := 0.0, 0.0
				for d := 0; d < fi.AEGIS_DIM; d += 1 {
					sw += corpus[wi_idx][d] * qa[d]
					sc_c += corpus[ch_idx][d] * qa[d]
				}
				if !(sc_c > sw) { ray_err += 1 }
			case .Horizon_Sphere_Reached:
				ray_hor += 1
				if rr.winner != 0 || rr.chall != 0 { ray_err += 1 }
				qb: [fi.AEGIS_DIM]f64
				for d := 0; d < fi.AEGIS_DIM; d += 1 {
					qb[d] = q0[d] + (0.999 * rr.t_impact_lo) * v[d]
				}
				if !is_same_topk(corpus[:], qb, winners) { ray_err += 1 }
			case .Refused_Invalid_Ray:
				ray_err += 1
			}
		}
	}
	razor_docs: [2][fi.AEGIS_DIM]f64
	razor_docs[0][0] = 1.0; razor_docs[0][1] = -1.0; razor_docs[0][2] = 0.5; razor_docs[0][3] = 0.25
	razor_h := [2]u64{10, 20}
	rq0: [fi.AEGIS_DIM]f64; rq0[0] = 1.0
	rw: [1]int
	raegis, _ := fi.aegis_build(razor_docs[:], razor_h[:], rq0, 4, 1, 1, 0, 0, 0, rw[:])
	dq_bad: [fi.AEGIS_DIM]f64; dq_bad[0] = -1.0 - 1e-15
	razor_rej := !fi.aegis_certify_dq_simd(&raegis, dq_bad)

	seg_cnt, seg_viol, path_ok_cnt, path_viol := 0, 0, 0, 0
	for s := 0; s < 3000 && seg_cnt < 600; s += 1 {
		wps: [4][fi.AEGIS_DIM]f64
		for w := 0; w < 4; w += 1 {
			nw := 0.0
			for d := 0; d < fi.AEGIS_DIM; d += 1 {
				wps[w][d] = rng_normal(&seed_a)
				nw += wps[w][d] * wps[w][d]
			}
			sw := rng_f64_range(&seed_a, 0.0, 0.99 * aegis.r_rest_lo) / math.sqrt(nw)
			for d := 0; d < fi.AEGIS_DIM; d += 1 {
				wps[w][d] = q0[d] + sw * wps[w][d]
			}
		}
		if fi.aegis_certify_segment(&aegis, wps[0], wps[1]) {
			seg_cnt += 1
			for th in ([5]f64{0.1, 0.25, 0.5, 0.75, 0.9}) {
				qm: [fi.AEGIS_DIM]f64
				for d := 0; d < fi.AEGIS_DIM; d += 1 {
					qm[d] = (1.0 - th) * wps[0][d] + th * wps[1][d]
				}
				if !is_same_topk(corpus[:], qm, winners) { seg_viol += 1 }
			}
		}
		pok, _ := fi.aegis_certify_path(&aegis, wps[:])
		if pok {
			path_ok_cnt += 1
			for seg_i := 0; seg_i < 3; seg_i += 1 {
				qm: [fi.AEGIS_DIM]f64
				for d := 0; d < fi.AEGIS_DIM; d += 1 {
					qm[d] = 0.5 * (wps[seg_i][d] + wps[seg_i + 1][d])
				}
				if !is_same_topk(corpus[:], qm, winners) { path_viol += 1 }
			}
		}
	}

	fmt.sbprintf(&b,
		"  \"fi_g2_aegis\": {{\"r_classic_lo\": %.17g, \"r_rest_lo\": %.17g, \"radius_ratio\": %.6f, \"classic_hits\": %d, \"peeled_scalar_hits\": %d, \"peeled_simd_hits\": %d, \"hit_boost\": %.6f, \"scalar_simd_mismatches\": %d, \"false_certs\": %d, \"razor_rejected\": %v, \"ray_impacts\": %d, \"ray_horizons\": %d, \"ray_errors\": %d, \"segments_certified\": %d, \"segment_violations\": %d, \"paths_certified\": %d, \"path_violations\": %d}},\n",
		aegis.r_classic_lo, aegis.r_rest_lo, aegis.r_rest_lo / aegis.r_classic_lo,
		cl_hits, sc_hits, sm_hits, f64(sm_hits) / f64(max(1, cl_hits)),
		sc_sm_mm, false_certs, razor_rej, ray_imp, ray_hor, ray_err,
		seg_cnt, seg_viol, path_ok_cnt, path_viol)

	// FI-G3 · Chrono-Rope, CoW Arena & Causal Descent (export leaves + slices for Python linear replay!)
	seed_r := u64(7777)
	leaves: [fi.ROPE_TICKS]fi.Chrono_Node
	for i := 0; i < fi.ROPE_TICKS; i += 1 {
		leaves[i] = make_rand_leaf(&seed_r)
	}
	rope_init_leaves_json: strings.Builder
	strings.builder_init(&rope_init_leaves_json, 0, 1 << 16)
	defer strings.builder_destroy(&rope_init_leaves_json)
	for i := 0; i < fi.ROPE_TICKS; i += 1 {
		if i > 0 { strings.write_byte(&rope_init_leaves_json, ',') }
		write_node_json(&rope_init_leaves_json, leaves[i])
	}
	rope: fi.Chrono_Rope
	_ = fi.rope_build(&rope, leaves[:])
	arena := new(fi.Cow_Chrono_Rope)
	defer free(arena)
	root0, _ := fi.cow_build(arena, leaves[:])
	snap_init, _ := fi.cow_query(arena, root0, 10, 120)

	// Export 60 slice checks against initial state (before splices) for exact Python replay!
	rope_checks_json: strings.Builder
	strings.builder_init(&rope_checks_json, 0, 1 << 15)
	defer strings.builder_destroy(&rope_checks_json)
	for c := 0; c < 60; c += 1 {
		l := int(rng_u64(&seed_r) % fi.ROPE_TICKS)
		r := l + 1 + int(rng_u64(&seed_r) % u64(fi.ROPE_TICKS - l))
		got, _ := fi.cow_query(arena, root0, l, r)
		if c > 0 { strings.write_byte(&rope_checks_json, ',') }
		fmt.sbprintf(&rope_checks_json, "{{\"l\":%d,\"r\":%d,\"res\":", l, r)
		write_node_json(&rope_checks_json, got)
		strings.write_byte(&rope_checks_json, '}')
	}

	// Now 500 slices + 50 splices!
	cur_root := root0
	rope_mm := 0
	for q := 0; q < 500; q += 1 {
		if q % 10 == 0 {
			idx := int(rng_u64(&seed_r) % fi.ROPE_TICKS)
			nl := make_rand_leaf(&seed_r)
			leaves[idx] = nl
			_ = fi.rope_splice(&rope, idx, nl)
			nr, _ := fi.cow_splice_rec(arena, cur_root, 0, fi.ROPE_TICKS, idx, nl)
			cur_root = nr
		}
		l := int(rng_u64(&seed_r) % fi.ROPE_TICKS)
		r := l + 1 + int(rng_u64(&seed_r) % u64(fi.ROPE_TICKS - l))
		got, _ := fi.rope_query(&rope, l, r)
		got_c, _ := fi.cow_query(arena, cur_root, l, r)
		ref := leaves[l]
		for k := l + 1; k < r; k += 1 { ref = fi.chrono_mul(ref, leaves[k]) }
		if !fi.chrono_node_equal(got, ref) || !fi.chrono_node_equal(got_c, ref) { rope_mm += 1 }
	}
	recheck_old, _ := fi.cow_query(arena, root0, 10, 120)
	old_immut := fi.chrono_node_equal(snap_init, recheck_old)

	div_mm, ex_sp, rf_cnt := 0, 0, 0
	for i := 0; i < 2000; i += 1 {
		te := int(rng_u64(&seed_r) % (fi.ROPE_TICKS - 1))
		dm := (u64(1) << (rng_u64(&seed_r) % 32)) | (u64(1) << (rng_u64(&seed_r) % 32))
		gd := fi.rope_find_first_divergence(&rope, te + 1, dm)
		gc := fi.cow_find_first_divergence(arena, cur_root, te + 1, dm)
		rd := -1
		for k := te + 1; k < fi.ROPE_TICKS; k += 1 {
			if (leaves[k].consult_or & dm) != 0 { rd = k; break }
		}
		if gd != rd || gc != rd { div_mm += 1 }
		if gd == -1 { ex_sp += 1 } else { rf_cnt += 1 }
	}

	// Negative toll, TROP_INF saturation, hazard preservation, frontier rot, Two-Sided fence
	bad_l := leaves[0]; bad_l.trop[0][1] = -1
	neg_ref := fi.rope_splice(&rope, 0, bad_l) == .Err_Negative_Lawvere_Toll
	ia := fi.chrono_identity(); ib := fi.chrono_identity()
	ia.trop[0][1] = fi.TROP_INF - 5; ib.trop[1][2] = 100
	sat_ok := fi.chrono_mul(ia, ib).trop[0][2] == fi.TROP_INF
	h1 := fi.chrono_identity(); h1.trans_map = {1, 0, 2, 3}; h1.hazard_map = {1, 0, 0, 0}
	h2 := fi.chrono_identity(); h2.trans_map = {1, 0, 2, 3}
	h12 := fi.chrono_mul(h1, h2)
	haz_ok := h12.trans_map[0] == 0 && h12.hazard_map[0] == 1

	pf := fi.Proof_Frontier{
		birth_epoch = 1, hub_mask = u64(1) << 63,
		fence = fi.Lens_Fence{guard_mask = u64(1) << 40, collapsed_mask = u64(1) << 41, authority_mark = 0xAA},
		r_birth_lo = 0.05, valid = true,
	}
	rot_ok := true
	for e := 0; e < 100; e += 1 {
		if !fi.frontier_check_edit(&pf, u64(1) << u64(e % 32), 0) { rot_ok = false }
	}
	fence_ok := !fi.frontier_check_edit(&pf, u64(1) << 40, 0) &&
		!fi.frontier_check_edit(&pf, u64(1) << 41, 0) &&
		!fi.frontier_check_edit(&pf, 0, u64(1) << 63)

	// Full clone comparison: 51 snapshots * 511 nodes = 26,061
	fmt.sbprintf(&b,
		"  \"fi_g3_rope\": {{\"mismatches\": %d, \"cow_nodes_used\": %d, \"full_clone_nodes\": 26061, \"cow_memory_saving_ratio\": %.4f, \"old_root_immutable\": %v, \"div_mismatches\": %d, \"exact_splices\": %d, \"butterfly_reforks\": %d, \"neg_toll_refused\": %v, \"trop_sat_ok\": %v, \"hazard_preserved\": %v, \"frontier_rot_free_100\": %v, \"lens_fence_fail_closed\": %v, \"init_leaves\": [%s], \"init_slice_checks\": [%s]}},\n",
		rope_mm, arena.used, 26061.0 / f64(arena.used), old_immut,
		div_mm, ex_sp, rf_cnt, neg_ref, sat_ok, haz_ok, rot_ok, fence_ok,
		strings.to_string(rope_init_leaves_json), strings.to_string(rope_checks_json))

	// FI-G4a · Fate-Cost (export 250 races for Python exact int oracle)
	seed_f := u64(999111)
	fc_err := 0
	fc_samples: strings.Builder
	strings.builder_init(&fc_samples, 0, 1 << 15)
	defer strings.builder_destroy(&fc_samples)
	for tr := 0; tr < 1000; tr += 1 {
		m := 2 + int(rng_u64(&seed_f) % 6)
		costs: [8]i64; rlo: [8]i64; rhi: [8]i64
		for k := 0; k < m; k += 1 {
			costs[k] = i64(rng_u64(&seed_f) % 100)
			rlo[k] = i64(rng_u64(&seed_f) % 10) - 5
			rhi[k] = rlo[k] + i64(rng_u64(&seed_f) % 4)
		}
		w := fi.fate_cost_window(costs[:m], rlo[:m], rhi[:m], 10)
		if w.status == .Valid_Window {
			opt := int(w.winner_idx)
			lim := u64(200) if w.next_change_lo == max(u64) else (w.next_change_lo - 10)
			for dt := u64(0); dt < lim; dt += 1 {
				co := i128(costs[opt]) + i128(rhi[opt]) * i128(dt)
				for k := 0; k < m; k += 1 {
					if k == opt { continue }
					if co >= i128(costs[k]) + i128(rlo[k]) * i128(dt) { fc_err += 1 }
				}
			}
		}
		if tr < 250 {
			if tr > 0 { strings.write_byte(&fc_samples, ',') }
			strings.write_string(&fc_samples, "{\"t0\":10,\"costs\":[")
			for k := 0; k < m; k += 1 { if k > 0 { strings.write_byte(&fc_samples, ',') }; fmt.sbprintf(&fc_samples, "%d", costs[k]) }
			strings.write_string(&fc_samples, "],\"r_lo\":[")
			for k := 0; k < m; k += 1 { if k > 0 { strings.write_byte(&fc_samples, ',') }; fmt.sbprintf(&fc_samples, "%d", rlo[k]) }
			strings.write_string(&fc_samples, "],\"r_hi\":[")
			for k := 0; k < m; k += 1 { if k > 0 { strings.write_byte(&fc_samples, ',') }; fmt.sbprintf(&fc_samples, "%d", rhi[k]) }
			fmt.sbprintf(&fc_samples, "],\"status\":%d,\"winner\":%d,\"next_change\":\"%d\"}}",
				int(w.status), w.winner_idx, w.next_change_lo)
		}
	}

	// FI-G4b · Lyapunov zero-libm directed affine doubling (150 regimes, incl L=1+1e-12)
	// Also record naive libm floor(log/log) diagnostic (Hillclimb rejected control!)
	test_ls := [10]f64{0.5, 0.9, 0.99, 0.999999, 1.0, 1.0 + 1e-12, 1.0001, 1.1, 1.5, 2.0}
	test_ds := [5]f64{0.0, 1e-9, 1e-4, 0.01, 0.1}
	test_es := [3]f64{1e-6, 0.05, 0.5}
	lyap_json: strings.Builder
	strings.builder_init(&lyap_json, 0, 1 << 15)
	defer strings.builder_destroy(&lyap_json)
	l_idx := 0
	for l_lip in test_ls {
		for dd in test_ds {
			for e0 in test_es {
				res := fi.lyapunov_horizon_certified(e0, 1.0, l_lip, dd, 10000)
				if l_idx > 0 { strings.write_byte(&lyap_json, ',') }
				fmt.sbprintf(&lyap_json, "{{\"e0\":%.17g,\"gamma\":1.0,\"L\":%.17g,\"d\":%.17g,\"status\":%d,\"h_safe\":%d,\"h_break\":%d}}",
					e0, l_lip, dd, int(res.status), res.h_safe_lo, res.h_break_hi)
				l_idx += 1
			}
		}
	}

	// FI-G4c · 2,000 extreme 124-bit i128 -> Q40 conversions (ALL exported for exact Fraction oracle!)
	seed_q := u64(314159265)
	q40_json: strings.Builder
	strings.builder_init(&q40_json, 0, 1 << 18)
	defer strings.builder_destroy(&q40_json)
	q40_fast_mm := 0
	for i := 0; i < 2000; i += 1 {
		sign := i128(-1) if (rng_u64(&seed_q) & 1) != 0 else i128(1)
		// 124-bit denominator (triggers full 40-step u128 long division!) on even i, <= 2^80 on odd i (triggers H5b fast path!)
		den: i128
		num: i128
		if (i & 1) == 0 {
			den = (i128(1) << 123) + i128(1 + (rng_u64(&seed_q) & ((u64(1) << 60) - 1)))
			qt := i128(rng_u64(&seed_q) & ((u64(1) << 30) - 1))
			rt := i128(rng_u64(&seed_q) & ((u64(1) << 60) - 1))
			num = sign * (qt * (den >> 30) + rt)
		} else {
			den = i128(1 + (rng_u64(&seed_q) % (1 << 50)))
			qt := i128(rng_u64(&seed_q) % (1 << 20))
			rt := i128(rng_u64(&seed_q) % u64(den))
			num = sign * (qt * den + rt)
		}
		a, sa := fi.rat_to_q40(num, den)
		lp, slp := fi.rat_to_q40_loop(num, den)
		if sa != slp || a.lo_q40 != lp.lo_q40 || a.hi_q40 != lp.hi_q40 {
			q40_fast_mm += 1
		}
		if i > 0 { strings.write_byte(&q40_json, ',') }
		strings.write_string(&q40_json, "{\"num\":\"")
		write_i128_dec(&q40_json, num)
		strings.write_string(&q40_json, "\",\"den\":\"")
		write_i128_dec(&q40_json, den)
		strings.write_string(&q40_json, "\",\"lo\":\"")
		write_i128_dec(&q40_json, a.lo_q40)
		strings.write_string(&q40_json, "\",\"hi\":\"")
		write_i128_dec(&q40_json, a.hi_q40)
		fmt.sbprintf(&q40_json, "\",\"status\":%d}}", int(sa))
	}

	fmt.sbprintf(&b,
		"  \"fi_g4_fate_lyap_q40\": {{\"fate_local_errors\": %d, \"fate_samples\": [%s], \"lyapunov_cases\": [%s], \"q40_fast_vs_loop_mismatches\": %d, \"q40_samples\": [%s]}},\n",
		fc_err, strings.to_string(fc_samples), strings.to_string(lyap_json),
		q40_fast_mm, strings.to_string(q40_json))

	// FI-G5 · Spider dialect receipt checks
	c_ok := abi.Causal_Stamp{source_epoch = 10, available_epoch = 12, origin_root = 0xDEAD}
	_, ok_inf := fi.emit_fiber_receipt(1, 2, 0.0, fi.f64_pos_inf(), c_ok, 0x1, .True, .Confirmed_Distinct, 5, 1)
	r1, ok_t1 := fi.emit_fiber_pair_receipt(17, 1.25, 1.25, 99, 1.25, 1.25, c_ok, 0, 7, 3)
	r2, ok_t2 := fi.emit_fiber_pair_receipt(4096 + 201, 1.25, 1.25, 4096 + 3, 1.25, 1.25, c_ok, 0, 7, 3)
	nb2_ok := ok_t1 && ok_t2 && r1.ocellus == .Fiber_Time && r1.identity == .Confirmed_Tie && abi.ocellus_epistemic_equal(r1, r2)
	fmt.sbprintf(&b,
		"  \"fi_g5_dialect\": {{\"inf_rejected\": %v, \"belnap_contested\": %v, \"nb2_g1_invariant\": %v, \"ocellus_kind_ok\": %v}}\n",
		!ok_inf, abi.belnap_join(.True, .False) == .Contested, nb2_ok, r1.ocellus == .Fiber_Time)
	strings.write_string(&b, "}\n")

	err_w := os.write_entire_file(out_path, transmute([]u8)strings.to_string(b))
	if err_w != nil {
		fmt.eprintln("Failed to write:", out_path, err_w)
		return 1
	}
	return 0
}

run_bench :: proc(mode: string, iters: int) -> int {
	seed := u64(20261220)
	corpus: [256][fi.AEGIS_DIM]f64
	handles: [256]u64
	for i := 0; i < 256; i += 1 {
		n2 := 0.0
		for d := 0; d < fi.AEGIS_DIM; d += 1 {
			v := rng_normal(&seed); corpus[i][d] = v; n2 += v * v
		}
		inv := 1.0 / math.sqrt(n2)
		for d := 0; d < fi.AEGIS_DIM; d += 1 { corpus[i][d] *= inv }
		handles[i] = u64(i)
	}
	q0: [fi.AEGIS_DIM]f64
	n0 := 0.0
	for d := 0; d < fi.AEGIS_DIM; d += 1 { q0[d] = rng_normal(&seed); n0 += q0[d] * q0[d] }
	for d := 0; d < fi.AEGIS_DIM; d += 1 { q0[d] /= math.sqrt(n0) }
	winners: [5]int
	aegis, _ := fi.aegis_build(corpus[:], handles[:], q0, fi.AEGIS_DIM, 5, 1, 0, 0, 0, winners[:])

	leaves: [fi.ROPE_TICKS]fi.Chrono_Node
	for i := 0; i < fi.ROPE_TICKS; i += 1 { leaves[i] = make_rand_leaf(&seed) }
	rope: fi.Chrono_Rope
	_ = fi.rope_build(&rope, leaves[:])
	arena := new(fi.Cow_Chrono_Rope)
	defer free(arena)
	root0, _ := fi.cow_build(arena, leaves[:])

	M := [fi.FIBER_DIM][fi.FIBER_DIM]f64{{2.5, 0.1, 0, 0}, {0, 2.5, 0.1, 0}, {0, 0, 2.5, 0.1}, {0.1, 0, 0, 2.5}}
	B, _ := mat4_invert(M)
	bv := [fi.FIBER_DIM]f64{1.0, -0.5, 0.7, 0.2}
	x0 := fi.mat4_vec4_f64(B, bv)
	dq: [fi.AEGIS_DIM]f64; dq[0] = 0.005

	samples := make([]f64, iters)
	defer delete(samples)
	sink := u64(0)
	ops := 256
	if mode == "BANACH_P0" || mode == "BANACH_P1" { ops = 64 }
	if mode == "LYAPUNOV_DBL" || mode == "Q40_LOOP" || mode == "Q40_FAST" { ops = 128 }
	if mode == "ROPE_COW_SPLICE" { ops = 64 }

	for it := 0; it < iters; it += 1 {
		t0 := time.tick_now()
		switch mode {
		case "AEGIS_CLASSIC":
			for k := 0; k < ops; k += 1 {
				dq[1] = f64(k & 7) * 0.0001
				if fi.aegis_certify_classic_dq(&aegis, dq) { sink += 1 }
			}
		case "AEGIS_PEEL_SCALAR":
			for k := 0; k < ops; k += 1 {
				dq[1] = f64(k & 7) * 0.0001
				if fi.aegis_certify_dq_scalar(&aegis, dq) { sink += 1 }
			}
		case "AEGIS_PEEL_SIMD":
			for k := 0; k < ops; k += 1 {
				dq[1] = f64(k & 7) * 0.0001
				if fi.aegis_certify_dq_simd(&aegis, dq) { sink += 1 }
			}
		case "ROPE_SLICE_LOGN":
			for k := 0; k < ops; k += 1 {
				l := k & 63
				n, _ := fi.rope_query(&rope, l, l + 128)
				sink += u64(n.trop[0][0])
			}
		case "ROPE_LINEAR_REPLAY":
			for k := 0; k < ops; k += 1 {
				l := k & 63
				acc := leaves[l]
				for j := l + 1; j < l + 128; j += 1 { acc = fi.chrono_mul(acc, leaves[j]) }
				sink += u64(acc.trop[0][0])
			}
		case "ROPE_COW_SPLICE":
			arena.used = 511
			cur := root0
			for k := 0; k < ops; k += 1 {
				nr, _ := fi.cow_splice_rec(arena, cur, 0, fi.ROPE_TICKS, k & 255, leaves[k & 255])
				cur = nr
				sink += u64(cur)
			}
		case "BANACH_P0":
			for k := 0; k < ops; k += 1 {
				c := fi.banach_certify_nonlinear(M, B, bv, x0, 0.08, 0)
				if c.status == .Certified { sink += 1 }
			}
		case "BANACH_P1":
			for k := 0; k < ops; k += 1 {
				c := fi.banach_certify_nonlinear(M, B, bv, x0, 0.08, 1)
				if c.status == .Certified { sink += 1 }
			}
		case "LYAPUNOV_DBL":
			for k := 0; k < ops; k += 1 {
				r := fi.lyapunov_horizon_certified(0.05, 1.0, 1.0 + 1e-12, 0.01, 10000)
				sink += r.h_safe_lo
			}
		case "Q40_LOOP":
			for k := 0; k < ops; k += 1 {
				q, _ := fi.rat_to_q40_loop(i128(k + 1) * 1000003, 999983)
				sink += u64(q.lo_q40)
			}
		case "Q40_FAST":
			for k := 0; k < ops; k += 1 {
				q, _ := fi.rat_to_q40(i128(k + 1) * 1000003, 999983)
				sink += u64(q.lo_q40)
			}
		case:
			fmt.eprintln("Unknown mode:", mode)
			return 1
		}
		dt := time.tick_since(t0)
		samples[it] = f64(time.duration_nanoseconds(dt)) / 1000.0
	}
	sort_f64(samples)
	p50 := samples[iters / 2]
	p95 := samples[(iters * 95) / 100]
	p99 := samples[(iters * 99) / 100]
	fmt.printf("{{\"mode\":\"%s\",\"iters\":%d,\"ops_per_iter\":%d,\"p50_us\":%.4f,\"p95_us\":%.4f,\"p99_us\":%.4f,\"sink\":%d}}\n",
		mode, iters, ops, p50, p95, p99, sink)
	return 0
}

main :: proc() {
	if len(os.args) == 3 && os.args[1] == "--functional" {
		os.exit(run_functional(os.args[2]))
	}
	if len(os.args) == 4 && os.args[1] == "--bench" {
		iters, ok := strconv.parse_int(os.args[3])
		if !ok || iters < 10 {
			fmt.eprintln("Invalid iters")
			os.exit(1)
		}
		os.exit(run_bench(os.args[2], iters))
	}
	fmt.eprintln("Usage: fiber_ocellus --functional <out_json> | --bench <mode> <iters>")
	os.exit(1)
}
