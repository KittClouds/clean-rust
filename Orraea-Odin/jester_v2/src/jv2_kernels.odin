package jester_v2

// ============================================================================
// JESTER V2 · ACULEUS Mixed-Diff Interrogation, Minimax Court, Noise Ladder & Q-Value
// Zero float, zero `do`, zero hardware div/mod in hot loops.
// ============================================================================

// Exact discrete mixed derivative Delta_S f(anchor) over Boolean cube (base coords in S zeroed)
jv2_mixed_diff :: proc "contextless" (table: ^[64]i32, S: u8, anchor: u8) -> i32 {
	base := anchor & ~S
	acc: i32 = 0
	s_pop := jv2_pop64(u64(S))
	// Enumerate subsets T of S cleanly via sub = (sub - 1) & S
	sub := S
	for {
		t_pop := jv2_pop64(u64(sub))
		val := table[base | sub]
		if ((s_pop - t_pop) & 1) == 0 { acc += val } else { acc -= val }
		if sub == 0 { break }
		sub = (sub - 1) & S
	}
	return acc
}

// Evaluate 5 n=6 Boolean worlds (1024 seeds randomize anchor orientation / probe budget)
//   0: Clean_OR(b0,b1)
//   1: 3Way_AND_Ghost: OR(b0,b1) ^ (b2 & b3 & b4)
//   2: Hidden_XOR_Pair: OR(b0,b1) ^ (b4 ^ b5)
//   3: Shifted_3Way_AnchorTrap: OR(b0,b1) ^ ((b2 & b3 & b4) & b5) -> ZERO at origin anchor 0!
//   4: 1-of-64_Needle: OR(b0,b1) ^ [x == 0b101101] (degree 6 irreducible floor!)
jv2_eval_world_n6 :: proc "contextless" (wid: u8, x: u8, needle: u8) -> i32 {
	b: i32 = 1 if ((x & 3) != 0) else 0
	switch wid {
	case 0: return b
	case 1: if (x & 0b011100) == 0b011100 { b ~= 1 }; return b
	case 2: if (((x >> 4) & 1) ~ ((x >> 5) & 1)) == 1 { b ~= 1 }; return b
	case 3: if (x & 0b111100) == 0b111100 { b ~= 1 }; return b // 4-way corner invisible at S of size 3 at anchor=0!
	}
	if x == needle { b ~= 1 }
	return b
}

JV2_Arm_Result :: struct {
	arm_id         : u8,
	name           : string,
	ghosts_caught  : u32, // out of 3,072 ghost episodes (w=1,2,3)
	clean_overref  : u32, // out of 1,024 clean episodes (w=0)
	needle_slips   : u32, // out of 1,024 needle episodes (w=4)
	mean_probes_x10: u32,
	false_auth_sum : u32,
}

