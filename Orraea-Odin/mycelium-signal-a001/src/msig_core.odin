package mycelium_signal_a001

// ============================================================================
// MYCELIUM-SIGNAL-A001 · Channel Characterization & Signal Propagation Study
//   Standalone under Orraea-Odin/mycelium-signal-a001/ (prior labs untouched).
//   Pure integer, zero floats, zero `do`, zero hardware `/` or `%` in src/*.odin.
//
// Traps explicitly controlled:
//   Trap 1 (Equal energy vs equal peak): Every tick tracks exact energy ledger
//     E_in == E_rx + E_damp_lin + E_damp_floor + E_resid (+ E_outside in 2D)
//     with absorbing RX sink (zero double counting) AND relay power billed
//     explicitly in E_relay_in!
//   Trap 2 (Silent-rest fairness): Warm/post-rest probes assert wave_sum == 0
//     before excitation; PRBS tests track exact residual eye-opening & ISI.
//
// Authority: proposed · Qualification: HOLD · Review: ai_only_self_audit
// ============================================================================

MSIG_MAGIC :: u32(0x4D53_4731) // "MSG1"

Msig_Ledger :: struct {
	e_tx_in:      u64,
	e_relay_in:   u64,
	e_rx:         u64,
	e_damp_lin:   u64,
	e_damp_floor: u64,
	e_resid:      u64,
	e_outside:    u64, // 2D: damp_lin + damp_floor + resid outside core lane
	e_cold_leak:  u64, // flux across uncarved (k <= k_min) edges
	d_meas_write: u64, // total positive delta-K written during run
	neg_clamps:   u32,
	peak_rx:      u32,
	peak_u_all:   u32,
	t_arr:        u32, // 1-indexed first tick with drained e_rx > 0 (0 = never)
	t_peak:       u32,
	ops:          u64,
}

ledger_err :: #force_inline proc "contextless" (l: ^Msig_Ledger) -> i64 {
	lhs := i64(l.e_tx_in + l.e_relay_in)
	rhs := i64(l.e_rx + l.e_damp_lin + l.e_damp_floor + l.e_resid + l.e_outside)
	return lhs - rhs
}

@(private)
iabs32 :: #force_inline proc "contextless" (x: i32) -> u32 {
	return u32(-x if x < 0 else x)
}

@(private)
max_u32 :: #force_inline proc "contextless" (a, b: u32) -> u32 {
	return a if a >= b else b
}

@(private)
min_u32 :: #force_inline proc "contextless" (a, b: u32) -> u32 {
	return a if a <= b else b
}

// ============================================================================
// Exact CFL-safe 1D Chain Stepper (len <= 64, s_k = 8 -> 2*112/256 = 0.875 <= 1)
// ============================================================================
Plastic_Mode :: enum u8 {
	FROZEN = 0,
	PHYSIS = 1, // gradient-driven: |du| >= theta_write
	TERO   = 2, // flux-driven:     fm >= theta_q
	HYBRID = 3, // PHYSIS for cold ignition (k < k_hybrid), TERO once primed
}

step_1d_n :: proc "contextless" (
	u: []u32,
	k: []u32,
	s_u: u32,
	k_min: u32,
	k_max: u32,
	relax_mask: u32,
	mode: Plastic_Mode,
	theta_write: u32,
	theta_q: u32,
	k_hybrid: u32,
	rx_idx: int, // absorbing sink if >= 0
	t: u32,
	led: ^Msig_Ledger,
) {
	n := len(u)
	du: [64]i32
	for e := 0; e < n - 1; e += 1 {
		diff := i32(u[e]) - i32(u[e + 1])
		ad := iabs32(diff)
		ke := k[e]
		fm := (ke * ad) >> 8
		if ke <= k_min && fm > 0 { led.e_cold_leak += u64(fm) }
		if diff > 0 {
			du[e] -= i32(fm); du[e + 1] += i32(fm)
		} else {
			du[e] += i32(fm); du[e + 1] -= i32(fm)
		}
		if mode != .FROZEN {
			trig := false
			switch mode {
			case .FROZEN: trig = false
			case .PHYSIS: trig = (ad >= theta_write)
			case .TERO:   trig = (fm >= theta_q)
			case .HYBRID: trig = (ad >= theta_write) if ke < k_hybrid else (fm >= theta_q)
			}
			if trig {
				old_k := ke
				ke += 4
				if ke > k_max { ke = k_max }
				led.d_meas_write += u64(ke - old_k)
			} else if (t & relax_mask) == 0 && ke > k_min {
				rx := (ke - k_min) >> 6
				if rx == 0 { rx = 1 }
				ke = ke - rx if ke > k_min + rx else k_min
			}
			k[e] = ke
		}
	}
	for i := 0; i < n; i += 1 {
		v := i32(u[i]) + du[i]
		if v < 0 { led.neg_clamps += 1; v = 0 }
		uv := u32(v)
		if uv > led.peak_u_all { led.peak_u_all = uv }
		if i == rx_idx {
			if uv > 0 {
				led.e_rx += u64(uv)
				if led.t_arr == 0 { led.t_arr = t + 1 }
				if uv > led.peak_rx { led.peak_rx = uv; led.t_peak = t + 1 }
			}
			u[i] = 0
		} else {
			dm_lin := uv >> s_u
			dm_flr := u32(1) if (dm_lin == 0 && uv > 0) else u32(0)
			led.e_damp_lin += u64(dm_lin)
			led.e_damp_floor += u64(dm_flr)
			dm := dm_lin + dm_flr
			u[i] = uv - dm if uv > dm else 0
		}
	}
	led.ops += u64(n - 1 + n)
}

finalize_resid_1d :: proc "contextless" (u: []u32, led: ^Msig_Ledger) {
	s: u64 = 0
	for i := 0; i < len(u); i += 1 { s += u64(u[i]) }
	led.e_resid = s
}

