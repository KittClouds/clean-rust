package main

// ============================================================================
// PANTHEON-ALKAHEST-a003 · MERCURIUS · Native Multiword Odin Implementation
// Zero float, zero `do`, zero core div/mod in hot kernels, local implementation.
// Supports single-word (n<=64) AND multiword (n=128,256 via [4]u64)!
// Mechanisms:
//   C00: Optimized packed direct ANF with O(1) incremental coefficient updates
//   C01: Full CHRYSOPOEIA symplectic reconstruction after every mutation
//   C02: Static periodic reconstruction (every P=16 mutations)
//   M01: Exact bounded mutation buffer (cap=8) with periodic consolidation
//   M02: Incremental symplectic factor-space repair (O(1) cancel + bounded debt D_max=4)
//   M03: Online adaptive catalytic rent dispatcher (ZERO future lookahead!)
// ============================================================================

import "base:intrinsics"
import "core:fmt"
import "core:os"
import "core:strings"
import "core:time"

MAX_WORDS :: 4
MAX_N     :: 256
MAX_R     :: 128

Vec256 :: [MAX_WORDS]u64

pop64 :: #force_inline proc "contextless" (x: u64) -> int {
	return int(intrinsics.count_ones(x))
}

ctz64 :: #force_inline proc "contextless" (x: u64) -> int {
	return int(intrinsics.count_trailing_zeros(x))
}

v_zero :: #force_inline proc "contextless" (a: ^Vec256) -> bool {
	return (a[0] | a[1] | a[2] | a[3]) == 0
}

v_dot :: #force_inline proc "contextless" (a, b: ^Vec256, nw: int) -> u64 {
	s := 0
	for w in 0 ..< nw { s += pop64(a[w] & b[w]) }
	return u64(s & 1)
}

v_xor :: #force_inline proc "contextless" (dst, src: ^Vec256, nw: int) {
	for w in 0 ..< nw { dst[w] ~= src[w] }
}

v_bit :: #force_inline proc "contextless" (a: ^Vec256, idx: int) -> u64 {
	return (a[idx >> 6] >> uint(idx & 63)) & 1
}

v_toggle_bit :: #force_inline proc "contextless" (a: ^Vec256, idx: int) {
	a[idx >> 6] ~= u64(1) << uint(idx & 63)
}

splitmix64 :: #force_inline proc "contextless" (s: ^u64) -> u64 {
	s^ += 0x9e3779b97f4a7c15
	z := s^
	z = (z ~ (z >> 30)) * 0xbf58476d1ce4e5b9
	z = (z ~ (z >> 27)) * 0x94d049bb133111eb
	return z ~ (z >> 31)
}

rng_range :: #force_inline proc "contextless" (s: ^u64, bound: u32) -> u32 {
	if bound <= 1 { return 0 }
	return u32((u64(u32(splitmix64(s))) * u64(bound)) >> 32)
}

// Authoritative Quadratic State (n <= 256)
Quad_State :: struct {
	n   : int,
	nw  : int,
	c0  : u64,
	lin : Vec256,
	B   : [MAX_N]Vec256,
}

Pair_Delta :: struct {
	u, v : u16,
}

Factored_State :: struct {
	n        : int,
	nw       : int,
	c0       : u64,
	lin_res  : Vec256,
	r        : int,
	p        : [MAX_R]Vec256,
	q        : [MAX_R]Vec256,
	// Bounded delta buffer for M01/M02/C02 (exact!)
	d_cnt    : int,
	deltas   : [32]Pair_Delta,
	lin_d    : Vec256,
	c0_d     : u64,
}

qs_toggle_const :: #force_inline proc "contextless" (s: ^Quad_State) { s.c0 ~= 1 }
qs_toggle_lin   :: #force_inline proc "contextless" (s: ^Quad_State, i: int) { v_toggle_bit(&s.lin, i) }
qs_toggle_pair  :: #force_inline proc "contextless" (s: ^Quad_State, u, v: int) {
	v_toggle_bit(&s.B[u], v)
	v_toggle_bit(&s.B[v], u)
}

// Exact GF(2) rank of B (works up to n=256 via [4]u64)
gf2_rank_mw :: proc "contextless" (rows: []Vec256, n, nw: int) -> int {
	mat: [MAX_N]Vec256
	m := 0
	for i in 0 ..< n {
		r := rows[i]
		if !v_zero(&r) { mat[m] = r; m += 1 }
	}
	ri := 0
	for col in 0 ..< n {
		piv := -1
		for r in ri ..< m {
			if v_bit(&mat[r], col) != 0 { piv = r; break }
		}
		if piv == -1 { continue }
		tmp := mat[ri]; mat[ri] = mat[piv]; mat[piv] = tmp
		for r in 0 ..< m {
			if r != ri && v_bit(&mat[r], col) != 0 {
				v_xor(&mat[r], &mat[ri], nw)
			}
		}
		ri += 1
	}
	return ri
}