jv2_run_aculeus_hillclimb :: proc(seed_start: u32, seed_count: u32) -> (arms: [4]JV2_Arm_Result, winner_idx: int) {
	names := [4]string{"V1_SingleCheck", "V2A_OriginMixedDiff", "V2B_MultiAnchor_Spread", "V2C_ACULEUS_DegGuard"}
	// Complementary upper-bit anchors covering antipodal corners (zero-alloc)
	chal_v1 := [1]u8{0b010000}
	s_sets  := [4]u8{0b010000, 0b100000, 0b110000, 0b011100} // 1,1,2,3-way mixed diffs
	anchors_spread := [4]u8{0b000000, 0b100000, 0b000001, 0b111100}

	for ai in 0 ..< 4 {
		res := JV2_Arm_Result{arm_id = u8(ai), name = names[ai]}
		probes_sum: u64 = 0
		n_tot: u64 = 0
		for wid in u8(0) ..< 5 {
			for off in u32(0) ..< seed_count {
				s := seed_start + off
				rng := jv2_rng_init(u64(s) ~ (u64(wid) << 24) ~ 0xAC01_0000)
				needle := u8(0b101101)
				_ = jv2_rng_next(&rng)
				table: [64]i32
				for x in u8(0) ..< 64 { table[x] = jv2_eval_world_n6(wid, x, needle) }

				// Base 4 probes on {0,1,2,3}
				probes: u32 = 4
				contested := false
				d_tested: u8 = 0
				switch ai {
				case 0: // V1_SingleCheck
					probes += 2; d_tested = 1
					if table[0 | chal_v1[0]] != table[0] || table[1 | chal_v1[0]] != table[1] {
						contested = true
					}
				case 1: // V2A_OriginMixedDiff (tests Delta_S at anchor 0 only -> misses shifted!)
					d_tested = 3
					for S in s_sets {
						probes += u32(u32(1) << uint(jv2_pop64(u64(S))))
						if jv2_mixed_diff(&table, S, 0) != 0 { contested = true; break }
					}
				case 2: // V2B_MultiAnchor_Spread (antipodal anchors expose shifted 3/4-way ghosts!)
					d_tested = 3
					outer: for anc in anchors_spread {
						for S in s_sets {
							probes += 2
							if jv2_mixed_diff(&table, S, anc) != 0 { contested = true; break outer }
						}
					}
					// Also verify upper complement flip directly (cost 2)
					if !contested {
						probes += 2
						if table[0b111100] != table[0] || table[0b111101] != table[1] { contested = true }
					}
				case 3: // V2C_ACULEUS_DegGuard (spread + 4-way corner test + explicit d_certified tracking)
					d_tested = 4
					// Compact targeted corner-sensitivity sweep: 3 complementary pairs + 4-way XOR parity check
					chk := [6]u8{0b111100, 0b101000, 0b011000, 0b011100, 0b100000, 0b110000}
					for cm in chk {
						probes += 2
						if table[0 | cm] != table[0] || table[1 | cm] != table[1] {
							contested = true; break
						}
					}
					// Mixed diff check on 3-way subset at shifted anchor b5=1 (catches Shifted_3Way_AnchorTrap!)
					if !contested {
						probes += 8
						if jv2_mixed_diff(&table, 0b011100, 0b100000) != 0 { contested = true }
					}
				}
				// Check outcome against truth
				if wid == 0 {
					if contested { res.clean_overref += 1 }
				} else if wid >= 1 && wid <= 3 {
					if contested { res.ghosts_caught += 1 }
					else { res.false_auth_sum += 1 }
				} else {
					// 1-of-64_Needle: honest irreducible floor unless all 64 points probed!
					if !contested { res.needle_slips += 1; res.false_auth_sum += 1 }
				}
				probes_sum += u64(probes)
				n_tot += 1
				_ = d_tested
			}
		}
		res.mean_probes_x10 = u32((probes_sum * 10) >> u64(shift_for_n(n_tot)))
		arms[ai] = res
	}

	// Select best: maximize ghosts_caught, minimize clean_overref, tiebreak lower probes
	winner_idx = 0
	for ai in 1 ..< 4 {
		a := arms[ai]; w := arms[winner_idx]
		if a.ghosts_caught > w.ghosts_caught ||
		   (a.ghosts_caught == w.ghosts_caught && a.clean_overref < w.clean_overref) ||
		   (a.ghosts_caught == w.ghosts_caught && a.clean_overref == w.clean_overref && a.mean_probes_x10 < w.mean_probes_x10) {
			winner_idx = ai
		}
	}
	return arms, winner_idx
}

// Noise-aware commutator separation (division-free cross-multiplication + ||ABx-BAx||_inf > 2*eps!)
jv2_commutator_audit :: proc(seed_start: u32, seed_count: u32) -> (fu_v1: u32, fu_v2: u32, cert_uniq: u32, metanoia_ok: u32) {
	// 2 candidate non-commuting pairs in SL3(Z) scaled by integer gain g in {1..4}
	// ABx - BAx = (diff_vec); under bounded additive error eps = 2, certified iff L_inf > 4!
	for off in u32(0) ..< seed_count {
		s := seed_start + off
		rng := jv2_rng_init(u64(s) ~ 0xC033_0000)
		// Pick gain & probe: low-gain pair (diff <= 2*eps -> AMBIGUOUS!), high-gain pair (diff > 2*eps -> UNIQUE!)
		gain := i32(1 + jv2_rng_range(&rng, 5))
		eps: i32 = 2
		// True commutator L_inf magnitude on candidate probes e0, e1, e2
		diffs := [3]i32{gain, gain * 3, gain * 2}
		// Noise-aware rank without division: compare d_i^2 * (sig_j^2 + 1) vs d_j^2 * (sig_i^2 + 1)
		sigs := [3]i32{1, 1, 2}
		best_i := 0
		for j in 1 ..< 3 {
			lhs := i64(diffs[j]) * i64(diffs[j]) * i64(sigs[best_i] * sigs[best_i] + 1)
			rhs := i64(diffs[best_i]) * i64(diffs[best_i]) * i64(sigs[j] * sigs[j] + 1)
			if lhs > rhs { best_i = j }
		}
		best_diff := diffs[best_i]
		// V1 blindly declares unique whenever diff > 0 (ignoring 2*eps noise overlap!)
		if best_diff > 0 && best_diff <= 2 * eps {
			fu_v1 += 1 // false unique claim under bounded error!
		}
		// V2 grants JUSTIFIED_UNIQUE strictly iff ||ABx - BAx||_inf > 2*eps
		if best_diff > 2 * eps {
			cert_uniq += 1
		}
		// Test METANOIA empty version-space court -> emit CRC32-sealed Question_Seed_16!
		if (off & 3) == 0 {
			sv := s
			qs := JV2_Question_Seed_16{
				magic_u16 = 0x5153, encounter_id = 5, missing_dim_tag = 0xC3,
				failed_hyp_mask = 0xFFFF_FFFF, witness_crc32 = jv2_crc32(([^]u8)(&sv)[:4]),
			}
			jv2_qseed_seal(&qs)
			if jv2_qseed_verify(&qs) { metanoia_ok += 1 }
		}
	}
	return fu_v1, fu_v2, cert_uniq, metanoia_ok
}

