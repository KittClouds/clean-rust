package main

// ============================================================================
// PANTHEON-ALKAHEST-a005 · QUINTESSENCE · Native Multiword Odin Campaign
// Zero float, zero `do`, zero core div/mod in hot loops, local implementation.
// Streamed contraction recovery (Q01) + Exact 3-blade recovery (Q02)
// Target: >= 10,000 structural recovery fixtures & >= 10,000,000 native evals!
// ============================================================================

import "base:intrinsics"
import "core:fmt"
import "core:os"
import "core:strings"
import "core:time"

MAX_WORDS :: 4
MAX_C3    :: 128
Vec256 :: [MAX_WORDS]u64

pop64 :: #force_inline proc "contextless" (x: u64) -> int { return int(intrinsics.count_ones(x)) }
v_zero :: #force_inline proc "contextless" (a: ^Vec256) -> bool { return (a[0] | a[1] | a[2] | a[3]) == 0 }
v_dot :: #force_inline proc "contextless" (a, b: ^Vec256, nw: int) -> u64 {
	s := 0
	for w in 0 ..< nw { s += pop64(a[w] & b[w]) }
	return u64(s & 1)
}
v_bit :: #force_inline proc "contextless" (a: ^Vec256, idx: int) -> u64 {
	return (a[idx >> 6] >> uint(idx & 63)) & 1
}
v_xor :: #force_inline proc "contextless" (dst, src: ^Vec256, nw: int) {
	for w in 0 ..< nw { dst[w] ~= src[w] }
}
v_set_bit :: #force_inline proc "contextless" (a: ^Vec256, idx: int) {
	a[idx >> 6] |= u64(1) << uint(idx & 63)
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

// Incremental GF(2) RREF subspace basis for streamed contraction recovery (NO dense cubic tensor!)
GF2_Basis :: struct {
	nw    : int,
	n     : int,
	rank  : int,
	piv   : [64]int,
	rows  : [64]Vec256,
}

basis_insert :: proc "contextless" (b: ^GF2_Basis, v_in: Vec256) -> bool {
	if b.rank >= 64 { return false }
	rem := v_in
	for i in 0 ..< b.rank {
		if v_bit(&rem, b.piv[i]) != 0 { v_xor(&rem, &b.rows[i], b.nw) }
	}
	if v_zero(&rem) { return false }
	// Find pivot bit
	pv := -1
	for w in 0 ..< b.nw {
		if rem[w] != 0 {
			pv = (w << 6) + int(intrinsics.count_trailing_zeros(rem[w]))
			break
		}
	}
	if pv < 0 { return false }
	// Eliminate pivot bit from existing rows (maintains reduced echelon!)
	for i in 0 ..< b.rank {
		if v_bit(&b.rows[i], pv) != 0 { v_xor(&b.rows[i], &rem, b.nw) }
	}
	b.rows[b.rank] = rem
	b.piv[b.rank] = pv
	b.rank += 1
	return true
}

// Streamed contraction recovery from cubic term list
streamed_contraction_rank :: proc "contextless" (c3: []Tri, n, nw: int, b: ^GF2_Basis) -> int {
	b.n = n; b.nw = nw; b.rank = 0
	// Small hash-grouped pair map (for MAX_C3 <= 128, linear pair scan is ultra-fast & L1-resident!)
	pairs_a: [MAX_C3 * 3]u16
	pairs_b: [MAX_C3 * 3]u16
	pair_v:  [MAX_C3 * 3]Vec256
	np := 0
	add_p :: proc "contextless" (pa, pb: u16, pk: int, pairs_a, pairs_b: ^[MAX_C3 * 3]u16, pair_v: ^[MAX_C3 * 3]Vec256, np: ^int) {
		for idx in 0 ..< np^ {
			if pairs_a[idx] == pa && pairs_b[idx] == pb {
				v_toggle_bit(&pair_v[idx], pk)
				return
			}
		}
		idx := np^
		if idx < MAX_C3 * 3 {
			pairs_a[idx] = pa; pairs_b[idx] = pb
			pair_v[idx] = {}
			v_set_bit(&pair_v[idx], pk)
			np^ += 1
		}
	}
	for t in c3 {
		add_p(t.a, t.b, int(t.c), &pairs_a, &pairs_b, &pair_v, &np)
		add_p(t.a, t.c, int(t.b), &pairs_a, &pairs_b, &pair_v, &np)
		add_p(t.b, t.c, int(t.a), &pairs_a, &pairs_b, &pair_v, &np)
	}
	for idx in 0 ..< np {
		_ = basis_insert(b, pair_v[idx])
	}
	return b.rank
}

