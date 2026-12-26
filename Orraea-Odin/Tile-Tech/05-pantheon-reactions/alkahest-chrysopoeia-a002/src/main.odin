package main

// ============================================================================
// PANTHEON-ALKAHEST-a002 · CHRYSOPOEIA · Native Odin Symplectic Factorization
// Zero float, zero `do`, zero core div/mod in hot loops, #o:speed -microarch:native.
// Local kernels (explicitly labeled as local; zero donor mutations).
// Compares:
//   - Scalar direct ANF
//   - Packed direct row-mask ANF (same u64 popcount instructions!)
//   - Acquired symplectic factorization (r = rank(B)/2 AND gates!)
//   - Frozen rent-directed dispatch vs always-direct vs always-factored vs oracle
// ============================================================================

import "base:intrinsics"
import "core:fmt"
import "core:os"
import "core:strings"
import "core:time"

MAX_N :: 64
MAX_R :: 32

pop64 :: #force_inline proc "contextless" (x: u64) -> int {
	return int(intrinsics.count_ones(x))
}

ctz64 :: #force_inline proc "contextless" (x: u64) -> int {
	return int(intrinsics.count_trailing_zeros(x))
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

Quad_Law :: struct {
	n         : int,
	c0        : u64,
	lin       : u64,
	B         : [MAX_N]u64, // symmetric alternating polarization matrix
	row_upper : [MAX_N]u64, // upper-triangular masks for packed direct eval
	n_pairs_u : int,
	pair_i    : [MAX_N * MAX_N]u8,
	pair_j    : [MAX_N * MAX_N]u8,
}

Factored_Circuit :: struct {
	n       : int,
	c0      : u64,
	lin_res : u64,
	r       : int,
	p       : [MAX_R]u64,
	q       : [MAX_R]u64,
}

compile_row_upper :: proc "contextless" (law: ^Quad_Law) {
	law.n_pairs_u = 0
	for i in 0 ..< law.n {
		up := law.B[i] & (~u64(0) << uint(i + 1)) if i < 63 else 0
		law.row_upper[i] = up
		rem := up
		for rem != 0 {
			j := ctz64(rem)
			rem &= rem - 1
			law.pair_i[law.n_pairs_u] = u8(i)
			law.pair_j[law.n_pairs_u] = u8(j)
			law.n_pairs_u += 1
		}
	}
}

gf2_rank64 :: proc "contextless" (rows: []u64, n: int) -> int {
	mat: [MAX_N]u64
	m := 0
	for r in rows {
		if r != 0 { mat[m] = r; m += 1 }
	}
	ri := 0
	for col in 0 ..< n {
		piv := -1
		for r in ri ..< m {
			if ((mat[r] >> uint(col)) & 1) != 0 { piv = r; break }
		}
		if piv == -1 { continue }
		tmp := mat[ri]; mat[ri] = mat[piv]; mat[piv] = tmp
		for r in 0 ..< m {
			if r != ri && ((mat[r] >> uint(col)) & 1) != 0 {
				mat[r] ~= mat[ri]
			}
		}
		ri += 1
	}
	return ri
}

symplectic_factor :: proc "contextless" (law: ^Quad_Law, out: ^Factored_Circuit) -> bool {
	B: [MAX_N]u64
	for i in 0 ..< law.n { B[i] = law.B[i] }
	out^ = {}
	out.n = law.n
	out.c0 = law.c0
	out.r = 0

	for {
		u := -1
		for i in 0 ..< law.n {
			if B[i] != 0 { u = i; break }
		}
		if u == -1 { break }
		if out.r >= MAX_R { return false }
		v := ctz64(B[u])
		pm := B[u]
		qm := B[v]
		for i in 0 ..< law.n {
			if ((pm >> uint(i)) & 1) != 0 { B[i] ~= qm }
			if ((qm >> uint(i)) & 1) != 0 { B[i] ~= pm }
		}
		out.p[out.r] = pm
		out.q[out.r] = qm
		out.r += 1
	}
	lres := law.lin
	for t in 0 ..< out.r {
		lres ~= (out.p[t] & out.q[t])
	}
	out.lin_res = lres
	return true
}