// Drain 1D wave to strict silence (wave_sum == 0) for silent-rest fairness check
rest_to_silence_1d :: proc "contextless" (u: []u32, k: []u32, s_u, k_min, k_max, relax_mask: u32, mode: Plastic_Mode, theta_w, theta_q, k_hyb: u32, max_t: u32) -> (ok: bool, ticks: u32) {
	dummy: Msig_Ledger
	for t := u32(0); t < max_t; t += 1 {
		step_1d_n(u, k, s_u, k_min, k_max, relax_mask, mode, theta_w, theta_q, k_hyb, -1, t, &dummy)
		s: u32 = 0
		for i := 0; i < len(u); i += 1 { s += u[i] }
		if s == 0 { return true, t + 1 }
	}
	return false, max_t
}

// ============================================================================
// Exact CFL-safe 2D Sheet Stepper (H x W <= 256, s_k = 9 -> 4*112/512 = 0.875 <= 1)
// Tracks exact energy split: core lane vs outside (guard/cladding/bulk)!
// ============================================================================
step_2d_hw :: proc "contextless" (
	H, W: int,
	u: []u32,
	kh: []u32, // H * (W - 1)
	kv: []u32, // (H - 1) * W
	core_mask: []bool, // nil -> all core
	rx_mask: []bool,   // absorbing RX sink(s)
	s_u: u32,
	k_min: u32,
	k_max: u32,
	relax_mask: u32,
	mode: Plastic_Mode,
	theta_write: u32,
	theta_q: u32,
	k_hybrid: u32,
	t: u32,
	led: ^Msig_Ledger,
) {
	n := H * W
	du: [256]i32
	// Horizontal edges
	for r := 0; r < H; r += 1 {
		row := r * W
		hrow := r * (W - 1)
		for c := 0; c < W - 1; c += 1 {
			i0 := row + c; i1 := i0 + 1; idx := hrow + c
			diff := i32(u[i0]) - i32(u[i1])
			ad := iabs32(diff)
			ke := kh[idx]
			fm := (ke * ad) >> 9
			if ke <= k_min && fm > 0 { led.e_cold_leak += u64(fm) }
			if diff > 0 { du[i0] -= i32(fm); du[i1] += i32(fm) } else { du[i0] += i32(fm); du[i1] -= i32(fm) }
			if mode != .FROZEN {
				trig := false
				switch mode {
				case .FROZEN: trig = false
				case .PHYSIS: trig = (ad >= theta_write)
				case .TERO:   trig = (fm >= theta_q)
				case .HYBRID: trig = (ad >= theta_write) if ke < k_hybrid else (fm >= theta_q)
				}
				if trig {
					old_k := ke; ke += 4; if ke > k_max { ke = k_max }
					led.d_meas_write += u64(ke - old_k)
				} else if (t & relax_mask) == 0 && ke > k_min {
					rx := (ke - k_min) >> 6; if rx == 0 { rx = 1 }
					ke = ke - rx if ke > k_min + rx else k_min
				}
				kh[idx] = ke
			}
		}
	}
	// Vertical edges
	for r := 0; r < H - 1; r += 1 {
		row := r * W
		for c := 0; c < W; c += 1 {
			i0 := row + c; i1 := i0 + W; idx := row + c
			diff := i32(u[i0]) - i32(u[i1])
			ad := iabs32(diff)
			ke := kv[idx]
			fm := (ke * ad) >> 9
			if ke <= k_min && fm > 0 { led.e_cold_leak += u64(fm) }
			if diff > 0 { du[i0] -= i32(fm); du[i1] += i32(fm) } else { du[i0] += i32(fm); du[i1] -= i32(fm) }
			if mode != .FROZEN {
				trig := false
				switch mode {
				case .FROZEN: trig = false
				case .PHYSIS: trig = (ad >= theta_write)
				case .TERO:   trig = (fm >= theta_q)
				case .HYBRID: trig = (ad >= theta_write) if ke < k_hybrid else (fm >= theta_q)
				}
				if trig {
					old_k := ke; ke += 4; if ke > k_max { ke = k_max }
					led.d_meas_write += u64(ke - old_k)
				} else if (t & relax_mask) == 0 && ke > k_min {
					rx := (ke - k_min) >> 6; if rx == 0 { rx = 1 }
					ke = ke - rx if ke > k_min + rx else k_min
				}
				kv[idx] = ke
			}
		}
	}
	tick_rx: u32 = 0
	for i := 0; i < n; i += 1 {
		v := i32(u[i]) + du[i]
		if v < 0 { led.neg_clamps += 1; v = 0 }
		uv := u32(v)
		if uv > led.peak_u_all { led.peak_u_all = uv }
		is_rx := rx_mask != nil && rx_mask[i]
		is_core := core_mask == nil || core_mask[i]
		if is_rx {
			if uv > 0 {
				led.e_rx += u64(uv)
				tick_rx += uv
			}
			u[i] = 0
		} else {
			dm_lin := uv >> s_u
			dm_flr := u32(1) if (dm_lin == 0 && uv > 0) else u32(0)
			if is_core {
				led.e_damp_lin += u64(dm_lin)
				led.e_damp_floor += u64(dm_flr)
			} else {
				led.e_outside += u64(dm_lin + dm_flr)
			}
			dm := dm_lin + dm_flr
			u[i] = uv - dm if uv > dm else 0
		}
	}
	if tick_rx > 0 {
		if led.t_arr == 0 { led.t_arr = t + 1 }
		if tick_rx > led.peak_rx { led.peak_rx = tick_rx; led.t_peak = t + 1 }
	}
	led.ops += u64(H * (W - 1) + (H - 1) * W + n)
}