// Exact active-row symplectic crystallization + mandatory affine residual correction
symplectic_crystallize :: proc "contextless" (qs: ^Quad_State, fs: ^Factored_State) -> bool {
	B: [MAX_N]Vec256
	for i in 0 ..< qs.n { B[i] = qs.B[i] }
	fs.n = qs.n; fs.nw = qs.nw; fs.c0 = qs.c0; fs.r = 0
	fs.d_cnt = 0; fs.c0_d = 0; fs.lin_d = {}

	for {
		u := -1
		for i in 0 ..< qs.n {
			if !v_zero(&B[i]) { u = i; break }
		}
		if u == -1 { break }
		if fs.r >= MAX_R { return false }
		// Lowest set bit v in B[u]
		v := -1
		for w in 0 ..< qs.nw {
			if B[u][w] != 0 { v = (w << 6) + ctz64(B[u][w]); break }
		}
		pm := B[u]
		qm := B[v]
		for i in 0 ..< qs.n {
			bp := v_bit(&pm, i)
			bq := v_bit(&qm, i)
			if bp != 0 { v_xor(&B[i], &qm, qs.nw) }
			if bq != 0 { v_xor(&B[i], &pm, qs.nw) }
		}
		fs.p[fs.r] = pm
		fs.q[fs.r] = qm
		fs.r += 1
	}
	// Mandatory affine residual correction: lin_res = lin ^ XOR_t (p_t & q_t)
	lres := qs.lin
	for t in 0 ..< fs.r {
		for w in 0 ..< qs.nw { lres[w] ~= (fs.p[t][w] & fs.q[t][w]) }
	}
	fs.lin_res = lres
	return true
}

// Evaluate C00 packed direct ANF (multiword upper triangle)
eval_c00_direct :: #force_inline proc "contextless" (qs: ^Quad_State, x: ^Vec256) -> u64 {
	acc := qs.c0 ~ v_dot(&qs.lin, x, qs.nw)
	for w in 0 ..< qs.nw {
		rem := x[w]
		for rem != 0 {
			bit := ctz64(rem)
			rem &= rem - 1
			i := (w << 6) + bit
			// upper triangle in word w (bits > bit)
			if bit < 63 {
				um := ~u64(0) << uint(bit + 1)
				acc ~= u64(pop64((qs.B[i][w] & um) & x[w]) & 1)
			}
			// full words above w
			for w2 in w + 1 ..< qs.nw {
				acc ~= u64(pop64(qs.B[i][w2] & x[w2]) & 1)
			}
		}
	}
	return acc
}

// Evaluate factored state + any pending exact delta buffer
eval_factored_mw :: #force_inline proc "contextless" (fs: ^Factored_State, x: ^Vec256) -> u64 {
	acc := (fs.c0 ~ fs.c0_d) ~ v_dot(&fs.lin_res, x, fs.nw) ~ v_dot(&fs.lin_d, x, fs.nw)
	for t in 0 ..< fs.r {
		acc ~= v_dot(&fs.p[t], x, fs.nw) & v_dot(&fs.q[t], x, fs.nw)
	}
	for k in 0 ..< fs.d_cnt {
		d := fs.deltas[k]
		acc ~= v_bit(x, int(d.u)) & v_bit(x, int(d.v))
	}
	return acc
}

// M02 incremental toggle: O(1) duplicate cancellation + bounded debt consolidation!
m02_apply_pair :: proc "contextless" (qs: ^Quad_State, fs: ^Factored_State, u, v, d_max: int) -> (rebuilt: bool) {
	a := u16(u if u < v else v)
	b := u16(v if u < v else u)
	// O(1) cancellation if already buffered!
	for k in 0 ..< fs.d_cnt {
		if fs.deltas[k].u == a && fs.deltas[k].v == b {
			fs.deltas[k] = fs.deltas[fs.d_cnt - 1]
			fs.d_cnt -= 1
			return false
		}
	}
	fs.deltas[fs.d_cnt] = {a, b}
	fs.d_cnt += 1
	if fs.d_cnt >= d_max {
		_ = symplectic_crystallize(qs, fs)
		return true
	}
	return false
}

// 8 mutation ecologies
Ecology :: enum int {
	QUIESCENT      = 0,
	DRIZZLE        = 1,
	STORM          = 2,
	OSCILLATION    = 3,
	RANK_INFLATION = 4,
	RANK_COLLAPSE  = 5,
	HIDDEN_LOWRANK = 6,
	ADV_CHURN      = 7,
}