certify_coeff_equiv :: proc "contextless" (law: ^Quad_Law, fc: ^Factored_Circuit) -> bool {
	if fc.c0 != law.c0 { return false }
	lchk := fc.lin_res
	for t in 0 ..< fc.r { lchk ~= (fc.p[t] & fc.q[t]) }
	if lchk != law.lin { return false }
	for i in 0 ..< law.n {
		row: u64 = 0
		for t in 0 ..< fc.r {
			if ((fc.p[t] >> uint(i)) & 1) != 0 { row ~= fc.q[t] }
			if ((fc.q[t] >> uint(i)) & 1) != 0 { row ~= fc.p[t] }
		}
		if row != law.B[i] { return false }
	}
	return true
}

// 1. Scalar direct ANF evaluation
eval_scalar_anf :: #force_inline proc "contextless" (law: ^Quad_Law, x: u64) -> u64 {
	acc := law.c0 ~ u64(pop64(law.lin & x) & 1)
	for k in 0 ..< law.n_pairs_u {
		bi := (x >> uint(law.pair_i[k])) & 1
		bj := (x >> uint(law.pair_j[k])) & 1
		acc ~= bi & bj
	}
	return acc
}

// 2. Packed direct row-mask ANF evaluation (same u64 popcount instructions!)
eval_packed_direct :: #force_inline proc "contextless" (law: ^Quad_Law, x: u64) -> u64 {
	acc := law.c0 ~ u64(pop64(law.lin & x) & 1)
	rem := x
	for rem != 0 {
		i := ctz64(rem)
		rem &= rem - 1
		acc ~= u64(pop64(law.row_upper[i] & x) & 1)
	}
	return acc
}

// 3. Acquired symplectic factorization evaluation
eval_factored :: #force_inline proc "contextless" (fc: ^Factored_Circuit, x: u64) -> u64 {
	acc := fc.c0 ~ u64(pop64(fc.lin_res & x) & 1)
	for t in 0 ..< fc.r {
		dp := u64(pop64(fc.p[t] & x) & 1)
		dq := u64(pop64(fc.q[t] & x) & 1)
		acc ~= dp & dq
	}
	return acc
}

// Frozen rent-directed dispatch rule (frozen BEFORE running final eval population):
//   Pick DIRECT_SCALAR if n_pairs_u <= 2*r (sparse quadratic beats factoring!)
//   Pick SYMPLECTIC_FACTORED if 2*r < n_active_rows
//   Else PACKED_DIRECT_ROW
Dispatch_Choice :: enum u8 {
	DIRECT_SCALAR       = 0,
	PACKED_DIRECT_ROW   = 1,
	SYMPLECTIC_FACTORED = 2,
}

rent_dispatch :: #force_inline proc "contextless" (n_pairs_u, n_active_rows, r: int) -> Dispatch_Choice {
	if r == 0 { return .DIRECT_SCALAR }
	if n_pairs_u <= (r << 1) { return .DIRECT_SCALAR }
	if (r << 1) < n_active_rows { return .SYMPLECTIC_FACTORED }
	return .PACKED_DIRECT_ROW
}

make_law :: proc "contextless" (rng: ^u64, n, r_gen: int, sparse: bool, out: ^Quad_Law) {
	out^ = {}
	out.n = n
	mask := (~u64(0)) if n == 64 else ((u64(1) << uint(n)) - 1)
	out.c0 = splitmix64(rng) & 1
	out.lin = splitmix64(rng) & mask
	if sparse {
		for _ in 0 ..< r_gen {
			i := int(rng_range(rng, u32(n)))
			j := int(rng_range(rng, u32(n)))
			for j == i { j = int(rng_range(rng, u32(n))) }
			out.B[i] |= u64(1) << uint(j)
			out.B[j] |= u64(1) << uint(i)
		}
	} else {
		for _ in 0 ..< r_gen {
			p := splitmix64(rng) & mask
			q := splitmix64(rng) & mask
			for i in 0 ..< n {
				if ((p >> uint(i)) & 1) != 0 { out.B[i] ~= q }
				if ((q >> uint(i)) & 1) != 0 { out.B[i] ~= p }
			}
		}
	}
	for i in 0 ..< n { out.B[i] &= ~(u64(1) << uint(i)) }
	compile_row_upper(out)
}