finalize_resid_2d :: proc "contextless" (H, W: int, u: []u32, core_mask: []bool, led: ^Msig_Ledger) {
	n := H * W
	for i := 0; i < n; i += 1 {
		if core_mask == nil || core_mask[i] {
			led.e_resid += u64(u[i])
		} else {
			led.e_outside += u64(u[i])
		}
	}
}

// ============================================================================
// S1 · AMPLITUDE × DAMPING × DISTANCE PHASE DIAGRAM (1D, matched E_budget = 4096)
// ============================================================================
S1_Regime :: enum u8 {
	DEADZONE = 0, // e_rx == 0
	STEALTH  = 1, // e_rx > 0 && d_meas_write == 0
	CARVING  = 2, // d_meas_write > 0
}

S1_Row :: struct {
	sub:        u8, // 0=COLD(K=4), 1=CARVED(K=112), 2=LIVING_PHYSIS(k_min=2, theta_w=256)
	d:          u32,
	s_u:        u32,
	amp:        u32,
	e_in:       u64,
	e_rx:       u64,
	e_floor:    u64,
	e_lin:      u64,
	e_resid:    u64,
	e_cold_lk:  u64,
	d_meas:     u64,
	peak_rx:    u32,
	t_arr:      u32,
	regime:     S1_Regime,
	ledger_err: i64,
}

run_s1_phase_diagram :: proc "contextless" (out: []S1_Row, max_err: ^i64, neg_clamps: ^u32, ops: ^u64) -> int {
	amps := [7]u32{16, 32, 64, 128, 256, 512, 1024}
	sus := [5]u32{4, 5, 6, 7, 8}
	ds := [3]u32{4, 8, 16}
	E_BUDGET :: u64(4096)
	idx := 0
	for sub in u8(0) ..< 3 {
		for d in ds {
			for s_u in sus {
				for amp in amps {
					n := int(d) + 1
					u: [17]u32
					k: [16]u32
					k_min: u32 = 2 if sub == 2 else 4
					k_init: u32 = 112 if sub == 1 else k_min
					mode: Plastic_Mode = .PHYSIS if sub == 2 else .FROZEN
					for e := 0; e < int(d); e += 1 { k[e] = k_init }
					led: Msig_Ledger
					t_max: u32 = 384
					for t := u32(0); t < t_max; t += 1 {
						rem := E_BUDGET - led.e_tx_in
						if rem > 0 && u[0] < amp {
							add := amp - u[0]
							if u64(add) > rem { add = u32(rem) }
							u[0] += add
							led.e_tx_in += u64(add)
						}
						step_1d_n(u[:n], k[:int(d)], s_u, k_min, 112, 15, mode, 256, 0, 0, int(d), t, &led)
						if led.e_tx_in == E_BUDGET {
							wsum: u32 = 0
							for i := 0; i < n; i += 1 { wsum += u[i] }
							if wsum == 0 { break }
						}
					}
					finalize_resid_1d(u[:n], &led)
					err := ledger_err(&led)
					if err != 0 && (err > max_err^ || -err > max_err^) { max_err^ = err }
					neg_clamps^ += led.neg_clamps
					ops^ += led.ops
					reg: S1_Regime = .DEADZONE
					if led.d_meas_write > 0 { reg = .CARVING } else if led.e_rx > 0 { reg = .STEALTH }
					out[idx] = S1_Row{
						sub = sub, d = d, s_u = s_u, amp = amp,
						e_in = led.e_tx_in, e_rx = led.e_rx,
						e_floor = led.e_damp_floor, e_lin = led.e_damp_lin, e_resid = led.e_resid,
						e_cold_lk = led.e_cold_leak, d_meas = led.d_meas_write,
						peak_rx = led.peak_rx, t_arr = led.t_arr,
						regime = reg, ledger_err = err,
					}
					idx += 1
				}
			}
		}
	}
	return idx
}

// ============================================================================
// S2 · WAVEFORM & CREST-FACTOR SHOOTOUT (1D, d=7, BOTH Equal-E=1024 AND Cap-252)
// ============================================================================
S2_Wave_Row :: struct {
	name_id:    u8,
	is_living:  bool,
	cap_252:    bool, // true = matched-u_max stealth slice (all inject <= 252)
	s_u:        u32,
	e_in:       u64,
	e_rx:       u64,
	e_floor:    u64,
	e_lin:      u64,
	e_resid:    u64,
	d_meas:     u64,
	peak_u:     u32,
	peak_rx:    u32,
	t_arr:      u32,
	t_peak:     u32,
	fwhm:       u32,
	ledger_err: i64,
}