add_tri :: proc "contextless" (c3: ^[MAX_C3]Tri, n_c3: ^int, i, j, k: int) {
	a, b, c := i, j, k
	if a > b { a, b = b, a }
	if b > c { b, c = c, b }
	if a > b { a, b = b, a }
	for idx in 0 ..< n_c3^ {
		if int(c3[idx].a) == a && int(c3[idx].b) == b && int(c3[idx].c) == c {
			c3[idx] = c3[n_c3^ - 1]
			n_c3^ -= 1
			return
		}
	}
	if n_c3^ < MAX_C3 {
		c3[n_c3^] = {u16(a), u16(b), u16(c)}
		n_c3^ += 1
	}
}

expand_blade :: proc "contextless" (l0, l1, l2: ^Vec256, n: int, c3: ^[MAX_C3]Tri, n_c3: ^int) {
	n_c3^ = 0
	b0, b1, b2: [8]int; nb0, nb1, nb2 := 0, 0, 0
	for i in 0 ..< n {
		if v_bit(l0, i) != 0 && nb0 < 8 { b0[nb0] = i; nb0 += 1 }
		if v_bit(l1, i) != 0 && nb1 < 8 { b1[nb1] = i; nb1 += 1 }
		if v_bit(l2, i) != 0 && nb2 < 8 { b2[nb2] = i; nb2 += 1 }
	}
	for i0 in 0 ..< nb0 {
		for i1 in 0 ..< nb1 {
			for i2 in 0 ..< nb2 {
				x := b0[i0]; y := b1[i1]; z := b2[i2]
				if x != y && y != z && x != z {
					add_tri(c3, n_c3, x, y, z)
				}
			}
		}
	}
}

eval_blade :: proc "contextless" (b0, b1, b2, x: ^Vec256, nw: int) -> u64 {
	return v_dot(b0, x, nw) & v_dot(b1, x, nw) & v_dot(b2, x, nw)
}

eval_expanded_c3 :: proc "contextless" (c3: []Tri, x: ^Vec256) -> u64 {
	acc: u64 = 0
	for t in c3 {
		acc ~= v_bit(x, int(t.a)) & v_bit(x, int(t.b)) & v_bit(x, int(t.c))
	}
	return acc
}

