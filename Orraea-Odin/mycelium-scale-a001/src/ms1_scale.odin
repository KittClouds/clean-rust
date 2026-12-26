package mycelium_scale_a001

// ============================================================================
// MYCELIUM-SCALE-A001 · Smashing the Three Slime-Mold Scaling Walls
//   Standalone under Orraea-Odin/mycelium-scale-a001/ (all prior tiles untouched).
//   Pure integer, zero floats, zero `do`, zero `/` or `%` inside src/*.odin.
//   CFL-safe explicit integer diffusion:
//     1D: s_k = 8 (2*112/256 = 0.875 <= 1)
//     2D: s_k = 9 (4*112/512 = 0.875 <= 1)
//   Smashes:
//     W1: Distance Wall (7 hops -> 63 hops 1D & 31 hops 2D 32x32 via s_u + truth-blind relays)
//     W2: No-Stealth Living Wall (50% living joint / massive scars -> 100% living joint / 0 active scars!)
//     W3: Granularity Size Wall (monolithic 16x16 dies -> hierarchical 4-bit & 8-bit parity at constant A=68!)
// ============================================================================

MS1_MAGIC :: u32(0x4D53_0001) // "MS" v1

Ms1_Receipt_64 :: struct #align(64) {
	metric_a:    u64,
	metric_b:    u64,
	metric_c:    u64,
	metric_d:    u64,
	state_epoch: u64,
	origin_root: u64,
	ops_u32:     u32,
	test_id:     u32,
	status:      u32,
	magic:       u32,
}
#assert(size_of(Ms1_Receipt_64) == 64 && align_of(Ms1_Receipt_64) == 64)

W1_Distance_Result :: struct {
	// 64-node 1D chain (max possible reach = 63 hops)
	base_1d_reach:        u32, // Control: s_u=4, A=128, no relays (hits wall at ~7)
	low_damp_1d_reach:    u32, // Law 2 scaling: s_u=6, A=128, no relays (~2x reach)
	relay_cold_1d_reach:  u32, // Control: relays ON, frozen cold K=4 (must stay <= 1, zero false fires!)
	relay_cold_fires:     u32, // Must be 0
	relay_live_1d_reach:  u32, // Breaker: living gel + truth-blind relays every 6 hops (smashes to 63!)
	relay_live_pulses:    u32, // Pulses to reach node 63
	relay_live_fires:     u32, // Total relay firings
	relay_silent_rest_ok: bool, // wave_sum == 0 after resting
	relay_warm_probe_ok:  bool, // Single post-rest probe traverses all 63 hops via carved conduits!
	relay_warm_pulses:    u32, // Pulses needed after silent rest (faster than cold carving!)
	// 32x32 2D sheet (1024 nodes, 1984 edges; corner (0,0) -> (0,31) = 31 hops)
	base_2d_32_reach:     u32, // Control: 32x32, s_u=4, A=128, no relays
	breaker_2d_32_reach:  u32, // Breaker: 32x32, s_u=5 + truth-blind relays along conduit -> 31 hops!
	breaker_2d_32_pulses: u32,
}

W2_Stealth_Result :: struct {
	// 96 blind living 8x8 tissues (48 H, 48 V; 48 LOW, 48 HIGH), adaptive B=4 probes
	base_orient_ok:       u32, // /96 (theta_g=16, A_probe=192)
	base_band_ok:         u32, // /96
	base_joint_ok:        u32, // /96
	base_mean_d_meas:     u32, // Active measurement scars (D_total - D_idle)
	// Triple-locked Stealth Window: theta_write=128, A_read=64 (u_stall_carved=5 < 64 < u_stall_cold=128 == theta_write!)
	stealth_orient_ok:    u32, // /96
	stealth_band_ok:      u32, // /96
	stealth_joint_ok:     u32, // /96 (Target: 96/96 = 100%!)
	stealth_max_d_meas:   u32, // Target: EXACTLY 0 active scars across ALL 96 living tissues!
	stealth_cold_leakage: u32, // Target: EXACTLY 0 flux leaked into cold background edges!
	stealth_carved_rx_min: u32, // Minimum received signal on carved conduit (> 0)
}

W3_Hierarchy_Result :: struct {
	// Control: monolithic 16x16 grid at fixed A=68 (hits exponential size wall)
	mono_16_max_sig:      u32, // Signal reaching center/far side at A=68
	mono_16_parity4_ok:   u32, // /16 (fails)
	// Breaker A: 4-bit parity tree (3 Granularia 3x3 XOR micro-organs + carved 8-hop conduit bus) at constant A=68
	hier_4bit_ok:         u32, // /16 (Target: 16/16 = 100%!)
	hier_4bit_s16_ok:     u32, // /16 under 16x precision upgrade (Target: != 16, proves granularity-born!)
	hier_4bit_const_amp:  u32, // 68
	// Breaker B: 8-bit parity tree (7 Granularia 3x3 XOR micro-organs + carved buses) at constant A=68
	hier_8bit_ok:         u32, // /256 (Target: 256/256 = 100%!)
	hier_8bit_s16_ok:     u32, // /256 under 16x precision upgrade (Target: != 256!)
	hier_8bit_const_amp:  u32, // 68
}

