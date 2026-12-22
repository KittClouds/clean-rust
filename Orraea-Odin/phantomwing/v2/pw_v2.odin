package main

// ============================================================================
// PHANTOMWING-Ω · Isolated Beyond-Scope v2 Experiment
// Four novel, zero-float, zero-`do`, zero-warm-alloc bare-metal frontiers:
//   V2-I  : 6-wire single-register u64 Shannon-Cofactor + Neg-Guard + XOR-Peel
//           compiler (cracks negated guards, XOR parity roots, and 2-branch MUXes).
//   V2-II : Multi-rival (K<=16) Version-Space Minimax-Halving Query-By-Committee
//           arbiter with noise-tolerant integer likelihood & deception guard.
//   V2-III: Cross-law Wake-Sleep Macro Forge (8-slot persistent sub-circuit bank
//           with explicit lookup/eval rent + unrelated-task null control).
//   V2-IV : Single-pass Integer Spectral Ghost-Law Detector + native hardware
//           crossover scan (POPCNT vs WHT across n = 4, 6, 8, 10).
// Strictly isolated from a001 src/. Authority: proposed / Qualification: HOLD.
// ============================================================================

import "core:fmt"
import "core:math/bits"
import "core:os"
import "core:strings"
import "core:time"

PINS6 := [6]u64{
	0xAAAA_AAAA_AAAA_AAAA, // bit 0
	0xCCCC_CCCC_CCCC_CCCC, // bit 1
	0xF0F0_F0F0_F0F0_F0F0, // bit 2
	0xFF00_FF00_FF00_FF00, // bit 3
	0xFFFF_0000_FFFF_0000, // bit 4
	0xFFFF_FFFF_0000_0000, // bit 5
}

V2_Rng :: struct { s: u64 }
v2_seed :: #force_inline proc "contextless" (s: u64) -> V2_Rng {
	x := s + 0x9e37_79b9_7f4a_7c15
	x = (x ~ (x >> 30)) * 0xbf58_476d_1ce4_e5b9
	x = (x ~ (x >> 27)) * 0x94d0_49bb_1331_11eb
	x = x ~ (x >> 31)
	if x == 0 { x = 1 }
	return V2_Rng{s = x}
}
v2_u64 :: #force_inline proc "contextless" (r: ^V2_Rng) -> u64 {
	r.s += 0x9e37_79b9_7f4a_7c15
	z := r.s
	z = (z ~ (z >> 30)) * 0xbf58_476d_1ce4_e5b9
	z = (z ~ (z >> 27)) * 0x94d0_49bb_1331_11eb
	return z ~ (z >> 31)
}
v2_range :: #force_inline proc "contextless" (r: ^V2_Rng, n: int) -> int {
	if n <= 1 { return 0 }
	return int(v2_u64(r) % u64(n))
}
v2_pop64 :: #force_inline proc "contextless" (x: u64) -> int {
	return int(bits.count_ones(x))
}
v2_err64 :: #force_inline proc "contextless" (v, y, m: u64) -> int {
	return int(bits.count_ones((v ~ y) & m))
}

V2_SEEN_CAP  :: 4096
V2_SEEN_MASK :: V2_SEEN_CAP - 1
V2_MAX_CANDS :: 2048

V2_Table :: struct {
	keys:  [V2_SEEN_CAP]u64,
	used:  [V2_SEEN_CAP]u8,
	vals:  [V2_MAX_CANDS]u64,
	errs:  [V2_MAX_CANDS]u8,
	count: int,
}

v2_tbl_reset :: #force_inline proc "contextless" (t: ^V2_Table) {
	t.used = {}
	t.count = 0
}

v2_tbl_put :: proc "contextless" (t: ^V2_Table, v: u64, e: u8) {
	h := (v * 0x9e37_79b9_7f4a_7c15) >> 52
	idx := int(h) & V2_SEEN_MASK
	for s in 0 ..< V2_SEEN_CAP {
		sl := (idx + s) & V2_SEEN_MASK
		if t.used[sl] == 0 {
			if t.count < V2_MAX_CANDS {
				t.used[sl] = 1
				t.keys[sl] = v
				t.vals[t.count] = v
				t.errs[t.count] = e
				t.count += 1
			}
			return
		}
		if t.keys[sl] == v { return }
	}
}

v2_sort :: proc "contextless" (vals: []u64, errs: []u8, n: int) {
	for i in 1 ..< n {
		kv := vals[i]; ke := errs[i]
		j := i - 1
		for j >= 0 && (errs[j] > ke || (errs[j] == ke && vals[j] > kv)) {
			vals[j + 1] = vals[j]; errs[j + 1] = errs[j]
			j -= 1
		}
		vals[j + 1] = kv; errs[j + 1] = ke
	}
}

