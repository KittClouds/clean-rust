package perfect_cell_glasswing

// ============================================================================
// PERFECT-CELL-GLASSWING-A001 · Glasswing V3 × Perfect Cell Swell
//
// Live-imports unmodified:
//   - `perfect-cell-a001/src`
//   - `glasswing-phoenix-a001/src` (PHX_WingV3, PHX_Poly_Escalator_V3)
//   - `glasswing-tempest-a002/src` (GW_Two_Speed_Cusum, GW_Pred)
//
// Zero floats, zero `do`, zero `/` or `%` in `src/*.odin`.
// Authority: proposed · Qualification: HOLD · Review: ai_only_self_audit
// ============================================================================

import pc  "../../perfect-cell-a001/src"
import gw  "../../glasswing-tempest-a002/src"
import phx "../../glasswing-phoenix-a001/src"

TICKS      :: 1536
WARM_END   :: 256
LATE_START :: 1280
SEEDS      :: 4
MAX_PAIRS  :: 6

PAIR_IDX := [MAX_PAIRS][2]u8{
	{0, 1}, {0, 2}, {0, 3}, {1, 2}, {1, 3}, {2, 3},
}

World_Kind :: enum u8 {
	W0_PC_CLEAN   = 0, // Standard Perfect Cell joint_law(xl, xr)
	W1_PC_JNTXOR  = 1, // 2-channel XOR (ch1 ^ ch2) — Perfect Cell's Stage-2 boss
	W2_3WAY_XOR   = 2, // 3-channel parity (ch1 ^ ch2 ^ ch3) — BLINDS Perfect Cell Stage-2!
	W3_MAJ5_BITS  = 3, // 5-bit majority across channels + bus bits (Glasswing Maj sweet spot)
	W4_SKEW_LTF   = 4, // Skewed weighted threshold 4*b0+2*b1+b2+b3+b4 >= 5 (PHX_Plane sweet spot)
	W5_ABA_CYCLE  = 5, // Continual return: Clean (0..511) -> Inverted (512..1023) -> Clean (1024..1535)
	W6_NULL_CTRL  = 6, // True independent-RNG random target (negative control, must sit near 250 pm)
	W7_PRNG_LEAK  = 7, // Accidental discovery: next xorshift64 draw right after extra14 (Glasswing cracks it!)
}

Agent_Kind :: enum u8 {
	PC_NATIVE    = 0, // Perfect Cell Stage-1 + Stage-2 pairwise XOR LUT
	GW_POLY_V3   = 1, // Real live PHX_Poly_Escalator_V3 (2 bit escalators: Maj -> Plane -> Lut6)
	GW_WING_V3   = 2, // Real live PHX_WingV3 (Vault V3 + Dual-Track T3 + Two-Speed CUSUM)
	SWELL_HYBRID = 3, // Perfect Cell fast membrane -> escalates to live Glasswing Poly V3 on blind worlds!
}

World_Row :: struct {
	world:         World_Kind,
	agent:         Agent_Kind,
	acc_pm:        u32, // ticks 256..1535
	late_pm:       u32, // ticks 1280..1535
	aba_ret_pm:    u32, // ticks 1024..1151 (first 128 ticks of A-return in W5!)
	gw_escalated:  u32, // how many seeds escalated to Glasswing (SWELL_HYBRID)
	vault_hits:    u32, // PHX_WingV3 vault recalls
	t3_triggers:   u32, // PHX_WingV3 T3 triggers
	cusum_alarms:  u32, // PHX_WingV3 CUSUM alarms
}

joint_law :: #force_inline proc "contextless" (xl, xr: u8, inverted: bool) -> u8 {
	if inverted { return ((xl & 3) ~ (((xr & 3) * 1 + 2) & 3)) & 3 }
	return ((xl & 3) ~ (((xr & 3) * 3 + 1) & 3)) & 3
}

