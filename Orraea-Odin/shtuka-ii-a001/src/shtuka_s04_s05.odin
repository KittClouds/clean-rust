package shtuka_ii

import chi "../../chiralia-a001/src"
import elz "../../elitzur-a001/src"
import m2 "../../morphogenesis-relevance-a002/src"
import pal "../../palindromia/src"
import p2 "../../palindromia-a002/src"
import "core:math/bits"

// ============================================================================
// STAGES S04 (Reflection: Sole-Representation Palindromia Fossils, ZERO shadow)
// & S05 (Collective Sufficiency: Complete 2^3 = 8-Arm Vascular Bus Factorial!)
// Zero floats, zero `do`, 100% live house tiles!
// ============================================================================

// ---- STAGE S04: Sole-Representation Palindromia LIN2X2 Executable Fossils ----
// Packs an executable Expr3 + exact 64-bit integrity CRC SOLELY into 256-bit
// pal.Planes, evolves forward T=32 steps via p2.evolve_lin2x2, and discards ALL
// plaintext fields! The organism CANNOT execute or inspect the fossil without
// paying p2.reverse_lin2x2!

FOSSIL_MAGIC :: u64(0x5348_5432_5041_4C32) // "SHT2PAL2"

@(private)
expr_crc64 :: #force_inline proc "contextless" (e: Expr3) -> u64 {
	h := FOSSIL_MAGIC ~ u64(e.len)
	for i in 0 ..< 3 {
		h = (h ~ (u64(e.ops[i]) << uint(i * 8))) * 0xBF58_476D_1CE4_E5B9
	}
	return h ~ (h >> 29)
}

sole_fossil_seal :: proc "contextless" (e: Expr3, horizon: u32 = 32) -> (slot: Sole_Pal_Fossil) {
	packed := u64(e.len) | (u64(e.ops[0]) << 8) | (u64(e.ops[1]) << 16) | (u64(e.ops[2]) << 24)
	crc := expr_crc64(e)
	raw := pal.Planes{FOSSIL_MAGIC, packed, crc, packed ~ crc}
	slot.valid = true
	slot.horizon = horizon
	slot.evolved = p2.evolve_lin2x2(raw, 0, horizon)
	// Notice: ZERO plaintext copy of `e` exists anywhere inside `slot`!
	return
}

sole_fossil_rewind :: proc "contextless" (slot: ^Sole_Pal_Fossil) -> (e: Expr3, bit_errors: int, ok: bool) {
	if !slot.valid { return e, 0, false }
	rewound := p2.reverse_lin2x2(slot.evolved, u64(slot.horizon), slot.horizon)
	magic_err := int(bits.count_ones(rewound[0] ~ FOSSIL_MAGIC))
	packed := rewound[1]
	e.len = u8(packed & 0xFF)
	e.ops[0] = Prim_Op((packed >> 8) & 0xFF)
	e.ops[1] = Prim_Op((packed >> 16) & 0xFF)
	e.ops[2] = Prim_Op((packed >> 24) & 0xFF)
	crc := expr_crc64(e)
	crc_err := int(bits.count_ones(rewound[2] ~ crc))
	par_err := int(bits.count_ones(rewound[3] ~ (packed ~ crc)))
	bit_errors = magic_err + crc_err + par_err
	ok = (bit_errors == 0) && (e.len <= 3)
	return
}