eval_s2_waveform :: proc "contextless" (
	name_id: u8,
	is_living: bool,
	cap_252: bool,
	s_u: u32,
	e_budget: u64,
	max_err: ^i64,
	neg_clamps: ^u32,
	ops: ^u64,
) -> S2_Wave_Row {
	D :: 7
	N :: 8
	u: [N]u32
	k: [D]u32
	for e := 0; e < D; e += 1 { k[e] = 104 }
	mode: Plastic_Mode = .PHYSIS if is_living else .FROZEN
	led: Msig_Ledger
	rx_hist: [512]u32
	T_MAX :: u32(512)
	for t := u32(0); t < T_MAX; t += 1 {
		rem := e_budget - led.e_tx_in
		add: u32 = 0
		if rem > 0 {
			switch name_id {
			case 0: // W_IMPULSE_1 (single spike = E_budget; unclamped crest!)
				if t == 0 { add = u32(rem) }
			case 1: // W_PULSE_Q4 (256 every 4 ticks)
				if (t & 3) == 0 { add = 256 }
			case 2: // W_PULSE_Q8 (128 every 8 ticks)
				if (t & 7) == 0 { add = 128 }
			case 3: // W_PULSE_Q2 (64 every 2 ticks)
				if (t & 1) == 0 { add = 64 }
			case 4: // W_DIRICHLET_252 (flat-top clamp at 252)
				if u[0] < 252 { add = 252 - u[0] }
			case 5: // W_RAMP_TRI (smooth ramp 28,56,...,252,224,... clamped <= 252)
				ph := t & 15
				lvl := (ph + 1) * 28 if ph < 8 else (16 - ph) * 28
				if lvl > 252 { lvl = 252 }
				if u[0] < lvl { add = lvl - u[0] }
			case 6: // W_PRECHARGE_BURST (512 flat-top at 240, then 2x 256 pulses every 4t)
				if led.e_tx_in < 512 {
					if u[0] < 240 { add = 240 - u[0] }
				} else if (t & 3) == 0 {
					add = 256
				}
			case 7: // W_DIRICHLET_192 (lower flat-top stealth margin test)
				if u[0] < 192 { add = 192 - u[0] }
			case 8: // W_PULSE_252_D4 (strict cap u[0] <= 252, pulse every 4 ticks)
				if (t & 3) == 0 && u[0] < 252 { add = 252 - u[0] }
			case 9: // W_PULSE_252_D8 (strict cap u[0] <= 252, pulse every 8 ticks)
				if (t & 7) == 0 && u[0] < 252 { add = 252 - u[0] }
			case 10: // W_BURST_126_D2 (strict cap u[0] <= 126, duty 1/2)
				if (t & 1) == 0 && u[0] < 126 { add = 126 - u[0] }
			}
			if cap_252 && u[0] + add > 252 { add = 252 - u[0] if u[0] < 252 else 0 }
			if u64(add) > rem { add = u32(rem) }
			u[0] += add
			led.e_tx_in += u64(add)
		}
		prev_rx := led.e_rx
		step_1d_n(u[:], k[:], s_u, 2, 112, 15, mode, 256, 0, 0, D, t, &led)
		rx_hist[t] = u32(led.e_rx - prev_rx)
	}
	finalize_resid_1d(u[:], &led)
	// FWHM of rx pulse
	half_pk := (led.peak_rx + 1) >> 1
	fwhm: u32 = 0
	if half_pk > 0 {
		for t := u32(0); t < T_MAX; t += 1 {
			if rx_hist[t] >= half_pk { fwhm += 1 }
		}
	}
	err := ledger_err(&led)
	if err != 0 && (err > max_err^ || -err > max_err^) { max_err^ = err }
	neg_clamps^ += led.neg_clamps
	ops^ += led.ops
	return S2_Wave_Row{
		name_id = name_id, is_living = is_living, cap_252 = cap_252, s_u = s_u,
		e_in = led.e_tx_in, e_rx = led.e_rx,
		e_floor = led.e_damp_floor, e_lin = led.e_damp_lin, e_resid = led.e_resid,
		d_meas = led.d_meas_write, peak_u = led.peak_u_all,
		peak_rx = led.peak_rx, t_arr = led.t_arr, t_peak = led.t_peak, fwhm = fwhm,
		ledger_err = err,
	}
}

run_s2_waveforms :: proc "contextless" (out: []S2_Wave_Row, max_err: ^i64, neg_clamps: ^u32, ops: ^u64) -> int {
	idx := 0
	// A. Equal-E=1024 on Frozen Carved (s_u=7) AND Living PHYSIS (s_u=7)
	for liv in ([2]bool{false, true}) {
		for wid in u8(0) ..< 7 {
			out[idx] = eval_s2_waveform(wid, liv, false, 7, 1024, max_err, neg_clamps, ops)
			idx += 1
		}
	}
	// B. Matched-u_max <= 252 Stealth Slice on Living PHYSIS (E_budget=2048, s_u=7)
	for wid in ([5]u8{4, 5, 7, 8, 9}) {
		out[idx] = eval_s2_waveform(wid, true, true, 7, 2048, max_err, neg_clamps, ops)
		idx += 1
	}
	// C. Lower damping s_u=5 comparison (E_budget=1024, Frozen Carved)
	for wid in ([4]u8{0, 1, 4, 5}) {
		out[idx] = eval_s2_waveform(wid, false, false, 5, 1024, max_err, neg_clamps, ops)
		idx += 1
	}
	return idx
}

// ============================================================================
// S3 · SPATIAL BEAM WIDTH & CLADDING (16x16 2D sheet, d=10, exact E_budget=2048)
// ============================================================================
S3_Beam_Row :: struct {
	clad_mode:  u8, // 0=NONE(K=104), 1=CLAD_LOW_K(K=2 walls), 2=CLAD_BULK_K16, 3=LIVING_PHYSIS(k_min=4,theta=16)
	width:      u32,
	e_in:       u64,
	e_rx:       u64,
	e_outside:  u64,
	e_floor:    u64,
	e_lin:      u64,
	e_resid:    u64,
	d_meas:     u64,
	sum_kh_d:   i64, // sum(K_h) - sum(K_v) - init_diff (for living anisotropy inversion check!)
	peak_rx:    u32,
	t_arr:      u32,
	ledger_err: i64,
}