// Generate 4 channels (2 bits each), xr (2 bits), and 24-bit Glasswing bus `x` + 2-bit `target`.
step_world :: proc "contextless" (
	w:        World_Kind,
	t:        int,
	d_prev:   ^u8,
	rng:      ^u64,
	null_rng: ^u64,
) -> (ch: [4]u8, xr: u8, x24: u32, target: u8) {
	xl := u8(pc.pc_xorshift64(rng) & 3)
	xr = u8(pc.pc_xorshift64(rng) & 3)
	dt := pc.pc_next_luz_decoy(d_prev^, rng); d_prev^ = dt
	ns := u8(pc.pc_xorshift64(rng) & 3)
	r1 := u8(pc.pc_xorshift64(rng) & 3)
	r2 := u8(pc.pc_xorshift64(rng) & 3)
	extra14 := u32(pc.pc_xorshift64(rng) & 0x3FFF)

	ch = {xl, dt, ns, xl}
	target = joint_law(xl, xr, false)

	switch w {
	case .W0_PC_CLEAN:
	case .W1_PC_JNTXOR:
		ch = {dt, r1, xl ~ r1, ns}
	case .W2_3WAY_XOR:
		// 3-channel pure parity: ANY single channel or ANY pair has ZERO mutual information with xl!
		ch = {dt, r1, r2, xl ~ r1 ~ r2}
		target = xl
	case .W3_MAJ5_BITS:
		// Pack uniform bits into ch0..ch3 + xr; target bit 0 = MAJ5(bits 0..4), bit 1 = MAJ5(bits 5..9)
		ch = {xl, r1, r2, ns}
	case .W4_SKEW_LTF:
		// Uniform bits across ch0..ch3 + xr; target bit 0/1 = skewed 5-var LTF (4*a + 2*b + c + d + e >= 5)
		ch = {xl, r1, r2, ns}
	case .W5_ABA_CYCLE:
		inv := (t >= 512 && t < 1024)
		target = joint_law(xl, xr, inv)
	case .W6_NULL_CTRL:
		target = u8(pc.pc_xorshift64(null_rng) & 3)
	case .W7_PRNG_LEAK:
		target = u8(pc.pc_xorshift64(rng) & 3)
	}

	// Pack 24-bit Glasswing bus:
	//   bits 0..1 : ch0, 2..3 : ch1, 4..5 : ch2, 6..7 : ch3, 8..9 : xr, 10..23 : 14 distractor bits
	x24 = u32(ch[0] & 3) |
	      (u32(ch[1] & 3) << 2) |
	      (u32(ch[2] & 3) << 4) |
	      (u32(ch[3] & 3) << 6) |
	      (u32(xr & 3)    << 8) |
	      (extra14        << 10)

	if w == .W3_MAJ5_BITS {
		c0 := pc.pc_popcnt16(u16(x24 & 0x1F))
		c1 := pc.pc_popcnt16(u16((x24 >> 5) & 0x1F))
		target = (u8(1) if c0 >= 3 else 0) | ((u8(1) if c1 >= 3 else 0) << 1)
	} else if w == .W4_SKEW_LTF {
		b0 := int((x24 >> 0) & 1); b1 := int((x24 >> 1) & 1); b2 := int((x24 >> 2) & 1)
		b3 := int((x24 >> 3) & 1); b4 := int((x24 >> 4) & 1)
		s0 := 4*b0 + 2*b1 + b2 + b3 + b4
		c0 := int((x24 >> 5) & 1); c1 := int((x24 >> 6) & 1); c2 := int((x24 >> 7) & 1)
		c3 := int((x24 >> 8) & 1); c4 := int((x24 >> 9) & 1)
		s1 := 4*c0 + 2*c1 + c2 + c3 + c4
		target = (u8(1) if s0 >= 5 else 0) | ((u8(1) if s1 >= 5 else 0) << 1)
	}
	return ch, xr, x24, target
}

pack_y20 :: #force_inline proc "contextless" (target: u8) -> u32 {
	y: u32 = 0
	t2 := u32(target & 3)
	for j in u32(0) ..< gw.GW_L {
		y |= t2 << (2 * j)
	}
	return y
}

// Scratch workspace passed in from heap so stack stays tiny!
Swell_Scratch :: struct {
	wing: phx.PHX_WingV3,
	pe0:  phx.PHX_Poly_Escalator_V3,
	pe1:  phx.PHX_Poly_Escalator_V3,
}

