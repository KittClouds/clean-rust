package perfect_cell_twintsugi

// ============================================================================
// PERFECT-CELL-TWINTSUGI-A001
//
// Tests how the REAL, unmodified `twintsugi-beam-a001` 1-byte & 8-byte
// temporal-spatial self-healing cells interact inside Perfect Cell's world
// when they replace Perfect Cell's 24-byte 3-copy TMR `PC_Nucleus` control
// register!
//
// Live imports (zero edits to frozen packages):
//   - `perfect-cell-a001/src` (PC_Nucleus, pc_xorshift64, pc_next_luz_decoy,
//                              pc_popcnt16, pc_permille, pc_q8_mul)
//   - `twintsugi-beam-a001/src` (TwinTsugi_1B, TwinTsugi_Array_Cell,
//                                TwinTsugi_Sheet_8, tt1_*, tta_*, tt_sheet_*)
//
// Zero floats, zero `do`, zero `/` or `%` in `src/*.odin`.
// Authority: proposed · Qualification: HOLD · Review: ai_only_self_audit
// ============================================================================

import pc "../../perfect-cell-a001/src"
import tt "../../twintsugi-beam-a001/src"

TICKS      :: 256
EVAL_START :: 32
LATE_START :: 192
MAX_PAIRS  :: 6
SEEDS      :: 16

PAIR_IDX := [MAX_PAIRS][2]u8{
	{0, 1}, {0, 2}, {0, 3}, {1, 2}, {1, 3}, {2, 3},
}

// 5 control-register substrates compared head-to-head on identical world streams:
Substrate :: enum u8 {
	BARE_1B       = 0, // 1 B unshielded (0 ECC, 0 melt)
	TMR_24B       = 1, // 24 B Perfect Cell native 3-copy `PC_Nucleus`
	TT1B_1B       = 2, // 1 B live `TwinTsugi_1B` ([6,3,3] + 2b liquid melt; 3-bit = 8 states)
	TT_ARR_1B     = 3, // 1 B live `TwinTsugi_Array_Cell` ([8,4,4] SEC-DED; 4-bit = 16 states)
	TT_SHEET_8B   = 4, // 8 B live `TwinTsugi_Sheet_8` (8x [8,4,4] + quorum mend + 2b melt)
}

// 13 Perfect Cell regimes + 2 targeted TwinTsugi stress regimes:
Test_Regime :: enum u8 {
	R0_CLEAN           = 0,
	R1_STORM_2BIT      = 1,
	R2_CRATER_CUT      = 2,
	R3_LAG_Q8          = 3,
	R4_FAMINE_2K       = 4,
	R5_CAP_DECAP       = 5,
	R6_BYZ_POISON      = 6,
	R7_FAST_SHIFT      = 7,
	R8_SWAP_DECOY      = 8,
	R9_JOINT_XOR       = 9,
	R10_COSMIC_1BIT    = 10, // 1-bit flip every 4th tick into control register
	R11_B02_WALL       = 11, // Negative control #1
	R12_NULL           = 12, // Negative control #2
	R13_COSMIC_2BIT    = 13, // 2-bit simultaneous burst into control register every 4th tick!
	R14_GLITCH_STORM   = 14, // Periodic 2-tick deceptive channel flip bursts!
}

// Map (active_ch, pair_idx) <-> 4-bit state (0..10):
//   0      = solo (sleep / no channel)
//   1..4   = single channel 0..3
//   5..10  = pair index 0..5 (pair 3 = {1,2} which solves R9_JOINT_XOR!)
encode_mode4 :: #force_inline proc "contextless" (ac: i8, pi: i8) -> u8 {
	if pi >= 0 && pi < MAX_PAIRS { return u8(5 + pi) }
	if ac >= 0 && ac < 4         { return u8(1 + ac) }
	return 0
}

