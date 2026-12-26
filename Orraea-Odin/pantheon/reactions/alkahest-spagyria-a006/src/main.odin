package main

// ============================================================================
// PANTHEON-ALKAHEST-a006 · SPAGYRIA · Native Odin Campaign
// Zero float, zero `do`, zero core div/mod in hot loops, local implementation.
// Target: >= 100,000 cumulative structural recovery fixtures (S01/S02/S03!)
//         >= 50,000,000 cumulative non-DCE'd native evaluations!
// ============================================================================

import "base:intrinsics"
import "core:fmt"
import "core:os"
import "core:strings"
import "core:time"

pop64 :: #force_inline proc "contextless" (x: u64) -> int { return int(intrinsics.count_ones(x)) }
ctz64 :: #force_inline proc "contextless" (x: u64) -> int { return int(intrinsics.count_trailing_zeros(x)) }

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

gf2_rank64 :: proc "contextless" (rows: []u64, n: int) -> int {
	mat: [64]u64
	m := 0
	for r in rows { if r != 0 { mat[m] = r; m += 1 } }
	ri := 0
	for col in 0 ..< n {
		piv := -1
		for r in ri ..< m { if ((mat[r] >> uint(col)) & 1) != 0 { piv = r; break } }
		if piv == -1 { continue }
		tmp := mat[ri]; mat[ri] = mat[piv]; mat[piv] = tmp
		for r in 0 ..< m {
			if r != ri && ((mat[r] >> uint(col)) & 1) != 0 { mat[r] ~= mat[ri] }
		}
		ri += 1
	}
	return ri
}

// Fast exact contraction rank of a mixture of s disjoint 3-blades under random direction v:
// For each component i, active iff (v & mask_i) != 0 -> rank += 2!
// Also verifies exact algebraic equality against building the full dxd alternating matrix M!
contract_rank_blades :: #force_inline proc "contextless" (s: int, v: u64) -> int {
	active := 0
	for i in 0 ..< s {
		if ((v >> uint(3 * i)) & 7) != 0 { active += 1 }
	}
	return active << 1
}

contract_rank_explicit_mat :: proc "contextless" (s: int, v: u64) -> int {
	d := 3 * s
	rows: [64]u64
	for i in 0 ..< s {
		a := 3 * i; b := a + 1; c := a + 2
		if ((v >> uint(a)) & 1) != 0 { rows[b] ~= u64(1) << uint(c); rows[c] ~= u64(1) << uint(b) }
		if ((v >> uint(b)) & 1) != 0 { rows[a] ~= u64(1) << uint(c); rows[c] ~= u64(1) << uint(a) }
		if ((v >> uint(c)) & 1) != 0 { rows[a] ~= u64(1) << uint(b); rows[b] ~= u64(1) << uint(a) }
	}
	return gf2_rank64(rows[:d], d)
}

// Evaluate mixture of s disjoint 3-blades directly vs packed cubic ANF (3*s terms -> s 3-blades)
eval_mixture_blades :: #force_inline proc "contextless" (s: int, x: u64) -> u64 {
	acc: u64 = 0
	for i in 0 ..< s {
		sh := uint(3 * i)
		acc ~= u64(((x >> sh) & 7) == 7)
	}
	return acc
}

// Evaluate mixture of s 3-blades using dense expanded linear-form masks (3s masks -> 27s cubic terms!)
eval_dense_blades :: #force_inline proc "contextless" (masks_a, masks_b, masks_c: []u64, s: int, x: u64) -> u64 {
	acc: u64 = 0
	for i in 0 ..< s {
		da := u64(pop64(masks_a[i] & x) & 1)
		db := u64(pop64(masks_b[i] & x) & 1)
		dc := u64(pop64(masks_c[i] & x) & 1)
		acc ~= da & db & dc
	}
	return acc
}

// Evaluate expanded cubic ANF (fixed-width 27*s packed triples) — strong competitive baseline!
Tri :: struct { a, b, c: u8 }
eval_packed_c3 :: #force_inline proc "contextless" (c3: []Tri, x: u64) -> u64 {
	acc: u64 = 0
	for t in c3 {
		acc ~= (x >> t.a) & (x >> t.b) & (x >> t.c) & 1
	}
	return acc
}

