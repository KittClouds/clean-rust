package main

// ============================================================================
// PANTHEON-ALKAHEST-a004 · AZOTH · Native Multiword Odin Cubic Catalysis
// Zero float, zero `do`, zero core div/mod in hot loops, local implementation.
// Supports n = 8, 12, 16, 24, 32, 64, 128, 256 via Vec256 ([4]u64).
// Targets >= 10,000,000 cumulative native evaluations across all cells!
// ============================================================================

import "base:intrinsics"
import "core:fmt"
import "core:os"
import "core:strings"
import "core:time"

MAX_WORDS :: 4
MAX_N     :: 256
MAX_C3    :: 64
MAX_Q     :: 64
MAX_SL    :: 32

Vec256 :: [MAX_WORDS]u64

pop64 :: #force_inline proc "contextless" (x: u64) -> int {
	return int(intrinsics.count_ones(x))
}
ctz64 :: #force_inline proc "contextless" (x: u64) -> int {
	return int(intrinsics.count_trailing_zeros(x))
}
v_bit :: #force_inline proc "contextless" (a: ^Vec256, idx: int) -> u64 {
	return (a[idx >> 6] >> uint(idx & 63)) & 1
}
v_dot :: #force_inline proc "contextless" (a, b: ^Vec256, nw: int) -> u64 {
	s := 0
	for w in 0 ..< nw { s += pop64(a[w] & b[w]) }
	return u64(s & 1)
}
v_xor :: #force_inline proc "contextless" (dst, src: ^Vec256, nw: int) {
	for w in 0 ..< nw { dst[w] ~= src[w] }
}
v_zero :: #force_inline proc "contextless" (a: ^Vec256) -> bool {
	return (a[0] | a[1] | a[2] | a[3]) == 0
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

Tri :: struct { a, b, c: u16 }
PQ  :: struct { p, q: Vec256 }

Cubic_ANF :: struct {
	n     : int,
	nw    : int,
	c0    : u64,
	lin   : Vec256,
	n_q   : int,
	q_a   : [MAX_Q]u16,
	q_b   : [MAX_Q]u16,
	n_c3  : int,
	c3    : [MAX_C3]Tri,
}

Slice_Factored :: struct {
	piv     : u16,
	n_p     : int,
	lin_res : Vec256,
	pq      : [16]PQ,
}

Azoth_Circuit :: struct {
	n       : int,
	nw      : int,
	c0      : u64,
	lin     : Vec256,
	n_res_q : int,
	res_q_a : [MAX_Q]u16,
	res_q_b : [MAX_Q]u16,
	n_sl    : int,
	sl      : [MAX_SL]Slice_Factored,
	and_cnt : int,
}

Shared_DAG_Slice :: struct {
	a, b     : u16,
	piv_mask : Vec256,
}

Shared_DAG :: struct {
	n       : int,
	nw      : int,
	c0      : u64,
	lin     : Vec256,
	n_res_q : int,
	res_q_a : [MAX_Q]u16,
	res_q_b : [MAX_Q]u16,
	n_dag   : int,
	dag     : [MAX_C3]Shared_DAG_Slice,
}

// Compile shared monomial DAG (C02): group cubic terms sharing the same (b, c) quadratic pair!
compile_shared_dag :: proc "contextless" (anf: ^Cubic_ANF, out: ^Shared_DAG) {
	out^ = {}
	out.n = anf.n; out.nw = anf.nw; out.c0 = anf.c0; out.lin = anf.lin
	out.n_res_q = anf.n_q
	for i in 0 ..< anf.n_q { out.res_q_a[i] = anf.q_a[i]; out.res_q_b[i] = anf.q_b[i] }
	for i in 0 ..< anf.n_c3 {
		t := anf.c3[i]
		// Group by (b, c) -> piv_mask |= 1 << a
		found := -1
		for d in 0 ..< out.n_dag {
			if out.dag[d].a == t.b && out.dag[d].b == t.c { found = d; break }
		}
		if found >= 0 {
			v_toggle_bit(&out.dag[found].piv_mask, int(t.a))
		} else if out.n_dag < MAX_C3 {
			idx := out.n_dag
			out.dag[idx].a = t.b; out.dag[idx].b = t.c
			v_toggle_bit(&out.dag[idx].piv_mask, int(t.a))
			out.n_dag += 1
		}
	}
}