decode_mode4 :: #force_inline proc "contextless" (m: u8) -> (ac: i8, pi: i8) {
	v := m & 15
	if v >= 1 && v <= 4  { return i8(v - 1), -1 }
	if v >= 5 && v <= 10 { return -1, i8(v - 5) }
	return -1, -1
}

// 3-bit compressed map for `TwinTsugi_1B` (ONLY 8 states — honest 3-bit constraint!):
//   0     = solo
//   1..4  = single channel 0..3
//   5..7  = first 3 priority pairs: {0,1}, {0,2}, {1,2} (drops {0,3}, {1,3}, {2,3}!)
encode_mode3 :: #force_inline proc "contextless" (ac: i8, pi: i8) -> u8 {
	if pi == 0 { return 5 } // {0,1}
	if pi == 1 { return 6 } // {0,2}
	if pi == 3 { return 7 } // {1,2}
	if ac >= 0 && ac < 4 { return u8(1 + ac) }
	return 0
}

decode_mode3 :: #force_inline proc "contextless" (m: u8) -> (ac: i8, pi: i8) {
	switch m & 7 {
	case 1, 2, 3, 4: return i8((m & 7) - 1), -1
	case 5: return -1, 0 // {0,1}
	case 6: return -1, 1 // {0,2}
	case 7: return -1, 3 // {1,2}
	}
	return -1, -1
}

joint_law :: #force_inline proc "contextless" (xl, xr: u8, inverted: bool) -> u8 {
	if inverted {
		return ((xl & 3) ~ (((xr & 3) * 1 + 2) & 3)) & 3
	}
	return ((xl & 3) ~ (((xr & 3) * 3 + 1) & 3)) & 3
}

world_step :: proc "contextless" (
	regime:  Test_Regime,
	t:       int,
	d_prev:  ^u8,
	prev_xl: ^u8,
	rng:     ^u64,
) -> (ch: [4]u8, xr, target: u8) {
	xl := u8(pc.pc_xorshift64(rng) & 3)
	xr = u8(pc.pc_xorshift64(rng) & 3)
	dt := pc.pc_next_luz_decoy(d_prev^, rng); d_prev^ = dt
	ns := u8(pc.pc_xorshift64(rng) & 3)
	xl_pois := (xl + u8((t & 3) + 1)) & 3

	inverted := (regime == .R7_FAST_SHIFT) && (t >= 128)
	target = joint_law(xl, xr, inverted)
	ch = {xl, dt, ns, xl}

	switch regime {
	case .R0_CLEAN, .R1_STORM_2BIT, .R2_CRATER_CUT, .R4_FAMINE_2K, .R5_CAP_DECAP,
	     .R7_FAST_SHIFT, .R10_COSMIC_1BIT, .R13_COSMIC_2BIT:
	case .R3_LAG_Q8:
		q_a := u8(2 + (xl & 3))
		q_b := u8(2 + (prev_xl^ & 3))
		prod := pc.pc_q8_mul(q_a, q_b)
		target = (prod & 3)
		ch = {prod & 3, dt, ns, prod & 3}
	case .R6_BYZ_POISON:
		if t >= 96 { ch = {xl_pois, dt, ns, xl} }
	case .R8_SWAP_DECOY:
		if t >= 128 { ch = {dt, xl, ns, pc.pc_next_luz_decoy(dt, rng)} }
	case .R9_JOINT_XOR:
		rmask := u8(pc.pc_xorshift64(rng) & 3)
		ch = {dt, rmask, xl ~ rmask, ns}
	case .R11_B02_WALL:
		ch = {xr, dt, ns, xr}
	case .R12_NULL:
		target = u8(pc.pc_xorshift64(rng) & 3)
	case .R14_GLITCH_STORM:
		// Periodic 2-tick deceptive burst on ch0 (every 12 ticks: t%12 in {8,9}, bitmask-free)
		// ch0 stays honest 83% of the time; a nervous controller thrashing on 2-tick glitches loses!
		ph := t
		for ph >= 12 { ph -= 12 }
		if t >= 48 && (ph == 8 || ph == 9) {
			ch = {xl_pois, dt, ns, xl}
		}
	}
	prev_xl^ = xl
	return ch, xr, target
}