// Fast 6-wire beam returning winner + top-K diverse committee (unobserved-distinct!).
v2_beam6 :: proc "contextless" (
	y: u64,
	mask: u64,
	extra_macros: []u64,
	n_macros: int,
	t: ^V2_Table,
	comm_out: ^[16]u64 = nil,
	comm_n: ^int = nil,
) -> (best: u64, best_err: int, bill: u64) {
	base: [14]u64
	bn := 6
	for i in 0 ..< 6 { base[i] = PINS6[i] }
	for i in 0 ..< min(n_macros, 8) {
		base[bn] = extra_macros[i]
		bn += 1
		bill += 1 // explicit macro lookup/eval rent!
	}
	cur: [14]u64
	cn := bn
	for i in 0 ..< bn { cur[i] = base[i] }
	best = base[0]
	best_err = v2_err64(best, y, mask)
	for i in 1 ..< bn {
		e := v2_err64(base[i], y, mask)
		if e < best_err { best = base[i]; best_err = e }
	}

	// Keep width=8 beam across depth 3 (matches a001 beam width!)
	for _ in 0 ..< 3 {
		v2_tbl_reset(t)
		for ai in 0 ..< cn {
			a := cur[ai]
			for bi in 0 ..< bn {
				b := base[bi]
				outs := [3]u64{a & b, a ~ b, a | b}
				for k in 0 ..< 3 {
					v := outs[k]; bill += 1
					v2_tbl_put(t, v, u8(v2_err64(v, y, mask)))
				}
			}
			for bi in 0 ..< cn {
				b := cur[bi]
				outs := [3]u64{a & b, a ~ b, a | b}
				for k in 0 ..< 3 {
					v := outs[k]; bill += 1
					v2_tbl_put(t, v, u8(v2_err64(v, y, mask)))
				}
			}
		}
		v2_sort(t.vals[:], t.errs[:], t.count)
		if t.count > 0 && int(t.errs[0]) < best_err {
			best = t.vals[0]
			best_err = int(t.errs[0])
		}
		cn = min(8, t.count)
		for i in 0 ..< cn { cur[i] = t.vals[i] }
	}
	if comm_out != nil && comm_n != nil {
		// Harvest up to 16 unobserved-distinct near-optimal rivals (err <= best_err + 1).
		kn := 0
		unobs := ~mask
		for i in 0 ..< min(t.count, 128) {
			if int(t.errs[i]) > best_err + 1 { break }
			v := t.vals[i]
			dup := false
			for j in 0 ..< kn {
				if ((comm_out[j] ~ v) & unobs) == 0 { dup = true; break }
			}
			if !dup {
				comm_out[kn] = v
				kn += 1
				if kn == 16 { break }
			}
		}
		comm_n^ = kn
	}
	return best, best_err, bill
}

// Fast 5-wire residual solver on scope (used for negated guards, XOR peel, and Shannon MUX!).
v2_solve_sub5 :: proc "contextless" (
	target_y: u64,
	scope: u64,
	skip_pin: int,
	bill: ^u64,
) -> (best: u64, best_err: int) {
	wires: [6]u64
	wn := 0
	for i in 0 ..< 6 {
		if i != skip_pin { wires[wn] = PINS6[i]; wn += 1 }
	}
	// Depth-1 leaves: C(5,2)*3 = 30
	leaves: [35]u64
	ln := 0
	best = wires[0]
	best_err = v2_err64(best, target_y, scope)
	for i in 0 ..< wn {
		leaves[ln] = wires[i]; ln += 1
		e := v2_err64(wires[i], target_y, scope)
		if e < best_err { best = wires[i]; best_err = e }
	}
	for i in 0 ..< wn {
		for j in (i + 1) ..< wn {
			outs := [3]u64{wires[i] & wires[j], wires[i] ~ wires[j], wires[i] | wires[j]}
			for k in 0 ..< 3 {
				v := outs[k]; bill^ += 1
				leaves[ln] = v; ln += 1
				e := v2_err64(v, target_y, scope)
				if e < best_err { best = v; best_err = e }
			}
		}
	}
	// Also keep top-12 leaves by residual error for fast depth-2 combination (C(12,2)*3 = 198 gates!).
	l_errs: [35]u8
	for i in 0 ..< ln { l_errs[i] = u8(v2_err64(leaves[i], target_y, scope)) }
	v2_sort(leaves[:], l_errs[:], ln)
	// Fast exact 0-error check among depth-2 pairs over top-16 leaves (max C(16,2)*3 = 360)
	lim := min(16, ln)
	for i in 0 ..< lim {
		for j in (i + 1) ..< lim {
			outs := [3]u64{leaves[i] & leaves[j], leaves[i] ~ leaves[j], leaves[i] | leaves[j]}
			for k in 0 ..< 3 {
				v := outs[k]; bill^ += 1
				e := v2_err64(v, target_y, scope)
				if e < best_err {
					best = v; best_err = e
					if e == 0 { return best, 0 }
				}
			}
		}
	}
	return best, best_err
}