main :: proc() {
	out_dir := "C:/orraea-odin-target/pantheon/runs/alkahest-chrysopoeia-a002"
	_ = os.make_directory_all(out_dir)

	// Prepare 64K deterministic input batch for native timing
	N_BATCH :: 65536
	inputs := make([]u64, N_BATCH)
	defer delete(inputs)
	irng: u64 = 0xC41250E1A
	for i in 0 ..< N_BATCH { inputs[i] = splitmix64(&irng) }

	rng: u64 = 20261224
	coeff_fails := 0
	and_mm := 0
	pt_mm := 0
	total_laws := 0

	// CSV builder
	cb: strings.Builder
	strings.builder_init(&cb)
	defer strings.builder_destroy(&cb)
	strings.write_string(&cb, "n,regime,rank_B,and_r,anf_pairs,active_rows,scalar_ns,packed_ns,factored_ns,dispatch,oracle,winner_ns,speedup_vs_packed_x100\n")

	dims := [6]int{8, 12, 16, 24, 32, 64}
	regimes := [3]struct{ name: string, sparse: bool }{
		{"sparse_2p", true},
		{"low_rank_r3", false},
		{"high_rank", false},
	}

	dispatch_wins_or_ties := 0
	for n in dims {
		mask := (~u64(0)) if n == 64 else ((u64(1) << uint(n)) - 1)
		for reg in regimes {
			law := new(Quad_Law)
			r_gen := 2
			if reg.name == "low_rank_r3" { r_gen = 3 if n >= 8 else 2 }
			if reg.name == "high_rank"   { r_gen = n >> 1 }
			make_law(&rng, n, r_gen, reg.sparse, law)

			rk_b := gf2_rank64(law.B[:n], n)
			fc: Factored_Circuit
			ok_f := symplectic_factor(law, &fc)
			if !ok_f || (fc.r << 1) != rk_b { and_mm += 1 }
			if !certify_coeff_equiv(law, &fc) { coeff_fails += 1 }

			// Verify point equivalence on 256 inputs
			for k in 0 ..< 256 {
				x := inputs[k] & mask
				y1 := eval_scalar_anf(law, x)
				y2 := eval_packed_direct(law, x)
				y3 := eval_factored(&fc, x)
				if y1 != y2 || y1 != y3 { pt_mm += 1 }
			}
			total_laws += 1

			n_act := 0
			for i in 0 ..< n { if law.row_upper[i] != 0 { n_act += 1 } }

			// Time all 3 evaluators over 65,536 inputs (prevent dead-code elimination via XOR sink)
			sink: u64 = 0
			t0 := time.tick_now()
			for i in 0 ..< N_BATCH { sink ~= eval_scalar_anf(law, inputs[i] & mask) }
			ns_sc := time.duration_nanoseconds(time.tick_since(t0))

			t1 := time.tick_now()
			for i in 0 ..< N_BATCH { sink ~= eval_packed_direct(law, inputs[i] & mask) }
			ns_pk := time.duration_nanoseconds(time.tick_since(t1))

			t2 := time.tick_now()
			for i in 0 ..< N_BATCH { sink ~= eval_factored(&fc, inputs[i] & mask) }
			ns_fa := time.duration_nanoseconds(time.tick_since(t2))

			disp := rent_dispatch(law.n_pairs_u, n_act, fc.r)
			oracle := Dispatch_Choice.DIRECT_SCALAR
			win_ns := ns_sc
			if ns_pk < win_ns { win_ns = ns_pk; oracle = .PACKED_DIRECT_ROW }
			if ns_fa < win_ns { win_ns = ns_fa; oracle = .SYMPLECTIC_FACTORED }
			if disp == oracle { dispatch_wins_or_ties += 1 }

			// Fixed-point speedup ratio: packed / factored * 100
			ratio_x100 := (ns_pk * 100) / max(i64(1), ns_fa)
			fmt.sbprintf(&cb, "%d,%s,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d\n",
				n, reg.name, rk_b, fc.r, law.n_pairs_u, n_act, ns_sc, ns_pk, ns_fa, int(disp), int(oracle), win_ns, ratio_x100)
			if sink == 0xdeadbeef { fmt.println("never") }
			free(law)
		}
	}

	csv_p := fmt.tprintf("%s/NATIVE-BENCH.csv", out_dir)
	_ = os.write_entire_file(csv_p, transmute([]u8)strings.to_string(cb))
	fmt.printf("CHRYSOPOEIA_ODIN_OK laws=%d coeff_fail=%d and_mm=%d pt_mm=%d dispatch_exact=%d/%d\n",
		total_laws, coeff_fails, and_mm, pt_mm, dispatch_wins_or_ties, total_laws)
	if coeff_fails != 0 || and_mm != 0 || pt_mm != 0 { os.exit(1) }
}