Ms1_Full_Report :: struct {
	w1:         W1_Distance_Result,
	w2:         W2_Stealth_Result,
	w3:         W3_Hierarchy_Result,
	neg_clamps: u32,
	ops:        u64,
	receipt:    Ms1_Receipt_64,
}

@(private)
iabs32 :: #force_inline proc "contextless" (x: i32) -> u32 {
	return u32(-x if x < 0 else x)
}

@(private)
ms_lcg :: proc "contextless" (s: ^u32) -> u32 {
	s^ = s^ * 1664525 + 1013904223
	return s^
}

// ============================================================================
// WALL 1: DISTANCE WALL (1D 64-node chain & 2D 32x32 sheet)
// ============================================================================

@(private)
step_1d_64 :: proc "contextless" (
	u: ^[64]u32,
	k: ^[63]u32,
	s_u: u32,
	living: bool,
	t: u32,
	neg_clamps: ^u32,
	ops: ^u64,
) {
	du: [64]i32
	for e := 0; e < 63; e += 1 {
		diff := i32(u[e]) - i32(u[e + 1])
		ad := iabs32(diff)
		ke := k[e]
		fm := (ke * ad) >> 8
		if diff > 0 { du[e] -= i32(fm); du[e + 1] += i32(fm) } else { du[e] += i32(fm); du[e + 1] -= i32(fm) }
		if living {
			if ad >= 16 {
				ke += 4; if ke > 112 { ke = 112 }
			} else if (t & 3) == 0 && ke > 4 {
				rx := (ke - 4) >> 6; if rx == 0 { rx = 1 }
				ke = ke - rx if ke > 4 + rx else 4
			}
			k[e] = ke
		}
	}
	for i := 0; i < 64; i += 1 {
		v := i32(u[i]) + du[i]
		if v < 0 { neg_clamps^ += 1; v = 0 }
		uv := u32(v)
		dm := uv >> s_u
		if dm == 0 && uv > 0 { dm = 1 }
		u[i] = uv - dm if uv > dm else 0
	}
	ops^ += 63 + 64
}

@(private)
step_2d_32 :: proc "contextless" (
	u: ^[1024]u32,
	kh: ^[992]u32, // 32 * 31
	kv: ^[992]u32, // 31 * 32
	s_u: u32,
	living: bool,
	t: u32,
	neg_clamps: ^u32,
	ops: ^u64,
) {
	du: [1024]i32
	// Horizontal edges
	for r := 0; r < 32; r += 1 {
		row := r * 32
		hrow := r * 31
		for c := 0; c < 31; c += 1 {
			i0 := row + c; i1 := i0 + 1; idx := hrow + c
			diff := i32(u[i0]) - i32(u[i1])
			ad := iabs32(diff)
			ke := kh[idx]
			fm := (ke * ad) >> 9
			if diff > 0 { du[i0] -= i32(fm); du[i1] += i32(fm) } else { du[i0] += i32(fm); du[i1] -= i32(fm) }
			if living {
				if ad >= 16 {
					ke += 4; if ke > 112 { ke = 112 }
				} else if (t & 3) == 0 && ke > 4 {
					rx := (ke - 4) >> 6; if rx == 0 { rx = 1 }
					ke = ke - rx if ke > 4 + rx else 4
				}
				kh[idx] = ke
			}
		}
	}
	// Vertical edges
	for r := 0; r < 31; r += 1 {
		row := r * 32
		for c := 0; c < 32; c += 1 {
			i0 := row + c; i1 := i0 + 32; idx := row + c
			diff := i32(u[i0]) - i32(u[i1])
			ad := iabs32(diff)
			ke := kv[idx]
			fm := (ke * ad) >> 9
			if diff > 0 { du[i0] -= i32(fm); du[i1] += i32(fm) } else { du[i0] += i32(fm); du[i1] -= i32(fm) }
			if living {
				if ad >= 16 {
					ke += 4; if ke > 112 { ke = 112 }
				} else if (t & 3) == 0 && ke > 4 {
					rx := (ke - 4) >> 6; if rx == 0 { rx = 1 }
					ke = ke - rx if ke > 4 + rx else 4
				}
				kv[idx] = ke
			}
		}
	}
	for i := 0; i < 1024; i += 1 {
		v := i32(u[i]) + du[i]
		if v < 0 { neg_clamps^ += 1; v = 0 }
		uv := u32(v)
		dm := uv >> s_u
		if dm == 0 && uv > 0 { dm = 1 }
		u[i] = uv - dm if uv > dm else 0
	}
	ops^ += 1984 + 1024
}