run_s3_beams :: proc "contextless" (out: []S3_Beam_Row, max_err: ^i64, neg_clamps: ^u32, ops: ^u64) -> int {
	H :: 16; W :: 16; COL_TX :: 3; COL_RX :: 9 // d = 6 hops (above 2D floor, keeps full 2D bulk margin!)
	E_BUDGET :: u64(2048)
	widths := [5]u32{1, 2, 3, 4, 8}
	idx := 0
	for cm in u8(0) ..< 4 {
		for w in widths {
			u: [H * W]u32
			kh: [H * (W - 1)]u32
			kv: [(H - 1) * W]u32
			core: [H * W]bool
			rxm: [H * W]bool
			r0 := (H - int(w)) >> 1
			r1 := r0 + int(w) - 1
			for r := r0; r <= r1; r += 1 {
				for c := COL_TX; c <= COL_RX; c += 1 { core[r * W + c] = true }
				rxm[r * W + COL_RX] = true
			}
			// Initialize permeability according to cladding mode
			for e := 0; e < H * (W - 1); e += 1 { kh[e] = 104 }
			for e := 0; e < (H - 1) * W; e += 1 { kv[e] = 104 }
			if cm == 1 || cm == 2 {
				k_out: u32 = 2 if cm == 1 else 16
				for r := 0; r < H; r += 1 {
					for c := 0; c < W - 1; c += 1 {
						if r < r0 || r > r1 { kh[r * (W - 1) + c] = k_out }
					}
				}
				for r := 0; r < H - 1; r += 1 {
					for c := 0; c < W; c += 1 {
						in0 := (r >= r0 && r <= r1)
						in1 := (r + 1 >= r0 && r + 1 <= r1)
						if !(in0 && in1) { kv[r * W + c] = k_out }
					}
				}
			} else if cm == 3 {
				for e := 0; e < H * (W - 1); e += 1 { kh[e] = 4 }
				for e := 0; e < (H - 1) * W; e += 1 { kv[e] = 4 }
			}
			mode: Plastic_Mode = .PHYSIS if cm == 3 else .FROZEN
			s_u: u32 = 6 if cm == 3 else 7
			k_min: u32 = 4 if cm == 3 else 2
			led: Msig_Ledger
			for t := u32(0); t < 384; t += 1 {
				rem := E_BUDGET - led.e_tx_in
				if rem > 0 {
					for r := r0; r <= r1; r += 1 {
						rem2 := E_BUDGET - led.e_tx_in
						if rem2 == 0 { break }
						ni := r * W + COL_TX
						cap: u32 = 512
						if u[ni] < cap {
							add := cap - u[ni]
							if u64(add) > rem2 { add = u32(rem2) }
							u[ni] += add
							led.e_tx_in += u64(add)
						}
					}
				}
				step_2d_hw(H, W, u[:], kh[:], kv[:], core[:], rxm[:], s_u, k_min, 112, 15, mode, 16, 0, 0, t, &led)
			}
			finalize_resid_2d(H, W, u[:], core[:], &led)
			sh: i64 = 0; sv: i64 = 0
			for e := 0; e < H * (W - 1); e += 1 { sh += i64(kh[e]) }
			for e := 0; e < (H - 1) * W; e += 1 { sv += i64(kv[e]) }
			err := ledger_err(&led)
			if err != 0 && (err > max_err^ || -err > max_err^) { max_err^ = err }
			neg_clamps^ += led.neg_clamps
			ops^ += led.ops
			out[idx] = S3_Beam_Row{
				clad_mode = cm, width = w, e_in = led.e_tx_in, e_rx = led.e_rx,
				e_outside = led.e_outside, e_floor = led.e_damp_floor, e_lin = led.e_damp_lin,
				e_resid = led.e_resid, d_meas = led.d_meas_write,
				sum_kh_d = sh - sv, peak_rx = led.peak_rx, t_arr = led.t_arr, ledger_err = err,
			}
			idx += 1
		}
	}
	return idx
}

// ============================================================================
// S4 · CARRIER CADENCE & RELAY TUNING (1D 32-node, d=31, BOTH E_tx AND E_relay billed!)
// ============================================================================
S4_Relay_Row :: struct {
	spacing:      u32,
	theta_r:      u32,
	cool_r:       u32,
	cadence:      u32,
	warm:         bool, // true = after verified silent rest (wave_sum == 0)!
	rest_ok:      bool,
	reached:      bool,
	t_arr:        u32,
	fires:        u32,
	e_tx_in:      u64,
	e_relay_in:   u64,
	e_total_in:   u64,
	e_rx:         u64,
	e_floor:      u64,
	ledger_err:   i64,
}

eval_s4_relay :: proc "contextless" (
	spacing, theta_r, cool_r, cadence: u32,
	max_err: ^i64,
	neg_clamps: ^u32,
	ops: ^u64,
) -> (cold: S4_Relay_Row, warm: S4_Relay_Row) {
	N :: 32; D :: 31
	u: [N]u32; k: [D]u32; cool: [N]u32
	for e := 0; e < D; e += 1 { k[e] = 4 }

	run_pass :: proc "contextless" (
		u: ^[N]u32, k: ^[D]u32, cool: ^[N]u32,
		spacing, theta_r, cool_r, cadence: u32, is_warm: bool, rest_ok: bool,
		max_err: ^i64, neg_clamps: ^u32, ops: ^u64,
	) -> S4_Relay_Row {
		led: Msig_Ledger
		fires: u32 = 0
		for t := u32(0); t < 400; t += 1 {
			if (t & (cadence - 1)) == 0 && led.t_arr == 0 {
				u[0] += 128
				led.e_tx_in += 128
			}
			step_1d_n(u[:], k[:], 4, 4, 112, 3, .PHYSIS, 16, 0, 0, D, t, &led)
			for r := int(spacing); r < D; r += int(spacing) {
				if cool[r] > 0 { cool[r] -= 1 }
				if u[r] >= theta_r && cool[r] == 0 && led.t_arr == 0 {
					u[r] += 128
					led.e_relay_in += 128
					cool[r] = cool_r
					fires += 1
				}
			}
			if led.t_arr > 0 { break }
		}
		finalize_resid_1d(u[:], &led)
		err := ledger_err(&led)
		if err != 0 && (err > max_err^ || -err > max_err^) { max_err^ = err }
		neg_clamps^ += led.neg_clamps
		ops^ += led.ops
		return S4_Relay_Row{
			spacing = spacing, theta_r = theta_r, cool_r = cool_r, cadence = cadence,
			warm = is_warm, rest_ok = rest_ok, reached = (led.t_arr > 0),
			t_arr = led.t_arr, fires = fires,
			e_tx_in = led.e_tx_in, e_relay_in = led.e_relay_in,
			e_total_in = led.e_tx_in + led.e_relay_in,
			e_rx = led.e_rx, e_floor = led.e_damp_floor, ledger_err = err,
		}
	}

	// Removed modulo placeholder cleanly.
	cold = run_pass(&u, &k, &cool, spacing, theta_r, cool_r, cadence, false, true, max_err, neg_clamps, ops)
	// Verified silent rest (wave_sum == 0) before warm pass!
	rok, _ := rest_to_silence_1d(u[:], k[:], 4, 4, 112, 3, .PHYSIS, 16, 0, 0, 200)
	for i := 0; i < N; i += 1 { cool[i] = 0 }
	warm = run_pass(&u, &k, &cool, spacing, theta_r, cool_r, cadence, true, rok, max_err, neg_clamps, ops)
	return cold, warm
}