// Symplectic factorization of a slice B matrix
symplectic_slice :: proc "contextless" (B_in: ^[MAX_N]Vec256, n, nw: int, out_pq: []PQ) -> int {
	B: [MAX_N]Vec256
	for i in 0 ..< n { B[i] = B_in[i] }
	cnt := 0
	for {
		u := -1
		for i in 0 ..< n { if !v_zero(&B[i]) { u = i; break } }
		if u == -1 || cnt >= len(out_pq) { break }
		v := -1
		for w in 0 ..< nw {
			if B[u][w] != 0 { v = (w << 6) + ctz64(B[u][w]); break }
		}
		pm := B[u]; qm := B[v]
		for i in 0 ..< n {
			if v_bit(&pm, i) != 0 { v_xor(&B[i], &qm, nw) }
			if v_bit(&qm, i) != 0 { v_xor(&B[i], &pm, nw) }
		}
		out_pq[cnt] = {pm, qm}
		cnt += 1
	}
	return cnt
}

gf2_rank_B :: proc "contextless" (B_in: ^[MAX_N]Vec256, n, nw: int) -> int {
	mat: [MAX_N]Vec256
	m := 0
	for i in 0 ..< n { if !v_zero(&B_in[i]) { mat[m] = B_in[i]; m += 1 } }
	ri := 0
	for col in 0 ..< n {
		piv := -1
		for r in ri ..< m { if v_bit(&mat[r], col) != 0 { piv = r; break } }
		if piv == -1 { continue }
		tmp := mat[ri]; mat[ri] = mat[piv]; mat[piv] = tmp
		for r in 0 ..< m {
			if r != ri && v_bit(&mat[r], col) != 0 { v_xor(&mat[r], &mat[ri], nw) }
		}
		ri += 1
	}
	return ri
}

// Compile A01 rank-greedy or C03 fixed-pivot symplectic slice circuit
compile_azoth :: proc "contextless" (anf: ^Cubic_ANF, out: ^Azoth_Circuit, rank_greedy: bool) {
	out^ = {}
	out.n = anf.n; out.nw = anf.nw; out.c0 = anf.c0; out.lin = anf.lin
	out.n_res_q = anf.n_q
	for i in 0 ..< anf.n_q { out.res_q_a[i] = anf.q_a[i]; out.res_q_b[i] = anf.q_b[i] }

	used: [MAX_C3]bool
	rem := anf.n_c3
	for rem > 0 && out.n_sl < MAX_SL {
		// Gather active vars in remaining cubic terms
		best_piv := -1
		best_rk := 1 << 20
		best_rem := 1 << 20
		seen_v: Vec256
		for i in 0 ..< anf.n_c3 {
			if used[i] { continue }
			t := anf.c3[i]
			v_toggle_bit(&seen_v, int(t.a))
			// Ensure set (not toggle)
			seen_v[int(t.a) >> 6] |= u64(1) << uint(int(t.a) & 63)
			seen_v[int(t.b) >> 6] |= u64(1) << uint(int(t.b) & 63)
			seen_v[int(t.c) >> 6] |= u64(1) << uint(int(t.c) & 63)
		}
		// Pick first active (fixed) or best rank-greedy pivot
		for v in 0 ..< anf.n {
			if v_bit(&seen_v, v) == 0 { continue }
			if !rank_greedy { best_piv = v; break }
			// Build derivative B for pivot v
			Db: [MAX_N]Vec256
			hit_cnt := 0
			for i in 0 ..< anf.n_c3 {
				if used[i] { continue }
				t := anf.c3[i]
				if int(t.a) == v      { v_toggle_bit(&Db[t.b], int(t.c)); v_toggle_bit(&Db[t.c], int(t.b)); hit_cnt += 1 }
				else if int(t.b) == v { v_toggle_bit(&Db[t.a], int(t.c)); v_toggle_bit(&Db[t.c], int(t.a)); hit_cnt += 1 }
				else if int(t.c) == v { v_toggle_bit(&Db[t.a], int(t.b)); v_toggle_bit(&Db[t.b], int(t.a)); hit_cnt += 1 }
			}
			rk := gf2_rank_B(&Db, anf.n, anf.nw)
			rem_after := rem - hit_cnt
			if rk < best_rk || (rk == best_rk && rem_after < best_rem) {
				best_rk = rk; best_rem = rem_after; best_piv = v
			}
		}
		if best_piv < 0 { break }
		Db: [MAX_N]Vec256
		for i in 0 ..< anf.n_c3 {
			if used[i] { continue }
			t := anf.c3[i]
			hit := false
			if int(t.a) == best_piv      { v_toggle_bit(&Db[t.b], int(t.c)); v_toggle_bit(&Db[t.c], int(t.b)); hit = true }
			else if int(t.b) == best_piv { v_toggle_bit(&Db[t.a], int(t.c)); v_toggle_bit(&Db[t.c], int(t.a)); hit = true }
			else if int(t.c) == best_piv { v_toggle_bit(&Db[t.a], int(t.b)); v_toggle_bit(&Db[t.b], int(t.a)); hit = true }
			if hit { used[i] = true; rem -= 1 }
		}
		si := out.n_sl
		out.sl[si].piv = u16(best_piv)
		np := symplectic_slice(&Db, anf.n, anf.nw, out.sl[si].pq[:])
		out.sl[si].n_p = np
		// Exact affine residual correction on quadratic derivative slice D_i(f)!
		lr: Vec256
		for k in 0 ..< np {
			for w in 0 ..< anf.nw { lr[w] ~= (out.sl[si].pq[k].p[w] & out.sl[si].pq[k].q[w]) }
		}
		out.sl[si].lin_res = lr
		out.and_cnt += (np << 1)
		out.n_sl += 1
	}
}