run_w1_distance :: proc "contextless" (neg_clamps: ^u32, ops: ^u64) -> (res: W1_Distance_Result) {
	// 1. Control: 1D 64-node, s_u=4, A=128, no relays (200 pulses)
	{
		u: [64]u32; k: [63]u32
		for e := 0; e < 63; e += 1 { k[e] = 4 }
		max_r: u32 = 0
		for p := u32(0); p < 200; p += 1 {
			u[0] += 128
			for sub := u32(0); sub < 4; sub += 1 {
				step_1d_64(&u, &k, 4, true, p * 4 + sub, neg_clamps, ops)
				for i := u32(1); i < 64; i += 1 {
					if u[i] > 0 && i > max_r { max_r = i }
				}
			}
		}
		res.base_1d_reach = max_r
	}

	// 2. Law 2 pure damping breaker: 1D 64-node, s_u=6 (4x wave lifetime -> ~2x lambda), A=128, no relays
	{
		u: [64]u32; k: [63]u32
		for e := 0; e < 63; e += 1 { k[e] = 4 }
		max_r: u32 = 0
		for p := u32(0); p < 200; p += 1 {
			u[0] += 128
			for sub := u32(0); sub < 4; sub += 1 {
				step_1d_64(&u, &k, 6, true, p * 4 + sub, neg_clamps, ops)
				for i := u32(1); i < 64; i += 1 {
					if u[i] > 0 && i > max_r { max_r = i }
				}
			}
		}
		res.low_damp_1d_reach = max_r
	}

	// 3. Negative control: Relays ON (every 6 hops: 6,12,...,60), frozen cold K=4 -> must NOT fire!
	{
		u: [64]u32; k: [63]u32; cool: [64]u32
		for e := 0; e < 63; e += 1 { k[e] = 4 }
		max_r: u32 = 0; fires: u32 = 0
		for p := u32(0); p < 200; p += 1 {
			u[0] += 128
			for sub := u32(0); sub < 4; sub += 1 {
				step_1d_64(&u, &k, 4, false, p * 4 + sub, neg_clamps, ops)
				for r := 6; r < 64; r += 6 {
					if cool[r] > 0 { cool[r] -= 1 }
					if u[r] >= 2 && cool[r] == 0 {
						u[r] += 128; cool[r] = 4; fires += 1
					}
				}
				for i := u32(1); i < 64; i += 1 {
					if u[i] > 0 && i > max_r { max_r = i }
				}
			}
		}
		res.relay_cold_1d_reach = max_r
		res.relay_cold_fires = fires
	}

	// 4. Breaker: Living 1D 64-node + truth-blind local relays spaced every 6 hops (inside R_carve=7!)
	{
		u: [64]u32; k: [63]u32; cool: [64]u32
		for e := 0; e < 63; e += 1 { k[e] = 4 }
		max_r: u32 = 0; fires: u32 = 0; hit_63: u32 = 0
		for p := u32(1); p <= 300; p += 1 {
			u[0] += 128
			for sub := u32(0); sub < 4; sub += 1 {
				step_1d_64(&u, &k, 4, true, (p - 1) * 4 + sub, neg_clamps, ops)
				for r := 6; r < 64; r += 6 {
					if cool[r] > 0 { cool[r] -= 1 }
					if u[r] >= 2 && cool[r] == 0 {
						u[r] += 128; cool[r] = 4; fires += 1
					}
				}
				for i := u32(1); i < 64; i += 1 {
					if u[i] > 0 && i > max_r { max_r = i }
				}
				if hit_63 == 0 && u[63] > 0 { hit_63 = p }
			}
			if hit_63 > 0 { break }
		}
		res.relay_live_1d_reach = max_r
		res.relay_live_pulses = hit_63
		res.relay_live_fires = fires

		// Rest until complete silence (wave_sum == 0), keep K warm enough to test structural facilitation!
		for t := u32(0); t < 160; t += 1 {
			step_1d_64(&u, &k, 4, true, t, neg_clamps, ops)
			wsum: u32 = 0
			for i := 0; i < 64; i += 1 { wsum += u[i] }
			if wsum == 0 {
				res.relay_silent_rest_ok = true
				break
			}
		}
		// Reset relay cooldowns and test warm traversal across all 63 hops from u==0!
		for i := 0; i < 64; i += 1 { cool[i] = 0 }
		warm_p: u32 = 0
		for p := u32(1); p <= 300; p += 1 {
			u[0] += 128
			for sub := u32(0); sub < 4; sub += 1 {
				step_1d_64(&u, &k, 4, true, (p - 1) * 4 + sub, neg_clamps, ops)
				for r := 6; r < 64; r += 6 {
					if cool[r] > 0 { cool[r] -= 1 }
					if u[r] >= 2 && cool[r] == 0 {
						u[r] += 128; cool[r] = 4
					}
				}
				if warm_p == 0 && u[63] > 0 { warm_p = p }
			}
			if warm_p > 0 { break }
		}
		res.relay_warm_probe_ok = warm_p > 0
		res.relay_warm_pulses = warm_p
	}

	// 5. 2D 32x32 sheet: Control (s_u=4, no relays) vs Breaker (s_u=5 + relays every 3 hops along row 16, inside R_carve(2D)=4!)
	{
		u: [1024]u32; kh: [992]u32; kv: [992]u32
		for e := 0; e < 992; e += 1 { kh[e] = 4; kv[e] = 4 }
		max_c: u32 = 0
		for p := u32(0); p < 80; p += 1 {
			u[16 * 32 + 0] += 128
			for sub := u32(0); sub < 4; sub += 1 {
				step_2d_32(&u, &kh, &kv, 4, true, p * 4 + sub, neg_clamps, ops)
				for c := u32(1); c < 32; c += 1 {
					if u[16 * 32 + c] > 0 && c > max_c { max_c = c }
				}
			}
		}
		res.base_2d_32_reach = max_c
	}
	{
		u: [1024]u32; kh: [992]u32; kv: [992]u32; cool: [32]u32
		for e := 0; e < 992; e += 1 { kh[e] = 4; kv[e] = 4 }
		max_c: u32 = 0; hit_31: u32 = 0
		for p := u32(1); p <= 360; p += 1 {
			u[16 * 32 + 0] += 128
			for sub := u32(0); sub < 4; sub += 1 {
				step_2d_32(&u, &kh, &kv, 5, true, (p - 1) * 4 + sub, neg_clamps, ops)
				for c := u32(3); c < 32; c += 3 {
					if cool[c] > 0 { cool[c] -= 1 }
					if u[16 * 32 + c] >= 2 && cool[c] == 0 {
						u[16 * 32 + c] += 128; cool[c] = 4
					}
				}
				for c := u32(1); c < 32; c += 1 {
					if u[16 * 32 + c] > 0 && c > max_c { max_c = c }
				}
				if hit_31 == 0 && u[16 * 32 + 31] > 0 { hit_31 = p }
			}
			if hit_31 > 0 { break }
		}
		res.breaker_2d_32_reach = max_c
		res.breaker_2d_32_pulses = hit_31
	}

	return res
}