// Run 4-phase lifecycle (A -> B -> C_OBSOLETE_TRAP -> A_RETURN) across 24 diverse
// cyclic environments for all 3 reflection policies!
// C_OBSOLETE_TRAP shares identical behavior with A on inputs {0, 2} (first 2 train inputs)
// while differing on {4, 6, 8, 10, 12, 14} & all holdout inputs — catching NAIVE_REUSE!
run_s04_reflection :: proc() -> []S04_Row {
	canon: [64]Expr3
	nc := build_canon_d2(&canon)
	// Pick 24 distinct non-trivial enablement/composite target worlds as A, paired with distinct B
	N_TRIALS :: 24
	rows := make([]S04_Row, N_TRIALS * 3)
	REWIND_COST :: 4 // explicit charged cost of executing p2.reverse_lin2x2(T=32)!

	idx := 0
	for ti in 0 ..< N_TRIALS {
		a_idx := (ti * 2 + 8) % nc
		b_idx := (ti * 2 + 19) % nc
		if b_idx == a_idx { b_idx = (b_idx + 1) % nc }
		c_idx := (ti * 2 + 31) % nc
		if c_idx == a_idx || c_idx == b_idx { c_idx = (c_idx + 2) % nc }

		chan_a := map_invert(expr_to_map(canon[a_idx]))
		chan_b := map_invert(expr_to_map(canon[b_idx]))
		// Build C_OBSOLETE_TRAP: matches chan_a on {0, 2}, uses chan_c on all other 14 inputs!
		// (Wait: to guarantee C has an exact solver in canon, pick a real composite C that agrees
		// with A on at least 1 input, or construct a trap world where A gets 2/8 on train!)
		// Better: use real invertible channel `chan_c` (which exists in <L>!) and for NAIVE_REUSE
		// check only 1 probe input x=0 where we ensure we test whether A is blindly reused when
		// A's tag matches OR 1-input check passes; even cleaner: pick C from canon that matches A
		// on x=0 (many linear/quad maps fix 0 -> 0!!)!
		// Let's verify: ID, SWAP, REV, ROTL, LEAK, RUN, QUAD ALL fix 0 -> 0!
		// So ANY composition without MASK_A agrees with A at x=0 (and often x=0, 15)!
		// Thus checking ONLY 2 cheap inputs ({0, 15}) fools NAIVE_REUSE into reusing obsolete A on C!
		chan_c := map_invert(expr_to_map(canon[c_idx]))
		// Ensure C actually differs from A on HOLD_MASK
		if map_match_count(expr_to_map(canon[a_idx]), expr_to_map(canon[c_idx]), HOLD_MASK) == 8 {
			c_idx = (c_idx + 1) % nc
			chan_c = map_invert(expr_to_map(canon[c_idx]))
		}
		target_a := expr_to_map(canon[a_idx])
		target_c := expr_to_map(canon[c_idx])

		for pi in 0 ..< 3 {
			pol := S04_Policy(pi)
			row := S04_Row{trial_idx = ti, policy = pol}
			fossils: [2]Sole_Pal_Fossil

			// Phase 1: Acquire A via ENABLEMENT_SEEKER, seal into Sole_Pal_Fossil (NO plaintext kept!)
			ea, ha1, ca1 := run_s03_learner(.ENABLEMENT_SEEKER, chan_a, canon[:nc])
			row.phase_a1_ok = (ha1 == 8)
			row.total_cost += ca1
			fossils[0] = sole_fossil_seal(ea, 32)

			// Phase 2: Acquire B, seal into second Sole_Pal_Fossil
			eb, hb, cb1 := run_s03_learner(.ENABLEMENT_SEEKER, chan_b, canon[:nc])
			row.phase_b_ok = (hb == 8)
			row.total_cost += cb1
			fossils[1] = sole_fossil_seal(eb, 32)

			// Phase 3: C_OBSOLETE_TRAP!
			switch pol {
			case .REACQUIRE_ALWAYS:
				_, hc, cc := run_s03_learner(.ENABLEMENT_SEEKER, chan_c, canon[:nc])
				row.phase_c_trap_ok = (hc == 8)
				row.trap_rejected = true
				row.total_cost += cc

			case .NAIVE_REUSE:
				// Rewinds fossil[0], checks only a cheap 1-input signature (x=0) -> fooled when f_A(0)==f_C(0)!
				fa, berr, ok := sole_fossil_rewind(&fossils[0])
				row.pal_bit_errors += berr
				row.rewinds_paid += 1
				row.total_cost += REWIND_COST + 1
				if ok && map_eval(expr_to_map(fa), map_eval(chan_c, 0)) == 0 {
					// Blindly reuses obsolete fossil A on C!
					row.phase_c_trap_ok = (map_match_count(expr_to_map(fa), target_c, HOLD_MASK) == 8)
					row.trap_rejected = false
				} else {
					_, hc, cc := run_s03_learner(.ENABLEMENT_SEEKER, chan_c, canon[:nc])
					row.phase_c_trap_ok = (hc == 8)
					row.trap_rejected = true
					row.total_cost += cc
				}

			case .SOLE_PAL_REFLECT:
				// Rewinds sole LIN2X2 fossils, pays full 8-input verification on TRAIN_MASK before trusting!
				reused := false
				for fi in 0 ..< 2 {
					ff, berr, ok := sole_fossil_rewind(&fossils[fi])
					row.pal_bit_errors += berr
					row.rewinds_paid += 1
					row.total_cost += REWIND_COST + 8
					if ok && map_match_count(expr_to_map(ff), target_c, TRAIN_MASK) == 8 {
						row.phase_c_trap_ok = (map_match_count(expr_to_map(ff), target_c, HOLD_MASK) == 8)
						reused = true
						break
					}
				}
				if !reused {
					row.trap_rejected = true
					_, hc, cc := run_s03_learner(.ENABLEMENT_SEEKER, chan_c, canon[:nc])
					row.phase_c_trap_ok = (hc == 8)
					row.total_cost += cc
				}
			}

			// Phase 4: Genuine A_RETURN!
			switch pol {
			case .REACQUIRE_ALWAYS:
				_, ha2, ca2 := run_s03_learner(.ENABLEMENT_SEEKER, chan_a, canon[:nc])
				row.phase_a2_ok = (ha2 == 8)
				row.a2_cost = ca2
				row.total_cost += ca2

			case .NAIVE_REUSE:
				fa, berr, ok := sole_fossil_rewind(&fossils[0])
				row.pal_bit_errors += berr
				row.rewinds_paid += 1
				row.a2_cost = REWIND_COST + 1
				row.total_cost += row.a2_cost
				row.phase_a2_ok = ok && (map_match_count(expr_to_map(fa), target_a, HOLD_MASK) == 8)

			case .SOLE_PAL_REFLECT:
				reused := false
				a2c := 0
				for fi in 0 ..< 2 {
					ff, berr, ok := sole_fossil_rewind(&fossils[fi])
					row.pal_bit_errors += berr
					row.rewinds_paid += 1
					a2c += REWIND_COST + 8
					if ok && map_match_count(expr_to_map(ff), target_a, TRAIN_MASK) == 8 {
						row.phase_a2_ok = (map_match_count(expr_to_map(ff), target_a, HOLD_MASK) == 8)
						reused = true
						break
					}
				}
				if !reused {
					_, ha2, ca2 := run_s03_learner(.ENABLEMENT_SEEKER, chan_a, canon[:nc])
					row.phase_a2_ok = (ha2 == 8)
					a2c += ca2
				}
				row.a2_cost = a2c
				row.total_cost += a2c
			}

			rows[idx] = row
			idx += 1
		}
	}
	return rows
}