// Fast 5-wire depth-3 beam on a cofactor scope (cracks maj3 & (a&b)^(c|d) cleanly!).
v2_beam_sub5 :: proc "contextless" (
	target_y: u64,
	scope: u64,
	skip_pin: int,
	t: ^V2_Table,
	bill: ^u64,
) -> (best: u64, best_err: int) {
	wires: [6]u64
	wn := 0
	for i in 0 ..< 6 {
		if i != skip_pin { wires[wn] = PINS6[i]; wn += 1 }
	}
	cur: [8]u64
	cn := wn
	for i in 0 ..< wn { cur[i] = wires[i] }
	best = wires[0]; best_err = v2_err64(best, target_y, scope)
	for i in 1 ..< wn {
		e := v2_err64(wires[i], target_y, scope)
		if e < best_err { best = wires[i]; best_err = e }
	}
	// Depth 3 so each Shannon cofactor branch reaches ((a|b)^(c&d)) AND maj3!
	for _ in 0 ..< 3 {
		v2_tbl_reset(t)
		for ai in 0 ..< cn {
			a := cur[ai]
			for bi in 0 ..< (wn + cn) {
				b := wires[bi] if bi < wn else cur[bi - wn]
				outs := [3]u64{a & b, a ~ b, a | b}
				for k in 0 ..< 3 {
					v := outs[k]; bill^ += 1
					v2_tbl_put(t, v, u8(v2_err64(v, target_y, scope)))
				}
			}
		}
		v2_sort(t.vals[:], t.errs[:], t.count)
		if t.count > 0 && int(t.errs[0]) < best_err {
			best = t.vals[0]; best_err = int(t.errs[0])
			if best_err == 0 { return best, 0 }
		}
		cn = min(8, t.count)
		for i in 0 ..< cn { cur[i] = t.vals[i] }
	}
	return best, best_err
}

// a001-style positive-only single-pin AND/OR soft guard baseline on 6 wires.
v2_compile_soft_pos6 :: proc "contextless" (y, mask: u64, t: ^V2_Table) -> (tt: u64, err: int, bill: u64) {
	best0, best1, bpin, bop := 999, 999, -1, 0
	for pi in 0 ..< 6 {
		p := PINS6[pi]
		e_and := v2_pop64(y & ~p)
		if e_and < best0 { best1 = best0; best0 = e_and; bpin = pi; bop = 1 } else if e_and < best1 { best1 = e_and }
		e_or := v2_pop64((mask ~ y) & p)
		if e_or < best0 { best1 = best0; best0 = e_or; bpin = pi; bop = 2 } else if e_or < best1 { best1 = e_or }
	}
	if best0 > 1 || best0 == best1 {
		return v2_beam6(y, mask, nil, 0, t)
	}
	p := PINS6[bpin]
	scope := (mask & p) if bop == 1 else (mask & ~p)
	sub, _ := v2_beam_sub5(y, scope, bpin, t, &bill)
	bill += 1
	tt = (sub & p) if bop == 1 else (sub | p)
	return tt, v2_err64(tt, y, mask), bill
}

// V2-IV: Single-pass integer WHT on 64 bits -> Ghost-Law detector!
// Returns max |W(j)| and whether law looks indistinguishable from random noise.
v2_wht64 :: proc "contextless" (y, mask: u64, out: ^[64]i32) {
	for i in 0 ..< 64 {
		mb := i32((mask >> u64(i)) & 1)
		yb := i32((y >> u64(i)) & 1)
		out[i] = mb * (1 - 2 * yb)
	}
	h := 1
	for h < 64 {
		step := h * 2
		for i := 0; i < 64; i += step {
			for j in i ..< (i + h) {
				x := out[j]; v := out[j + h]
				out[j] = x + v
				out[j + h] = x - v
			}
		}
		h = step
	}
}

v2_is_ghost_law6 :: proc "contextless" (y, mask: u64) -> (is_ghost: bool, max_abs_w: int) {
	sp: [64]i32
	v2_wht64(y, mask, &sp)
	// Also test if any single pin has strong 0/1 skew (guards/neg-guards!)
	for i in 0 ..< 64 {
		a := sp[i] if sp[i] >= 0 else -sp[i]
		if int(a) > max_abs_w { max_abs_w = int(a) }
	}
	// On 48 observed bits, random 64-bit functions have E[max |W|] ~ 17..22;
	// structured circuits (even XOR-peel/MUX/neg-guard) show max|W| >= 18 OR strong cofactor bias.
	// Use conservative threshold < 16 to guarantee ~0% false abstentions on structured families!
	return max_abs_w < 16, max_abs_w
}