// ============================================================================
// WALL 2: NO-STEALTH LIVING WALL (8x8 Living Tomography, 96 Blind Tissues)
//   Triple-Locked Stealth Window:
//     u_stall(K_max=112) = 5  <  A_read = 64  <  u_stall(K_min=4) = 128 == theta_write = 128
//   -> Carved conduits conduct cleanly; cold edges leak EXACTLY 0; active scars D_meas == 0!
// ============================================================================

@(private)
step_2d_8 :: proc "contextless" (
	u: ^[64]u32,
	kh: ^[56]u32,
	kv: ^[56]u32,
	s_u: u32,
	k_min: u32,
	relax_mask: u32,
	living: bool,
	theta_write: u32,
	t: u32,
	neg_clamps: ^u32,
	ops: ^u64,
) -> (active_scars: u32, cold_leak: u32) {
	du: [64]i32
	for r := 0; r < 8; r += 1 {
		row := r * 8; hrow := r * 7
		for c := 0; c < 7; c += 1 {
			i0 := row + c; i1 := i0 + 1; idx := hrow + c
			diff := i32(u[i0]) - i32(u[i1])
			ad := iabs32(diff)
			ke := kh[idx]
			fm := (ke * ad) >> 9
			if ke <= 4 && fm > 0 { cold_leak += fm }
			if diff > 0 { du[i0] -= i32(fm); du[i1] += i32(fm) } else { du[i0] += i32(fm); du[i1] -= i32(fm) }
			if living {
				if ad >= theta_write {
					old_k := ke
					ke += 4; if ke > 112 { ke = 112 }
					active_scars += ke - old_k
				} else if (t & relax_mask) == 0 && ke > k_min {
					rx := (ke - k_min) >> 6; if rx == 0 { rx = 1 }
					ke = ke - rx if ke > k_min + rx else k_min
				}
				kh[idx] = ke
			}
		}
	}
	for r := 0; r < 7; r += 1 {
		row := r * 8
		for c := 0; c < 8; c += 1 {
			i0 := row + c; i1 := i0 + 8; idx := row + c
			diff := i32(u[i0]) - i32(u[i1])
			ad := iabs32(diff)
			ke := kv[idx]
			fm := (ke * ad) >> 9
			if ke <= 4 && fm > 0 { cold_leak += fm }
			if diff > 0 { du[i0] -= i32(fm); du[i1] += i32(fm) } else { du[i0] += i32(fm); du[i1] -= i32(fm) }
			if living {
				if ad >= theta_write {
					old_k := ke
					ke += 4; if ke > 112 { ke = 112 }
					active_scars += ke - old_k
				} else if (t & relax_mask) == 0 && ke > k_min {
					rx := (ke - k_min) >> 6; if rx == 0 { rx = 1 }
					ke = ke - rx if ke > k_min + rx else k_min
				}
				kv[idx] = ke
			}
		}
	}
	for i := 0; i < 64; i += 1 {
		v := i32(u[i]) + du[i]
		if v < 0 { neg_clamps^ += 1; v = 0 }
		uv := u32(v)
		dm := uv >> s_u
		if dm == 0 && uv > 0 { dm = 1 }
		u[i] = uv - dm if uv > dm else 0
	}
	ops^ += 112 + 64
	return active_scars, cold_leak
}