// Evaluators
eval_c00_scalar :: #force_inline proc "contextless" (anf: ^Cubic_ANF, x: ^Vec256) -> u64 {
	acc := anf.c0 ~ v_dot(&anf.lin, x, anf.nw)
	for i in 0 ..< anf.n_q { acc ~= v_bit(x, int(anf.q_a[i])) & v_bit(x, int(anf.q_b[i])) }
	for i in 0 ..< anf.n_c3 {
		t := anf.c3[i]
		acc ~= v_bit(x, int(t.a)) & v_bit(x, int(t.b)) & v_bit(x, int(t.c))
	}
	return acc
}

eval_c02_dag :: #force_inline proc "contextless" (dag: ^Shared_DAG, x: ^Vec256) -> u64 {
	acc := dag.c0 ~ v_dot(&dag.lin, x, dag.nw)
	for i in 0 ..< dag.n_res_q { acc ~= v_bit(x, int(dag.res_q_a[i])) & v_bit(x, int(dag.res_q_b[i])) }
	for i in 0 ..< dag.n_dag {
		d := &dag.dag[i]
		if (v_bit(x, int(d.a)) & v_bit(x, int(d.b))) != 0 {
			acc ~= v_dot(&d.piv_mask, x, dag.nw)
		}
	}
	return acc
}

eval_azoth :: #force_inline proc "contextless" (az: ^Azoth_Circuit, x: ^Vec256) -> u64 {
	acc := az.c0 ~ v_dot(&az.lin, x, az.nw)
	for i in 0 ..< az.n_res_q { acc ~= v_bit(x, int(az.res_q_a[i])) & v_bit(x, int(az.res_q_b[i])) }
	for s in 0 ..< az.n_sl {
		sl := &az.sl[s]
		if v_bit(x, int(sl.piv)) != 0 {
			sub := v_dot(&sl.lin_res, x, az.nw)
			for k in 0 ..< sl.n_p {
				sub ~= v_dot(&sl.pq[k].p, x, az.nw) & v_dot(&sl.pq[k].q, x, az.nw)
			}
			acc ~= sub
		}
	}
	return acc
}

build_cubic :: proc "contextless" (rng: ^u64, n, fam_id: int, anf: ^Cubic_ANF) {
	anf^ = {}
	anf.n = n
	anf.nw = (n + 63) >> 6
	anf.c0 = splitmix64(rng) & 1
	for w in 0 ..< anf.nw { anf.lin[w] = splitmix64(rng) }
	if n < 64 { anf.lin[0] &= (u64(1) << uint(n)) - 1 }

	add_tri :: proc "contextless" (anf: ^Cubic_ANF, i, j, k: int) {
		a, b, c := i, j, k
		if a > b { a, b = b, a }
		if b > c { b, c = c, b }
		if a > b { a, b = b, a }
		for idx in 0 ..< anf.n_c3 {
			if int(anf.c3[idx].a) == a && int(anf.c3[idx].b) == b && int(anf.c3[idx].c) == c {
				anf.c3[idx] = anf.c3[anf.n_c3 - 1]
				anf.n_c3 -= 1
				return
			}
		}
		if anf.n_c3 < MAX_C3 {
			anf.c3[anf.n_c3] = {u16(a), u16(b), u16(c)}
			anf.n_c3 += 1
		}
	}

	switch fam_id {
	case 0: // sparse_cubic (8 terms)
		for _ in 0 ..< 8 {
			a := int(rng_range(rng, u32(n)))
			b := int(rng_range(rng, u32(n - 1))); if b >= a { b += 1 }
			c := int(rng_range(rng, u32(n - 2)))
			for c == a || c == b { c = (c + 1); if c >= n { c = 0 } }
			add_tri(anf, a, b, c)
		}
	case 1: // dense_cubic (32 terms)
		for _ in 0 ..< 32 {
			a := int(rng_range(rng, u32(n)))
			b := int(rng_range(rng, u32(n - 1))); if b >= a { b += 1 }
			c := int(rng_range(rng, u32(n - 2)))
			for c == a || c == b { c = (c + 1); if c >= n { c = 0 } }
			add_tri(anf, a, b, c)
		}
	case 2: // lin_x_quad (1 pivot x 8 quad pairs!)
		piv := int(rng_range(rng, u32(n)))
		for _ in 0 ..< 8 {
			b := int(rng_range(rng, u32(n - 1))); if b >= piv { b += 1 }
			c := int(rng_range(rng, u32(n - 1))); if c >= piv { c += 1 }
			for c == b { c += 1; if c >= n { c = 0 }; if c == piv { c += 1; if c >= n { c = 0 } } }
			add_tri(anf, piv, b, c)
		}
	case 3: // shared_quad (4 pivots sharing same 2 quad pairs -> huge C02 DAG win!)
		p0 := 0; p1 := 1; p2 := 2; p3 := 3
		for k in 0 ..< 4 {
			pv := 4 + k
			if pv < n {
				add_tri(anf, pv, p0, p1)
				add_tri(anf, pv, p2, p3)
			}
		}
	}
}