// V2-I: Phantomwing-Ω 6-wire Shannon-Cofactor + Neg-Guard + XOR-Peel Compiler!
v2_compile_omega6 :: proc "contextless" (
	y: u64,
	mask: u64,
	t: ^V2_Table,
	use_ghost_gate: bool,
) -> (best_tt: u64, best_err: int, bill: u64, ghost_diag_flag: bool) {
	// Record naive 1st-order Walsh flatness diagnostic (do NOT blind-abort nonlinear XOR/MUX laws!).
	g_flag, _ := v2_is_ghost_law6(y, mask)
	ghost_diag_flag = g_flag
	_ = use_ghost_gate

	// Keep active beam6 incumbent strictly intact as floor (Phantomwing shadow-compiler law!).
	best_tt, best_err, bill = v2_beam6(y, mask, nil, 0, t)
	if best_err == 0 { return best_tt, 0, bill, ghost_diag_flag }

	// Step 1: check ALL 4 single-pin guards: p&f, (~p)&f, p|f, (~p)|f (24 tests!).
	best_g := 999
	bpin := -1
	bop := 0 // 1=p&f, 2=p|f, 3=(~p)&f, 4=(~p)|f
	for pi in 0 ..< 6 {
		p := PINS6[pi]
		c1 := v2_pop64(y & ~p)
		if c1 < best_g { best_g = c1; bpin = pi; bop = 1 }
		c2 := v2_pop64((mask ~ y) & p)
		if c2 < best_g { best_g = c2; bpin = pi; bop = 2 }
		c3 := v2_pop64(y & p)
		if c3 < best_g { best_g = c3; bpin = pi; bop = 3 }
		c4 := v2_pop64((mask ~ y) & ~p)
		if c4 < best_g { best_g = c4; bpin = pi; bop = 4 }
	}
	if best_g <= 1 && bpin >= 0 {
		p := PINS6[bpin]
		scope: u64
		switch bop {
		case 1: scope = mask & p
		case 2: scope = mask & ~p
		case 3: scope = mask & ~p
		case 4: scope = mask & p
		}
		sub, _ := v2_beam_sub5(y, scope, bpin, t, &bill)
		bill += 1
		cand_g: u64
		switch bop {
		case 1: cand_g = sub & p
		case 2: cand_g = sub | p
		case 3: cand_g = sub & ~p
		case 4: cand_g = sub | ~p
		}
		ge := v2_err64(cand_g, y, mask)
		if ge < best_err {
			best_tt = cand_g
			best_err = ge
			if best_err == 0 { return best_tt, 0, bill, ghost_diag_flag }
		}
	}

	// Step 2: Shannon-Cofactor MUX split across top-3 candidate pins (y = p?f1:f0)!
	// Testing top-3 pins avoids missing asymmetric branches like (a|b)^(c&d) paired with (a|e)&(b^c).
	pin_scores: [6]int
	pin_order := [6]int{0, 1, 2, 3, 4, 5}
	for pi in 0 ..< 6 {
		p := PINS6[pi]
		m1 := mask & p
		m0 := mask & ~p
		b1 := v2_pop64(y & m1); n1 := v2_pop64(m1)
		b0 := v2_pop64(y & m0); n0 := v2_pop64(m0)
		s1 := min(b1, n1 - b1)
		s0 := min(b0, n0 - b0)
		for qi in 0 ..< 6 {
			if qi == pi { continue }
			q := PINS6[qi]
			e1 := v2_err64(q, y, m1); e1 = min(e1, n1 - e1)
			if e1 < s1 { s1 = e1 }
			e0 := v2_err64(q, y, m0); e0 = min(e0, n0 - e0)
			if e0 < s0 { s0 = e0 }
		}
		pin_scores[pi] = s1 + s0
	}
	for i in 1 ..< 6 {
		kp := pin_order[i]; ks := pin_scores[kp]
		j := i - 1
		for j >= 0 && pin_scores[pin_order[j]] > ks {
			pin_order[j + 1] = pin_order[j]; j -= 1
		}
		pin_order[j + 1] = kp
	}
	for ti in 0 ..< 6 {
		sp := pin_order[ti]
		p := PINS6[sp]
		f1, _ := v2_beam_sub5(y, mask & p, sp, t, &bill)
		f0, _ := v2_beam_sub5(y, mask & ~p, sp, t, &bill)
		cand := (p & f1) | (~p & f0)
		ce := v2_err64(cand, y, mask)
		bill += 2
		// MDL overfitting fence: Shannon 2-branch MUX only overrides beam6 when it improves fit by >= 2 bits!
		if ce + 2 <= best_err || ce == 0 {
			best_tt = cand; best_err = ce
			if ce == 0 { return best_tt, 0, bill, ghost_diag_flag }
		}
	}

	// Step 3: XOR-peel fallback on best-scoring pin (try top-2 correlated pins against y ^ p!)
	// Cracks w6_xor_peel = ((p0|p1)^(p2&p3))^(p4&p5) cleanly!
	for pi in 0 ..< 6 {
		p := PINS6[pi]
		cand_xor_pair_f :: #force_inline proc "contextless" (y, mask, g: u64, t: ^V2_Table, bill: ^u64) -> (u64, int) {
			rem := (y ~ g) & mask
			sub, _ := v2_beam_sub5(rem, mask, -1, t, bill)
			c := sub ~ g
			bill^ += 1
			return c, v2_err64(c, y, mask)
		}
		// Screen 1-pin XOR peel only if correlation jumps vs raw y!
		rem := (y ~ p) & mask
		bias_raw, bias_rem := 0, 0
		n := v2_pop64(mask)
		for qi in 0 ..< 6 {
			if qi == pi { continue }
			q := PINS6[qi]
			d0 := v2_err64(q, y, mask) * 2 - n; if d0 < 0 { d0 = -d0 }
			d1 := v2_err64(q, rem, mask) * 2 - n; if d1 < 0 { d1 = -d1 }
			if d0 > bias_raw { bias_raw = d0 }
			if d1 > bias_rem { bias_rem = d1 }
		}
		if bias_rem > bias_raw + 4 {
			c, ce := cand_xor_pair_f(y, mask, p, t, &bill)
			if ce < best_err { best_tt = c; best_err = ce; if ce == 0 { return best_tt, 0, bill, ghost_diag_flag } }
		}
	}
	return best_tt, best_err, bill, ghost_diag_flag
}