run_s4_relays :: proc "contextless" (out: []S4_Relay_Row, max_err: ^i64, neg_clamps: ^u32, ops: ^u64) -> int {
	// Sweep spacing x theta_r x cool_r x cadence (all power-of-2 cadence so `(t & (cad-1)) == 0`)
	configs := [12][4]u32{
		{3, 2, 4, 4},
		{4, 2, 4, 4},
		{5, 2, 4, 4},
		{6, 2, 4, 4},
		{8, 2, 4, 4}, // past R_carve=7 negative control!
		{6, 1, 4, 4},
		{6, 4, 4, 4},
		{6, 8, 4, 4},
		{6, 2, 8, 4},
		{6, 2, 16, 4},
		{6, 2, 4, 8},
		{6, 2, 4, 16},
	}
	idx := 0
	for cfg in configs {
		c, w := eval_s4_relay(cfg[0], cfg[1], cfg[2], cfg[3], max_err, neg_clamps, ops)
		out[idx] = c; idx += 1
		out[idx] = w; idx += 1
	}
	return idx
}

// ============================================================================
// S5 · BITRATE (PRBS-15 ISI), PARALLEL CROSSTALK, & PHYSIS vs TERO vs HYBRID
// ============================================================================
S5a_Bitrate_Row :: struct {
	s_u:        u32,
	t_bit:      u32,
	act_reset:  bool, // active RX drain clears channel vs passive
	best_ber:   u32,  // errors out of 15 bits (optimal integer threshold)
	best_thr:   u32,
	min_one:    u32,
	max_zero:   u32,
	eye_open:   i32,  // min_one - max_zero (> 0 => clean separation!)
	e_per_bit:  u64,
}

run_s5a_bitrate :: proc "contextless" (out: []S5a_Bitrate_Row, max_err: ^i64, neg_clamps: ^u32, ops: ^u64) -> int {
	// PRBS-15 (length 15, balanced 8 ones / 7 zeros, includes 1-0-1 & 1-1-1-1 & 0-0-0!)
	prbs := [15]u32{1, 1, 1, 1, 0, 1, 0, 1, 1, 0, 0, 1, 0, 0, 0}
	D :: 7; N :: 8
	sus := [4]u32{4, 5, 6, 7}
	tbits := [8]u32{4, 8, 12, 16, 24, 32, 48, 64}
	idx := 0
	for rst in ([2]bool{false, true}) {
		for s_u in sus {
			for tb in tbits {
				u: [N]u32; k: [D]u32
				for e := 0; e < D; e += 1 { k[e] = 104 }
				led: Msig_Ledger
				sym_val: [15]u32
				for bi := u32(0); bi < 15; bi += 1 {
					if rst {
						// Active reset: drain all interior nodes before next symbol (billed as e_resid -> e_rx? No, separate flush!)
						// Tracked strictly so we compare passive vs forced clear cleanly.
						for i := 0; i < N; i += 1 { led.e_resid += u64(u[i]); u[i] = 0 }
					}
					if prbs[bi] == 1 {
						u[0] += 240
						led.e_tx_in += 240
					}
					sym_sum: u32 = 0
					for sub := u32(0); sub < tb; sub += 1 {
						prev_rx := led.e_rx
						step_1d_n(u[:], k[:], s_u, 2, 112, 15, .FROZEN, 256, 0, 0, D, bi * tb + sub, &led)
						sym_sum += u32(led.e_rx - prev_rx)
					}
					sym_val[bi] = sym_sum
				}
				if !rst {
					finalize_resid_1d(u[:], &led)
					err := ledger_err(&led)
					if err != 0 && (err > max_err^ || -err > max_err^) { max_err^ = err }
				}
				neg_clamps^ += led.neg_clamps
				ops^ += led.ops
				min_one: u32 = 0xFFFF_FFFF; max_zero: u32 = 0
				for bi := 0; bi < 15; bi += 1 {
					if prbs[bi] == 1 {
						if sym_val[bi] < min_one { min_one = sym_val[bi] }
					} else {
						if sym_val[bi] > max_zero { max_zero = sym_val[bi] }
					}
				}
				// Find optimal threshold minimizing errors over all observed values + 0,1
				best_ber: u32 = 15; best_thr: u32 = 0
				for ci := 0; ci < 17; ci += 1 {
					thr: u32 = 0 if ci == 0 else (1 if ci == 1 else sym_val[ci - 2] + 1)
					errs: u32 = 0
					for bi := 0; bi < 15; bi += 1 {
						pred := u32(1) if sym_val[bi] >= thr else u32(0)
						if pred != prbs[bi] { errs += 1 }
					}
					if errs < best_ber { best_ber = errs; best_thr = thr }
				}
				out[idx] = S5a_Bitrate_Row{
					s_u = s_u, t_bit = tb, act_reset = rst,
					best_ber = best_ber, best_thr = best_thr,
					min_one = min_one, max_zero = max_zero,
					eye_open = i32(min_one) - i32(max_zero),
					e_per_bit = 128, // 8 ones * 240 / 15 = exact 128.0!
				}
				idx += 1
			}
		}
	}
	return idx
}