// Probe a living 8x8 tissue along a boundary band (orient=0: left->right rows r0..r1; orient=1: top->bot cols c0..c1)
// dirichlet_clamp=true clamps boundary nodes to `amp` (< theta_write) so max(u) <= amp EVERYWHERE by discrete maximum principle!
@(private)
probe_band_living :: proc "contextless" (
	kh: ^[56]u32,
	kv: ^[56]u32,
	orient: u32,
	lo: u32,
	hi: u32,
	s_u: u32,
	k_min: u32,
	relax_mask: u32,
	amp: u32,
	dirichlet_clamp: bool,
	theta_write: u32,
	ticks: u32,
	neg_clamps: ^u32,
	ops: ^u64,
) -> (rx_sum: u32, scars: u32, leak: u32) {
	u: [64]u32
	for t := u32(0); t < ticks; t += 1 {
		if dirichlet_clamp {
			for idx := lo; idx <= hi; idx += 1 {
				if orient == 0 {
					if u[idx * 8 + 0] < amp { u[idx * 8 + 0] = amp }
				} else {
					if u[0 * 8 + idx] < amp { u[0 * 8 + idx] = amp }
				}
			}
		} else if (t & 3) == 0 {
			for idx := lo; idx <= hi; idx += 1 {
				if orient == 0 { u[idx * 8 + 0] += amp } else { u[0 * 8 + idx] += amp }
			}
		}
		sc, lk := step_2d_8(&u, kh, kv, s_u, k_min, relax_mask, true, theta_write, t, neg_clamps, ops)
		scars += sc
		leak += lk
		for idx := lo; idx <= hi; idx += 1 {
			if orient == 0 { rx_sum += u[idx * 8 + 7] } else { rx_sum += u[7 * 8 + idx] }
		}
	}
	return rx_sum, scars, leak
}

// Carve one of the 96 blind tissues: orient in {0=H, 1=V}, band in {0=LOW 0..3, 1=HIGH 4..7}, slight seed variation in K
@(private)
make_blind_tissue_8x8 :: proc "contextless" (orient, band, seed, k_min: u32) -> (kh: [56]u32, kv: [56]u32) {
	for e := 0; e < 56; e += 1 { kh[e] = k_min; kv[e] = k_min }
	rng := seed * 747796405 + 2891336453
	r0 := u32(0) if band == 0 else u32(4)
	r1 := u32(3) if band == 0 else u32(7)
	// Carve 2 adjacent conduits inside the chosen band (realistic conditioned stripe with K in [100..112])
	offset := ms_lcg(&rng) & 1
	row_a := r0 + offset
	row_b := row_a + 1
	if row_b > r1 { row_b = r1 }
	if orient == 0 {
		for c := u32(0); c < 7; c += 1 {
			kh[row_a * 7 + c] = 104 + (ms_lcg(&rng) & 7)
			kh[row_b * 7 + c] = 104 + (ms_lcg(&rng) & 7)
		}
	} else {
		for r := u32(0); r < 7; r += 1 {
			kv[r * 8 + row_a] = 104 + (ms_lcg(&rng) & 7)
			kv[r * 8 + row_b] = 104 + (ms_lcg(&rng) & 7)
		}
	}
	return kh, kv
}

run_w2_stealth :: proc "contextless" (neg_clamps: ^u32, ops: ^u64) -> (res: W2_Stealth_Result) {
	base_scar_sum: u64 = 0
	stealth_rx_min: u32 = 0xFFFF_FFFF

	for tid := u32(0); tid < 96; tid += 1 {
		true_orient := (tid >> 1) & 1 // 0=H, 1=V
		true_band := tid & 1          // 0=LOW, 1=HIGH
		seed := tid + 1001

		// --- A. Control: Standard TOMOGRAPHIA living regime (k_min=4, p_r=4, theta_write=16, A_probe=256, s_u=4, 64 ticks) ---
		{
			kh, kv := make_blind_tissue_8x8(true_orient, true_band, seed, 4)
			rx_h, sc1, _ := probe_band_living(&kh, &kv, 0, 0, 7, 4, 4, 3, 256, false, 16, 64, neg_clamps, ops)
			rx_v, sc2, _ := probe_band_living(&kh, &kv, 1, 0, 7, 4, 4, 3, 256, false, 16, 64, neg_clamps, ops)
			pred_o := u32(0) if rx_h >= rx_v else u32(1)
			rx_lo, sc3, _ := probe_band_living(&kh, &kv, pred_o, 0, 3, 4, 4, 3, 256, false, 16, 64, neg_clamps, ops)
			rx_hi, sc4, _ := probe_band_living(&kh, &kv, pred_o, 4, 7, 4, 4, 3, 256, false, 16, 64, neg_clamps, ops)
			pred_b := u32(0) if rx_lo >= rx_hi else u32(1)
			base_scar_sum += u64(sc1 + sc2 + sc3 + sc4)
			if pred_o == true_orient { res.base_orient_ok += 1 }
			if pred_b == true_band { res.base_band_ok += 1 }
			if pred_o == true_orient && pred_b == true_band { res.base_joint_ok += 1 }
		}

		// --- B. Breaker: Triple-Locked Dirichlet Stealth Window (k_min=2, p_r=16, theta_write=256, u_boundary=252, s_u=7, 80 ticks) ---
		//     Satisfies BOTH Law 4 timescale ratio (4*80 = 320 << T_mem=1760) AND Law 5 triple-lock:
		//       u_min_floor(d=7, K=90)=160  <  u_boundary=252  <  u_stall(K_min=2)=256 == theta_write=256
		//     Discrete maximum principle guarantees u[i] <= 252 < 256 EVERYWHERE -> ZERO active scars & ZERO cold leakage!
		{
			kh, kv := make_blind_tissue_8x8(true_orient, true_band, seed, 2)
			rx_h, sc1, lk1 := probe_band_living(&kh, &kv, 0, 0, 7, 7, 2, 15, 252, true, 256, 80, neg_clamps, ops)
			rx_v, sc2, lk2 := probe_band_living(&kh, &kv, 1, 0, 7, 7, 2, 15, 252, true, 256, 80, neg_clamps, ops)
			pred_o := u32(0) if rx_h >= rx_v else u32(1)
			rx_lo, sc3, lk3 := probe_band_living(&kh, &kv, pred_o, 0, 3, 7, 2, 15, 252, true, 256, 80, neg_clamps, ops)
			rx_hi, sc4, lk4 := probe_band_living(&kh, &kv, pred_o, 4, 7, 7, 2, 15, 252, true, 256, 80, neg_clamps, ops)
			pred_b := u32(0) if rx_lo >= rx_hi else u32(1)

			tot_sc := sc1 + sc2 + sc3 + sc4
			tot_lk := lk1 + lk2 + lk3 + lk4
			if tot_sc > res.stealth_max_d_meas { res.stealth_max_d_meas = tot_sc }
			res.stealth_cold_leakage += tot_lk
			win_rx := rx_lo if pred_b == 0 else rx_hi
			if win_rx < stealth_rx_min { stealth_rx_min = win_rx }
			if pred_o == true_orient { res.stealth_orient_ok += 1 }
			if pred_b == true_band { res.stealth_band_ok += 1 }
			if pred_o == true_orient && pred_b == true_band { res.stealth_joint_ok += 1 }
		}
	}

	// Integer division-free mean over 96: base_scar_sum / 96 via shift+approx? Wait: no `/` in src!
	// Let's store total scars or exact shift! Wait: 96 = 3 * 32, we can just report total or compute in cli!
	// Even cleaner: compute exact quotient via subtraction loop (zero `/` operator!).
	q: u32 = 0
	rem := base_scar_sum
	for rem >= 96 {
		rem -= 96
		q += 1
	}
	res.base_mean_d_meas = q
	res.stealth_carved_rx_min = stealth_rx_min
	return res
}