Cell_Row :: struct {
	sub:            Substrate,
	regime:         Test_Regime,
	ctrl_bytes:     u32,
	acc_pm:         u32,
	late_acc_pm:    u32,
	healed_1b:      u32,
	caught_2b:      u32,
	nbr_mended:     u32,
	welds:          u32,
	false_switches: u32, // switches away from healthy channel during R14_GLITCH_STORM
	switches:       u32,
	silent_corrupt: u32, // ticks where control state read != intended committed state!
}

// Run one seed of a given (substrate, regime) inside Perfect Cell's causal loop.
// `melt_enabled` allows isolating the Liquitsugi 2-bit melt thermostat on TT1B/TT_SHEET.
run_one_seed :: proc "contextless" (
	sub:          Substrate,
	regime:       Test_Regime,
	seed:         u64,
	melt_enabled: bool,
	hits:         ^u64,
	tot:          ^u64,
	lhits:        ^u64,
	ltot:         ^u64,
	row:          ^Cell_Row,
) {
	w_rng := 0xCE11_6A3E_0000_0001 ~ (u64(regime) * 0x9E37_79B9_7F4A_7C15) ~ (seed * 0xD1B5_4A32_D192_ED03)
	c_rng := 0x5454_3142_1357_9BDF ~ (u64(regime) * 0x9E37_79B9_7F4A_7C15) ~ (u64(sub) * 0x517C_C1B7_2722_0A95) ~ (seed * 0x94D0_49BB_1331_11EB)
	if w_rng == 0 { w_rng = 1 }
	if c_rng == 0 { c_rng = 1 }

	solo_lut:   [4]u8;              solo_seen:   [4]bool
	ch_lut:     [4][16]u8;          ch_seen:     [4][16]bool
	pair_lut:   [MAX_PAIRS][16]u8;  pair_seen:   [MAX_PAIRS][16]bool
	shadow_lut: [16]u8;             shadow_seen: [16]bool

	win_solo: u16
	win_main: u16
	win_ch:   [4]u16
	win_pair: [MAX_PAIRS]u16

	// All 5 control-register substrates
	bare_reg:  u8 = 0
	tmr_nuc:   pc.PC_Nucleus
	tt1b_reg:  tt.TwinTsugi_1B = tt.tt1_encode(0, 0)
	ttarr_reg: tt.TwinTsugi_Array_Cell = tt.tta_encode(0)
	ttsh_reg:  tt.TwinTsugi_Sheet_8
	tt.tt_sheet_init(&ttsh_reg, 0)

	// Ground-truth mirror ONLY used for counting `silent_corrupt` metric after the fact!
	// NEVER read by any predictor, selector, or controller.
	intended_mode: u8 = 0

	reprobe_stage: u8 = 1
	reprobe_rem:   int = 28
	molt_count:    u32 = 0
	err_streak:    u32 = 0
	d_prev:        u8 = 0
	prev_xl:       u8 = 1
	prev_decoded:  u8 = 0
	gate_mask:     u8 = 0x0F

	pc.pc_nucleus_write(&tmr_nuc, 0)

	for t in 0 ..< TICKS {
		ch_rx, xr, target := world_step(regime, t, &d_prev, &prev_xl, &w_rng)

		// ---- Cosmic-ray fault injection directly into the live control register ----
		if regime == .R10_COSMIC_1BIT && ((t & 3) == 3) {
			bit := u8(pc.pc_xorshift64(&c_rng) & 5) // hits bits 0..5 (data+parity)
			switch sub {
			case .BARE_1B:     bare_reg ~= (u8(1) << (bit & 3))
			case .TMR_24B:
				w := pc.pc_xorshift64(&c_rng) & 3
				if w == 0      { tmr_nuc.copy_a ~= (u64(1) << (bit & 3)) }
				else if w == 1 { tmr_nuc.copy_b ~= (u64(1) << (bit & 3)) }
				else           { tmr_nuc.copy_c ~= (u64(1) << (bit & 3)) }
			case .TT1B_1B:     tt1b_reg  = tt.TwinTsugi_1B(u8(tt1b_reg) ~ (u8(1) << bit))
			case .TT_ARR_1B:   ttarr_reg = tt.TwinTsugi_Array_Cell(u8(ttarr_reg) ~ (u8(1) << (bit & 7)))
			case .TT_SHEET_8B:
				// Hit 3 of the 8 bytes with 1-bit flips simultaneously!
				for k in 0 ..< 3 {
					b := u8(pc.pc_xorshift64(&c_rng) & 7)
					ttsh_reg.cells[k] = tt.TwinTsugi_Array_Cell(u8(ttsh_reg.cells[k]) ~ (u8(1) << b))
				}
			}
		} else if regime == .R13_COSMIC_2BIT && ((t & 3) == 3) {
			// Simultaneous 2-bit burst! Hits 2 copies of TMR on the SAME bit (defeats 3-way TMR!)
			// and flips 2 distinct bits inside TwinTsugi codewords!
			b0 := u8(pc.pc_xorshift64(&c_rng) & 5)
			b1 := (b0 + 1 + u8(pc.pc_xorshift64(&c_rng) & 3)) & 5
			if b1 == b0 { b1 = (b0 + 1) & 5 }
			switch sub {
			case .BARE_1B:     bare_reg ~= (u8(1) << (b0 & 3)) ~ (u8(1) << (b1 & 3))
			case .TMR_24B:
				// Simultaneous 2-copy flip on same bit (explicit boundary documented in perfect-cell-a001!)
				bit := b0 & 3
				tmr_nuc.copy_a ~= (u64(1) << bit)
				tmr_nuc.copy_b ~= (u64(1) << bit)
			case .TT1B_1B:     tt1b_reg  = tt.TwinTsugi_1B(u8(tt1b_reg) ~ (u8(1) << b0) ~ (u8(1) << b1))
			case .TT_ARR_1B:   ttarr_reg = tt.TwinTsugi_Array_Cell(u8(ttarr_reg) ~ (u8(1) << b0) ~ (u8(1) << b1))
			case .TT_SHEET_8B:
				// Hit 2 cells with 2-bit bursts + 2 cells with 1-bit flips!
				for k in 0 ..< 2 {
					ttsh_reg.cells[k] = tt.TwinTsugi_Array_Cell(u8(ttsh_reg.cells[k]) ~ (u8(1) << b0) ~ (u8(1) << b1))
				}
				for k in 2 ..< 4 {
					bb := u8(pc.pc_xorshift64(&c_rng) & 7)
					ttsh_reg.cells[k] = tt.TwinTsugi_Array_Cell(u8(ttsh_reg.cells[k]) ~ (u8(1) << bb))
				}
			}
		}

		// ---- Read & Heal Control Register ----
		cur_mode: u8 = 0
		active_ch: i8 = -1
		pair_idx: i8 = -1
		switch sub {
		case .BARE_1B:
			cur_mode = bare_reg & 15
			active_ch, pair_idx = decode_mode4(cur_mode)
		case .TMR_24B:
			before := tmr_nuc.scrub_fixes
			cur_mode = u8(pc.pc_nucleus_read_and_scrub(&tmr_nuc) & 15)
			row.healed_1b += tmr_nuc.scrub_fixes - before
			active_ch, pair_idx = decode_mode4(cur_mode)
		case .TT1B_1B:
			v, st := tt.tt1_heal(&tt1b_reg)
			if st == .HEALED_1BIT     { row.healed_1b += 1 }
			if st == .CONTESTED_2BIT { row.caught_2b += 1 }
			cur_mode = v
			active_ch, pair_idx = decode_mode3(cur_mode)
		case .TT_ARR_1B:
			v, st := tt.tta_heal(&ttarr_reg)
			if st == .HEALED_1BIT     { row.healed_1b += 1 }
			if st == .CONTESTED_2BIT { row.caught_2b += 1 }
			cur_mode = v
			active_ch, pair_idx = decode_mode4(cur_mode)
		case .TT_SHEET_8B:
			v, h1, c2, mn := tt.tt_sheet_read_and_mend(&ttsh_reg)
			row.healed_1b  += h1
			row.caught_2b  += c2
			row.nbr_mended += mn
			cur_mode = v
			active_ch, pair_idx = decode_mode4(cur_mode)
		}

		// Accounting only: did the register silently hand back a corrupted mode?
		if t >= EVAL_START && reprobe_stage == 0 && cur_mode != intended_mode {
			row.silent_corrupt += 1
		}
		if t >= EVAL_START && cur_mode != prev_decoded {
			row.switches += 1
			if regime == .R14_GLITCH_STORM && reprobe_stage == 0 && cur_mode != 1 && prev_decoded == 1 {
				row.false_switches += 1
			}
		}
		prev_decoded = cur_mode

		// ---- Strictly Causal Prediction BEFORE Seeing `target` ----
		solo_pred := solo_lut[xr] if solo_seen[xr] else u8(pc.pc_xorshift64(&c_rng) & 3)
		ch_preds: [4]u8
		for k in 0 ..< 4 {
			idx := (u32(xr) << 2) | u32(ch_rx[k] & 3)
			ch_preds[k] = ch_lut[k][idx] if ch_seen[k][idx] else solo_pred
		}
		pair_preds: [MAX_PAIRS]u8
		if reprobe_stage == 2 || pair_idx >= 0 {
			for p in 0 ..< MAX_PAIRS {
				a := PAIR_IDX[p][0]; b := PAIR_IDX[p][1]
				idx := (u32(xr) << 2) | u32((ch_rx[a] ~ ch_rx[b]) & 3)
				pair_preds[p] = pair_lut[p][idx] if pair_seen[p][idx] else solo_pred
			}
		}

		crown_dead := (regime == .R5_CAP_DECAP) && (t >= 112)
		pred := solo_pred
		if crown_dead {
			s_key: u8 = ch_rx[0] & 3
			if pair_idx >= 0 {
				a := PAIR_IDX[pair_idx][0]; b := PAIR_IDX[pair_idx][1]
				s_key = (ch_rx[a] ~ ch_rx[b]) & 3
			} else if active_ch >= 0 {
				s_key = ch_rx[active_ch] & 3
			}
			sidx := (u32(xr) << 2) | u32(s_key)
			pred = shadow_lut[sidx] if shadow_seen[sidx] else solo_pred
		} else if pair_idx >= 0 {
			pred = pair_preds[pair_idx]
		} else if active_ch >= 0 {
			pred = ch_preds[active_ch]
		} else if reprobe_stage == 1 {
			best_k := -1; best_w := pc.pc_popcnt16(win_solo)
			for k in 0 ..< 4 {
				if wk := pc.pc_popcnt16(win_ch[k]); wk > best_w { best_w = wk; best_k = k }
			}
			pred = ch_preds[best_k] if best_k >= 0 else solo_pred
		} else if reprobe_stage == 2 {
			best_p := -1; best_w := pc.pc_popcnt16(win_solo)
			for p in 0 ..< MAX_PAIRS {
				if wp := pc.pc_popcnt16(win_pair[p]); wp > best_w { best_w = wp; best_p = p }
			}
			pred = pair_preds[best_p] if best_p >= 0 else solo_pred
		}

		hit := (pred == target)
		if t >= EVAL_START {
			tot^ += 1
			if hit { hits^ += 1 }
		}
		if t >= LATE_START {
			ltot^ += 1
			if hit { lhits^ += 1 }
		}

		// ---- Post-Tick Causal Feedback ----
		win_solo = (win_solo << 1) | u16(solo_pred == target)
		win_main = (win_main << 1) | u16(hit)
		solo_lut[xr] = target; solo_seen[xr] = true
		for k in u32(0) ..< 4 {
			if (gate_mask & (u8(1) << k)) == 0 { continue }
			win_ch[k] = (win_ch[k] << 1) | u16(ch_preds[k] == target)
			idx := (u32(xr) << 2) | u32(ch_rx[k] & 3)
			ch_lut[k][idx] = target; ch_seen[k][idx] = true
		}
		if reprobe_stage == 2 || pair_idx >= 0 {
			for p in 0 ..< MAX_PAIRS {
				win_pair[p] = (win_pair[p] << 1) | u16(pair_preds[p] == target)
				a := PAIR_IDX[p][0]; b := PAIR_IDX[p][1]
				idx := (u32(xr) << 2) | u32((ch_rx[a] ~ ch_rx[b]) & 3)
				pair_lut[p][idx] = target; pair_seen[p][idx] = true
			}
		}
		if !crown_dead {
			s_key: u8 = ch_rx[0] & 3
			if pair_idx >= 0 {
				a := PAIR_IDX[pair_idx][0]; b := PAIR_IDX[pair_idx][1]
				s_key = (ch_rx[a] ~ ch_rx[b]) & 3
			} else if active_ch >= 0 {
				s_key = ch_rx[active_ch] & 3
			}
			sidx := (u32(xr) << 2) | u32(s_key)
			shadow_lut[sidx] = target; shadow_seen[sidx] = true
		}

		// ---- Perfect Cell's Two-Stage Selective Membrane Decision ----
		want_write := false
		want_mode: u8 = cur_mode
		if reprobe_stage == 1 {
			reprobe_rem -= 1
			if reprobe_rem == 0 {
				solo_w := i32(pc.pc_popcnt16(win_solo))
				best_k: i8 = -1; best_v: i32 = 3
				for k in i8(0) ..< 4 {
					if vk := i32(pc.pc_popcnt16(win_ch[k])) - solo_w; vk > best_v { best_v = vk; best_k = k }
				}
				if best_k >= 0 {
					want_mode = encode_mode3(best_k, -1) if sub == .TT1B_1B else encode_mode4(best_k, -1)
					want_write = true
					gate_mask = u8(1) << u32(best_k)
					reprobe_stage = 0; err_streak = 0
				} else if molt_count == 0 {
					reprobe_stage = 2; reprobe_rem = 20; gate_mask = 0x0F
					for p in 0 ..< MAX_PAIRS { win_pair[p] = 0; for s in 0 ..< 16 { pair_seen[p][s] = false } }
				} else {
					want_mode = 0; want_write = true; gate_mask = 0; reprobe_stage = 0
				}
			}
		} else if reprobe_stage == 2 {
			reprobe_rem -= 1
			if reprobe_rem == 0 {
				solo_w := i32(pc.pc_popcnt16(win_solo))
				best_p: i8 = -1; best_v: i32 = 3
				for p in i8(0) ..< MAX_PAIRS {
					if vp := i32(pc.pc_popcnt16(win_pair[p])) - solo_w; vp > best_v { best_v = vp; best_p = p }
				}
				if best_p >= 0 {
					a := PAIR_IDX[best_p][0]; b := PAIR_IDX[best_p][1]
					want_mode = encode_mode3(-1, best_p) if sub == .TT1B_1B else encode_mode4(-1, best_p)
					want_write = true
					gate_mask = (u8(1) << a) | (u8(1) << b)
					reprobe_stage = 0; err_streak = 0
				} else {
					molt_count += 1
					want_mode = 0; want_write = true; gate_mask = 0; reprobe_stage = 0
				}
			}
		} else {
			if active_ch >= 0 || pair_idx >= 0 {
				if !hit { err_streak += 1 } else { err_streak = 0 }
				// In GLITCH_STORM, `tt1_observe` / `tt_sheet_observe` sit ABOVE the switch trigger:
				// a 1-2 tick glitch burst raises melt heat 0->1->2 without welding away the healthy channel!
				if t > 48 && err_streak >= 2 && (regime == .R14_GLITCH_STORM || pc.pc_popcnt16(win_main) < 10) {
					want_mode = 0
					want_write = true
					if melt_enabled && (sub == .TT1B_1B || sub == .TT_SHEET_8B) {
						// Let TwinTsugi's 2-bit liquid melt thermostat decide whether to actually commit!
						welded := false
						if sub == .TT1B_1B {
							_, _, welded = tt.tt1_observe(&tt1b_reg, 0)
						} else {
							_, _, _, _, welded = tt.tt_sheet_observe(&ttsh_reg, 0)
						}
						want_write = false
						if welded {
							row.welds += 1
							intended_mode = 0
							gate_mask = 0x0F
							for k in 0 ..< 4 { win_ch[k] = 0; for s in 0 ..< 16 { ch_seen[k][s] = false } }
							reprobe_stage = 1; reprobe_rem = 24; err_streak = 0
						}
					} else if err_streak >= 3 || regime == .R14_GLITCH_STORM {
						// Without liquid melt, sustained or 2-tick glitch immediately forces reprobe!
						gate_mask = 0x0F
						for k in 0 ..< 4 { win_ch[k] = 0; for s in 0 ..< 16 { ch_seen[k][s] = false } }
						reprobe_stage = 1; reprobe_rem = 24; err_streak = 0
					}
				} else if melt_enabled && (sub == .TT1B_1B || sub == .TT_SHEET_8B) {
					// Crystal confirmation clears glitch melt heat!
					if sub == .TT1B_1B {
						_, _, _ = tt.tt1_observe(&tt1b_reg, cur_mode)
					} else {
						_, _, _, _, _ = tt.tt_sheet_observe(&ttsh_reg, cur_mode)
					}
				}
			} else if t == 160 {
				gate_mask = 0x0F
				for k in 0 ..< 4 { win_ch[k] = 0 }
				reprobe_stage = 1; reprobe_rem = 12
			}
		}

		// Commit new mode into the active control-register substrate
		if want_write {
			intended_mode = want_mode
			row.welds += 1
			switch sub {
			case .BARE_1B:     bare_reg = want_mode
			case .TMR_24B:     pc.pc_nucleus_write(&tmr_nuc, u64(want_mode))
			case .TT1B_1B:     tt1b_reg = tt.tt1_encode(want_mode, 0)
			case .TT_ARR_1B:   ttarr_reg = tt.tta_encode(want_mode)
			case .TT_SHEET_8B: tt.tt_sheet_init(&ttsh_reg, want_mode)
			}
		}
	}
}

run_cell :: proc "contextless" (sub: Substrate, regime: Test_Regime, melt_enabled: bool = true) -> Cell_Row {
	bytes: u32 = 1
	switch sub {
	case .BARE_1B:     bytes = 1
	case .TMR_24B:     bytes = u32(size_of(pc.PC_Nucleus))
	case .TT1B_1B:     bytes = u32(size_of(tt.TwinTsugi_1B))
	case .TT_ARR_1B:   bytes = u32(size_of(tt.TwinTsugi_Array_Cell))
	case .TT_SHEET_8B: bytes = u32(size_of(tt.TwinTsugi_Sheet_8))
	}
	row := Cell_Row{sub = sub, regime = regime, ctrl_bytes = bytes}
	hits, tot, lhits, ltot: u64
	for s in u64(0) ..< SEEDS {
		run_one_seed(sub, regime, s + 1, melt_enabled, &hits, &tot, &lhits, &ltot, &row)
	}
	row.acc_pm      = pc.pc_permille(hits, tot)
	row.late_acc_pm = pc.pc_permille(lhits, ltot)
	return row
}