run_arena1_cell :: proc "contextless" (
	w:  World_Kind,
	ag: Agent_Kind,
	sc: ^Swell_Scratch,
) -> World_Row {
	row := World_Row{world = w, agent = ag}
	hits, tot, lhits, ltot, rhits, rtot: u64

	for seed in u64(0) ..< SEEDS {
		w_rng := 0x6757_CE11_0000_0001 ~ (u64(w) * 0x9E37_79B9_7F4A_7C15) ~ ((seed + 1) * 0xD1B5_4A32_D192_ED03)
		n_rng := 0xDEAD_BEEF_CAFE_0001 ~ (u64(w) * 0x2545_F491_4F6C_DD1D) ~ ((seed + 1) * 0x9E37_79B9_7F4A_7C15)
		c_rng := 0x5043_4757_1357_9BDF ~ (u64(w) * 0x9E37_79B9_7F4A_7C15) ~ (u64(ag) * 0x517C_C1B7_2722_0A95) ~ ((seed + 1) * 0x94D0_49BB_1331_11EB)
		if w_rng == 0 { w_rng = 1 }
		if n_rng == 0 { n_rng = 1 }
		if c_rng == 0 { c_rng = 1 }

		// Perfect Cell native state
		solo_lut: [4]u8;              solo_seen: [4]bool
		ch_lut:   [4][16]u8;          ch_seen:   [4][16]bool
		pair_lut: [MAX_PAIRS][16]u8;  pair_seen: [MAX_PAIRS][16]bool
		win_solo, win_main: u16
		win_ch:   [4]u16
		win_pair: [MAX_PAIRS]u16
		active_ch: i8 = -1
		pair_idx:  i8 = -1
		reprobe_stage: u8 = 1
		reprobe_rem: int = 28
		err_streak: u32 = 0
		molt_count: u32 = 0
		gw_active := false

		// Reset live Glasswing organs
		if ag == .GW_WING_V3 {
			phx.phx_w3_reset(&sc.wing)
		}
		if ag == .GW_POLY_V3 || ag == .SWELL_HYBRID {
			phx.phx_pe3_reset(&sc.pe0, true, 256, 384)
			phx.phx_pe3_reset(&sc.pe1, true, 256, 384)
		}

		d_prev: u8 = 0
		for t in 0 ..< TICKS {
			ch, xr, x24, target := step_world(w, t, &d_prev, &w_rng, &n_rng)
			b0_pm1 := 1 if (target & 1) != 0 else -1
			b1_pm1 := 1 if (target & 2) != 0 else -1

			pred: u8 = 0
			solo_pred := solo_lut[xr] if solo_seen[xr] else u8(pc.pc_xorshift64(&c_rng) & 3)
			ch_preds: [4]u8
			pair_preds: [MAX_PAIRS]u8

			if ag == .PC_NATIVE || ag == .SWELL_HYBRID {
				for k in 0 ..< 4 {
					idx := (u32(xr) << 2) | u32(ch[k] & 3)
					ch_preds[k] = ch_lut[k][idx] if ch_seen[k][idx] else solo_pred
				}
				if reprobe_stage == 2 || pair_idx >= 0 {
					for p in 0 ..< MAX_PAIRS {
						a := PAIR_IDX[p][0]; b := PAIR_IDX[p][1]
						idx := (u32(xr) << 2) | u32((ch[a] ~ ch[b]) & 3)
						pair_preds[p] = pair_lut[p][idx] if pair_seen[p][idx] else solo_pred
					}
				}
			}

			switch ag {
			case .PC_NATIVE:
				if pair_idx >= 0 { pred = pair_preds[pair_idx] }
				else if active_ch >= 0 { pred = ch_preds[active_ch] }
				else { pred = solo_pred }
			case .GW_POLY_V3:
				p0 := phx.phx_pe3_step(&sc.pe0, x24, b0_pm1)
				p1 := phx.phx_pe3_step(&sc.pe1, x24, b1_pm1)
				pred = (u8(1) if p0 > 0 else 0) | ((u8(1) if p1 > 0 else 0) << 1)
			case .GW_WING_V3:
				gp := phx.phx_w3_step(&sc.wing, x24, 0, pack_y20(target))
				pred = u8(gp.word & 3)
			case .SWELL_HYBRID:
				if gw_active {
					p0 := phx.phx_pe3_step(&sc.pe0, x24, b0_pm1)
					p1 := phx.phx_pe3_step(&sc.pe1, x24, b1_pm1)
					pred = (u8(1) if p0 > 0 else 0) | ((u8(1) if p1 > 0 else 0) << 1)
				} else if pair_idx >= 0 {
					pred = pair_preds[pair_idx]
				} else if active_ch >= 0 {
					pred = ch_preds[active_ch]
				} else {
					pred = solo_pred
				}
			}

			hit := (pred == target)
			if t >= WARM_END {
				tot += 1
				if hit { hits += 1 }
			}
			if t >= LATE_START {
				ltot += 1
				if hit { lhits += 1 }
			}
			if w == .W5_ABA_CYCLE && t >= 1024 && t < 1152 {
				rtot += 1
				if hit { rhits += 1 }
			}

			// Update Perfect Cell native tables & membrane
			if ag == .PC_NATIVE || (ag == .SWELL_HYBRID && !gw_active) {
				win_solo = (win_solo << 1) | u16(solo_pred == target)
				win_main = (win_main << 1) | u16(hit)
				solo_lut[xr] = target; solo_seen[xr] = true
				for k in 0 ..< 4 {
					win_ch[k] = (win_ch[k] << 1) | u16(ch_preds[k] == target)
					idx := (u32(xr) << 2) | u32(ch[k] & 3)
					ch_lut[k][idx] = target; ch_seen[k][idx] = true
				}
				if reprobe_stage == 2 || pair_idx >= 0 {
					for p in 0 ..< MAX_PAIRS {
						win_pair[p] = (win_pair[p] << 1) | u16(pair_preds[p] == target)
						a := PAIR_IDX[p][0]; b := PAIR_IDX[p][1]
						idx := (u32(xr) << 2) | u32((ch[a] ~ ch[b]) & 3)
						pair_lut[p][idx] = target; pair_seen[p][idx] = true
					}
				}
				if reprobe_stage == 1 {
					reprobe_rem -= 1
					if reprobe_rem == 0 {
						solo_w := i32(pc.pc_popcnt16(win_solo))
						best_k: i8 = -1; best_v: i32 = 3
						for k in i8(0) ..< 4 {
							if vk := i32(pc.pc_popcnt16(win_ch[k])) - solo_w; vk > best_v { best_v = vk; best_k = k }
						}
						if best_k >= 0 {
							active_ch = best_k; pair_idx = -1; reprobe_stage = 0; err_streak = 0
						} else if molt_count == 0 {
							reprobe_stage = 2; reprobe_rem = 24
							for p in 0 ..< MAX_PAIRS { win_pair[p] = 0; for s in 0 ..< 16 { pair_seen[p][s] = false } }
						} else {
							active_ch = -1; pair_idx = -1; reprobe_stage = 0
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
							active_ch = -1; pair_idx = best_p; reprobe_stage = 0; err_streak = 0
						} else {
							// Stage-1 & Stage-2 BOTH failed!
							// SWELL_HYBRID wakes live Glasswing Poly V3 instead of giving up!
							if ag == .SWELL_HYBRID {
								gw_active = true
								row.gw_escalated += 1
							}
							molt_count += 1
							active_ch = -1; pair_idx = -1; reprobe_stage = 0
						}
					}
				} else {
					if active_ch >= 0 || pair_idx >= 0 {
						if !hit { err_streak += 1 } else { err_streak = 0 }
						if t > 48 && err_streak >= 3 && pc.pc_popcnt16(win_main) < 10 {
							active_ch = -1; pair_idx = -1
							for k in 0 ..< 4 { win_ch[k] = 0; for s in 0 ..< 16 { ch_seen[k][s] = false } }
							reprobe_stage = 1; reprobe_rem = 24; err_streak = 0
						}
					}
				}
			}
		}

		if ag == .GW_WING_V3 {
			row.vault_hits   += u32(sc.wing.vault.full_hits)
			row.t3_triggers  += u32(sc.wing.t3_triggers)
			row.cusum_alarms += u32(sc.wing.cusum_alarms)
		}
	}

	row.acc_pm     = pc.pc_permille(hits, tot)
	row.late_pm    = pc.pc_permille(lhits, ltot)
	if rtot > 0 { row.aba_ret_pm = pc.pc_permille(rhits, rtot) }
	return row
}

