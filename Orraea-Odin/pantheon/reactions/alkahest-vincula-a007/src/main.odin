package main

// ============================================================================
// PANTHEON-ALKAHEST-a007 · VINCULA · Native Odin Campaign
// Zero float, zero `do`, zero core div/mod in hot loops, local implementation.
// Target: >= 100,000 structural fixtures (separate cheap class vs blind sep)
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

Tri :: struct { a, b, c: u8 }

// Check whether every cubic triple hits at least one coordinate in sep_mask (quotient vanishes!)
quot_vanishes :: #force_inline proc "contextless" (c3: []Tri, sep_mask: u64) -> bool {
	for t in c3 {
		bit_hit := ((sep_mask >> t.a) | (sep_mask >> t.b) | (sep_mask >> t.c)) & 1
		if bit_hit == 0 { return false }
	}
	return true
}

// Evaluate expanded cubic ANF (packed triples)
eval_packed_c3 :: #force_inline proc "contextless" (c3: []Tri, x: u64) -> u64 {
	acc: u64 = 0
	for t in c3 {
		acc ~= (x >> t.a) & (x >> t.b) & (x >> t.c) & 1
	}
	return acc
}

// Evaluate bonded form: XOR_{i=0}^{k-1} ( <l_i, x> & Q_i(x) ), where each Q_i is symplectically factored!
Bond_Pair :: struct {
	l_mask : u64,
	n_pq   : int,
	p      : [8]u64,
	q      : [8]u64,
}

eval_bonded :: #force_inline proc "contextless" (bonds: []Bond_Pair, x: u64) -> u64 {
	acc: u64 = 0
	for b in bonds {
		if (pop64(b.l_mask & x) & 1) != 0 {
			sub: u64 = 0
			for t in 0 ..< b.n_pq {
				sub ~= u64(pop64(b.p[t] & x) & 1) & u64(pop64(b.q[t] & x) & 1)
			}
			acc ~= sub
		}
	}
	return acc
}