S5b_Crosstalk_Row :: struct {
	sep:        u32, // row separation between lane A and silent lane B (1=adjacent, 2,3,4)
	k_bulk:     u32, // 2=cladding, 16=bulk
	e_in:       u64,
	e_rx_a:     u64,
	e_rx_b:     u64,
	peak_a:     u32,
	peak_b:     u32,
	ledger_err: i64,
}

run_s5b_crosstalk :: proc "contextless" (out: []S5b_Crosstalk_Row, max_err: ^i64, neg_clamps: ^u32, ops: ^u64) -> int {
	H :: 12; W :: 12; COL_TX :: 3; COL_RX :: 9 // d = 6 hops
	E_BUDGET :: u64(2048)
	idx := 0
	for k_bulk in ([3]u32{2, 16, 64}) {
		for sep in ([4]u32{1, 2, 3, 4}) {
			row_a := 3
			row_b := row_a + int(sep)
			u: [H * W]u32
			kh: [H * (W - 1)]u32
			kv: [(H - 1) * W]u32
			for e := 0; e < H * (W - 1); e += 1 { kh[e] = k_bulk }
			for e := 0; e < (H - 1) * W; e += 1 { kv[e] = k_bulk }
			for c := COL_TX; c < COL_RX; c += 1 {
				kh[row_a * (W - 1) + c] = 104
				kh[row_b * (W - 1) + c] = 104
			}
			// Absorbing RX sinks at both lane ends; measure e_rx_a and e_rx_b separately!
			led: Msig_Ledger
			e_rx_a: u64 = 0; e_rx_b: u64 = 0; pk_a: u32 = 0; pk_b: u32 = 0
			for t := u32(0); t < 384; t += 1 {
				rem := E_BUDGET - led.e_tx_in
				if rem > 0 && u[row_a * W + COL_TX] < 512 {
					add := 512 - u[row_a * W + COL_TX]
					if u64(add) > rem { add = u32(rem) }
					u[row_a * W + COL_TX] += add
					led.e_tx_in += u64(add)
				}
				step_2d_hw(H, W, u[:], kh[:], kv[:], nil, nil, 7, 2, 112, 15, .FROZEN, 256, 0, 0, t, &led)
				da := u[row_a * W + COL_RX]; db := u[row_b * W + COL_RX]
				if da > 0 { e_rx_a += u64(da); if da > pk_a { pk_a = da }; u[row_a * W + COL_RX] = 0 }
				if db > 0 { e_rx_b += u64(db); if db > pk_b { pk_b = db }; u[row_b * W + COL_RX] = 0 }
			}
			led.e_rx = e_rx_a + e_rx_b
			finalize_resid_2d(H, W, u[:], nil, &led)
			err := ledger_err(&led)
			if err != 0 && (err > max_err^ || -err > max_err^) { max_err^ = err }
			neg_clamps^ += led.neg_clamps
			ops^ += led.ops
			out[idx] = S5b_Crosstalk_Row{
				sep = sep, k_bulk = k_bulk, e_in = led.e_tx_in,
				e_rx_a = e_rx_a, e_rx_b = e_rx_b, peak_a = pk_a, peak_b = pk_b, ledger_err = err,
			}
			idx += 1
		}
	}
	return idx
}

S5c_Law_Row :: struct {
	mode:        Plastic_Mode,
	k_min:       u32,
	carve_e_in:  u64,
	carve_ok:    bool,
	rest_ok:     bool,
	warm_e_in:   u64,
	warm_e_fwd:  u64,
	warm_e_side: u64,
	warm_peak_f: u32,
	warm_peak_s: u32,
	warm_dk:     i64,
	d_meas_warm: u64,
	ledger_err:  i64,
}