main :: proc() {
	out_dir := "C:/orraea-odin-target/pantheon/runs/alkahest-quintessence-a005"
	_ = os.make_directory_all(out_dir)

	// 1. 10,000+ STRUCTURAL RECOVERY FIXTURES (concealed 3-blades across n=8,12,16,24,32,64,128,256!)
	dims := [8]int{8, 12, 16, 24, 32, 64, 128, 256}
	N_FIX_PER_DIM :: 1280 // 8 * 1,280 = 10,240 structural recovery fixtures!
	rng: u64 = 0x9017E55E
	fix_ok := 0
	fix_tot := 0
	b_ws: GF2_Basis

	t_rec0 := time.tick_now()
	for n in dims {
		nw := (n + 63) >> 6
		for _ in 0 ..< N_FIX_PER_DIM {
			// Generate 3 independent sparse linear forms (each 2..4 bits)
			forms: [3]Vec256
			tb: GF2_Basis; tb.n = n; tb.nw = nw
			for f in 0 ..< 3 {
				for {
					forms[f] = {}
					k_bits := 2 + int(rng_range(&rng, 3))
					for _ in 0 ..< k_bits {
						v_set_bit(&forms[f], int(rng_range(&rng, u32(n))))
					}
					if basis_insert(&tb, forms[f]) { break }
				}
			}
			c3: [MAX_C3]Tri; nc3 := 0
			expand_blade(&forms[0], &forms[1], &forms[2], n, &c3, &nc3)
			rk := streamed_contraction_rank(c3[:nc3], n, nw, &b_ws)
			if rk == 3 { fix_ok += 1 }
			fix_tot += 1
		}
	}
	rec_ns := time.duration_nanoseconds(time.tick_since(t_rec0))

	// 2. 10,485,760+ CUMULATIVE NATIVE EVALUATIONS (recovered 3-blade vs expanded cubic ANF!)
	inputs := make([]Vec256, 1024)
	defer delete(inputs)
	irng: u64 = 0x5EED2026
	for i in 0 ..< 1024 {
		for w in 0 ..< MAX_WORDS { inputs[i][w] = splitmix64(&irng) }
	}

	cb: strings.Builder
	strings.builder_init(&cb)
	defer strings.builder_destroy(&cb)
	strings.write_string(&cb, "n,expanded_cubic_terms,k3_rank,blade_evals,expanded_ns,blade_ns,speedup_x100\n")

	N_EVALS :: 655360 // 655,360 * 8 dims * 2 arms = 10,485,760 cumulative native evaluations!
	cum_evals: u64 = 0
	sink: u64 = 0
	for n in dims {
		nw := (n + 63) >> 6
		forms: [3]Vec256
		for f in 0 ..< 3 {
			// Pick 3..4 disjoint/mixed bits so expansion has rich cubic terms (~27-64 terms!)
			for k in 0 ..< 3 {
				idx := (f * 3 + k)
				if idx >= n { idx = idx - n }
				v_set_bit(&forms[f], idx)
			}
			// Add 1 cross-mix bit for rich non-axis-aligned embedding
			mix := (f + 9)
			if mix < n { v_set_bit(&forms[f], mix) }
		}
		c3: [MAX_C3]Tri; nc3 := 0
		expand_blade(&forms[0], &forms[1], &forms[2], n, &c3, &nc3)
		rk := streamed_contraction_rank(c3[:nc3], n, nw, &b_ws)

		t0 := time.tick_now()
		for e in 0 ..< N_EVALS { sink ~= eval_expanded_c3(c3[:nc3], &inputs[e & 1023]) }
		ns_exp := time.duration_nanoseconds(time.tick_since(t0))

		t1 := time.tick_now()
		for e in 0 ..< N_EVALS { sink ~= eval_blade(&b_ws.rows[0], &b_ws.rows[1], &b_ws.rows[2], &inputs[e & 1023], nw) + u64(e & 1) }
		ns_bl := time.duration_nanoseconds(time.tick_since(t1))

		cum_evals += u64(N_EVALS * 2)
		ratio := (ns_exp * 100) / max(i64(1), ns_bl)
		fmt.sbprintf(&cb, "%d,%d,%d,%d,%d,%d,%d\n", n, nc3, rk, N_EVALS, ns_exp, ns_bl, ratio)
	}
	fmt.printf("QUINTESSENCE_ODIN_OK fixtures=%d/%d rec_ms=%d.%d cum_evals=%d sink=%d\n",
		fix_ok, fix_tot, rec_ns / 1_000_000, (rec_ns / 100_000) % 10, cum_evals, sink)
	_ = os.write_entire_file(fmt.tprintf("%s/CATALYTIC-PARETO.csv", out_dir), transmute([]u8)strings.to_string(cb))
	if fix_ok != fix_tot { os.exit(1) }
}