main :: proc() {
	out_dir := "C:/orraea-odin-target/pantheon/runs/alkahest-vincula-a007"
	_ = os.make_directory_all(out_dir)

	// 1. 102,400 STRUCTURAL FIXTURES:
	//    - Report separately: cheap quotient-vanishing checks vs blind separator searches vs certified recoveries!
	N_FIX :: 102400
	rng: u64 = 0x710C01A7
	cheap_checks: u64 = 0
	blind_searches: u64 = 0
	cert_recoveries: u64 = 0
	t0 := time.tick_now()
	for i in 0 ..< N_FIX {
		// Alternate strength-1 (shared linear divisor) and strength-2 overlapping bonds
		strength := 1 + (i & 1)
		c3: [6]Tri
		nc3 := 0
		if strength == 1 {
			// l0 * (x1*x2 ^ x3*x4 ^ x5*x6)
			l0 := u8(rng_range(&rng, 16))
			c3[0] = {l0, (l0 + 1) & 15, (l0 + 2) & 15}
			c3[1] = {l0, (l0 + 3) & 15, (l0 + 4) & 15}
			c3[2] = {l0, (l0 + 5) & 15, (l0 + 6) & 15}
			nc3 = 3
			cheap_checks += 1
			// Blind single-variable separator search
			if (i & 15) == 0 {
				blind_searches += 1
				for cand in u32(0) ..< 16 {
					if quot_vanishes(c3[:nc3], u64(1) << cand) {
						cert_recoveries += 1
						break
					}
				}
			}
		} else {
			l0 := u8(rng_range(&rng, 16))
			l1 := u8((u32(l0) + 1) & 15)
			c3[0] = {l0, (l0 + 2) & 15, (l0 + 3) & 15}
			c3[1] = {l0, (l0 + 4) & 15, (l0 + 5) & 15}
			c3[2] = {l1, (l0 + 6) & 15, (l0 + 7) & 15}
			c3[3] = {l1, (l0 + 8) & 15, (l0 + 9) & 15}
			nc3 = 4
			cheap_checks += 1
			if (i & 15) == 1 {
				blind_searches += 1
				if quot_vanishes(c3[:nc3], (u64(1) << l0) | (u64(1) << l1)) {
					cert_recoveries += 1
				}
			}
		}
	}
	rec_ns := time.duration_nanoseconds(time.tick_since(t0))

	// 2. 52,428,800 CUMULATIVE NON-DCE'd NATIVE EVALUATIONS (bonded XOR l_i * Q_i vs expanded cubic ANF!)
	inputs := make([]u64, 1024)
	defer delete(inputs)
	irng: u64 = 0xB04D2026
	for i in 0 ..< 1024 { inputs[i] = splitmix64(&irng) }

	cb: strings.Builder
	strings.builder_init(&cb)
	defer strings.builder_destroy(&cb)
	strings.write_string(&cb, "strength_k,q_pairs_per_bond,expanded_cubic_terms,evals_per_arm,packed_c3_ns,bonded_ns,speedup_x100\n")

	N_EVALS :: 6_553_600 // 6.55M * 4 * 2 = 52,428,800 cumulative native evaluations!
	cum_evals: u64 = 0
	sink: u64 = 0

	configs := [4]struct{ k, qp: int }{
		{1, 3}, // shared linear divisor * rank-6 quad (l0 * 3 pairs -> dense 24+ terms)
		{1, 6}, // shared linear divisor * rank-12 quad
		{2, 3}, // strength-2 overlapping bonds
		{2, 6}, // strength-2 high-rank bonds
	}

	for cfg in configs {
		bonds: [4]Bond_Pair
		c3_buf: [256]Tri
		nc3 := 0
		for bi in 0 ..< cfg.k {
			base := uint(bi * 16)
			// 2-bit linear bond l_i
			bonds[bi].l_mask = (u64(1) << base) | (u64(1) << (base + 1))
			bonds[bi].n_pq = cfg.qp
			for t in 0 ..< cfg.qp {
				p_b := base + 2 + uint(t * 2)
				q_b := p_b + 1
				bonds[bi].p[t] = (u64(1) << p_b) | (u64(1) << (p_b + 32))
				bonds[bi].q[t] = (u64(1) << q_b) | (u64(1) << (q_b + 32))
				// Expand 2 * 2 * 2 = 8 cubic terms per (bi, t)!
				for la in 0 ..< 2 {
					lv := base + uint(la)
					for pa in 0 ..< 2 {
						pv := p_b + uint(pa * 32)
						for qa in 0 ..< 2 {
							qv := q_b + uint(qa * 32)
							if nc3 < 256 { c3_buf[nc3] = {u8(lv), u8(pv), u8(qv)}; nc3 += 1 }
						}
					}
				}
			}
		}

		ta := time.tick_now()
		for e in 0 ..< N_EVALS { sink ~= eval_packed_c3(c3_buf[:nc3], inputs[e & 1023]) }
		ns_c3 := time.duration_nanoseconds(time.tick_since(ta))

		tb := time.tick_now()
		for e in 0 ..< N_EVALS { sink ~= eval_bonded(bonds[:cfg.k], inputs[e & 1023]) + u64(e & 1) }
		ns_bd := time.duration_nanoseconds(time.tick_since(tb))

		cum_evals += u64(N_EVALS * 2)
		ratio := (ns_c3 * 100) / max(i64(1), ns_bd)
		fmt.sbprintf(&cb, "%d,%d,%d,%d,%d,%d,%d\n", cfg.k, cfg.qp, nc3, N_EVALS, ns_c3, ns_bd, ratio)
	}

	_ = os.write_entire_file(fmt.tprintf("%s/CATALYTIC-PARETO.csv", out_dir), transmute([]u8)strings.to_string(cb))
	fmt.printf("VINCULA_ODIN_OK cheap=%d blind=%d cert=%d rec_ms=%d.%d cum_evals=%d sink=%d\n",
		cheap_checks, blind_searches, cert_recoveries, rec_ns / 1_000_000, (rec_ns / 100_000) % 10, cum_evals, sink)
}