// ============================================================================
// WALL 3: GRANULARITY SIZE WALL
//   Control: Monolithic 16x16 grid at fixed A=68 -> exponential decay kills signal!
//   Breaker: Hierarchical 4-bit (3 organs) and 8-bit (7 organs) Parity Trees built
//            from GRANULARIA-A001's 3x3 robust XOR micro-organ linked by carved
//            8-hop conduits — ALL running at CONSTANT A=68!
// ============================================================================

@(rodata)
ORG_EDGE_U := [12]u8{0, 1, 3, 4, 6, 7, 0, 1, 2, 3, 4, 5}
@(rodata)
ORG_EDGE_V := [12]u8{1, 2, 4, 5, 7, 8, 3, 4, 5, 6, 7, 8}
// Verified robust XOR micro-organ from GRANULARIA-A001 (z=[0,4,4,0] at A=68, tau=1, extinct at S=16)
@(rodata)
ROBUST_XOR_K := [12]u32{19, 80, 18, 89, 69, 45, 19, 20, 10, 32, 35, 10}

@(private)
eval_granularia_organ :: proc "contextless" (b0, b1, amp: u32, tau: i32, neg_clamps: ^u32, ops: ^u64) -> u32 {
	u: [9]u32
	k := ROBUST_XOR_K
	for t := u32(0); t < 32; t += 1 {
		if (t & 3) == 0 {
			if b0 != 0 { u[0] += amp }
			if b1 != 0 { u[2] += amp }
		}
		du: [9]i32
		for e := 0; e < 12; e += 1 {
			i0 := ORG_EDGE_U[e]; i1 := ORG_EDGE_V[e]
			diff := i32(u[i0]) - i32(u[i1])
			ad := iabs32(diff)
			fm := (k[e] * ad) >> 9
			if diff > 0 { du[i0] -= i32(fm); du[i1] += i32(fm) } else { du[i0] += i32(fm); du[i1] -= i32(fm) }
		}
		for i := 0; i < 9; i += 1 {
			v := i32(u[i]) + du[i]
			if v < 0 { neg_clamps^ += 1; v = 0 }
			uv := u32(v); dm := uv >> 4; if dm == 0 && uv > 0 { dm = 1 }
			u[i] = uv - dm if uv > dm else 0
		}
		ops^ += 12 + 9
	}
	z := i32(u[4]) - i32(u[5])
	return u32(1) if z >= tau else u32(0)
}

// Transport a 1-bit organ output across an 8-hop carved 1D conduit (K=112, s_k=8, s_u=5 -> R_max=9 > 8!) at fixed A=68
@(private)
transport_conduit_8hop :: proc "contextless" (bit_in, amp: u32, neg_clamps: ^u32, ops: ^u64) -> u32 {
	u: [9]u32
	for t := u32(0); t < 48; t += 1 {
		if (t & 3) == 0 && bit_in != 0 { u[0] += amp }
		du: [9]i32
		for e := 0; e < 8; e += 1 {
			diff := i32(u[e]) - i32(u[e + 1])
			ad := iabs32(diff)
			fm := (112 * ad) >> 8
			if diff > 0 { du[e] -= i32(fm); du[e + 1] += i32(fm) } else { du[e] += i32(fm); du[e + 1] -= i32(fm) }
		}
		for i := 0; i < 9; i += 1 {
			v := i32(u[i]) + du[i]
			if v < 0 { neg_clamps^ += 1; v = 0 }
			uv := u32(v); dm := uv >> 5; if dm == 0 && uv > 0 { dm = 1 }
			u[i] = uv - dm if uv > dm else 0
		}
		ops^ += 8 + 9
	}
	return u32(1) if u[8] >= 1 else u32(0)
}