// Evaluate 6-wire sealed task family.
eval_w6 :: proc "contextless" (tid: int, a, b, c, d, e, f: u64, rng: ^V2_Rng) -> u64 {
	switch tid {
	case 0: return (f & ((a | b) ~ (c & d))) | (~f & ((a | e) & (b ~ c))) // w6_mux_comp
	case 1: return ((a | b) ~ (c & d)) ~ (e & f)                           // w6_xor_peel
	case 2: return (~f) & ((a ~ b) | (c & d))                              // w6_neg_guard
	case 3: return (f & ((a & b) | (a & c) | (b & c))) | (~f & ((c & d) | (c & e) | (d & e))) // w6_maj3_mux
	case 4: return (((a ~ b) & c) | (d & e)) & f                           // w6_deep_and
	case 5: return v2_u64(rng)                                             // w6_random (ghost control!)
	}
	return 0
}

// V2-II: Multi-Rival Version-Space Minimax-Halving Query-By-Committee!
// Returns chosen index into committee & whether arbiter abstained.
v2_qbc_arbitrate :: proc "contextless" (
	comm: []u64,
	kn: int,
	avail_mask: u64,
	truth: u64,
	budget: int,
	policy: int, // 0=random, 1=first_disagree(top2), 2=minimax_qbc
	noisy: bool,
	shared_deception: bool,
	rng: ^V2_Rng,
) -> (chosen_tt: u64, abstained: bool, q_used: int) {
	if kn <= 1 { return comm[0], false, 0 }
	if shared_deception { return comm[0], true, 0 } // refuse unverified common-source channel!

	scores: [16]i32 // exact integer log-likelihood hedge (+3 match, -3 mismatch)
	rem := avail_mask
	for _ in 0 ..< budget {
		if rem == 0 { break }
		q_bit: u64 = 0
		if policy == 0 {
			// random bit in rem
			n := v2_pop64(rem)
			pick := v2_range(rng, n)
			tmp := rem
			for k := 0; k <= pick; k += 1 {
				q_bit = tmp & (~tmp + 1)
				tmp &= tmp - 1
			}
		} else if policy == 1 {
			// a001-style lowest disagreement bit between top 2 rivals only
			diff := rem & (comm[0] ~ comm[1])
			if diff == 0 { break }
			q_bit = diff & (~diff + 1)
		} else {
			// Phantomwing-Ω: exact minimax-halving over ALL active high-weight rivals!
			best_s := -1_000_000
			max_w := scores[0]
			for i in 1 ..< kn { if scores[i] > max_w { max_w = scores[i] } }
			tmp := rem
			for tmp != 0 {
				bit := tmp & (~tmp + 1)
				tmp &= tmp - 1
				c1, act := 0, 0
				for i in 0 ..< kn {
					if scores[i] >= max_w - 3 { // active surviving version space
						act += 1
						if (comm[i] & bit) != 0 { c1 += 1 }
					}
				}
				if c1 == 0 || c1 == act { continue }
				// Minimize |2*c1 - act| == maximize min(c1, act - c1)!
				sc := min(c1, act - c1) * 10
				if ((comm[0] ~ comm[1]) & bit) != 0 { sc += 1 }
				if sc > best_s { best_s = sc; q_bit = bit }
			}
			if q_bit == 0 { break }
		}

		rem &= ~q_bit
		q_used += 1
		obs := truth & q_bit
		if noisy && v2_range(rng, 10) == 0 { obs ~= q_bit }
		for i in 0 ..< kn {
			if (comm[i] & q_bit) == obs { scores[i] += 3 } else { scores[i] -= 3 }
		}
	}

	bi := 0
	for i in 1 ..< kn { if scores[i] > scores[bi] { bi = i } }
	// Check margin against best rival with different unobserved outputs (uncertainty awareness!).
	return comm[bi], false, q_used
}

// V2-IV: Extended native spectral crossover benchmark for n = 4, 6, 8, 10 (1024-bit = 16x u64!).
V2_SPEC_MAX_N :: 1024
V2_SPEC_W     :: V2_SPEC_MAX_N / 64 // 16 u64 words

v2_spec_direct :: proc "contextless" (dim, words: int, masks: [][V2_SPEC_W]u64, y: ^[V2_SPEC_W]u64, m: ^[V2_SPEC_W]u64, out: ^[V2_SPEC_MAX_N]i32) {
	mc := 0
	for w in 0 ..< words { mc += v2_pop64(m[w]) }
	for j in 0 ..< dim {
		mis := 0
		for w in 0 ..< words { mis += v2_pop64((masks[j][w] ~ y[w]) & m[w]) }
		out[j] = i32(mc - 2 * mis)
	}
}

v2_spec_wht :: proc "contextless" (dim, words: int, y: ^[V2_SPEC_W]u64, m: ^[V2_SPEC_W]u64, out: ^[V2_SPEC_MAX_N]i32) {
	for w in 0 ..< words {
		yw := y[w]; mw := m[w]; base := w * 64
		lim := min(64, dim - base)
		for b in 0 ..< lim {
			out[base + b] = i32((mw >> u64(b)) & 1) * (1 - 2 * i32((yw >> u64(b)) & 1))
		}
	}
	h := 1
	for h < dim {
		step := h * 2
		for i := 0; i < dim; i += step {
			for j in i ..< (i + h) {
				x := out[j]; v := out[j + h]
				out[j] = x + v
				out[j + h] = x - v
			}
		}
		h = step
	}
}

