package main

// ============================================================================
// PRISM v2 — Beyond-Scope Observatory Extensions (Tag: Tempest)
// Strictly isolated from frozen a001 src/. Zero floats, zero `do`.
//
// Three Novel Extensions:
//   V2-1 · Full Charged-Lens vs Charged-Frame Phase Diagram (n = 6, 8, 12;
//          c_tog in 0..3, c_carry in 0..2, b in 1..n). Finds exact crossover
//          budget b*(n, c_tog, c_carry) and strict Lens-dominance zones!
//   V2-2 · Live n=8 (255 laws) A -> B -> C -> A Thermodynamic Atlas comparing:
//            (a) In-Place Composition (non-closure order explosion!)
//            (b) Unbounded Cold-H Involution Bank (c_tog = 1)
//            (c) Realistic Capacity-2 Cold-H LRU Bank (eviction tax!)
//   V2-3 · 3-State Horizon Audit (P4-ext): classifies 4,096 sampled 3-state
//          1b->1b Mealy machines into Tier 0 (Comb), Tier 1 (Definite FIR),
//          Tier 2 (2-state reducible), and Tier 3 (irreducible 3-state IIR,
//          connecting directly to Chronospindle W4B mod-3 cycle counter!).
// ============================================================================

import "core:fmt"
import "core:os"
import "core:strings"
import pr "../src"

fill_profile_n :: proc "contextless" (g: pr.PRISM_GF2_Mat, out_p: ^[256]u8) {
	inv, ok := pr.pr_gf2_inv(g)
	if !ok { return }
	git := pr.pr_gf2_transpose(inv)
	n_all := (1 << uint(g.n)) - 1
	out_p[0] = 0
	for a in 1..=n_all {
		out_p[a] = u8(pr.pr_pop16(pr.pr_gf2_apply_vec(git, u16(a))))
	}
}

tax_n :: proc "contextless" (p0, p1: ^[256]u8, n_all: int) -> int {
	mx := 0
	for a in 1..=n_all {
		d := int(p1[a]) - int(p0[a])
		if d > mx { mx = d }
	}
	return mx
}

stats_n :: proc "contextless" (p: ^[256]u8, n_all: int, half_n: int) -> (vh: int, tot: int) {
	for a in 1..=n_all {
		w := int(p[a])
		if w <= half_n { vh += 1 }
		tot += w
	}
	return vh, tot
}

// Check if a 3-state deterministic Mealy machine (nxt[q*2+x], out[q*2+x]) is:
//   0 = Combinational (0-state: output depends only on x_t on all reachable states)
//   1 = Finite-lag definite FIR (subset construction collapses {0,1,2} to singleton in <= 3 steps!)
//   2 = Non-FIR with <= 2 distinct behavioral states (reducible to 2-state Hinge)
//   3 = True irreducible 3-state IIR (like Chronospindle mod-3 cycle counter!)
classify_mealy3 :: proc "contextless" (nxt: [6]u8, out: [6]u8) -> int {
	// Reachable states from q0 = 0
	reach: u8 = 1
	for _ in 0..<3 {
		for q in 0..<3 {
			if ((reach >> uint(q)) & 1) == 0 { continue }
			reach |= u8(1) << uint(nxt[q * 2])
			reach |= u8(1) << uint(nxt[q * 2 + 1])
		}
	}
	// Pairwise state distinguishability (Moore minimization over reachable states!)
	dist: [3][3]bool
	for a in 0..<3 {
		for b in (a + 1)..<3 {
			if out[a * 2] != out[b * 2] || out[a * 2 + 1] != out[b * 2 + 1] {
				dist[a][b] = true; dist[b][a] = true
			}
		}
	}
	for _ in 0..<3 {
		for a in 0..<3 {
			for b in (a + 1)..<3 {
				if dist[a][b] { continue }
				for x in 0..<2 {
					na := int(nxt[a * 2 + x])
					nb := int(nxt[b * 2 + x])
					if dist[na][nb] {
						dist[a][b] = true; dist[b][a] = true
						break
					}
				}
			}
		}
	}
	// Count equivalence classes among reachable states
	n_min := 0
	rep_seen: [3]bool
	for a in 0..<3 {
		if ((reach >> uint(a)) & 1) == 0 { continue }
		if rep_seen[a] { continue }
		n_min += 1
		for b in a..<3 {
			if ((reach >> uint(b)) & 1) != 0 && !dist[a][b] {
				rep_seen[b] = true
			}
		}
	}
	if n_min <= 1 { return 0 } // Tier 0 combinational!

	// Check if ALL words of length 3 collapse the reachable set to a single equivalence class (definite FIR!)
	all_def := true
	for w in 0..<8 {
		class_mask: u8 = 0
		for q0 in 0..<3 {
			if ((reach >> uint(q0)) & 1) == 0 { continue }
			q := q0
			for p := 2; p >= 0; p -= 1 {
				x := (w >> uint(p)) & 1
				q = int(nxt[q * 2 + x])
			}
			// Find canonical rep of q
			rep := q
			for r in 0..<q {
				if ((reach >> uint(r)) & 1) != 0 && !dist[r][q] { rep = r; break }
			}
			class_mask |= u8(1) << uint(rep)
		}
		if pr.pr_pop16(u16(class_mask)) > 1 {
			all_def = false
			break
		}
	}
	if all_def { return 1 } // Tier 1 finite-lag definite FIR
	if n_min == 2 { return 2 } // Tier 2 (2-state Hinge)
	return 3 // Tier 3 (irreducible 3-state IIR!)
}