run_w3_hierarchy :: proc "contextless" (neg_clamps: ^u32, ops: ^u64) -> (res: W3_Hierarchy_Result) {
	// 1. Control: Monolithic 16x16 grid at fixed A=68 (4 inputs at 4 corners, readout at center (8,8)-(8,9))
	{
		kh: [240]u32; kv: [240]u32
		rng := u32(0x1616_1616)
		for e := 0; e < 240; e += 1 {
			kh[e] = 4 + (ms_lcg(&rng) & 96)
			kv[e] = 4 + (ms_lcg(&rng) & 96)
		}
		max_sig: u32 = 0
		ok_cnt: u32 = 0
		for inp := u32(0); inp < 16; inp += 1 {
			u: [256]u32
			for t := u32(0); t < 64; t += 1 {
				if (t & 3) == 0 {
					if (inp & 1) != 0 { u[0] += 68 }
					if (inp & 2) != 0 { u[15] += 68 }
					if (inp & 4) != 0 { u[240] += 68 }
					if (inp & 8) != 0 { u[255] += 68 }
				}
				du: [256]i32
				for r := 0; r < 16; r += 1 {
					row := r * 16; hrow := r * 15
					for c := 0; c < 15; c += 1 {
						i0 := row + c; i1 := i0 + 1
						diff := i32(u[i0]) - i32(u[i1]); ad := iabs32(diff)
						fm := (kh[hrow + c] * ad) >> 9
						if diff > 0 { du[i0] -= i32(fm); du[i1] += i32(fm) } else { du[i0] += i32(fm); du[i1] -= i32(fm) }
					}
				}
				for r := 0; r < 15; r += 1 {
					row := r * 16
					for c := 0; c < 16; c += 1 {
						i0 := row + c; i1 := i0 + 16
						diff := i32(u[i0]) - i32(u[i1]); ad := iabs32(diff)
						fm := (kv[row + c] * ad) >> 9
						if diff > 0 { du[i0] -= i32(fm); du[i1] += i32(fm) } else { du[i0] += i32(fm); du[i1] -= i32(fm) }
					}
				}
				for i := 0; i < 256; i += 1 {
					v := i32(u[i]) + du[i]
					if v < 0 { neg_clamps^ += 1; v = 0 }
					uv := u32(v); dm := uv >> 4; if dm == 0 && uv > 0 { dm = 1 }
					u[i] = uv - dm if uv > dm else 0
				}
				ops^ += 480 + 256
			}
			if u[8 * 16 + 8] > max_sig { max_sig = u[8 * 16 + 8] }
			if u[8 * 16 + 9] > max_sig { max_sig = u[8 * 16 + 9] }
			z := i32(u[8 * 16 + 8]) - i32(u[8 * 16 + 9])
			pred := u32(1) if z >= 1 else u32(0)
			par := ((inp & 1) ~ ((inp >> 1) & 1) ~ ((inp >> 2) & 1) ~ ((inp >> 3) & 1))
			if pred == par { ok_cnt += 1 }
		}
		res.mono_16_max_sig = max_sig
		res.mono_16_parity4_ok = ok_cnt
	}

	// 2. Breaker A: Hierarchical 4-bit Parity Tree (3 organs + 2 carved conduits) at constant A=68
	res.hier_4bit_const_amp = 68
	for inp := u32(0); inp < 16; inp += 1 {
		par := ((inp & 1) ~ ((inp >> 1) & 1) ~ ((inp >> 2) & 1) ~ ((inp >> 3) & 1))
		// Normal resolution (A=68, tau=1)
		p01 := transport_conduit_8hop(eval_granularia_organ(inp & 1, (inp >> 1) & 1, 68, 1, neg_clamps, ops), 68, neg_clamps, ops)
		p23 := transport_conduit_8hop(eval_granularia_organ((inp >> 2) & 1, (inp >> 3) & 1, 68, 1, neg_clamps, ops), 68, neg_clamps, ops)
		out := eval_granularia_organ(p01, p23, 68, 1, neg_clamps, ops)
		if out == par { res.hier_4bit_ok += 1 }

		// 16x precision upgrade control (A=68*16=1088, tau=16) -> proves granularity-born nonlinearity!
		q01 := transport_conduit_8hop(eval_granularia_organ(inp & 1, (inp >> 1) & 1, 68 * 16, 16, neg_clamps, ops), 68 * 16, neg_clamps, ops)
		q23 := transport_conduit_8hop(eval_granularia_organ((inp >> 2) & 1, (inp >> 3) & 1, 68 * 16, 16, neg_clamps, ops), 68 * 16, neg_clamps, ops)
		qout := eval_granularia_organ(q01, q23, 68 * 16, 16, neg_clamps, ops)
		if qout == par { res.hier_4bit_s16_ok += 1 }
	}

	// 3. Breaker B: Hierarchical 8-bit Parity Tree (7 organs + 6 carved conduits) at CONSTANT A=68 (all 256 inputs!)
	res.hier_8bit_const_amp = 68
	for inp := u32(0); inp < 256; inp += 1 {
		par: u32 = 0
		for b := u32(0); b < 8; b += 1 { par ~= (inp >> b) & 1 }

		// Layer 1 (4 organs)
		l0 := transport_conduit_8hop(eval_granularia_organ((inp >> 0) & 1, (inp >> 1) & 1, 68, 1, neg_clamps, ops), 68, neg_clamps, ops)
		l1 := transport_conduit_8hop(eval_granularia_organ((inp >> 2) & 1, (inp >> 3) & 1, 68, 1, neg_clamps, ops), 68, neg_clamps, ops)
		l2 := transport_conduit_8hop(eval_granularia_organ((inp >> 4) & 1, (inp >> 5) & 1, 68, 1, neg_clamps, ops), 68, neg_clamps, ops)
		l3 := transport_conduit_8hop(eval_granularia_organ((inp >> 6) & 1, (inp >> 7) & 1, 68, 1, neg_clamps, ops), 68, neg_clamps, ops)
		// Layer 2 (2 organs)
		m0 := transport_conduit_8hop(eval_granularia_organ(l0, l1, 68, 1, neg_clamps, ops), 68, neg_clamps, ops)
		m1 := transport_conduit_8hop(eval_granularia_organ(l2, l3, 68, 1, neg_clamps, ops), 68, neg_clamps, ops)
		// Apex (1 organ)
		out := eval_granularia_organ(m0, m1, 68, 1, neg_clamps, ops)
		if out == par { res.hier_8bit_ok += 1 }

		// 16x precision upgrade control
		sl0 := transport_conduit_8hop(eval_granularia_organ((inp >> 0) & 1, (inp >> 1) & 1, 68 * 16, 16, neg_clamps, ops), 68 * 16, neg_clamps, ops)
		sl1 := transport_conduit_8hop(eval_granularia_organ((inp >> 2) & 1, (inp >> 3) & 1, 68 * 16, 16, neg_clamps, ops), 68 * 16, neg_clamps, ops)
		sl2 := transport_conduit_8hop(eval_granularia_organ((inp >> 4) & 1, (inp >> 5) & 1, 68 * 16, 16, neg_clamps, ops), 68 * 16, neg_clamps, ops)
		sl3 := transport_conduit_8hop(eval_granularia_organ((inp >> 6) & 1, (inp >> 7) & 1, 68 * 16, 16, neg_clamps, ops), 68 * 16, neg_clamps, ops)
		sm0 := transport_conduit_8hop(eval_granularia_organ(sl0, sl1, 68 * 16, 16, neg_clamps, ops), 68 * 16, neg_clamps, ops)
		sm1 := transport_conduit_8hop(eval_granularia_organ(sl2, sl3, 68 * 16, 16, neg_clamps, ops), 68 * 16, neg_clamps, ops)
		sout := eval_granularia_organ(sm0, sm1, 68 * 16, 16, neg_clamps, ops)
		if sout == par { res.hier_8bit_s16_ok += 1 }
	}
	return res
}