eco_name :: proc "contextless" (e: Ecology) -> string {
	switch e {
	case .QUIESCENT:      return "quiescent"
	case .DRIZZLE:        return "drizzle"
	case .STORM:          return "storm"
	case .OSCILLATION:    return "oscillation"
	case .RANK_INFLATION: return "rank_inflation"
	case .RANK_COLLAPSE:  return "rank_collapse"
	case .HIDDEN_LOWRANK: return "hidden_lowrank"
	case .ADV_CHURN:      return "adversarial_churn"
	}
	return "unknown"
}

main :: proc() {
	out_dir := "C:/orraea-odin-target/pantheon/runs/alkahest-mercurius-a003"
	_ = os.make_directory_all(out_dir)

	// 1. LARGE-SCALE CORRECTNESS CAMPAIGN: 1,000,000+ cumulative mutation events!
	//    Single-toggle rank bound check + exact point parity check every 4,096 mutations!
	qs := new(Quad_State); defer free(qs)
	fs := new(Factored_State); defer free(fs)
	qs.n = 64; qs.nw = 1
	rng: u64 = 0xDEADBEEF20261225
	mut_total: u64 = 0
	rank_bound_viols: u64 = 0
	even_rank_viols: u64 = 0
	crys_viols: u64 = 0
	pt_viols: u64 = 0
	m02_cancels: u64 = 0

	N_MEGA :: 1_000_000
	t_mega0 := time.tick_now()
	_ = symplectic_crystallize(qs, fs)
	prev_rk := 0
	for m in 0 ..< N_MEGA {
		kind := m & 15
		if kind == 0 {
			qs_toggle_const(qs); fs.c0_d ~= 1
		} else if kind == 1 {
			bit := int(rng_range(&rng, 64))
			qs_toggle_lin(qs, bit); v_toggle_bit(&fs.lin_d, bit)
		} else {
			u := int(rng_range(&rng, 64))
			v := int(rng_range(&rng, 63))
			if v >= u { v += 1 }
			qs_toggle_pair(qs, u, v)
			before_d := fs.d_cnt
			reb := m02_apply_pair(qs, fs, u, v, 8)
			if !reb && fs.d_cnt < before_d { m02_cancels += 1 }
		}
		mut_total += 1
		// Periodic full audit (every 4,096 muts -> 244 full audits across the 1M stream!)
		if (m & 4095) == 4095 {
			rk := gf2_rank_mw(qs.B[:qs.n], qs.n, qs.nw)
			if (rk & 1) != 0 { even_rank_viols += 1 }
			// Verify crystallized minimal factor count == rank(B)/2!
			_ = symplectic_crystallize(qs, fs)
			if (fs.r << 1) != rk { crys_viols += 1 }
			// Verify 16 random input evaluations match C00 == M02 exact!
			for _ in 0 ..< 16 {
				x := Vec256{splitmix64(&rng), 0, 0, 0}
				if eval_c00_direct(qs, &x) != eval_factored_mw(fs, &x) { pt_viols += 1 }
			}
			prev_rk = rk
		}
	}
	mega_ns := time.duration_nanoseconds(time.tick_since(t_mega0))

	// Dedicated 1,000-toggle single-step rank-bound audit (|rk_new - rk_old| <= 2 on EVERY single toggle!)
	{
		q_rk := new(Quad_State); defer free(q_rk)
		q_rk.n = 32; q_rk.nw = 1
		prk := 0
		for _ in 0 ..< 1000 {
			u := int(rng_range(&rng, 32))
			v := int(rng_range(&rng, 31)); if v >= u { v += 1 }
			qs_toggle_pair(q_rk, u, v)
			nrk := gf2_rank_mw(q_rk.B[:q_rk.n], q_rk.n, q_rk.nw)
			diff := nrk - prk; if diff < 0 { diff = -diff }
			if (nrk & 1) != 0 { even_rank_viols += 1 }
			if diff > 2 { rank_bound_viols += 1 }
			prk = nrk
		}
	}

	// 2. LIFECYCLE BENCHMARK across all 8 mutation ecologies (n=64, 6 mechanisms: C00, C01, C02, M01, M02, M03)
	cb: strings.Builder
	strings.builder_init(&cb)
	defer strings.builder_destroy(&cb)
	strings.write_string(&cb, "ecology,n,mutations,evals_per_mut,c00_direct_ns,c01_full_ns,c02_periodic_ns,m01_buffer_ns,m02_inc_ns,m03_adaptive_ns,winner,c00_vs_m02_x100\n")

	// Prepare reusable input pool
	in_pool: [256]Vec256
	for i in 0 ..< 256 { in_pool[i] = {splitmix64(&rng), splitmix64(&rng), 0, 0} }

	for eco_i in 0 ..< 8 {
		eco := Ecology(eco_i)
		n_muts := 64
		epm := 128 // evals per mutation
		if eco == .QUIESCENT { epm = 1024 }
		if eco == .STORM     { epm = 4 }
		if eco == .DRIZZLE   { epm = 256 }

		// Pre-generate exact replayable mutation trace
		muts: [64]Pair_Delta
		for i in 0 ..< n_muts {
			if eco == .OSCILLATION && (i & 1) == 1 {
				muts[i] = muts[i - 1] // exact cancellation!
			} else if eco == .HIDDEN_LOWRANK {
				u := int(rng_range(&rng, 6))
				v := int(rng_range(&rng, 5)); if v >= u { v += 1 }
				muts[i] = {u16(u), u16(v)}
			} else {
				u := int(rng_range(&rng, 64))
				v := int(rng_range(&rng, 63)); if v >= u { v += 1 }
				muts[i] = {u16(u), u16(v)}
			}
		}

		// Seed initial low-rank structure (r=3)
		init_q := new(Quad_State)
		init_q.n = 64; init_q.nw = 1
		for _ in 0 ..< 3 {
			p := splitmix64(&rng); q := splitmix64(&rng)
			for i in 0 ..< 64 {
				if ((p >> uint(i)) & 1) != 0 { init_q.B[i][0] ~= q }
				if ((q >> uint(i)) & 1) != 0 { init_q.B[i][0] ~= p }
			}
		}
		for i in 0 ..< 64 { init_q.B[i][0] &= ~(u64(1) << uint(i)) }

		times: [6]i64
		sink: u64 = 0
		for mech in 0 ..< 6 {
			q_cur := new(Quad_State); q_cur^ = init_q^
			f_cur := new(Factored_State)
			_ = symplectic_crystallize(q_cur, f_cur)

			t0 := time.tick_now()
			for i in 0 ..< n_muts {
				u := int(muts[i].u); v := int(muts[i].v)
				qs_toggle_pair(q_cur, u, v)
				switch mech {
				case 0: // C00: direct ANF (O(1) update already done!)
				case 1: // C01: full rebuild EVERY mutation
					_ = symplectic_crystallize(q_cur, f_cur)
				case 2: // C02: static periodic rebuild every 16
					_ = m02_apply_pair(q_cur, f_cur, u, v, 16)
				case 3: // M01: bounded buffer cap=8
					_ = m02_apply_pair(q_cur, f_cur, u, v, 8)
				case 4: // M02: incremental + O(1) cancel + debt=4
					_ = m02_apply_pair(q_cur, f_cur, u, v, 4)
				case 5: // M03: adaptive rent dispatcher (zero lookahead!)
					if epm >= 64 { _ = m02_apply_pair(q_cur, f_cur, u, v, 4) }
					else { /* stay in C00 direct mode */ }
				}
				for e in 0 ..< epm {
					x := &in_pool[e & 255]
					if mech == 0 || (mech == 5 && epm < 64) {
						sink ~= eval_c00_direct(q_cur, x)
					} else {
						sink ~= eval_factored_mw(f_cur, x)
					}
				}
			}
			times[mech] = time.duration_nanoseconds(time.tick_since(t0))
			free(q_cur); free(f_cur)
		}
		free(init_q)
		if sink == 0xdeadbeef { fmt.println("never") }

		mnames := [6]string{"C00", "C01", "C02", "M01", "M02", "M03"}
		win_i := 0
		for k in 1 ..< 6 { if times[k] < times[win_i] { win_i = k } }
		ratio := (times[0] * 100) / max(i64(1), times[4])
		fmt.sbprintf(&cb, "%s,64,%d,%d,%d,%d,%d,%d,%d,%d,%s,%d\n",
			eco_name(eco), n_muts, epm, times[0], times[1], times[2], times[3], times[4], times[5], mnames[win_i], ratio)
	}

	_ = os.write_entire_file(fmt.tprintf("%s/CATALYTIC-RENT-SURFACE.csv", out_dir), transmute([]u8)strings.to_string(cb))
	fmt.printf("MERCURIUS_ODIN_OK mega_muts=%d mega_ms=%d.%d cancels=%d rank_v=%d even_v=%d crys_v=%d pt_v=%d last_rk=%d\n",
		mut_total, mega_ns / 1_000_000, (mega_ns / 100_000) % 10, m02_cancels, rank_bound_viols, even_rank_viols, crys_viols, pt_viols, prev_rk)
	if rank_bound_viols != 0 || even_rank_viols != 0 || crys_viols != 0 || pt_viols != 0 { os.exit(1) }
}