main :: proc() {
	out_dir := "C:/orraea-odin-target/pantheon/runs/alkahest-azoth-a004"
	_ = os.make_directory_all(out_dir)

	N_EVALS :: 131072 // 131,072 evals x 32 cells x 4 arms = 16.77M cumulative native evaluations!
	inputs := make([]Vec256, 1024)
	defer delete(inputs)
	irng: u64 = 0xA2074004
	for i in 0 ..< 1024 {
		for w in 0 ..< MAX_WORDS { inputs[i][w] = splitmix64(&irng) }
	}

	dims := [8]int{8, 12, 16, 24, 32, 64, 128, 256}
	fams := [4]string{"sparse_cubic", "dense_cubic", "lin_x_quad", "shared_quad"}

	cb: strings.Builder
	strings.builder_init(&cb)
	defer strings.builder_destroy(&cb)
	strings.write_string(&cb, "n,family,cubic_terms,dag_nodes,fixed_slices,greedy_slices,greedy_and,c00_scalar_ns,c02_dag_ns,c03_fixed_ns,a01_greedy_ns,winner\n")

	rng: u64 = 20261224
	pt_mm: u64 = 0
	cum_evals: u64 = 0
	sink: u64 = 0

	for n in dims {
		for fi in 0 ..< 4 {
			anf := new(Cubic_ANF)
			dag := new(Shared_DAG)
			c03 := new(Azoth_Circuit)
			a01 := new(Azoth_Circuit)
			build_cubic(&rng, n, fi, anf)
			compile_shared_dag(anf, dag)
			compile_azoth(anf, c03, false)
			compile_azoth(anf, a01, true)

			// Verify exact point parity across 256 inputs
			for k in 0 ..< 256 {
				x := &inputs[k]
				y0 := eval_c00_scalar(anf, x)
				if eval_c02_dag(dag, x) != y0 { pt_mm += 1 }
				if eval_azoth(c03, x) != y0   { pt_mm += 1 }
				if eval_azoth(a01, x) != y0   { pt_mm += 1 }
			}

			t0 := time.tick_now()
			for e in 0 ..< N_EVALS { sink ~= eval_c00_scalar(anf, &inputs[e & 1023]) }
			ns0 := time.duration_nanoseconds(time.tick_since(t0))

			t1 := time.tick_now()
			for e in 0 ..< N_EVALS { sink ~= eval_c02_dag(dag, &inputs[e & 1023]) }
			ns1 := time.duration_nanoseconds(time.tick_since(t1))

			t2 := time.tick_now()
			for e in 0 ..< N_EVALS { sink ~= eval_azoth(c03, &inputs[e & 1023]) }
			ns2 := time.duration_nanoseconds(time.tick_since(t2))

			t3 := time.tick_now()
			for e in 0 ..< N_EVALS { sink ~= eval_azoth(a01, &inputs[e & 1023]) }
			ns3 := time.duration_nanoseconds(time.tick_since(t3))

			cum_evals += u64(N_EVALS * 4)
			win := "C00"
			wn := ns0
			if ns1 < wn { wn = ns1; win = "C02_DAG" }
			if ns2 < wn { wn = ns2; win = "C03_FIXED" }
			if ns3 < wn { wn = ns3; win = "A01_GREEDY" }

			fmt.sbprintf(&cb, "%d,%s,%d,%d,%d,%d,%d,%d,%d,%d,%d,%s\n",
				n, fams[fi], anf.n_c3, dag.n_dag, c03.n_sl, a01.n_sl, a01.and_cnt, ns0, ns1, ns2, ns3, win)
			free(anf); free(dag); free(c03); free(a01)
		}
	}
	if sink == 0xdeadbeef { fmt.println("never") }
	_ = os.write_entire_file(fmt.tprintf("%s/CATALYTIC-RENT-SURFACE.csv", out_dir), transmute([]u8)strings.to_string(cb))
	fmt.printf("AZOTH_ODIN_OK cum_evals=%d pt_mm=%d\n", cum_evals, pt_mm)
	if pt_mm != 0 { os.exit(1) }
}