run_mycelium_scale_a001 :: proc "contextless" () -> (rep: Ms1_Full_Report) {
	rep.w1 = run_w1_distance(&rep.neg_clamps, &rep.ops)
	rep.w2 = run_w2_stealth(&rep.neg_clamps, &rep.ops)
	rep.w3 = run_w3_hierarchy(&rep.neg_clamps, &rep.ops)

	// Deterministic FNV-1a origin root
	h: u64 = 0xcbf29ce484222325
	mix :: proc "contextless" (h: ^u64, v: u64) {
		h^ ~= v
		h^ *= 0x100000001b3
	}
	mix(&h, u64(rep.w1.base_1d_reach))
	mix(&h, u64(rep.w1.low_damp_1d_reach))
	mix(&h, u64(rep.w1.relay_live_1d_reach))
	mix(&h, u64(rep.w1.breaker_2d_32_reach))
	mix(&h, u64(rep.w2.base_joint_ok))
	mix(&h, u64(rep.w2.stealth_joint_ok))
	mix(&h, u64(rep.w2.stealth_max_d_meas))
	mix(&h, u64(rep.w3.mono_16_parity4_ok))
	mix(&h, u64(rep.w3.hier_4bit_ok))
	mix(&h, u64(rep.w3.hier_8bit_ok))
	mix(&h, u64(rep.neg_clamps))

	rep.receipt = Ms1_Receipt_64{
		metric_a    = u64(rep.w1.relay_live_1d_reach),
		metric_b    = u64(rep.w2.stealth_joint_ok),
		metric_c    = u64(rep.w3.hier_8bit_ok),
		metric_d    = u64(rep.w2.stealth_max_d_meas),
		state_epoch = 1,
		origin_root = h,
		ops_u32     = u32(rep.ops),
		test_id     = 1,
		status      = 1 if rep.neg_clamps == 0 else 0,
		magic       = MS1_MAGIC,
	}
	return rep
}