// ============================================================================
// Arena 2 · Glasswing Two-Speed CUSUM Inside Perfect Cell's Membrane
//   Compares native `err_streak >= 3` vs live `gw.gw_tsc_step` on:
//     S0_STAT_NOISE10 (10% random noise, ZERO real shift -> false alarms?)
//     S1_ABRUPT_FLIP  (instant law inversion at t=256)
//     S2_GRADUAL_RAMP (inversion probability ramps 0%->100% over t=256..511)
// ============================================================================
Cusum_Scenario :: enum u8 { S0_STAT_NOISE10, S1_ABRUPT_FLIP, S2_GRADUAL_RAMP }

Cusum_Row :: struct {
	scen:           Cusum_Scenario,
	use_gw_cusum:   bool,
	acc_pm:         u32,
	late_pm:        u32,
	reprobes:       u32,
	fast_alarms:    u32,
	slow_alarms:    u32,
}

run_arena2_cusum :: proc "contextless" (scen: Cusum_Scenario, use_gw_cusum: bool) -> Cusum_Row {
	row := Cusum_Row{scen = scen, use_gw_cusum = use_gw_cusum}
	hits, tot, lhits, ltot: u64
	T2 :: 768

	for seed in u64(0) ..< 16 {
		w_rng := 0xC050_0001 ~ (u64(scen) * 0x9E37_79B9_7F4A_7C15) ~ ((seed + 1) * 0xD1B5_4A32_D192_ED03)
		c_rng := 0xC050_BEEF ~ (u64(scen) * 0x517C_C1B7_2722_0A95) ~ ((seed + 1) * 0x94D0_49BB_1331_11EB)

		lut: [16]u8; seen: [16]bool
		tsc: gw.GW_Two_Speed_Cusum
		gw.gw_tsc_init(&tsc, 0)
		win_main: u16
		err_streak: u32 = 0
		lock_ticks: int = 0

		for t in 0 ..< T2 {
			xl := u8(pc.pc_xorshift64(&w_rng) & 3)
			xr := u8(pc.pc_xorshift64(&w_rng) & 3)
			inv := false
			switch scen {
			case .S0_STAT_NOISE10: inv = false
			case .S1_ABRUPT_FLIP:  inv = (t >= 256)
			case .S2_GRADUAL_RAMP:
				if t >= 512 { inv = true }
				else if t >= 256 {
					p := u32(t - 256) // 0..255
					inv = (u32(pc.pc_xorshift64(&w_rng) & 255) < p)
				}
			}
			target := joint_law(xl, xr, inv)
			if scen == .S0_STAT_NOISE10 && (pc.pc_xorshift64(&w_rng) & 15) == 0 {
				// ~6.25% stationary channel flip noise
				xl ~= 1
			}

			idx := (u32(xr) << 2) | u32(xl)
			pred := lut[idx] if seen[idx] else u8(pc.pc_xorshift64(&c_rng) & 3)
			hit := (pred == target)

			if t >= 64 {
				tot += 1
				if hit { hits += 1 }
			}
			if t >= 576 {
				ltot += 1
				if hit { lhits += 1 }
			}

			win_main = (win_main << 1) | u16(hit)
			lut[idx] = target; seen[idx] = true

			if !use_gw_cusum {
				if !hit { err_streak += 1 } else { err_streak = 0 }
				if t > 64 && err_streak >= 3 && pc.pc_popcnt16(win_main) < 10 {
					row.reprobes += 1
					for s in 0 ..< 16 { seen[s] = false }
					err_streak = 0
				}
			} else {
				lock_ticks += 1
				// Scale 1-tick miss to Glasswing's 20-bit word error scale (10 bits on miss, 0 on hit)
				we := 10 if !hit else 0
				alarm, lane := gw.gw_tsc_step(&tsc, we, 64, lock_ticks)
				if alarm {
					row.reprobes += 1
					if lane == 1 { row.fast_alarms += 1 } else { row.slow_alarms += 1 }
					for s in 0 ..< 16 { seen[s] = false }
					gw.gw_tsc_init(&tsc, 0)
					lock_ticks = 0
				}
			}
		}
	}
	row.acc_pm  = pc.pc_permille(hits, tot)
	row.late_pm = pc.pc_permille(lhits, ltot)
	return row
}