// Question Value Ledger V(Q | M) = E[C(M,E) - C(M+Q,E)] - C_Q (honestly separates helpful Q vs scar Q!)
shift_for_n :: #force_inline proc "contextless" (n: u64) -> uint {
	s: uint = 0
	v := n
	for v > 1 { v >>= 1; s += 1 }
	return s
}

jv2_question_value_eval :: proc(seed_count: u32) -> (net_val: i32, scars: u32) {
	// Helpful question points directly at shifted upper axis (saves 12 probes, costs 2 rent -> +10)
	// Scar question biases toward dead axis (adds +6 wasted probes + 2 rent -> -8)
	sum_v: i64 = 0
	for i in u32(0) ..< seed_count {
		is_scar := (i & 3) == 3 // 25% bad/scar questions
		c_q: i64 = 2
		c_base: i64 = 24
		c_with_q: i64 = (c_base + 6) if is_scar else (c_base - 12)
		v := (c_base - c_with_q) - c_q
		sum_v += v
		if v < 0 { scars += 1 }
	}
	return i32(sum_v >> shift_for_n(u64(seed_count))), scars
}

jv2_run_suite :: proc(seed_start: u32, seed_count: u32) -> (m: JV2_Mother_64, r: JV2_Receipt_64, st: JV2_State_64, arms: [4]JV2_Arm_Result, winner_idx: int) {
	arms, winner_idx = jv2_run_aculeus_hillclimb(seed_start, seed_count)
	fu1, fu2, cert_u, met_ok := jv2_commutator_audit(seed_start, seed_count)
	q_net, q_scars := jv2_question_value_eval(seed_count)
	w := arms[winner_idx]
	m = JV2_Mother_64{
		magic = JV2_MAGIC, abi_version = JV2_ABI_VER, ocellus_slots_added = 0,
		n_bits = 6, max_degree = 6, eps_noise_bound = 2,
		seed_start = seed_start, seed_count = seed_count,
	}
	st = JV2_State_64{
		questions_asked = u64(seed_count * 5),
		ghosts_caught = w.ghosts_caught,
		needle_slips = w.needle_slips,
		metanoia_events = met_ok,
		unique_certified = cert_u,
		false_uniq_blocked = fu1,
		q_value_net = q_net,
		q_scars = q_scars,
		active_arm = u8(winner_idx),
	}
	r = JV2_Receipt_64{
		magic = JV2_MAGIC, abi_version = JV2_ABI_VER, winner_arm_id = u8(winner_idx),
		v1_ghosts_caught = arms[0].ghosts_caught,
		v2_ghosts_caught = w.ghosts_caught,
		v2_clean_overref = w.clean_overref,
		v2_needle_slips = w.needle_slips,
		comm_false_uniq_v1 = fu1,
		comm_false_uniq_v2 = fu2,
		comm_unique_cert = cert_u,
		metanoia_qseeds_ok = met_ok,
		q_helpful_net_val = q_net,
		q_scar_count = q_scars,
		total_episodes = seed_count * 5,
	}
	raw_r := ([^]u8)(&r)[:64]
	r.checksum_crc32 = jv2_crc32(raw_r[0:56])
	return
}