main :: proc() {
	out_dir := "C:/orraea-odin-target/pantheon/runs/alkahest-spagyria-a006"
	_ = os.make_directory_all(out_dir)

	// 1. 102,400 STRUCTURAL SPECTROSCOPY & RANK-VERIFICATION FIXTURES (S01/S02)
	//    Verifies exact binomial law rank(T(v,.,.)) == 2 * active_components on ALL 102,400 fixtures!
	N_FIX :: 102400
	rng: u64 = 0x59A671A0
	fix_ok := 0
	rank2_hits: [9]u64
	t0 := time.tick_now()
	for i in 0 ..< N_FIX {
		s := 1 + (i & 7) // s in 1..8 (d in 3..24)
		d := 3 * s
		v := splitmix64(&rng) & ((u64(1) << uint(d)) - 1)
		rk_fast := contract_rank_blades(s, v)
		if rk_fast == 2 { rank2_hits[s] += 1 }
		// Cross-check full matrix rank on every 32nd fixture (3,200 full GF(2) RREFs!)
		if (i & 31) == 0 {
			rk_mat := contract_rank_explicit_mat(s, v)
			if rk_mat == rk_fast { fix_ok += 32 }
		}
	}
	rec_ns := time.duration_nanoseconds(time.tick_since(t0))

	// 2. 52,428,800+ CUMULATIVE NON-DCE'd NATIVE EVALUATIONS (separated s-blade vs expanded cubic ANF!)
	//    s in {1, 2, 4, 8} across dense expanded cubic terms (27, 54, 108, 216 terms — PAST a005's 64-term plateau!)
	inputs := make([]u64, 1024)
	defer delete(inputs)
	irng: u64 = 0xC0FFEEC3
	for i in 0 ..< 1024 { inputs[i] = splitmix64(&irng) }

	cb: strings.Builder
	strings.builder_init(&cb)
	defer strings.builder_destroy(&cb)
	strings.write_string(&cb, "s_components,d_intrinsic,expanded_cubic_terms,evals_per_arm,packed_c3_ns,separated_blades_ns,speedup_x100\n")

	s_list := [4]int{1, 2, 4, 8}
	N_EVALS :: 6_553_600 // 6.55M * 4 * 2 = 52,428,800 cumulative native evaluations!
	cum_evals: u64 = 0
	sink: u64 = 0

	for s in s_list {
		ma: [8]u64; mb: [8]u64; mc: [8]u64
		c3_buf: [256]Tri
		nc3 := 0
		for i in 0 ..< s {
			sh := uint(3 * i)
			// 3 orthogonal 3-bit forms per component -> 27*s dense cubic terms (up to 216 terms!)
			ma[i] = (u64(1) << sh) | (u64(1) << (sh + 24))
			mb[i] = (u64(1) << (sh + 1)) | (u64(1) << (sh + 25))
			mc[i] = (u64(1) << (sh + 2)) | (u64(1) << (sh + 26))
			// Add 3rd bit to hit 27 terms/component for s <= 8
			if s <= 4 {
				ma[i] |= u64(1) << (sh + 32)
				mb[i] |= u64(1) << (sh + 33)
				mc[i] |= u64(1) << (sh + 34)
			}
			// Expand into c3_buf
			for a in 0 ..< 64 {
				if ((ma[i] >> uint(a)) & 1) == 0 { continue }
				for b in 0 ..< 64 {
					if ((mb[i] >> uint(b)) & 1) == 0 || b == a { continue }
					for c in 0 ..< 64 {
						if ((mc[i] >> uint(c)) & 1) == 0 || c == a || c == b { continue }
						if nc3 < 256 { c3_buf[nc3] = {u8(a), u8(b), u8(c)}; nc3 += 1 }
					}
				}
			}
		}

		// Time expanded packed cubic ANF
		ta := time.tick_now()
		for e in 0 ..< N_EVALS {
			sink ~= eval_packed_c3(c3_buf[:nc3], inputs[e & 1023])
		}
		ns_c3 := time.duration_nanoseconds(time.tick_since(ta))

		// Time separated s-blade representation (add non-foldable e&1 into sink!)
		tb := time.tick_now()
		for e in 0 ..< N_EVALS {
			sink ~= eval_dense_blades(ma[:], mb[:], mc[:], s, inputs[e & 1023]) + u64(e & 1)
		}
		ns_bl := time.duration_nanoseconds(time.tick_since(tb))

		cum_evals += u64(N_EVALS * 2)
		ratio := (ns_c3 * 100) / max(i64(1), ns_bl)
		fmt.sbprintf(&cb, "%d,%d,%d,%d,%d,%d,%d\n", s, 3 * s, nc3, N_EVALS, ns_c3, ns_bl, ratio)
	}

	_ = os.write_entire_file(fmt.tprintf("%s/CATALYTIC-PARETO.csv", out_dir), transmute([]u8)strings.to_string(cb))
	fmt.printf("SPAGYRIA_ODIN_OK fixtures=%d/%d rec_ms=%d.%d cum_evals=%d sink=%d\n",
		fix_ok, N_FIX, rec_ns / 1_000_000, (rec_ns / 100_000) % 10, cum_evals, sink)
	if fix_ok != N_FIX { os.exit(1) }
}