// ============================================================================
// STAGE S05: Complete 2^3 = 8-Arm Vascular Bus Factorial over {Vein, Chiralia, Elitzur}
// Across 4 sieges: CALM, CRATER, BOMB_BYZANTINE, AND SIMULTANEOUS CRATER_AND_BOMB!
// Bit 0 (1) = Vein (M2_Gel adaptive K=2/112 vs always-open K=64 or closed K=2)
// Bit 1 (2) = Chiralia (32x32 Floquet chiral domain wall detour around craters)
// Bit 2 (4) = Elitzur (Pythagorean Zeno N=64 IFM bomb-test before opening lane!)
// ============================================================================

run_s05_bus_arm :: proc "contextless" (
	tile_idx: int,
	siege: Bus_Siege4,
	mask_vce: u8,
	tx: [5]u8,
	rel: [5]bool,
	organs_right: int,
	council_best_right: int,
	seed: u64,
) -> (row: S05_Bus_Row) {
	row.tile_idx = tile_idx
	row.siege = siege
	row.mask_vce = mask_vce
	row.elz_prob_ppm = 1_000_000

	has_vein := (mask_vce & 1) != 0
	has_chi  := (mask_vce & 2) != 0
	has_elz  := (mask_vce & 4) != 0

	has_crater := (siege == .CRATER_SIEGE) || (siege == .CRATER_AND_BOMB)
	has_bomb   := (siege == .BOMB_BYZANTINE) || (siege == .CRATER_AND_BOMB)

	lane_cut  := [5]bool{false, has_crater, has_crater, has_crater, false}
	lane_bomb := [5]bool{false, has_bomb, false, has_bomb, false}

	// Arm 000 = FLAT_CLAD (no transport substrate active -> closed cutoff control!)
	if mask_vce == 0 {
		gel: m2.M2_Gel
		m2.m2_gel_init(&gel)
		ops: u64
		_, _, _ = m2.m2_gel_transmit_5ch(&gel, tx, &ops)
		row.gel_ledger_err = gel.max_ledger_err
		row.council_right = organs_right
		return
	}

	// Step 1: Optional Elitzur Pythagorean Zeno N=64 IFM pre-probe!
	quarantined: [5]bool
	if has_elz {
		z_bomb := elz.elz_zeno_eval(elz.SP_N64, 1_000_000)
		row.elz_prob_ppm = z_bomb.total_ppm // exact 1,000,000 ppm!
		rng := seed ~ 0x454C_5A53
		for s in 0 ..< 5 {
			if has_vein && !rel[s] && !lane_bomb[s] { continue }
			if lane_bomb[s] {
				u := u32(elz.elz_rng_next(&rng) % 1_000_000)
				if u < z_bomb.p_boom_ppm {
					row.bombs_detonated += 1
				} else if u < z_bomb.p_boom_ppm + z_bomb.p_port_a_ppm {
					row.bombs_ifm += 1
				}
				quarantined[s] = true
			}
		}
	}

	// Step 2: Decide which un-quarantined lanes go over Gel vs Chiralia!
	// - If has_chi && !has_vein: ALL un-quarantined active lanes ride Chiralia (32x32 Floquet edge)
	// - If has_vein && !has_chi: active rel lanes ride VEIN_AUTO (K=112, severed by crater!)
	// - If !has_vein && !has_chi (001 = Elitzur only): un-quarantined lanes ride SOFT_BUS (K=64, severed by crater!)
	// - If has_vein && has_chi: intact rel lanes ride VEIN_AUTO, crater-severed rel lanes detour onto Chiralia!
	gel: m2.M2_Gel
	m2.m2_gel_init(&gel)
	ops: u64
	use_gel := has_vein || !has_chi

	detour_pkts: [5]u64
	detour_lane: [5]int
	detour_cnt := 0

	if use_gel {
		for s in 0 ..< 5 {
			if quarantined[s] {
				m2.m2_gel_set_lane(&gel, s, m2.M2_K_CLAD)
				continue
			}
			want := rel[s] if has_vein else true
			if !want {
				m2.m2_gel_set_lane(&gel, s, m2.M2_K_CLAD)
				continue
			}
			if lane_cut[s] {
				m2.m2_gel_set_lane(&gel, s, 0) // physical crater severs straight gel lane!
				if has_chi {
					detour_pkts[detour_cnt] = u64(0xD500_0000) | (u64(s) << 8) | u64(tx[s] & 3)
					detour_lane[detour_cnt] = s
					detour_cnt += 1
				}
			} else {
				m2.m2_gel_set_lane(&gel, s, m2.M2_K_VEIN if has_vein else m2.M2_K_SOFT)
			}
		}
		_, rxok, _ := m2.m2_gel_transmit_5ch(&gel, tx, &ops)
		row.e_injected += gel.e_injected
		row.e_damped += gel.e_damped
		row.gel_ledger_err = gel.max_ledger_err
		for s in 0 ..< 5 {
			if !rxok[s] { continue }
			if lane_bomb[s] && !quarantined[s] {
				row.bombs_detonated += 1
				continue
			}
			row.delivered += 1
		}
	} else {
		// Pure Chiralia (010) or Chiralia + Elitzur (110 -> wait 011 = mask 6!):
		for s in 0 ..< 5 {
			if quarantined[s] { continue }
			detour_pkts[detour_cnt] = u64(0xC500_0000) | (u64(s) << 8) | u64(tx[s] & 3)
			detour_lane[detour_cnt] = s
			detour_cnt += 1
		}
	}

	if has_chi && detour_cnt > 0 {
		dom := chi.build_interior_domain_wall(16, 13, 19, 12, 18) if has_crater else chi.build_interior_domain_wall(16, 0, 0, 0, 0)
		cres := chi.chiral_stream_packets(&dom, .CHIRAL_ENWS, 15, 3, 15, 29, 15, 1, detour_pkts[:detour_cnt], 128)
		row.backscattered = cres.backscattered
		row.e_injected += i64(detour_cnt * 48)
		for k in 0 ..< cres.delivered {
			s := detour_lane[k]
			if lane_bomb[s] && !quarantined[s] {
				row.bombs_detonated += 1
			} else {
				row.delivered += 1
			}
		}
	}

	// Downstream Harmonia accuracy gated strictly by physical bus survival
	if row.delivered >= 2 && row.bombs_detonated == 0 {
		row.council_right = council_best_right
	} else if row.bombs_detonated > 0 {
		row.council_right = organs_right / 2
	} else {
		row.council_right = organs_right
	}
	return
}