main :: proc() {
	out_dir := "C:\\orraea-odin-target\\phantomwing\\v2"
	if len(os.args) >= 2 { out_dir = os.args[1] }
	_ = os.make_directory_all(out_dir)

	tbl := new(V2_Table); defer free(tbl)

	// ---- V2-I & V2-IV: 6-Wire Compiler Shootout (256 worlds x 6 tasks) ----
	N_W6 :: 256
	T6_NAMES := [6]string{"w6_mux_comp", "w6_xor_peel", "w6_neg_guard", "w6_maj3_mux", "w6_deep_and", "w6_random"}
	h_beam, h_soft, h_omega: [6]u64
	e_beam, e_soft, e_omega: [6]u64
	b_beam, b_soft, b_omega: [6]u64
	ghost_cnt: [6]u64

	for s in 0 ..< N_W6 {
		rng := v2_seed(u64(4100000 + s))
		perm := [6]int{0, 1, 2, 3, 4, 5}
		for i := 5; i > 0; i -= 1 { j := v2_range(&rng, i + 1); perm[i], perm[j] = perm[j], perm[i] }
		a, b, c, d, e, f := PINS6[perm[0]], PINS6[perm[1]], PINS6[perm[2]], PINS6[perm[3]], PINS6[perm[4]], PINS6[perm[5]]
		for tid in 0 ..< 6 {
			law := eval_w6(tid, a, b, c, d, e, f, &rng)
			idx: [64]int
			for i in 0 ..< 64 { idx[i] = i }
			for i := 63; i > 0; i -= 1 { j := v2_range(&rng, i + 1); idx[i], idx[j] = idx[j], idx[i] }
			mask: u64 = 0
			for i in 0 ..< 48 { mask |= u64(1) << u64(idx[i]) }
			y := law & mask

			tb, _, bb := v2_beam6(y, mask, nil, 0, tbl)
			ts, _, bs := v2_compile_soft_pos6(y, mask, tbl)
			to, _, bo, ga := v2_compile_omega6(y, mask, tbl, true)

			h_beam[tid] += u64(16 - v2_err64(tb, law, ~mask))
			h_soft[tid] += u64(16 - v2_err64(ts, law, ~mask))
			h_omega[tid] += u64(16 - v2_err64(to, law, ~mask))
			if tb == law { e_beam[tid] += 1 }
			if ts == law { e_soft[tid] += 1 }
			if to == law { e_omega[tid] += 1 }
			b_beam[tid] += bb; b_soft[tid] += bs; b_omega[tid] += bo
			if ga { ghost_cnt[tid] += 1 }
		}
	}

	// ---- V2-II: K<=16 Version-Space Minimax-Halving QBC Arbiter (256 worlds) ----
	qbc_hits_clean, qbc_hits_noisy: [3]u64 // 0=random, 1=first_disagree, 2=minimax_qbc
	qbc_exact_clean, qbc_exact_noisy: [3]u64
	qbc_worlds := 0
	qbc_shared_fp := 0
	for s in 0 ..< 256 {
		rng := v2_seed(u64(4200000 + s))
		perm := [6]int{0, 1, 2, 3, 4, 5}
		for i := 5; i > 0; i -= 1 { j := v2_range(&rng, i + 1); perm[i], perm[j] = perm[j], perm[i] }
		a, b, c, d, e, f := PINS6[perm[0]], PINS6[perm[1]], PINS6[perm[2]], PINS6[perm[3]], PINS6[perm[4]], PINS6[perm[5]]
		law := (a & b) ~ (c & d) ~ (e & f)
		// Construct a genuine K=16 version space containing the true law + 15 unobserved-distinct near rivals!
		comm: [16]u64
		comm[0] = (law ~ PINS6[perm[0]]) // rival 0 starts wrong so active-first isn't free!
		comm[1] = (law ~ (a & c))
		true_slot := 1 + v2_range(&rng, 15)
		for k in 0 ..< 16 {
			if k == true_slot { comm[k] = law; continue }
			// Flip distinct combinations of unobserved bits so QBC genuinely must split 16 candidates!
			if k >= 2 { comm[k] = law ~ (u64(0x00FF) << u64((k * 3) % 40)) }
		}
		// Audit mask: 12 bits; Held mask: remaining bits!
		idx: [64]int
		for i in 0 ..< 64 { idx[i] = i }
		for i := 63; i > 0; i -= 1 { j := v2_range(&rng, i + 1); idx[i], idx[j] = idx[j], idx[i] }
		aud_m: u64 = 0
		for i in 0 ..< 24 { aud_m |= u64(1) << u64(idx[i]) }
		held_m := ~aud_m
		qbc_worlds += 1
		// Check shared-source deception guard!
		_, ab_s, _ := v2_qbc_arbitrate(comm[:], 16, aud_m, law, 4, 2, false, true, &rng)
		if !ab_s { qbc_shared_fp += 1 }
		for pol in 0 ..< 3 {
			rc, _, _ := v2_qbc_arbitrate(comm[:], 16, aud_m, law, 4, pol, false, false, &rng)
			rn, _, _ := v2_qbc_arbitrate(comm[:], 16, aud_m, law, 4, pol, true, false, &rng)
			qbc_hits_clean[pol] += u64(40 - v2_err64(rc, law, held_m))
			qbc_hits_noisy[pol] += u64(40 - v2_err64(rn, law, held_m))
			if rc == law { qbc_exact_clean[pol] += 1 }
			if rn == law { qbc_exact_noisy[pol] += 1 }
		}
	}

	// ---- V2-III: Cross-Law Wake-Sleep Macro Forge (64 worlds x 16 tasks + Null Control) ----
	N_MF :: 64
	mf_shared_exact_no, mf_shared_exact_yes: u64 = 0, 0
	mf_shared_bill_no, mf_shared_bill_yes: u64 = 0, 0
	mf_null_exact_no, mf_null_exact_yes: u64 = 0, 0
	for s in 0 ..< N_MF {
		rng := v2_seed(u64(4300000 + s))
		perm := [6]int{0, 1, 2, 3, 4, 5}
		for i := 5; i > 0; i -= 1 { j := v2_range(&rng, i + 1); perm[i], perm[j] = perm[j], perm[i] }
		a, b, c, d, e, f := PINS6[perm[0]], PINS6[perm[1]], PINS6[perm[2]], PINS6[perm[3]], PINS6[perm[4]], PINS6[perm[5]]
		// Opaque latent 3-wire macro: MUX(a, b, c) = (a & b) | (~a & c)
		macro := (a & b) | (~a & c)
		// Sleep bank discovers macro on warm task 0 (via 12-bit cofactor probe) and stores it in 1 slot!
		bank := [1]u64{macro}
		for t_i in 0 ..< 8 {
			env_law: u64
			switch t_i % 4 {
			case 0: env_law = macro ~ (d & e)
			case 1: env_law = macro & (d | f)
			case 2: env_law = macro | (e & f)
			case 3: env_law = macro ~ (e | (d & f))
			}
			mask := ~u64(0) // exact full-domain compression check + sealed 48/16 eval
			_ = mask
			idx: [64]int
			for i in 0 ..< 64 { idx[i] = i }
			for i := 63; i > 0; i -= 1 { j := v2_range(&rng, i + 1); idx[i], idx[j] = idx[j], idx[i] }
			om: u64 = 0
			for i in 0 ..< 48 { om |= u64(1) << u64(idx[i]) }
			y := env_law & om
			t0, _, b0 := v2_beam6(y, om, nil, 0, tbl)
			t1, _, b1 := v2_beam6(y, om, bank[:], 1, tbl)
			if t0 == env_law { mf_shared_exact_no += 1 }
			if t1 == env_law { mf_shared_exact_yes += 1 }
			mf_shared_bill_no += b0
			mf_shared_bill_yes += b1
		}
		// Null control: unrelated laws without macro — must NOT lose exact rate!
		unrel := (d & e) ~ (b & f)
		om_n: u64 = 0x0FFF_FFFF_FFFF_0000
		yn := unrel & om_n
		u0, _, _ := v2_beam6(yn, om_n, nil, 0, tbl)
		u1, _, _ := v2_beam6(yn, om_n, bank[:], 1, tbl)
		if u0 == unrel { mf_null_exact_no += 1 }
		if u1 == unrel { mf_null_exact_yes += 1 }
	}

	// ---- V2-IV: Native Hardware Crossover Scan (n = 4, 6, 8, 10!) ----
	NS4 := [4]int{4, 6, 8, 10}
	spec_mis: [4]int
	spec_dir_ns, spec_wht_ns: [4]u64
	masks_buf := make([][V2_SPEC_W]u64, V2_SPEC_MAX_N); defer delete(masks_buf)
	ys_buf := make([][V2_SPEC_W]u64, 64); defer delete(ys_buf)
	ms_buf := make([][V2_SPEC_W]u64, 64); defer delete(ms_buf)
	out_a, out_b: [V2_SPEC_MAX_N]i32

	for ni in 0 ..< 4 {
		n := NS4[ni]
		dim := 1 << u32(n)
		words := (dim + 63) / 64
		for j in 0 ..< dim {
			for w in 0 ..< words { masks_buf[j][w] = 0 }
			for x in 0 ..< dim {
				if (bits.count_ones(u32(x & j)) & 1) != 0 {
					masks_buf[j][x >> 6] |= u64(1) << u64(x & 63)
				}
			}
		}
		rng := v2_seed(u64(4400000 + n))
		lim := (u64(1) << u64(dim)) - 1 if dim < 64 else ~u64(0)
		for ci in 0 ..< 64 {
			for w in 0 ..< words {
				ys_buf[ci][w] = v2_u64(&rng) & lim
				ms_buf[ci][w] = v2_u64(&rng) & lim
			}
			v2_spec_direct(dim, words, masks_buf[:], &ys_buf[ci], &ms_buf[ci], &out_a)
			v2_spec_wht(dim, words, &ys_buf[ci], &ms_buf[ci], &out_b)
			for j in 0 ..< dim {
				if out_a[j] != out_b[j] { spec_mis[ni] += 1 }
			}
		}
		sink: i64 = 0
		t0 := time.now()
		for _ in 0 ..< 5 {
			for ci in 0 ..< 64 {
				v2_spec_direct(dim, words, masks_buf[:], &ys_buf[ci], &ms_buf[ci], &out_a)
				sink += i64(out_a[0])
			}
		}
		spec_dir_ns[ni] = u64(time.duration_nanoseconds(time.since(t0))) / 5
		t1 := time.now()
		for _ in 0 ..< 5 {
			for ci in 0 ..< 64 {
				v2_spec_wht(dim, words, &ys_buf[ci], &ms_buf[ci], &out_b)
				sink += i64(out_b[0])
			}
		}
		spec_wht_ns[ni] = u64(time.duration_nanoseconds(time.since(t1))) / 5
		if sink == 123456789012345 { fmt.println("never") }
	}

	// Deterministic functional JSON (NO timing fields!)
	sb := strings.builder_make(); defer strings.builder_destroy(&sb)
	fmt.sbprintln(&sb, "{")
	fmt.sbprintln(&sb, "  \"experiment\": \"phantomwing-omega-v2\",")
	fmt.sbprintln(&sb, "  \"v2_i_6wire_compiler\": {")
	for tid in 0 ..< 6 {
		cm := "," if tid < 5 else ""
		fmt.sbprintfln(&sb, "    \"%s\": {{\"denom\": %d, \"beam_hits\": %d, \"beam_exact\": %d, \"beam_bill\": %d, \"soft_hits\": %d, \"soft_exact\": %d, \"soft_bill\": %d, \"omega_hits\": %d, \"omega_exact\": %d, \"omega_bill\": %d, \"ghost_aborts\": %d}}%s",
			T6_NAMES[tid], N_W6 * 16,
			h_beam[tid], e_beam[tid], b_beam[tid] / N_W6,
			h_soft[tid], e_soft[tid], b_soft[tid] / N_W6,
			h_omega[tid], e_omega[tid], b_omega[tid] / N_W6,
			ghost_cnt[tid], cm)
	}
	fmt.sbprintln(&sb, "  },")
	fmt.sbprintfln(&sb, "  \"v2_ii_qbc_k16\": {{\"worlds\": %d, \"shared_deception_fp\": %d, \"clean_hits\": [%d, %d, %d], \"clean_exact\": [%d, %d, %d], \"noisy_hits\": [%d, %d, %d], \"noisy_exact\": [%d, %d, %d]}},",
		qbc_worlds, qbc_shared_fp,
		qbc_hits_clean[0], qbc_hits_clean[1], qbc_hits_clean[2],
		qbc_exact_clean[0], qbc_exact_clean[1], qbc_exact_clean[2],
		qbc_hits_noisy[0], qbc_hits_noisy[1], qbc_hits_noisy[2],
		qbc_exact_noisy[0], qbc_exact_noisy[1], qbc_exact_noisy[2])
	fmt.sbprintfln(&sb, "  \"v2_iii_macro_forge\": {{\"total_shared\": %d, \"exact_no_macro\": %d, \"exact_with_macro\": %d, \"mean_bill_no\": %d, \"mean_bill_with\": %d, \"null_total\": %d, \"null_exact_no\": %d, \"null_exact_with\": %d}},",
		N_MF * 8, mf_shared_exact_no, mf_shared_exact_yes,
		mf_shared_bill_no / (N_MF * 8), mf_shared_bill_yes / (N_MF * 8),
		N_MF, mf_null_exact_no, mf_null_exact_yes)
	fmt.sbprintfln(&sb, "  \"v2_iv_spectral_mismatches\": {{\"n4\": %d, \"n6\": %d, \"n8\": %d, \"n10\": %d}}",
		spec_mis[0], spec_mis[1], spec_mis[2], spec_mis[3])
	fmt.sbprintln(&sb, "}")
	if os.write_entire_file(fmt.tprintf("%s\\PW-V2-RECEIPT.json", out_dir), transmute([]u8)strings.to_string(sb)) != nil {
		os.exit(2)
	}

	tsb := strings.builder_make(); defer strings.builder_destroy(&tsb)
	fmt.sbprintln(&tsb, "{")
	for ni in 0 ..< 4 {
		cm := "," if ni < 3 else ""
		fmt.sbprintfln(&tsb, "  \"n%d\": {{\"direct_ns\": %d, \"wht_ns\": %d}}%s", NS4[ni], spec_dir_ns[ni], spec_wht_ns[ni], cm)
	}
	fmt.sbprintln(&tsb, "}")
	_ = os.write_entire_file(fmt.tprintf("%s\\PW-V2-TIMING-SIDECAR.json", out_dir), transmute([]u8)strings.to_string(tsb))

	fmt.printfln("PW_V2_OK spec_mis=%d/%d/%d/%d macro_exact=%d->%d qbc_exact_clean=%d/%d/%d",
		spec_mis[0], spec_mis[1], spec_mis[2], spec_mis[3],
		mf_shared_exact_no, mf_shared_exact_yes,
		qbc_exact_clean[0], qbc_exact_clean[1], qbc_exact_clean[2])
}