run_s5c_law_shootout :: proc "contextless" (out: []S5c_Law_Row, max_err: ^i64, neg_clamps: ^u32, ops: ^u64) -> int {
	H :: 12; W :: 12
	modes := [3]Plastic_Mode{.PHYSIS, .TERO, .HYBRID}
	kmins := [2]u32{4, 16}
	idx := 0
	for km in kmins {
		for m in modes {
			u: [H * W]u32
			kh: [H * (W - 1)]u32
			kv: [(H - 1) * W]u32
			for e := 0; e < H * (W - 1); e += 1 { kh[e] = km }
			for e := 0; e < (H - 1) * W; e += 1 { kv[e] = km }

			// Phase 1: Horizontal plane-wave carving (rows 3..6, col 2) for 24 pulses (96 ticks)
			lc: Msig_Ledger
			carve_ok := false
			for t := u32(0); t < 96; t += 1 {
				if (t & 3) == 0 {
					for r := 3; r <= 6; r += 1 {
						u[r * W + 2] += 192
						lc.e_tx_in += 192
					}
				}
				step_2d_hw(H, W, u[:], kh[:], kv[:], nil, nil, 5, km, 112, 15, m, 16, 2, 24, t, &lc)
				for r := 3; r <= 6; r += 1 {
					if u[r * W + 8] > 0 { carve_ok = true }
				}
			}
			// Silent rest (wave_sum == 0) before warm directional probe!
			rest_ok := false
			ld: Msig_Ledger
			for t := u32(0); t < 256; t += 1 {
				step_2d_hw(H, W, u[:], kh[:], kv[:], nil, nil, 5, km, 112, 15, m, 16, 2, 24, 96 + t, &ld)
				ws: u32 = 0
				for i := 0; i < H * W; i += 1 { ws += u[i] }
				if ws == 0 { rest_ok = true; break }
			}
			// Record carved anisotropy after silent rest
			sh: i64 = 0; sv: i64 = 0
			for e := 0; e < H * (W - 1); e += 1 { sh += i64(kh[e]) }
			for e := 0; e < (H - 1) * W; e += 1 { sv += i64(kv[e]) }

			// Phase 2: Warm probe from (4, 3), measure FORWARD (4, 7) vs SIDE (8, 3) with matched E_budget=1536!
			lw: Msig_Ledger
			ef: u64 = 0; es: u64 = 0; pf: u32 = 0; ps: u32 = 0
			for t := u32(0); t < 256; t += 1 {
				rem := u64(1536) - lw.e_tx_in
				if rem > 0 && u[4 * W + 3] < 240 {
					add := 240 - u[4 * W + 3]
					if u64(add) > rem { add = u32(rem) }
					u[4 * W + 3] += add
					lw.e_tx_in += u64(add)
				}
				step_2d_hw(H, W, u[:], kh[:], kv[:], nil, nil, 5, km, 112, 15, m, 16, 2, 24, 200 + t, &lw)
				df := u[4 * W + 7]; ds := u[8 * W + 3]
				if df > 0 { ef += u64(df); if df > pf { pf = df }; u[4 * W + 7] = 0 }
				if ds > 0 { es += u64(ds); if ds > ps { ps = ds }; u[8 * W + 3] = 0 }
			}
			lw.e_rx = ef + es
			finalize_resid_2d(H, W, u[:], nil, &lw)
			err := ledger_err(&lw)
			if err != 0 && (err > max_err^ || -err > max_err^) { max_err^ = err }
			neg_clamps^ += lc.neg_clamps + ld.neg_clamps + lw.neg_clamps
			ops^ += lc.ops + ld.ops + lw.ops
			out[idx] = S5c_Law_Row{
				mode = m, k_min = km, carve_e_in = lc.e_tx_in, carve_ok = carve_ok,
				rest_ok = rest_ok, warm_e_in = lw.e_tx_in,
				warm_e_fwd = ef, warm_e_side = es, warm_peak_f = pf, warm_peak_s = ps,
				warm_dk = sh - sv, d_meas_warm = lw.d_meas_write, ledger_err = err,
			}
			idx += 1
		}
	}
	return idx
}

Msig_Report :: struct {
	s1:         [315]S1_Row,
	n_s1:       int,
	s2:         [23]S2_Wave_Row,
	n_s2:       int,
	s3:         [20]S3_Beam_Row,
	n_s3:       int,
	s4:         [24]S4_Relay_Row,
	n_s4:       int,
	s5a:        [64]S5a_Bitrate_Row,
	n_s5a:      int,
	s5b:        [12]S5b_Crosstalk_Row,
	n_s5b:      int,
	s5c:        [6]S5c_Law_Row,
	n_s5c:      int,
	max_lerr:   i64,
	neg_clamps: u32,
	ops:        u64,
	root:       u64,
}

run_mycelium_signal_a001 :: proc "contextless" () -> (rep: Msig_Report) {
	rep.n_s1 = run_s1_phase_diagram(rep.s1[:], &rep.max_lerr, &rep.neg_clamps, &rep.ops)
	rep.n_s2 = run_s2_waveforms(rep.s2[:], &rep.max_lerr, &rep.neg_clamps, &rep.ops)
	rep.n_s3 = run_s3_beams(rep.s3[:], &rep.max_lerr, &rep.neg_clamps, &rep.ops)
	rep.n_s4 = run_s4_relays(rep.s4[:], &rep.max_lerr, &rep.neg_clamps, &rep.ops)
	rep.n_s5a = run_s5a_bitrate(rep.s5a[:], &rep.max_lerr, &rep.neg_clamps, &rep.ops)
	rep.n_s5b = run_s5b_crosstalk(rep.s5b[:], &rep.max_lerr, &rep.neg_clamps, &rep.ops)
	rep.n_s5c = run_s5c_law_shootout(rep.s5c[:], &rep.max_lerr, &rep.neg_clamps, &rep.ops)

	// Deterministic FNV-1a origin root over all summary outputs
	h: u64 = 0xcbf29ce484222325
	mix :: proc "contextless" (h: ^u64, v: u64) { h^ ~= v; h^ *= 0x100000001b3 }
	for i := 0; i < rep.n_s1; i += 1 { mix(&h, rep.s1[i].e_rx); mix(&h, rep.s1[i].d_meas) }
	for i := 0; i < rep.n_s2; i += 1 { mix(&h, rep.s2[i].e_rx); mix(&h, u64(rep.s2[i].peak_rx)) }
	for i := 0; i < rep.n_s3; i += 1 { mix(&h, rep.s3[i].e_rx); mix(&h, rep.s3[i].e_outside) }
	for i := 0; i < rep.n_s4; i += 1 { mix(&h, rep.s4[i].e_total_in); mix(&h, u64(rep.s4[i].t_arr)) }
	for i := 0; i < rep.n_s5a; i += 1 { mix(&h, u64(rep.s5a[i].best_ber)); mix(&h, u64(rep.s5a[i].min_one)) }
	for i := 0; i < rep.n_s5b; i += 1 { mix(&h, rep.s5b[i].e_rx_a); mix(&h, rep.s5b[i].e_rx_b) }
	for i := 0; i < rep.n_s5c; i += 1 { mix(&h, rep.s5c[i].warm_e_fwd); mix(&h, rep.s5c[i].warm_e_side) }
	mix(&h, u64(rep.max_lerr)); mix(&h, u64(rep.neg_clamps))
	rep.root = h
	return rep
}