main :: proc() {
	out_dir := "C:\\code land\\clean-rust\\Orraea-Odin\\prism\\attempts\\v2"
	if len(os.args) > 2 && os.args[1] == "--out-dir" { out_dir = os.args[2] }
	_ = os.make_directory_all(out_dir)

	// -------------------------------------------------------------------------
	// V2-1 · Charged-Lens vs Charged-Frame Phase Diagram (n = 6, 8, 12)
	// -------------------------------------------------------------------------
	pb := strings.builder_make()
	defer strings.builder_destroy(&pb)
	fmt.sbprint(&pb, "dim_n,c_tog,c_carry,crossover_b,lens_strict_dom\n")
	ns := [3]int{6, 8, 12}
	strict_dom_cells := 0
	total_cells := 0
	for n in ns {
		for ct in 0..=3 {
			for cc in 0..=2 {
				total_cells += 1
				// Find smallest b where Charged Frame beats Lens (crossover_b = -1 if Lens dominates ALL b!)
				cross_b := -1
				for b in 1..=n {
					vl: i64 = 0
					vfc: i64 = 0
					for w in 1..=n {
						c0 := pr.pr_comb(n - 1, w) if w <= n - 1 else 0
						c1 := pr.pr_comb(n - 1, w - 1)
						cw := pr.pr_comb(n, w)
						if w <= b { vl += c0 }
						alt := ct + (n + 1 - w)
						lw := w if w < alt else alt
						if lw <= b { vl += c1 }
						lf := w if w < 1 + n - w else 1 + n - w
						if lf + cc <= b { vfc += cw }
					}
					if vfc > vl { cross_b = b; break }
				}
				sdom := (cross_b < 0)
				if sdom { strict_dom_cells += 1 }
				fmt.sbprintf(&pb, "%d,%d,%d,%d,%v\n", n, ct, cc, cross_b, sdom)
			}
		}
	}
	if os.write_entire_file(fmt.tprintf("%s\\PRISM-V2-PHASE-DIAGRAM.csv", out_dir), transmute([]u8)strings.to_string(pb)) != nil { os.exit(1) }

	// -------------------------------------------------------------------------
	// V2-2 · Live n=8 (255 laws) A -> B -> C -> A Thermodynamic Atlas
	//   Compare: (a) In-Place, (b) Unbounded Cold-H Bank, (c) LRU-2 Cold-H Bank!
	// -------------------------------------------------------------------------
	i8 := pr.pr_gf2_eye(8)
	ga := pr.pr_gf2_make_row_inv(0b11111111, 8)
	gb := pr.pr_gf2_make_row_inv(0b11111110, 8)
	gc := pr.pr_gf2_make_row_inv(0b00001111, 8)
	n_all := 255
	p0, pa, pb8, pc: [256]u8
	fill_profile_n(i8, &p0)
	fill_profile_n(ga, &pa)
	fill_profile_n(gb, &pb8)
	fill_profile_n(gc, &pc)
	seq_mats := [4]pr.PRISM_GF2_Mat{ga, gb, gc, ga}
	seq_profs := [4]^[256]u8{&pa, &pb8, &pc, &pa}

	ab := strings.builder_make()
	defer strings.builder_destroy(&ab)
	fmt.sbprint(&ab, "strategy,stage,regime,tax_cum,v4,total_cost,extra\n")

	cur_ip := i8
	ip_max_tax := 0
	for st in 0..<4 {
		cur_ip = pr.pr_gf2_mul(seq_mats[st], cur_ip)
		p_cur: [256]u8
		fill_profile_n(cur_ip, &p_cur)
		tc := tax_n(&p0, &p_cur, n_all)
		if tc > ip_max_tax { ip_max_tax = tc }
		v4, tot := stats_n(&p_cur, n_all, 4)
		ord := pr.pr_gf2_order(cur_ip, 64)
		fmt.sbprintf(&ab, "in_place,%d,%d,%d,%d,%d,%d\n", st + 1, st, tc, v4, tot, ord)
	}

	// Unbounded Cold-H Bank {I, ...seen}
	bank_seen: [5]^[256]u8
	bank_seen[0] = &p0
	n_bank := 1
	ch_max_tax := 0
	ch_final_v4 := 0
	for st in 0..<4 {
		// Add current regime if not already in bank
		dup := false
		for bi in 0..<n_bank {
			if bank_seen[bi] == seq_profs[st] { dup = true; break }
		}
		if !dup { bank_seen[n_bank] = seq_profs[st]; n_bank += 1 }
		p_cur: [256]u8
		for a in 1..=n_all {
			best := seq_profs[st][a]
			for bi in 0..<n_bank {
				cand := bank_seen[bi][a] + (0 if bank_seen[bi] == seq_profs[st] else 1)
				if cand < best { best = cand }
			}
			p_cur[a] = best
		}
		tc := tax_n(&p0, &p_cur, n_all)
		if tc > ch_max_tax { ch_max_tax = tc }
		v4, tot := stats_n(&p_cur, n_all, 4)
		ch_final_v4 = v4
		fmt.sbprintf(&ab, "cold_h_unbounded,%d,%d,%d,%d,%d,%d\n", st + 1, st, tc, v4, tot, n_bank)
	}

	// Capacity-2 Cold-H LRU Bank (holds {active, 1 most-recently-used})
	lru_prev: ^[256]u8 = &p0
	lru_evicts := 0
	lru_a_miss := 0
	for st in 0..<4 {
		cur_p := seq_profs[st]
		if st == 3 && lru_prev != &pa { lru_a_miss = 1 }
		p_cur: [256]u8
		for a in 1..=n_all {
			c_act := cur_p[a]
			c_sh  := lru_prev[a] + 1
			p_cur[a] = c_act if c_act < c_sh else c_sh
		}
		tc := tax_n(&p0, &p_cur, n_all)
		v4, tot := stats_n(&p_cur, n_all, 4)
		fmt.sbprintf(&ab, "cold_h_lru2,%d,%d,%d,%d,%d,%d\n", st + 1, st, tc, v4, tot, lru_evicts)
		if st > 0 && cur_p != lru_prev { lru_evicts += 1 }
		lru_prev = cur_p
	}
	if os.write_entire_file(fmt.tprintf("%s\\PRISM-V2-N8-ATLAS.csv", out_dir), transmute([]u8)strings.to_string(ab)) != nil { os.exit(1) }

	// -------------------------------------------------------------------------
	// V2-3 · 3-State Horizon Audit (P4-ext, 4,096 sampled 3-state Mealy machines)
	// -------------------------------------------------------------------------
	rng := pr.pr_rng_seed(60000)
	tiers: [4]int
	for _ in 0..<4096 {
		nxt: [6]u8
		out: [6]u8
		for i in 0..<6 {
			nxt[i] = u8(pr.pr_rng_u64(&rng) % 3)
			out[i] = u8(pr.pr_rng_u64(&rng) & 1)
		}
		tr := classify_mealy3(nxt, out)
		tiers[tr] += 1
	}
	// Verify Chronospindle W4B mod-3 cycle counter lands strictly in Tier 3!
	mod3_nxt := [6]u8{0, 1, 1, 2, 2, 0} // stay on x=0, advance (q+1)%3 on x=1
	mod3_out := [6]u8{0, 0, 0, 0, 1, 1} // emit 1 iff q == 2
	mod3_tier := classify_mealy3(mod3_nxt, mod3_out)

	jb := strings.builder_make()
	defer strings.builder_destroy(&jb)
	fmt.sbprintf(&jb, "{{\n  \"schema\": \"prism-v2-beyond-scope-v1\",\n  \"tag\": \"Tempest\",\n  \"phase_total_cells\": %d,\n  \"phase_strict_lens_dom_cells\": %d,\n  \"n8_ip_max_tax\": %d,\n  \"n8_ch_max_tax\": %d,\n  \"n8_ch_final_v4\": %d,\n  \"n8_lru2_evicts\": %d,\n  \"n8_lru2_return_a_miss\": %d,\n  \"p4ext_samples\": 4096,\n  \"p4ext_tiers\": [%d, %d, %d, %d],\n  \"p4ext_mod3_counter_tier\": %d\n}}\n",
		total_cells, strict_dom_cells, ip_max_tax, ch_max_tax, ch_final_v4, lru_evicts, lru_a_miss,
		tiers[0], tiers[1], tiers[2], tiers[3], mod3_tier)
	if os.write_entire_file(fmt.tprintf("%s\\PRISM-V2-RECEIPT.json", out_dir), transmute([]u8)strings.to_string(jb)) != nil { os.exit(1) }

	fmt.printf("PRISM_V2_DONE phase_dom=%d/%d n8_tax=%d->%d(ch_v4=%d/255,lru2_miss=%d) p4ext=[%d,%d,%d,%d] mod3_tier=%d\n",
		strict_dom_cells, total_cells, ip_max_tax, ch_max_tax, ch_final_v4, lru_a_miss,
		tiers[0], tiers[1], tiers[2], tiers[3], mod3_tier)
}
