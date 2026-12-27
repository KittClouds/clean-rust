package pfa_wave1

import pfa "../shared"

// ============================================================================
// F2 · POLYMORPHIA (Glasswing-OPZO x Granularia · Resolution Multiplexing
//      and Protected Continual Acquisition on Non-Differentiable Integer Goo)
//   Reconciles FRONTIER-A001 MUX0 witness + scales to 3x3 AND 4x4 lattices,
//   9 competitors across 32 dev + 128 sealed confirm seeds, 4 sequential
//   acquisition regimes, robustness neighborhoods, living-query erosion,
//   16x precision-upgrade interference, and blind task-context check.
//   Strict: zero floats, zero `do`, zero `/` or `%` anywhere in file.
// ============================================================================

F2_DEV_SEEDS   :: 32
F2_CONF_SEEDS  :: 128
F2_TOT_SEEDS   :: F2_DEV_SEEDS + F2_CONF_SEEDS

F2_K_MIN       :: u32(4)
F2_K_MAX       :: u32(112)
F2_S_K         :: u32(9)
F2_S_U         :: u32(4)

F2_3X3_NODES   :: 9
F2_3X3_EDGES   :: 12
F2_4X4_NODES   :: 16
F2_4X4_EDGES   :: 24
F2_MAX_NODES   :: 16
F2_MAX_EDGES   :: 24

F2_3X3_OUT_P   :: u32(4)
F2_3X3_OUT_M   :: u32(5)
F2_4X4_OUT_P   :: u32(6)
F2_4X4_OUT_M   :: u32(9)

F2_TT_XOR      :: u32(0b0110)
F2_TT_AND      :: u32(0b1000)
F2_TT_OR       :: u32(0b1110)
F2_TT_XNOR     :: u32(0b1001)
F2_TT_MAJ3     :: u32(0xE8)
F2_TT_PARITY3  :: u32(0x96)

F2_TICKS       :: u32(32)
F2_BASE_TAU    :: i32(4)

@(rodata)
F2_3X3_EDGE_U := [F2_3X3_EDGES]u8{0, 1, 3, 4, 6, 7, 0, 1, 2, 3, 4, 5}
@(rodata)
F2_3X3_EDGE_V := [F2_3X3_EDGES]u8{1, 2, 4, 5, 7, 8, 3, 4, 5, 6, 7, 8}

@(rodata)
F2_4X4_EDGE_U := [F2_4X4_EDGES]u8{
	0, 1, 2, 4, 5, 6, 8, 9, 10, 12, 13, 14,
	0, 1, 2, 3, 4, 5, 6, 7, 8,  9,  10, 11,
}
@(rodata)
F2_4X4_EDGE_V := [F2_4X4_EDGES]u8{
	1, 2, 3, 5, 6, 7, 9, 10, 11, 13, 14, 15,
	4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15,
}

F2_Competitor_Id :: enum u8 {
	C0_NO_UPDATE              = 0,
	C1_LOCAL_ELIG_3FACTOR     = 1,
	C2_RANDOM_MATCHED         = 2,
	C3_COORDINATE_PERTURB     = 3,
	C4_OPZO_JOINT_UPPER       = 4,
	C5_LINEAR_EXACT_RATIONAL  = 5,
	C6_LUT_PERCEPTRON_MATCHED = 6,
	C7_SEQ_NAIVE              = 7,
	C8_SEQ_PROTECTED          = 8,
}

F2_Seq_Scenario_Id :: enum u8 {
	SEQ_FORWARD         = 0, // XOR@32 -> AND@128
	SEQ_REVERSE         = 1, // AND@128 -> XOR@32
	SEQ_CHAIN           = 2, // XOR@32 -> AND@128 -> OR@64 -> XOR@32
	SEQ_SAME_S_CONFLICT = 3, // XOR@32 -> AND@32
}

F2_Mux0_Reconcile :: struct {
	k:              [F2_3X3_EDGES]u32,
	z_32:           [4]i32,
	z_128:          [4]i32,
	tau_32:         i32,
	tau_128:        i32,
	gamma_32:       i32,
	gamma_128:      i32,
	lin_z32_q16:    [4]i64,
	lin_z128_q16:   [4]i64,
	lin_exact_4x:   bool,
	lin_gamma_zero: bool,
	lin_rank_inv:   bool,
	int_rank_inv:   bool,
	xor_ok:         bool,
	and_ok:         bool,
	neg_clamps:     u32,
	reconcile_ok:   bool,
}

F2_Lattice_Comp_Row :: struct {
	comp:            F2_Competitor_Id,
	learned_2in:     u32,
	learned_mask_16: u32,
	xor_ok:          bool,
	xnor_ok:         bool,
	xor_nat_ok:      bool,
	maj3_hits:       u32,
	maj3_ok:         bool,
	parity3_hits:    u32,
	parity3_ok:      bool,
	parity3_tau:     i32,
	state_bytes:     u64,
	evals:           u64,
	ops:             u64,
	neg_clamps:      u32,
}

F2_Lattice_Suite :: struct {
	is_4x4:    bool,
	n_nodes:   u32,
	n_edges:   u32,
	rows:      [9]F2_Lattice_Comp_Row,
	opzo_gate: pfa.Disposition,
}

F2_Seq_Comp_Summary :: struct {
	comp:             F2_Competitor_Id,
	scenario:         F2_Seq_Scenario_Id,
	is_continual:     bool,
	n_dev:            u32,
	n_conf:           u32,
	dev_a_pm:         u32,
	dev_b_pm:         u32,
	dev_both_pm:      u32,
	conf_a_pm:        u32,
	conf_b_pm:        u32,
	conf_both_pm:     u32,
	conf_all3_pm:     u32,
	all_both_pm:      u32,
	med_comb_pm:      i64,
	q25_comb_pm:      i64,
	q75_comb_pm:      i64,
	med_margin_min:   i64,
	q25_margin_min:   i64,
	q75_margin_min:   i64,
	rank_inv_pm:      u32,
	rob_amp_pm1_pm:   u32,
	rob_amp_pm2_pm:   u32,
	rob_tick_pm1_pm:  u32,
	rob_tick_pm2_pm:  u32,
	state_bytes:      u64,
	extra_prot_bytes: u64,
	mean_evals:       u64,
	total_evals:      u64,
	ops:              u64,
	max_neg_clamps:   u32,
	gate_80:          pfa.Disposition,
}

F2_Seq_Scenario_Report :: struct {
	scenario:         F2_Seq_Scenario_Id,
	comps:            [9]F2_Seq_Comp_Summary,
	c8_vs_c7_delta_pm: i64,
	c8_gate:          pfa.Disposition,
}

F2_Interference_Report :: struct {
	n_witnesses:       u32,
	baseline_both_pm:  u32,
	live8_xor_pm:      u32,
	live8_and_pm:      u32,
	live8_both_pm:     u32,
	live8_mean_dk:     u32,
	live32_xor_pm:     u32,
	live32_and_pm:     u32,
	live32_both_pm:    u32,
	live32_mean_dk:    u32,
	live128_xor_pm:    u32,
	live128_and_pm:    u32,
	live128_both_pm:   u32,
	live128_mean_dk:   u32,
	s16_xor_pm:        u32,
	s16_and_pm:        u32,
	s16_both_pm:       u32,
	s16_rank_inv_pm:   u32,
	s16_extinct_pm:    u32,
	blind_ctx_best_pm: u32,
	scaled_ctx_pm:     u32,
	blind_ctx_gap_pm:  i64,
	interference_gate: pfa.Disposition,
}

F2_Tiers_Summary :: struct {
	reconcile_gate:    pfa.Disposition,
	acq_3x3_gate:      pfa.Disposition,
	acq_4x4_gate:      pfa.Disposition,
	seq_forward_gate:  pfa.Disposition,
	seq_reverse_gate:  pfa.Disposition,
	seq_chain_gate:    pfa.Disposition,
	seq_conflict_gate: pfa.Disposition,
	interference_gate: pfa.Disposition,
}

F2_Report :: struct {
	mux0:         F2_Mux0_Reconcile,
	lattice_3x3:  F2_Lattice_Suite,
	lattice_4x4:  F2_Lattice_Suite,
	seq:          [4]F2_Seq_Scenario_Report,
	interference: F2_Interference_Report,
	tiers:        F2_Tiers_Summary,
	cfl_ok:       bool,
	neg_clamps:   u32,
	ops:          u64,
	receipt:      pfa.Pfa_Receipt_64,
}

// ============================================================================
// Lattice Geometry & Exact Integer Diffusion Kernels (3x3 and 4x4)
// ============================================================================

@(private)
F2_Lattice_Cfg :: struct {
	is_4x4:  bool,
	n_nodes: int,
	n_edges: int,
	in0:     u32,
	in1:     u32,
	in2:     u32,
	out_p:   u32,
	out_m:   u32,
}

@(private)
f2_cfg_3x3 :: #force_inline proc "contextless" () -> F2_Lattice_Cfg {
	return F2_Lattice_Cfg{
		is_4x4 = false, n_nodes = F2_3X3_NODES, n_edges = F2_3X3_EDGES,
		in0 = 0, in1 = 2, in2 = 6, out_p = F2_3X3_OUT_P, out_m = F2_3X3_OUT_M,
	}
}

@(private)
f2_cfg_4x4 :: #force_inline proc "contextless" () -> F2_Lattice_Cfg {
	return F2_Lattice_Cfg{
		is_4x4 = true, n_nodes = F2_4X4_NODES, n_edges = F2_4X4_EDGES,
		in0 = 0, in1 = 3, in2 = 12, out_p = F2_4X4_OUT_P, out_m = F2_4X4_OUT_M,
	}
}

@(private)
f2_clamp_k :: #force_inline proc "contextless" (v: i32) -> u32 {
	if v < i32(F2_K_MIN) { return F2_K_MIN }
	if v > i32(F2_K_MAX) { return F2_K_MAX }
	return u32(v)
}

@(private)
f2_init_k :: proc "contextless" (k: ^[F2_MAX_EDGES]u32, n_edges: int, val: u32) {
	for e := 0; e < n_edges; e += 1 { k[e] = val }
}

@(private)
f2_rand_k :: proc "contextless" (rng: ^u64, n_edges: int) -> (k: [F2_MAX_EDGES]u32) {
	for e := 0; e < n_edges; e += 1 {
		r := u32((pfa.pfa_splitmix64(rng) >> 16) & 127)
		if r >= 109 { r -= 109 }
		k[e] = F2_K_MIN + r
	}
	return
}

@(private)
f2_step_lattice :: proc "contextless" (
	u: ^[F2_MAX_NODES]u32,
	k: ^[F2_MAX_EDGES]u32,
	cfg: F2_Lattice_Cfg,
	nc: ^u32,
	ops: ^u64,
) {
	du: [F2_MAX_NODES]i32
	if !cfg.is_4x4 {
		for e := 0; e < F2_3X3_EDGES; e += 1 {
			i0 := int(F2_3X3_EDGE_U[e]); i1 := int(F2_3X3_EDGE_V[e])
			diff := i32(u[i0]) - i32(u[i1])
			ad := pfa.pfa_abs_i32(diff)
			fm := (k[e] * ad) >> F2_S_K
			if diff > 0 { du[i0] -= i32(fm); du[i1] += i32(fm) }
			else { du[i0] += i32(fm); du[i1] -= i32(fm) }
		}
		ops^ += u64(F2_3X3_EDGES) * 4
	} else {
		for e := 0; e < F2_4X4_EDGES; e += 1 {
			i0 := int(F2_4X4_EDGE_U[e]); i1 := int(F2_4X4_EDGE_V[e])
			diff := i32(u[i0]) - i32(u[i1])
			ad := pfa.pfa_abs_i32(diff)
			fm := (k[e] * ad) >> F2_S_K
			if diff > 0 { du[i0] -= i32(fm); du[i1] += i32(fm) }
			else { du[i0] += i32(fm); du[i1] -= i32(fm) }
		}
		ops^ += u64(F2_4X4_EDGES) * 4
	}
	for i := 0; i < cfg.n_nodes; i += 1 {
		v := i32(u[i]) + du[i]
		if v < 0 { nc^ += 1; v = 0 }
		uv := u32(v)
		dm := uv >> F2_S_U
		if dm == 0 && uv > 0 { dm = 1 }
		u[i] = uv - dm if uv > dm else 0
	}
	ops^ += u64(cfg.n_nodes) * 3
}

@(private)
f2_eval_2in_ticks :: proc "contextless" (
	k: ^[F2_MAX_EDGES]u32,
	cfg: F2_Lattice_Cfg,
	amp, ticks: u32,
	nc: ^u32,
	ops: ^u64,
) -> (z: [4]i32) {
	for inp := u32(0); inp < 4; inp += 1 {
		u: [F2_MAX_NODES]u32
		b0 := inp & 1
		b1 := (inp >> 1) & 1
		for t := u32(0); t < ticks; t += 1 {
			if (t & 3) == 0 {
				if b0 != 0 { u[cfg.in0] += amp }
				if b1 != 0 { u[cfg.in1] += amp }
			}
			f2_step_lattice(&u, k, cfg, nc, ops)
		}
		z[inp] = i32(u[cfg.out_p]) - i32(u[cfg.out_m])
	}
	return z
}

@(private)
f2_eval_3in :: proc "contextless" (
	k: ^[F2_MAX_EDGES]u32,
	cfg: F2_Lattice_Cfg,
	amp: u32,
	nc: ^u32,
	ops: ^u64,
) -> (z: [8]i32) {
	for inp := u32(0); inp < 8; inp += 1 {
		u: [F2_MAX_NODES]u32
		b0 := inp & 1
		b1 := (inp >> 1) & 1
		b2 := (inp >> 2) & 1
		for t := u32(0); t < F2_TICKS; t += 1 {
			if (t & 3) == 0 {
				if b0 != 0 { u[cfg.in0] += amp }
				if b1 != 0 { u[cfg.in1] += amp }
				if b2 != 0 { u[cfg.in2] += amp }
			}
			f2_step_lattice(&u, k, cfg, nc, ops)
		}
		z[inp] = i32(u[cfg.out_p]) - i32(u[cfg.out_m])
	}
	return z
}

// Living-medium single query on 3x3 (plasticity ON during execution, zero labels!)
@(private)
f2_eval_living_query_3x3 :: proc "contextless" (
	k: ^[F2_MAX_EDGES]u32,
	inp, amp: u32,
	nc: ^u32,
	ops: ^u64,
) -> i32 {
	u: [F2_3X3_NODES]u32
	b0 := inp & 1
	b1 := (inp >> 1) & 1
	for t := u32(0); t < F2_TICKS; t += 1 {
		if (t & 3) == 0 {
			if b0 != 0 { u[0] += amp }
			if b1 != 0 { u[2] += amp }
		}
		du: [F2_3X3_NODES]i32
		for e := 0; e < F2_3X3_EDGES; e += 1 {
			i0 := int(F2_3X3_EDGE_U[e]); i1 := int(F2_3X3_EDGE_V[e])
			diff := i32(u[i0]) - i32(u[i1])
			ad := pfa.pfa_abs_i32(diff)
			ke := k[e]
			fm := (ke * ad) >> F2_S_K
			if diff > 0 { du[i0] -= i32(fm); du[i1] += i32(fm) }
			else { du[i0] += i32(fm); du[i1] -= i32(fm) }
			if ad >= 16 {
				ke += 4
				if ke > F2_K_MAX { ke = F2_K_MAX }
			} else if (t & 3) == 0 && ke > F2_K_MIN {
				rx := (ke - F2_K_MIN) >> 6
				if rx == 0 { rx = 1 }
				ke = ke - rx if ke > F2_K_MIN + rx else F2_K_MIN
			}
			k[e] = ke
		}
		ops^ += u64(F2_3X3_EDGES) * 6
		for i := 0; i < F2_3X3_NODES; i += 1 {
			v := i32(u[i]) + du[i]
			if v < 0 { nc^ += 1; v = 0 }
			uv := u32(v)
			dm := uv >> F2_S_U
			if dm == 0 && uv > 0 { dm = 1 }
			u[i] = uv - dm if uv > dm else 0
		}
		ops^ += u64(F2_3X3_NODES) * 3
	}
	return i32(u[F2_3X3_OUT_P]) - i32(u[F2_3X3_OUT_M])
}

// ============================================================================
// Exact Linear Twin (Q32 via pfa_round_div_i128 AND fast Q20 via pfa_div_u64)
//   Zero hardware `/` or `%`. Proves exact scaling & zero rank inversion!
// ============================================================================

@(private)
f2_eval_linear_q32 :: proc "contextless" (
	k: ^[F2_MAX_EDGES]u32,
	cfg: F2_Lattice_Cfg,
	amp: u32,
	ops: ^u64,
) -> (z_q32: [4]i128) {
	amp_q32 := i128(amp) << 32
	for inp := u32(0); inp < 4; inp += 1 {
		u: [F2_MAX_NODES]i128
		b0 := inp & 1
		b1 := (inp >> 1) & 1
		for t := u32(0); t < F2_TICKS; t += 1 {
			if (t & 3) == 0 {
				if b0 != 0 { u[cfg.in0] += amp_q32 }
				if b1 != 0 { u[cfg.in1] += amp_q32 }
			}
			du: [F2_MAX_NODES]i128
			for e := 0; e < cfg.n_edges; e += 1 {
				i0 := int(F2_3X3_EDGE_U[e]) if !cfg.is_4x4 else int(F2_4X4_EDGE_U[e])
				i1 := int(F2_3X3_EDGE_V[e]) if !cfg.is_4x4 else int(F2_4X4_EDGE_V[e])
				diff := u[i0] - u[i1]
				flux := pfa.pfa_round_div_i128(i128(k[e]) * diff, 512)
				du[i0] -= flux
				du[i1] += flux
			}
			for i := 0; i < cfg.n_nodes; i += 1 {
				v := u[i] + du[i]
				u[i] = pfa.pfa_round_div_i128(v * 15, 16)
			}
			ops^ += u64(cfg.n_edges + cfg.n_nodes) * 8
		}
		z_q32[inp] = u[cfg.out_p] - u[cfg.out_m]
	}
	return z_q32
}

@(private)
f2_round_div_i64 :: #force_inline proc "contextless" (num, den: i64) -> i64 {
	if den <= 0 { return 0 }
	neg := num < 0
	an := u64(-num if neg else num)
	ud := u64(den)
	q, _ := pfa.pfa_div_u64(an + (ud >> 1), ud)
	return -i64(q) if neg else i64(q)
}

@(private)
f2_eval_linear_2in_q20 :: proc "contextless" (
	k: ^[F2_MAX_EDGES]u32,
	cfg: F2_Lattice_Cfg,
	amp: u32,
	ops: ^u64,
) -> (z: [4]i32) {
	// Superposition in linear regime: run single-bit basis (01) and (10), then combine!
	basis: [2][F2_MAX_NODES]i64
	amp_q20 := i64(amp) << 20
	for bi := 0; bi < 2; bi += 1 {
		u: [F2_MAX_NODES]i64
		port := cfg.in0 if bi == 0 else cfg.in1
		for t := u32(0); t < F2_TICKS; t += 1 {
			if (t & 3) == 0 { u[port] += amp_q20 }
			du: [F2_MAX_NODES]i64
			for e := 0; e < cfg.n_edges; e += 1 {
				i0 := int(F2_3X3_EDGE_U[e]) if !cfg.is_4x4 else int(F2_4X4_EDGE_U[e])
				i1 := int(F2_3X3_EDGE_V[e]) if !cfg.is_4x4 else int(F2_4X4_EDGE_V[e])
				diff := u[i0] - u[i1]
				flux := f2_round_div_i64(i64(k[e]) * diff, 512)
				du[i0] -= flux
				du[i1] += flux
			}
			for i := 0; i < cfg.n_nodes; i += 1 {
				basis[bi][i] = f2_round_div_i64((u[i] + du[i]) * 15, 16)
				u[i] = basis[bi][i]
			}
			ops^ += u64(cfg.n_edges + cfg.n_nodes) * 4
		}
	}
	z01 := basis[0][cfg.out_p] - basis[0][cfg.out_m]
	z10 := basis[1][cfg.out_p] - basis[1][cfg.out_m]
	z[0] = 0
	z[1] = i32(f2_round_div_i64(z01, 1 << 20))
	z[2] = i32(f2_round_div_i64(z10, 1 << 20))
	z[3] = i32(f2_round_div_i64(z01 + z10, 1 << 20))
	return z
}

@(private)
f2_eval_linear_3in_q20 :: proc "contextless" (
	k: ^[F2_MAX_EDGES]u32,
	cfg: F2_Lattice_Cfg,
	amp: u32,
	ops: ^u64,
) -> (z: [8]i32) {
	basis: [3]i64
	amp_q20 := i64(amp) << 20
	ports := [3]u32{cfg.in0, cfg.in1, cfg.in2}
	for bi := 0; bi < 3; bi += 1 {
		u: [F2_MAX_NODES]i64
		port := ports[bi]
		for t := u32(0); t < F2_TICKS; t += 1 {
			if (t & 3) == 0 { u[port] += amp_q20 }
			du: [F2_MAX_NODES]i64
			for e := 0; e < cfg.n_edges; e += 1 {
				i0 := int(F2_3X3_EDGE_U[e]) if !cfg.is_4x4 else int(F2_4X4_EDGE_U[e])
				i1 := int(F2_3X3_EDGE_V[e]) if !cfg.is_4x4 else int(F2_4X4_EDGE_V[e])
				diff := u[i0] - u[i1]
				flux := f2_round_div_i64(i64(k[e]) * diff, 512)
				du[i0] -= flux
				du[i1] += flux
			}
			for i := 0; i < cfg.n_nodes; i += 1 {
				u[i] = f2_round_div_i64((u[i] + du[i]) * 15, 16)
			}
			ops^ += u64(cfg.n_edges + cfg.n_nodes) * 4
		}
		basis[bi] = u[cfg.out_p] - u[cfg.out_m]
	}
	for inp := u32(0); inp < 8; inp += 1 {
		acc := i64(0)
		if (inp & 1) != 0 { acc += basis[0] }
		if (inp & 2) != 0 { acc += basis[1] }
		if (inp & 4) != 0 { acc += basis[2] }
		z[inp] = i32(f2_round_div_i64(acc, 1 << 20))
	}
	return z
}

// ============================================================================
// Loss, Margin, Rank-Inversion & Sampling Utilities
// ============================================================================

@(private)
f2_loss_2in :: proc "contextless" (z: [4]i32, tt: u32, tau: i32) -> (hits: u32, loss: i32) {
	for i := u32(0); i < 4; i += 1 {
		want := (tt >> i) & 1
		got := u32(1) if z[i] >= tau else u32(0)
		if got == want { hits += 1 }
		if want == 1 {
			if z[i] < tau + 1 { loss += (tau + 1 - z[i]) }
		} else {
			if z[i] >= tau { loss += (z[i] - tau + 1) }
		}
	}
	return
}

@(private)
f2_margin_2in :: proc "contextless" (z: [4]i32, tt: u32, tau: i32) -> i32 {
	best_m := i32(0x7FFF_FFFF)
	for i := u32(0); i < 4; i += 1 {
		want := (tt >> i) & 1
		m := (z[i] - tau + 1) if want == 1 else (tau - z[i])
		if m < best_m { best_m = m }
	}
	return best_m
}

@(private)
f2_loss_3in :: proc "contextless" (z: [8]i32, tt: u32, tau: i32) -> (hits: u32, loss: i32) {
	for i := u32(0); i < 8; i += 1 {
		want := (tt >> i) & 1
		got := u32(1) if z[i] >= tau else u32(0)
		if got == want { hits += 1 }
		if want == 1 {
			if z[i] < tau + 1 { loss += (tau + 1 - z[i]) }
		} else {
			if z[i] >= tau { loss += (z[i] - tau + 1) }
		}
	}
	return
}

@(private)
f2_loss_3in_best_tau :: proc "contextless" (z: [8]i32, tt: u32) -> (best_h: u32, best_l: i32, best_tau: i32) {
	best_l = i32(0x7FFF_FFFF)
	best_tau = 1
	for tau := i32(-8); tau <= 18; tau += 1 {
		h, l := f2_loss_3in(z, tt, tau)
		if h > best_h || (h == best_h && l < best_l) {
			best_h = h; best_l = l; best_tau = tau
		}
	}
	return
}

@(private)
f2_has_rank_inversion :: proc "contextless" (za, zb: [4]i32) -> bool {
	for i := 0; i < 4; i += 1 {
		for j := i + 1; j < 4; j += 1 {
			da := za[i] - za[j]
			db := zb[i] - zb[j]
			if (da > 0 && db < 0) || (da < 0 && db > 0) {
				return true
			}
		}
	}
	return false
}

@(private)
f2_has_rank_inversion_i128 :: proc "contextless" (za, zb: [4]i128) -> bool {
	for i := 0; i < 4; i += 1 {
		for j := i + 1; j < 4; j += 1 {
			da := za[i] - za[j]
			db := zb[i] - zb[j]
			if (da > 0 && db < 0) || (da < 0 && db > 0) {
				return true
			}
		}
	}
	return false
}

@(private)
f2_sample_rademacher :: proc "contextless" (rng: ^u64, n_edges: int, step: u32) -> (z: [F2_MAX_EDGES]i32) {
	r := pfa.pfa_splitmix64(rng)
	if (step & 1) == 0 {
		for e := 0; e < n_edges; e += 1 {
			z[e] = i32(1) if ((r >> uint(e)) & 1) == 0 else i32(-1)
		}
	} else {
		n_picks := 3 if n_edges <= 12 else 5
		for pk := 0; pk < n_picks; pk += 1 {
			idx := int((pfa.pfa_splitmix64(rng) >> 16) & 31)
			for idx >= n_edges { idx -= n_edges }
			s := i32(1) if ((r >> uint(pk)) & 1) == 0 else i32(-1)
			z[idx] = s
		}
	}
	return
}

// ============================================================================
// Part 1: Reconcile FRONTIER-A001 MUX0 Witness
// ============================================================================

@(private)
f2_run_mux0_reconcile :: proc "contextless" (nc: ^u32, ops: ^u64) -> (m: F2_Mux0_Reconcile) {
	m.k = [F2_3X3_EDGES]u32{90, 39, 5, 108, 62, 4, 82, 112, 12, 34, 67, 39}
	k_buf: [F2_MAX_EDGES]u32
	for e := 0; e < F2_3X3_EDGES; e += 1 { k_buf[e] = m.k[e] }

	cfg := f2_cfg_3x3()
	m.tau_32  = 4
	m.tau_128 = 16
	m.z_32    = f2_eval_2in_ticks(&k_buf, cfg, 32, F2_TICKS, &m.neg_clamps, ops)
	m.z_128   = f2_eval_2in_ticks(&k_buf, cfg, 128, F2_TICKS, &m.neg_clamps, ops)
	nc^ += m.neg_clamps

	m.gamma_32  = m.z_32[3] - m.z_32[2] - m.z_32[1] + m.z_32[0]
	m.gamma_128 = m.z_128[3] - m.z_128[2] - m.z_128[1] + m.z_128[0]

	h32, _ := f2_loss_2in(m.z_32, F2_TT_XOR, m.tau_32)
	h128, _ := f2_loss_2in(m.z_128, F2_TT_AND, m.tau_128)
	m.xor_ok = (h32 == 4)
	m.and_ok = (h128 == 4)
	m.int_rank_inv = f2_has_rank_inversion(m.z_32, m.z_128)

	// Exact linear twin verification via pfa_round_div_i128 at Q32
	lz32  := f2_eval_linear_q32(&k_buf, cfg, 32, ops)
	lz128 := f2_eval_linear_q32(&k_buf, cfg, 128, ops)

	m.lin_exact_4x = true
	for i := 0; i < 4; i += 1 {
		m.lin_z32_q16[i]  = i64(pfa.pfa_round_div_i128(lz32[i], 1 << 16))
		m.lin_z128_q16[i] = i64(pfa.pfa_round_div_i128(lz128[i], 1 << 16))
		diff4 := pfa.pfa_abs_i64(i64(lz128[i] - 4 * lz32[i]))
		if diff4 > 4096 { m.lin_exact_4x = false }
	}
	lg := lz32[3] - lz32[2] - lz32[1] + lz32[0]
	m.lin_gamma_zero = (lg >= -64 && lg <= 64)
	m.lin_rank_inv   = f2_has_rank_inversion_i128(lz32, lz128)

	exact_vals := (m.z_32[0] == 0 && m.z_32[1] == 5 && m.z_32[2] == 4 && m.z_32[3] == 3) &&
		(m.z_128[0] == 0 && m.z_128[1] == 15 && m.z_128[2] == -1 && m.z_128[3] == 16)

	m.reconcile_ok = exact_vals && m.xor_ok && m.and_ok && m.int_rank_inv &&
		m.lin_exact_4x && m.lin_gamma_zero && !m.lin_rank_inv && (m.neg_clamps == 0)
	return
}

// ============================================================================
// Part 2: Single-Task Acquisition Competitors on 3x3 AND 4x4
//   All 16 2-in Boolean functions + 3-MAJ + 3-PARITY
// ============================================================================

@(private)
f2_single_2in_eval_comp :: proc "contextless" (
	comp: F2_Competitor_Id,
	cfg: F2_Lattice_Cfg,
	tt, amp: u32,
	tau: i32,
	max_evals: u32,
	seed: u64,
	nc: ^u32,
	ops: ^u64,
) -> (best_k: [F2_MAX_EDGES]u32, ok: bool, evals: u32) {
	rng := seed
	f2_init_k(&best_k, cfg.n_edges, 32)

	switch comp {
	case .C0_NO_UPDATE:
		h, _ := f2_loss_2in(f2_eval_2in_ticks(&best_k, cfg, amp, F2_TICKS, nc, ops), tt, tau)
		return best_k, (h == 4), 1

	case .C1_LOCAL_ELIG_3FACTOR:
		// Inherited granuloria-a001 3-factor local eligibility search
		k := best_k
		bh, bl := f2_loss_2in(f2_eval_2in_ticks(&k, cfg, amp, F2_TICKS, nc, ops), tt, tau)
		evals = 1
		if bh == 4 { return k, true, evals }
		for evals < max_evals {
			cand := k
			ne := 1 + int((pfa.pfa_splitmix64(&rng) >> 16) & 3)
			if ne == 4 { ne = 2 }
			for _ in 0 ..< ne {
				e := int((pfa.pfa_splitmix64(&rng) >> 16) & 31)
				for e >= cfg.n_edges { e -= cfg.n_edges }
				mag := i32(1 + ((pfa.pfa_splitmix64(&rng) >> 16) & 15))
				if ((pfa.pfa_splitmix64(&rng) >> 16) & 1) == 0 { mag = -mag }
				cand[e] = f2_clamp_k(i32(cand[e]) + mag)
			}
			ch, cl := f2_loss_2in(f2_eval_2in_ticks(&cand, cfg, amp, F2_TICKS, nc, ops), tt, tau)
			evals += 1
			if cl < bl || (cl == bl && ch >= bh && ((pfa.pfa_splitmix64(&rng) >> 16) & 3) == 0) {
				k = cand; bh = ch; bl = cl
				if bh == 4 { return k, true, evals }
			}
		}
		return k, false, evals

	case .C2_RANDOM_MATCHED:
		for ev := u32(1); ev <= max_evals; ev += 1 {
			cand := f2_rand_k(&rng, cfg.n_edges)
			h, _ := f2_loss_2in(f2_eval_2in_ticks(&cand, cfg, amp, F2_TICKS, nc, ops), tt, tau)
			if h == 4 { return cand, true, ev }
		}
		return best_k, false, max_evals

	case .C3_COORDINATE_PERTURB:
		restarts := u32(6)
		per_r, _ := pfa.pfa_div_u64(u64(max_evals), u64(restarts))
		for rs := u32(0); rs < restarts && evals < max_evals; rs += 1 {
			k := best_k if rs == 0 else f2_rand_k(&rng, cfg.n_edges)
			bh, bl := f2_loss_2in(f2_eval_2in_ticks(&k, cfg, amp, F2_TICKS, nc, ops), tt, tau)
			evals += 1
			if bh == 4 { return k, true, evals }
			lim := evals + u32(per_r)
			if lim > max_evals { lim = max_evals }
			for step := u32(0); evals < lim; step += 1 {
				rad := i32(16)
				if step >= 60 { rad = 8 }
				if step >= 140 { rad = 4 }
				if step >= 220 { rad = 2 }
				e := int(step)
				for e >= cfg.n_edges { e -= cfg.n_edges }
				sgn := i32(1) if (pfa.pfa_splitmix64(&rng) & 1) == 0 else i32(-1)
				cand := k
				cand[e] = f2_clamp_k(i32(cand[e]) + sgn * rad)
				ch, cl := f2_loss_2in(f2_eval_2in_ticks(&cand, cfg, amp, F2_TICKS, nc, ops), tt, tau)
				evals += 1
				if ch == 4 { return cand, true, evals }
				if cl < bl || (cl == bl && ch >= bh && (pfa.pfa_splitmix64(&rng) & 3) == 0) {
					k = cand; bh = ch; bl = cl
				}
			}
			best_k = k
		}
		return best_k, false, evals

	case .C4_OPZO_JOINT_UPPER, .C7_SEQ_NAIVE, .C8_SEQ_PROTECTED:
		restarts := u32(8)
		per_r, _ := pfa.pfa_div_u64(u64(max_evals), u64(restarts))
		for rs := u32(0); rs < restarts && evals < max_evals; rs += 1 {
			k := best_k if rs == 0 else f2_rand_k(&rng, cfg.n_edges)
			h0, l0 := f2_loss_2in(f2_eval_2in_ticks(&k, cfg, amp, F2_TICKS, nc, ops), tt, tau)
			evals += 1
			if h0 == 4 { return k, true, evals }
			cur_l := l0; cur_h := h0
			mom: [F2_MAX_EDGES]i32
			lim := evals + u32(per_r)
			if lim > max_evals { lim = max_evals }
			for step := u32(0); evals + 3 <= lim; step += 1 {
				rad := i32(16)
				if step >= 45 { rad = 8 }
				if step >= 95 { rad = 4 }
				if step >= 135 { rad = 2 }
				z := f2_sample_rademacher(&rng, cfg.n_edges, step)
				kp, km: [F2_MAX_EDGES]u32
				for e := 0; e < cfg.n_edges; e += 1 {
					kp[e] = f2_clamp_k(i32(k[e]) + rad * z[e])
					km[e] = f2_clamp_k(i32(k[e]) - rad * z[e])
				}
				hp, lp := f2_loss_2in(f2_eval_2in_ticks(&kp, cfg, amp, F2_TICKS, nc, ops), tt, tau)
				hm, lm := f2_loss_2in(f2_eval_2in_ticks(&km, cfg, amp, F2_TICKS, nc, ops), tt, tau)
				evals += 2
				if hp == 4 { return kp, true, evals }
				if hm == 4 { return km, true, evals }
				if lp < cur_l && lp <= lm {
					k = kp; cur_l = lp; cur_h = hp
				} else if lm < cur_l {
					k = km; cur_l = lm; cur_h = hm
				} else if lp == cur_l && hp >= cur_h && (pfa.pfa_splitmix64(&rng) & 3) == 0 {
					k = kp; cur_h = hp
				} else if lm == cur_l && hm >= cur_h && (pfa.pfa_splitmix64(&rng) & 3) == 0 {
					k = km; cur_h = hm
				}
				diff := lm - lp
				sgn := i32(1) if diff > 0 else (i32(-1) if diff < 0 else i32(0))
				if sgn != 0 {
					kt: [F2_MAX_EDGES]u32
					for e := 0; e < cfg.n_edges; e += 1 {
						m := mom[e] - (mom[e] >> 2) + sgn * z[e] * 8
						if m > 64 { m = 64 } else if m < -64 { m = -64 }
						mom[e] = m
						kt[e] = f2_clamp_k(i32(k[e]) + ((m * rad) >> 5))
					}
					ht, lt := f2_loss_2in(f2_eval_2in_ticks(&kt, cfg, amp, F2_TICKS, nc, ops), tt, tau)
					evals += 1
					if ht == 4 { return kt, true, evals }
					if lt < cur_l || (lt == cur_l && ht >= cur_h && (pfa.pfa_splitmix64(&rng) & 1) == 0) {
						k = kt; cur_l = lt; cur_h = ht
					}
				}
			}
			best_k = k
		}
		return best_k, false, evals

	case .C5_LINEAR_EXACT_RATIONAL:
		// Exact linear diffusive twin search (cannot solve XOR or XNOR!)
		lin_budget := u32(360)
		restarts := u32(4)
		per_r, _ := pfa.pfa_div_u64(u64(lin_budget), u64(restarts))
		for rs := u32(0); rs < restarts && evals < lin_budget; rs += 1 {
			k := best_k if rs == 0 else f2_rand_k(&rng, cfg.n_edges)
			h0, l0 := f2_loss_2in(f2_eval_linear_2in_q20(&k, cfg, amp, ops), tt, tau)
			evals += 1
			if h0 == 4 { return k, true, evals }
			cur_l := l0
			lim := evals + u32(per_r)
			if lim > lin_budget { lim = lin_budget }
			for step := u32(0); evals + 2 <= lim; step += 1 {
				rad := i32(16) if step < 25 else i32(6)
				z := f2_sample_rademacher(&rng, cfg.n_edges, step)
				kp, km: [F2_MAX_EDGES]u32
				for e := 0; e < cfg.n_edges; e += 1 {
					kp[e] = f2_clamp_k(i32(k[e]) + rad * z[e])
					km[e] = f2_clamp_k(i32(k[e]) - rad * z[e])
				}
				hp, lp := f2_loss_2in(f2_eval_linear_2in_q20(&kp, cfg, amp, ops), tt, tau)
				hm, lm := f2_loss_2in(f2_eval_linear_2in_q20(&km, cfg, amp, ops), tt, tau)
				evals += 2
				if hp == 4 { return kp, true, evals }
				if hm == 4 { return km, true, evals }
				if lp < cur_l && lp <= lm { k = kp; cur_l = lp }
				else if lm < cur_l { k = km; cur_l = lm }
			}
		}
		return best_k, false, evals

	case .C6_LUT_PERCEPTRON_MATCHED:
		// Equal-byte 12B linear perceptron (w0, w1, bias: 3 x i32 = 12B) + threshold comparator
		scale := i32(amp >> 5)
		if scale < 1 { scale = 1 }
		for w0 := i32(-6); w0 <= 6; w0 += 1 {
			for w1 := i32(-6); w1 <= 6; w1 += 1 {
				for bias := i32(-6); bias <= 6; bias += 1 {
					evals += 1
					ops^ += 12
					zp := [4]i32{
						bias * scale,
						(w0 + bias) * scale,
						(w1 + bias) * scale,
						(w0 + w1 + bias) * scale,
					}
					h, _ := f2_loss_2in(zp, tt, tau)
					if h == 4 { return best_k, true, evals }
				}
			}
		}
		return best_k, false, evals
	}
	return best_k, false, evals
}

@(private)
f2_single_3in_eval_comp :: proc "contextless" (
	comp: F2_Competitor_Id,
	cfg: F2_Lattice_Cfg,
	tt, amp: u32,
	max_evals: u32,
	seed: u64,
	nc: ^u32,
	ops: ^u64,
) -> (best_k: [F2_MAX_EDGES]u32, best_h: u32, best_tau: i32, evals: u32) {
	rng := seed
	f2_init_k(&best_k, cfg.n_edges, 32)
	best_l := i32(0x7FFF_FFFF)
	best_tau = 1

	switch comp {
	case .C0_NO_UPDATE:
		h, _, tau := f2_loss_3in_best_tau(f2_eval_3in(&best_k, cfg, amp, nc, ops), tt)
		return best_k, h, tau, 1

	case .C1_LOCAL_ELIG_3FACTOR:
		k := best_k
		bh, bl, bt := f2_loss_3in_best_tau(f2_eval_3in(&k, cfg, amp, nc, ops), tt)
		best_h = bh; best_l = bl; best_tau = bt; evals = 1
		if best_h == 8 { return k, 8, best_tau, evals }
		for evals < max_evals {
			cand := k
			ne := 1 + int((pfa.pfa_splitmix64(&rng) >> 16) & 3)
			if ne == 4 { ne = 2 }
			for _ in 0 ..< ne {
				e := int((pfa.pfa_splitmix64(&rng) >> 16) & 31)
				for e >= cfg.n_edges { e -= cfg.n_edges }
				mag := i32(1 + ((pfa.pfa_splitmix64(&rng) >> 16) & 15))
				if ((pfa.pfa_splitmix64(&rng) >> 16) & 1) == 0 { mag = -mag }
				cand[e] = f2_clamp_k(i32(cand[e]) + mag)
			}
			ch, cl, ct := f2_loss_3in_best_tau(f2_eval_3in(&cand, cfg, amp, nc, ops), tt)
			evals += 1
			if ch > best_h || (ch == best_h && cl < best_l) {
				best_h = ch; best_l = cl; best_k = cand; best_tau = ct
			}
			if best_h == 8 { return best_k, 8, best_tau, evals }
			if cl < bl || (cl == bl && ch >= bh && ((pfa.pfa_splitmix64(&rng) >> 16) & 3) == 0) {
				k = cand; bh = ch; bl = cl
			}
		}
		return best_k, best_h, best_tau, evals

	case .C2_RANDOM_MATCHED:
		for ev := u32(1); ev <= max_evals; ev += 1 {
			cand := f2_rand_k(&rng, cfg.n_edges)
			h, l, tau := f2_loss_3in_best_tau(f2_eval_3in(&cand, cfg, amp, nc, ops), tt)
			if h > best_h || (h == best_h && l < best_l) {
				best_h = h; best_l = l; best_k = cand; best_tau = tau
			}
			if best_h == 8 { return best_k, 8, best_tau, ev }
		}
		return best_k, best_h, best_tau, max_evals

	case .C3_COORDINATE_PERTURB:
		restarts := u32(8)
		per_r, _ := pfa.pfa_div_u64(u64(max_evals), u64(restarts))
		for rs := u32(0); rs < restarts && evals < max_evals; rs += 1 {
			k := best_k if rs == 0 else f2_rand_k(&rng, cfg.n_edges)
			bh, bl, bt := f2_loss_3in_best_tau(f2_eval_3in(&k, cfg, amp, nc, ops), tt)
			evals += 1
			if bh > best_h || (bh == best_h && bl < best_l) { best_h = bh; best_l = bl; best_k = k; best_tau = bt }
			if best_h == 8 { return best_k, 8, best_tau, evals }
			lim := evals + u32(per_r)
			if lim > max_evals { lim = max_evals }
			for step := u32(0); evals < lim; step += 1 {
				rad := i32(16)
				if step >= 60 { rad = 8 }
				if step >= 150 { rad = 4 }
				if step >= 240 { rad = 2 }
				e := int(step)
				for e >= cfg.n_edges { e -= cfg.n_edges }
				sgn := i32(1) if (pfa.pfa_splitmix64(&rng) & 1) == 0 else i32(-1)
				cand := k
				cand[e] = f2_clamp_k(i32(cand[e]) + sgn * rad)
				ch, cl, ct := f2_loss_3in_best_tau(f2_eval_3in(&cand, cfg, amp, nc, ops), tt)
				evals += 1
				if ch > best_h || (ch == best_h && cl < best_l) { best_h = ch; best_l = cl; best_k = cand; best_tau = ct }
				if best_h == 8 { return best_k, 8, best_tau, evals }
				if cl < bl || (cl == bl && ch >= bh && (pfa.pfa_splitmix64(&rng) & 3) == 0) {
					k = cand; bh = ch; bl = cl
				}
			}
		}
		return best_k, best_h, best_tau, evals

	case .C4_OPZO_JOINT_UPPER, .C7_SEQ_NAIVE, .C8_SEQ_PROTECTED:
		restarts := u32(10)
		per_r, _ := pfa.pfa_div_u64(u64(max_evals), u64(restarts))
		for rs := u32(0); rs < restarts && evals < max_evals; rs += 1 {
			k := best_k if rs == 0 else f2_rand_k(&rng, cfg.n_edges)
			h0, l0, t0 := f2_loss_3in_best_tau(f2_eval_3in(&k, cfg, amp, nc, ops), tt)
			evals += 1
			if h0 > best_h || (h0 == best_h && l0 < best_l) { best_h = h0; best_l = l0; best_k = k; best_tau = t0 }
			if best_h == 8 { return best_k, 8, best_tau, evals }
			cur_l := l0; cur_h := h0
			mom: [F2_MAX_EDGES]i32
			lim := evals + u32(per_r)
			if lim > max_evals { lim = max_evals }
			for step := u32(0); evals + 3 <= lim; step += 1 {
				rad := i32(16)
				if step >= 45 { rad = 8 }
				if step >= 95 { rad = 4 }
				if step >= 140 { rad = 2 }
				z := f2_sample_rademacher(&rng, cfg.n_edges, step)
				kp, km: [F2_MAX_EDGES]u32
				for e := 0; e < cfg.n_edges; e += 1 {
					kp[e] = f2_clamp_k(i32(k[e]) + rad * z[e])
					km[e] = f2_clamp_k(i32(k[e]) - rad * z[e])
				}
				hp, lp, tp := f2_loss_3in_best_tau(f2_eval_3in(&kp, cfg, amp, nc, ops), tt)
				hm, lm, tm := f2_loss_3in_best_tau(f2_eval_3in(&km, cfg, amp, nc, ops), tt)
				evals += 2
				if hp > best_h || (hp == best_h && lp < best_l) { best_h = hp; best_l = lp; best_k = kp; best_tau = tp }
				if hm > best_h || (hm == best_h && lm < best_l) { best_h = hm; best_l = lm; best_k = km; best_tau = tm }
				if best_h == 8 { return best_k, 8, best_tau, evals }
				if lp < cur_l && lp <= lm {
					k = kp; cur_l = lp; cur_h = hp
				} else if lm < cur_l {
					k = km; cur_l = lm; cur_h = hm
				} else if lp == cur_l && hp >= cur_h && (pfa.pfa_splitmix64(&rng) & 3) == 0 {
					k = kp; cur_h = hp
				} else if lm == cur_l && hm >= cur_h && (pfa.pfa_splitmix64(&rng) & 3) == 0 {
					k = km; cur_h = hm
				}
				diff := lm - lp
				sgn := i32(1) if diff > 0 else (i32(-1) if diff < 0 else i32(0))
				if sgn != 0 {
					kt: [F2_MAX_EDGES]u32
					for e := 0; e < cfg.n_edges; e += 1 {
						m := mom[e] - (mom[e] >> 2) + sgn * z[e] * 8
						if m > 64 { m = 64 } else if m < -64 { m = -64 }
						mom[e] = m
						kt[e] = f2_clamp_k(i32(k[e]) + ((m * rad) >> 5))
					}
					ht, lt, tt_opt := f2_loss_3in_best_tau(f2_eval_3in(&kt, cfg, amp, nc, ops), tt)
					evals += 1
					if ht > best_h || (ht == best_h && lt < best_l) { best_h = ht; best_l = lt; best_k = kt; best_tau = tt_opt }
					if best_h == 8 { return best_k, 8, best_tau, evals }
					if lt < cur_l || (lt == cur_l && ht >= cur_h && (pfa.pfa_splitmix64(&rng) & 1) == 0) {
						k = kt; cur_l = lt; cur_h = ht
					}
				}
			}
		}
		return best_k, best_h, best_tau, evals

	case .C5_LINEAR_EXACT_RATIONAL:
		lin_budget := u32(480)
		restarts := u32(4)
		per_r, _ := pfa.pfa_div_u64(u64(lin_budget), u64(restarts))
		for rs := u32(0); rs < restarts && evals < lin_budget; rs += 1 {
			k := best_k if rs == 0 else f2_rand_k(&rng, cfg.n_edges)
			h0, l0, t0 := f2_loss_3in_best_tau(f2_eval_linear_3in_q20(&k, cfg, amp, ops), tt)
			evals += 1
			if h0 > best_h || (h0 == best_h && l0 < best_l) { best_h = h0; best_l = l0; best_k = k; best_tau = t0 }
			if best_h == 8 { return best_k, 8, best_tau, evals }
			cur_l := l0
			lim := evals + u32(per_r)
			if lim > lin_budget { lim = lin_budget }
			for step := u32(0); evals + 2 <= lim; step += 1 {
				rad := i32(16) if step < 30 else i32(6)
				z := f2_sample_rademacher(&rng, cfg.n_edges, step)
				kp, km: [F2_MAX_EDGES]u32
				for e := 0; e < cfg.n_edges; e += 1 {
					kp[e] = f2_clamp_k(i32(k[e]) + rad * z[e])
					km[e] = f2_clamp_k(i32(k[e]) - rad * z[e])
				}
				hp, lp, tp := f2_loss_3in_best_tau(f2_eval_linear_3in_q20(&kp, cfg, amp, ops), tt)
				hm, lm, tm := f2_loss_3in_best_tau(f2_eval_linear_3in_q20(&km, cfg, amp, ops), tt)
				evals += 2
				if hp > best_h || (hp == best_h && lp < best_l) { best_h = hp; best_l = lp; best_k = kp; best_tau = tp }
				if hm > best_h || (hm == best_h && lm < best_l) { best_h = hm; best_l = lm; best_k = km; best_tau = tm }
				if best_h == 8 { return best_k, 8, best_tau, evals }
				if lp < cur_l && lp <= lm { k = kp; cur_l = lp }
				else if lm < cur_l { k = km; cur_l = lm }
			}
		}
		return best_k, best_h, best_tau, evals

	case .C6_LUT_PERCEPTRON_MATCHED:
		// 12B linear perceptron (w0, w1, w2, bias in i8 + tau in i32)
		for w0 := i32(-3); w0 <= 3; w0 += 1 {
			for w1 := i32(-3); w1 <= 3; w1 += 1 {
				for w2 := i32(-3); w2 <= 3; w2 += 1 {
					for bias := i32(-3); bias <= 3; bias += 1 {
						zp: [8]i32
						for inp := u32(0); inp < 8; inp += 1 {
							b0 := i32(inp & 1)
							b1 := i32((inp >> 1) & 1)
							b2 := i32((inp >> 2) & 1)
							zp[inp] = (w0 * b0 + w1 * b1 + w2 * b2 + bias) * 2
						}
						evals += 1
						ops^ += 24
						h, l, tau := f2_loss_3in_best_tau(zp, tt)
						if h > best_h || (h == best_h && l < best_l) {
							best_h = h; best_l = l; best_tau = tau
						}
						if best_h == 8 { return best_k, 8, best_tau, evals }
					}
				}
			}
		}
		return best_k, best_h, best_tau, evals
	}
	return best_k, best_h, best_tau, evals
}

@(private)
f2_run_lattice_suite :: proc "contextless" (cfg: F2_Lattice_Cfg) -> (suite: F2_Lattice_Suite) {
	suite.is_4x4 = cfg.is_4x4
	suite.n_nodes = u32(cfg.n_nodes)
	suite.n_edges = u32(cfg.n_edges)

	AMP_2IN  :: u32(64)
	BUDGET_2 := u32(2800) if !cfg.is_4x4 else u32(4200)
	BUDGET_3 := u32(5200) if !cfg.is_4x4 else u32(7200)

	// Evaluate representative single-task competitors on 16 2-in + 3-MAJ + 3-PARITY
	// (C4_OPZO_JOINT_UPPER represents Rademacher OPZO single-task; C7/C8 alias OPZO here)
	for ci := 0; ci < 9; ci += 1 {
		comp := F2_Competitor_Id(ci)
		row := &suite.rows[ci]
		row.comp = comp

		switch comp {
		case .C0_NO_UPDATE: row.state_bytes = u64(cfg.n_edges)
		case .C1_LOCAL_ELIG_3FACTOR: row.state_bytes = u64(cfg.n_edges * 2)
		case .C2_RANDOM_MATCHED: row.state_bytes = u64(cfg.n_edges * 2)
		case .C3_COORDINATE_PERTURB: row.state_bytes = u64(cfg.n_edges * 2)
		case .C4_OPZO_JOINT_UPPER: row.state_bytes = u64(cfg.n_edges * 5)
		case .C5_LINEAR_EXACT_RATIONAL: row.state_bytes = u64(cfg.n_edges) + u64(cfg.n_nodes) * 8
		case .C6_LUT_PERCEPTRON_MATCHED: row.state_bytes = 12
		case .C7_SEQ_NAIVE: row.state_bytes = u64(cfg.n_edges * 5)
		case .C8_SEQ_PROTECTED: row.state_bytes = u64(cfg.n_edges * 7)
		}

		// C7 and C8 use the same single-task OPZO engine as C4 on single-task benchmarks
		if comp == .C7_SEQ_NAIVE || comp == .C8_SEQ_PROTECTED {
			c4_row := suite.rows[int(F2_Competitor_Id.C4_OPZO_JOINT_UPPER)]
			row.learned_2in     = c4_row.learned_2in
			row.learned_mask_16 = c4_row.learned_mask_16
			row.xor_ok          = c4_row.xor_ok
			row.xnor_ok         = c4_row.xnor_ok
			row.xor_nat_ok      = c4_row.xor_nat_ok
			row.maj3_hits       = c4_row.maj3_hits
			row.maj3_ok         = c4_row.maj3_ok
			row.parity3_hits    = c4_row.parity3_hits
			row.parity3_ok      = c4_row.parity3_ok
			row.parity3_tau     = c4_row.parity3_tau
			row.evals           = c4_row.evals
			row.ops             = c4_row.ops
			row.neg_clamps      = c4_row.neg_clamps
			continue
		}

		for fn := u32(0); fn < 16; fn += 1 {
			ftau := i32(0) if (fn & 1) == 1 else i32(1)
			seed := u64(0xF210_0001) + u64(fn) * 7919 + (u64(0x4040) if cfg.is_4x4 else u64(0))
			_, ok, ev := f2_single_2in_eval_comp(comp, cfg, fn, AMP_2IN, ftau, BUDGET_2, seed, &row.neg_clamps, &row.ops)
			row.evals += u64(ev)
			if ok {
				row.learned_2in += 1
				row.learned_mask_16 |= (1 << fn)
				if fn == F2_TT_XOR { row.xor_ok = true }
				if fn == F2_TT_XNOR { row.xnor_ok = true }
			}
		}

		// Natural-threshold XOR at A = 32, tau = 7 (3x3) or tau = 4 (4x4)
		nat_tau := i32(7) if !cfg.is_4x4 else i32(4)
		_, nat_ok, nat_ev := f2_single_2in_eval_comp(
			comp, cfg, F2_TT_XOR, 32, nat_tau, BUDGET_2,
			u64(0xF220_0001) + (u64(0x4040) if cfg.is_4x4 else u64(0)),
			&row.neg_clamps, &row.ops,
		)
		row.xor_nat_ok = nat_ok
		row.evals += u64(nat_ev)

		// 3-MAJ (0xE8) and 3-PARITY (0x96)
		_, mh, _, mev := f2_single_3in_eval_comp(
			comp, cfg, F2_TT_MAJ3, AMP_2IN, BUDGET_3,
			u64(0xF230_0001) + (u64(0x4040) if cfg.is_4x4 else u64(0)),
			&row.neg_clamps, &row.ops,
		)
		row.maj3_hits = mh
		row.maj3_ok = (mh == 8)
		row.evals += u64(mev)

		_, ph, ptau, pev := f2_single_3in_eval_comp(
			comp, cfg, F2_TT_PARITY3, AMP_2IN, BUDGET_3,
			u64(0xF230_0002) + (u64(0x4040) if cfg.is_4x4 else u64(0)),
			&row.neg_clamps, &row.ops,
		)
		row.parity3_hits = ph
		row.parity3_ok = (ph == 8)
		row.parity3_tau = ptau
		row.evals += u64(pev)
	}

	opzo := suite.rows[int(F2_Competitor_Id.C4_OPZO_JOINT_UPPER)]
	rand := suite.rows[int(F2_Competitor_Id.C2_RANDOM_MATCHED)]
	lin  := suite.rows[int(F2_Competitor_Id.C5_LINEAR_EXACT_RATIONAL)]
	perc := suite.rows[int(F2_Competitor_Id.C6_LUT_PERCEPTRON_MATCHED)]

	ok_suite := (opzo.neg_clamps == 0) && opzo.xor_nat_ok &&
		(opzo.learned_2in >= rand.learned_2in) &&
		(!lin.xor_ok) && (!perc.xor_ok) && (opzo.maj3_ok)
	suite.opzo_gate = .PASS if ok_suite else .FAIL
	return
}

// ============================================================================
// Part 3: Continual & Multiplexed Sequential Acquisition (32 dev + 128 sealed)
// ============================================================================

@(private)
f2_phase_a_train_opzo :: proc "contextless" (
	cfg: F2_Lattice_Cfg,
	tt, amp: u32,
	tau: i32,
	max_evals: u32,
	seed: u64,
	nc: ^u32,
	ops: ^u64,
) -> (best_k: [F2_MAX_EDGES]u32, ok: bool, evals: u32) {
	rng := seed
	f2_init_k(&best_k, cfg.n_edges, 32)
	best_h: u32 = 0
	best_l := i32(0x7FFF_FFFF)

	// Homeostatic Phase-A score: once hits == 4, keep outputs near threshold (low |z| excess)
	// strictly using Phase-A samples (ZERO Phase-B knowledge!) so operating regime stays non-saturated.
	phase_a_score :: proc "contextless" (z: [4]i32, tt: u32, tau: i32) -> (hits: u32, loss: i32, homeo: i32) {
		hits, loss = f2_loss_2in(z, tt, tau)
		if hits < 4 {
			return hits, loss, loss * 64
		}
		m := f2_margin_2in(z, tt, tau)
		// Reward margin up to 2, penalize large output saturation |z[i]| beyond tau+4
		m_pen := i32(0) if m >= 2 else (2 - m) * 12
		sat_pen := i32(0)
		for i := 0; i < 4; i += 1 {
			az := i32(pfa.pfa_abs_i32(z[i]))
			if az > tau + 4 { sat_pen += (az - (tau + 4)) }
		}
		return hits, 0, m_pen + sat_pen
	}

	restarts := u32(4)
	per_r, _ := pfa.pfa_div_u64(u64(max_evals), u64(restarts))
	best_homeo := i32(0x7FFF_FFFF)

	for rs := u32(0); rs < restarts && evals < max_evals; rs += 1 {
		k := best_k if rs == 0 else f2_rand_k(&rng, cfg.n_edges)
		h0, l0, hm0 := phase_a_score(f2_eval_2in_ticks(&k, cfg, amp, F2_TICKS, nc, ops), tt, tau)
		evals += 1
		if h0 > best_h || (h0 == best_h && hm0 < best_homeo) {
			best_h = h0; best_l = l0; best_homeo = hm0; best_k = k
		}
		cur_s := hm0; cur_h := h0
		mom: [F2_MAX_EDGES]i32
		lim := evals + u32(per_r)
		if lim > max_evals { lim = max_evals }

		polish_left := i32(-1)
		if h0 == 4 { polish_left = 48 }

		for step := u32(0); evals + 3 <= lim; step += 1 {
			if polish_left == 0 { break }
			if polish_left > 0 { polish_left -= 1 }

			rad := i32(16)
			if step >= 40 || polish_left > 0 { rad = 4 }
			if step >= 85 { rad = 2 }
			if polish_left > 0 && polish_left < 24 { rad = 1 }

			z := f2_sample_rademacher(&rng, cfg.n_edges, step)
			kp, km: [F2_MAX_EDGES]u32
			for e := 0; e < cfg.n_edges; e += 1 {
				kp[e] = f2_clamp_k(i32(k[e]) + rad * z[e])
				km[e] = f2_clamp_k(i32(k[e]) - rad * z[e])
			}
			hp, lp, hmp := phase_a_score(f2_eval_2in_ticks(&kp, cfg, amp, F2_TICKS, nc, ops), tt, tau)
			hm, lm, hmm := phase_a_score(f2_eval_2in_ticks(&km, cfg, amp, F2_TICKS, nc, ops), tt, tau)
			evals += 2

			if hp > best_h || (hp == best_h && hmp < best_homeo) {
				best_h = hp; best_l = lp; best_homeo = hmp; best_k = kp
				if hp == 4 && polish_left < 0 { polish_left = 48 }
			}
			if hm > best_h || (hm == best_h && hmm < best_homeo) {
				best_h = hm; best_l = lm; best_homeo = hmm; best_k = km
				if hm == 4 && polish_left < 0 { polish_left = 48 }
			}

			if hmp < cur_s && hmp <= hmm {
				k = kp; cur_s = hmp; cur_h = hp
			} else if hmm < cur_s {
				k = km; cur_s = hmm; cur_h = hm
			} else if hmp == cur_s && hp >= cur_h && (pfa.pfa_splitmix64(&rng) & 3) == 0 {
				k = kp; cur_h = hp
			} else if hmm == cur_s && hm >= cur_h && (pfa.pfa_splitmix64(&rng) & 3) == 0 {
				k = km; cur_h = hm
			}

			diff := hmm - hmp
			sgn := i32(1) if diff > 0 else (i32(-1) if diff < 0 else i32(0))
			if sgn != 0 {
				kt: [F2_MAX_EDGES]u32
				for e := 0; e < cfg.n_edges; e += 1 {
					m := mom[e] - (mom[e] >> 2) + sgn * z[e] * 8
					if m > 64 { m = 64 } else if m < -64 { m = -64 }
					mom[e] = m
					kt[e] = f2_clamp_k(i32(k[e]) + ((m * rad) >> 5))
				}
				ht, lt, hmt := phase_a_score(f2_eval_2in_ticks(&kt, cfg, amp, F2_TICKS, nc, ops), tt, tau)
				evals += 1
				if ht > best_h || (ht == best_h && hmt < best_homeo) {
					best_h = ht; best_l = lt; best_homeo = hmt; best_k = kt
					if ht == 4 && polish_left < 0 { polish_left = 48 }
				}
				if hmt < cur_s || (hmt == cur_s && ht >= cur_h && (pfa.pfa_splitmix64(&rng) & 1) == 0) {
					k = kt; cur_s = hmt; cur_h = ht
				}
			}
		}
		if best_h == 4 { break }
	}
	_ = best_l
	return best_k, (best_h == 4), evals
}

// Local Phase-A sensitivity mask sens[e] computed STRICTLY from Phase-A samples!
@(private)
f2_compute_phase_a_sens :: proc "contextless" (
	k_a: ^[F2_MAX_EDGES]u32,
	cfg: F2_Lattice_Cfg,
	tt_a, amp_a: u32,
	tau_a: i32,
	nc: ^u32,
	ops: ^u64,
) -> (sens: [F2_MAX_EDGES]u8, evals: u32) {
	z_base := f2_eval_2in_ticks(k_a, cfg, amp_a, F2_TICKS, nc, ops)
	evals += 1
	probes := [4]i32{8, 4, 2, 1}
	scores := [4]u8{80, 140, 200, 255}

	for e := 0; e < cfg.n_edges; e += 1 {
		s_val := u8(8)
		max_dz := u32(0)
		for pi := 0; pi < 4; pi += 1 {
			d := probes[pi]
			broke := false
			for sgn := 0; sgn < 2; sgn += 1 {
				kp := k_a^
				kp[e] = f2_clamp_k(i32(kp[e]) + (d if sgn == 0 else -d))
				zp := f2_eval_2in_ticks(&kp, cfg, amp_a, F2_TICKS, nc, ops)
				evals += 1
				hp, _ := f2_loss_2in(zp, tt_a, tau_a)
				if pi == 0 {
					for i := 0; i < 4; i += 1 {
						dz := pfa.pfa_abs_i32(zp[i] - z_base[i])
						if dz > max_dz { max_dz = dz }
					}
				}
				if hp < 4 { broke = true }
			}
			if broke {
				s_val = scores[pi]
			} else {
				break
			}
		}
		if s_val == 8 {
			cand := 4 + max_dz * 2
			if cand > 48 { cand = 48 }
			s_val = u8(cand)
		}
		sens[e] = s_val
	}
	return sens, evals
}

@(private)
f2_ewc_penalty :: proc "contextless" (
	k, k_anchor: ^[F2_MAX_EDGES]u32,
	sens: ^[F2_MAX_EDGES]u8,
	n_edges: int,
	shift_r: uint,
) -> i32 {
	pen := u64(0)
	for e := 0; e < n_edges; e += 1 {
		d := u64(pfa.pfa_abs_i32(i32(k[e]) - i32(k_anchor[e])))
		pen += (u64(sens[e]) * d * d) >> shift_r
	}
	if pen > 0x3FFF_FFFF { pen = 0x3FFF_FFFF }
	return i32(pen)
}

// Phase B protected update: starts from K_A, sees ZERO A data & ZERO A score!
@(private)
f2_phase_b_protected_opzo :: proc "contextless" (
	k_init: ^[F2_MAX_EDGES]u32,
	sens: ^[F2_MAX_EDGES]u8,
	cfg: F2_Lattice_Cfg,
	tt_b, amp_b: u32,
	tau_b: i32,
	max_evals: u32,
	seed: u64,
	nc: ^u32,
	ops: ^u64,
) -> (best_k: [F2_MAX_EDGES]u32, ok: bool, evals: u32) {
	rng := seed
	k_anchor := k_init^
	k := k_init^
	best_k = k

	// Check if already solved at Phase-B entry
	h0, l0 := f2_loss_2in(f2_eval_2in_ticks(&k, cfg, amp_b, F2_TICKS, nc, ops), tt_b, tau_b)
	evals += 1
	if h0 == 4 { return k, true, evals }

	// Build edge protection tiers: allow low-sensitivity edges first!
	best_solved := false
	best_solved_pen := i32(0x7FFF_FFFF)
	best_l := l0
	best_h := h0

	stage_caps := [3]u8{80, 140, 255}
	stage_shifts := [3]uint{4, 3, 2}
	stage_budgets := [3]u32{560, 480, 460}

	for stg := 0; stg < 3 && evals < max_evals; stg += 1 {
		if best_solved { break }
		cap := stage_caps[stg]
		shf := stage_shifts[stg]
		// Ensure at least 4 lowest-sensitivity edges are active in stage 0
		active: [F2_MAX_EDGES]bool
		cnt := 0
		for e := 0; e < cfg.n_edges; e += 1 {
			if sens[e] <= cap { active[e] = true; cnt += 1 }
		}
		if cnt < 4 {
			// Activate lowest-sensitivity edges up to 5
			used: [F2_MAX_EDGES]bool
			for _ in 0 ..< 5 {
				bi := -1; bv := u8(255)
				for e := 0; e < cfg.n_edges; e += 1 {
					if !used[e] && sens[e] <= bv { bv = sens[e]; bi = e }
				}
				if bi >= 0 { active[bi] = true; used[bi] = true }
			}
		}

		cur_h, cur_l := f2_loss_2in(f2_eval_2in_ticks(&k, cfg, amp_b, F2_TICKS, nc, ops), tt_b, tau_b)
		cur_obj := cur_l * 1024 + f2_ewc_penalty(&k, &k_anchor, sens, cfg.n_edges, shf)
		mom: [F2_MAX_EDGES]i32
		lim := evals + stage_budgets[stg]
		if lim > max_evals { lim = max_evals }

		polish := i32(-1)
		for step := u32(0); evals + 3 <= lim; step += 1 {
			if polish == 0 { break }
			if polish > 0 { polish -= 1 }

			rad := i32(8)
			if step >= 50 || polish > 0 { rad = 4 }
			if step >= 110 { rad = 2 }
			if polish > 0 && polish < 12 { rad = 1 }

			z_raw := f2_sample_rademacher(&rng, cfg.n_edges, step)
			z: [F2_MAX_EDGES]i32
			for e := 0; e < cfg.n_edges; e += 1 {
				if active[e] { z[e] = z_raw[e] }
			}

			kp, km: [F2_MAX_EDGES]u32
			for e := 0; e < cfg.n_edges; e += 1 {
				kp[e] = f2_clamp_k(i32(k[e]) + rad * z[e])
				km[e] = f2_clamp_k(i32(k[e]) - rad * z[e])
			}
			hp, lp := f2_loss_2in(f2_eval_2in_ticks(&kp, cfg, amp_b, F2_TICKS, nc, ops), tt_b, tau_b)
			hm, lm := f2_loss_2in(f2_eval_2in_ticks(&km, cfg, amp_b, F2_TICKS, nc, ops), tt_b, tau_b)
			evals += 2

			pen_p := f2_ewc_penalty(&kp, &k_anchor, sens, cfg.n_edges, shf)
			pen_m := f2_ewc_penalty(&km, &k_anchor, sens, cfg.n_edges, shf)
			obj_p := lp * 1024 + pen_p
			obj_m := lm * 1024 + pen_m

			if hp == 4 && (!best_solved || pen_p < best_solved_pen) {
				best_solved = true; best_solved_pen = pen_p; best_k = kp
				if polish < 0 { polish = 20 }
			}
			if hm == 4 && (!best_solved || pen_m < best_solved_pen) {
				best_solved = true; best_solved_pen = pen_m; best_k = km
				if polish < 0 { polish = 20 }
			}
			if !best_solved && (lp < best_l || (lp == best_l && hp > best_h)) {
				best_l = lp; best_h = hp; best_k = kp
			}
			if !best_solved && (lm < best_l || (lm == best_l && hm > best_h)) {
				best_l = lm; best_h = hm; best_k = km
			}

			if obj_p < cur_obj && obj_p <= obj_m {
				k = kp; cur_obj = obj_p; cur_l = lp; cur_h = hp
			} else if obj_m < cur_obj {
				k = km; cur_obj = obj_m; cur_l = lm; cur_h = hm
			} else if !best_solved && lp <= cur_l && hp >= cur_h && (pfa.pfa_splitmix64(&rng) & 7) == 0 {
				k = kp; cur_obj = obj_p; cur_l = lp; cur_h = hp
			} else if !best_solved && lm <= cur_l && hm >= cur_h && (pfa.pfa_splitmix64(&rng) & 7) == 0 {
				k = km; cur_obj = obj_m; cur_l = lm; cur_h = hm
			}

			diff := obj_m - obj_p
			sgn := i32(1) if diff > 0 else (i32(-1) if diff < 0 else i32(0))
			if sgn != 0 {
				kt: [F2_MAX_EDGES]u32
				for e := 0; e < cfg.n_edges; e += 1 {
					if !active[e] { kt[e] = k[e]; continue }
					m := mom[e] - (mom[e] >> 2) + sgn * z[e] * 8
					if m > 64 { m = 64 } else if m < -64 { m = -64 }
					mom[e] = m
					kt[e] = f2_clamp_k(i32(k[e]) + ((m * rad) >> 5))
				}
				ht, lt := f2_loss_2in(f2_eval_2in_ticks(&kt, cfg, amp_b, F2_TICKS, nc, ops), tt_b, tau_b)
				evals += 1
				pen_t := f2_ewc_penalty(&kt, &k_anchor, sens, cfg.n_edges, shf)
				obj_t := lt * 1024 + pen_t
				if ht == 4 && (!best_solved || pen_t < best_solved_pen) {
					best_solved = true; best_solved_pen = pen_t; best_k = kt
					if polish < 0 { polish = 20 }
				}
				if obj_t < cur_obj {
					k = kt; cur_obj = obj_t
				}
			}
		}
		if !best_solved { k = best_k }
	}
	return best_k, best_solved, evals
}

// Phase B naive (ZERO A data & ZERO protection)
@(private)
f2_phase_b_naive_opzo :: proc "contextless" (
	k_init: ^[F2_MAX_EDGES]u32,
	cfg: F2_Lattice_Cfg,
	tt_b, amp_b: u32,
	tau_b: i32,
	max_evals: u32,
	seed: u64,
	nc: ^u32,
	ops: ^u64,
) -> (best_k: [F2_MAX_EDGES]u32, ok: bool, evals: u32) {
	rng := seed
	k := k_init^
	best_k = k
	h0, l0 := f2_loss_2in(f2_eval_2in_ticks(&k, cfg, amp_b, F2_TICKS, nc, ops), tt_b, tau_b)
	evals += 1
	if h0 == 4 { return k, true, evals }
	cur_l := l0; cur_h := h0
	mom: [F2_MAX_EDGES]i32
	for step := u32(0); evals + 3 <= max_evals; step += 1 {
		rad := i32(12)
		if step >= 45 { rad = 6 }
		if step >= 95 { rad = 3 }
		if step >= 150 { rad = 1 }
		z := f2_sample_rademacher(&rng, cfg.n_edges, step)
		kp, km: [F2_MAX_EDGES]u32
		for e := 0; e < cfg.n_edges; e += 1 {
			kp[e] = f2_clamp_k(i32(k[e]) + rad * z[e])
			km[e] = f2_clamp_k(i32(k[e]) - rad * z[e])
		}
		hp, lp := f2_loss_2in(f2_eval_2in_ticks(&kp, cfg, amp_b, F2_TICKS, nc, ops), tt_b, tau_b)
		hm, lm := f2_loss_2in(f2_eval_2in_ticks(&km, cfg, amp_b, F2_TICKS, nc, ops), tt_b, tau_b)
		evals += 2
		if hp == 4 { return kp, true, evals }
		if hm == 4 { return km, true, evals }
		if lp < cur_l && lp <= lm {
			k = kp; cur_l = lp; cur_h = hp; best_k = kp
		} else if lm < cur_l {
			k = km; cur_l = lm; cur_h = hm; best_k = km
		}
		diff := lm - lp
		sgn := i32(1) if diff > 0 else (i32(-1) if diff < 0 else i32(0))
		if sgn != 0 {
			kt: [F2_MAX_EDGES]u32
			for e := 0; e < cfg.n_edges; e += 1 {
				m := mom[e] - (mom[e] >> 2) + sgn * z[e] * 8
				if m > 64 { m = 64 } else if m < -64 { m = -64 }
				mom[e] = m
				kt[e] = f2_clamp_k(i32(k[e]) + ((m * rad) >> 5))
			}
			ht, lt := f2_loss_2in(f2_eval_2in_ticks(&kt, cfg, amp_b, F2_TICKS, nc, ops), tt_b, tau_b)
			evals += 1
			if ht == 4 { return kt, true, evals }
			if lt < cur_l { k = kt; cur_l = lt; cur_h = ht; best_k = kt }
		}
	}
	return best_k, false, evals
}

// Joint offline upper bound (C4_OPZO_JOINT_UPPER): optimizes A@S1 + B@S2 (+ C@S3) simultaneously
@(private)
f2_joint_offline_opzo :: proc "contextless" (
	cfg: F2_Lattice_Cfg,
	tt_a, amp_a: u32, tau_a: i32,
	tt_b, amp_b: u32, tau_b: i32,
	has_c: bool, tt_c, amp_c: u32, tau_c: i32,
	max_evals: u32,
	seed: u64,
	nc: ^u32,
	ops: ^u64,
) -> (best_k: [F2_MAX_EDGES]u32, ok: bool, evals: u32) {
	rng := seed
	f2_init_k(&best_k, cfg.n_edges, 32)
	need := u32(8) if !has_c else u32(12)
	best_h: u32 = 0
	best_l := i32(0x7FFF_FFFF)

	eval_joint :: proc "contextless" (
		k: ^[F2_MAX_EDGES]u32, cfg: F2_Lattice_Cfg,
		ta, aa: u32, taua: i32, tb, ab: u32, taub: i32,
		hc_flag: bool, tc, ac: u32, tauc: i32,
		nc: ^u32, ops: ^u64,
	) -> (h: u32, l: i32) {
		ha, la := f2_loss_2in(f2_eval_2in_ticks(k, cfg, aa, F2_TICKS, nc, ops), ta, taua)
		hb, lb := f2_loss_2in(f2_eval_2in_ticks(k, cfg, ab, F2_TICKS, nc, ops), tb, taub)
		h = ha + hb; l = la + lb
		if hc_flag {
			hc, lc := f2_loss_2in(f2_eval_2in_ticks(k, cfg, ac, F2_TICKS, nc, ops), tc, tauc)
			h += hc; l += lc
		}
		return
	}

	restarts := u32(4)
	per_r, _ := pfa.pfa_div_u64(u64(max_evals), u64(restarts))
	for rs := u32(0); rs < restarts && evals < max_evals; rs += 1 {
		k := best_k if rs == 0 else f2_rand_k(&rng, cfg.n_edges)
		h0, l0 := eval_joint(&k, cfg, tt_a, amp_a, tau_a, tt_b, amp_b, tau_b, has_c, tt_c, amp_c, tau_c, nc, ops)
		evals += 1
		if h0 > best_h || (h0 == best_h && l0 < best_l) { best_h = h0; best_l = l0; best_k = k }
		if best_h == need { return best_k, true, evals }
		cur_l := l0; cur_h := h0
		mom: [F2_MAX_EDGES]i32
		lim := evals + u32(per_r)
		if lim > max_evals { lim = max_evals }
		for step := u32(0); evals + 3 <= lim; step += 1 {
			rad := i32(16)
			if step >= 45 { rad = 8 }
			if step >= 95 { rad = 4 }
			if step >= 135 { rad = 2 }
			z := f2_sample_rademacher(&rng, cfg.n_edges, step)
			kp, km: [F2_MAX_EDGES]u32
			for e := 0; e < cfg.n_edges; e += 1 {
				kp[e] = f2_clamp_k(i32(k[e]) + rad * z[e])
				km[e] = f2_clamp_k(i32(k[e]) - rad * z[e])
			}
			hp, lp := eval_joint(&kp, cfg, tt_a, amp_a, tau_a, tt_b, amp_b, tau_b, has_c, tt_c, amp_c, tau_c, nc, ops)
			hm, lm := eval_joint(&km, cfg, tt_a, amp_a, tau_a, tt_b, amp_b, tau_b, has_c, tt_c, amp_c, tau_c, nc, ops)
			evals += 2
			if hp > best_h || (hp == best_h && lp < best_l) { best_h = hp; best_l = lp; best_k = kp }
			if hm > best_h || (hm == best_h && lm < best_l) { best_h = hm; best_l = lm; best_k = km }
			if best_h == need { return best_k, true, evals }
			if lp < cur_l && lp <= lm {
				k = kp; cur_l = lp; cur_h = hp
			} else if lm < cur_l {
				k = km; cur_l = lm; cur_h = hm
			} else if lp == cur_l && hp >= cur_h && (pfa.pfa_splitmix64(&rng) & 3) == 0 {
				k = kp; cur_h = hp
			} else if lm == cur_l && hm >= cur_h && (pfa.pfa_splitmix64(&rng) & 3) == 0 {
				k = km; cur_h = hm
			}
			diff := lm - lp
			sgn := i32(1) if diff > 0 else (i32(-1) if diff < 0 else i32(0))
			if sgn != 0 {
				kt: [F2_MAX_EDGES]u32
				for e := 0; e < cfg.n_edges; e += 1 {
					m := mom[e] - (mom[e] >> 2) + sgn * z[e] * 8
					if m > 64 { m = 64 } else if m < -64 { m = -64 }
					mom[e] = m
					kt[e] = f2_clamp_k(i32(k[e]) + ((m * rad) >> 5))
				}
				ht, lt := eval_joint(&kt, cfg, tt_a, amp_a, tau_a, tt_b, amp_b, tau_b, has_c, tt_c, amp_c, tau_c, nc, ops)
				evals += 1
				if ht > best_h || (ht == best_h && lt < best_l) { best_h = ht; best_l = lt; best_k = kt }
				if best_h == need { return best_k, true, evals }
				if lt < cur_l || (lt == cur_l && ht >= cur_h && (pfa.pfa_splitmix64(&rng) & 1) == 0) {
					k = kt; cur_l = lt; cur_h = ht
				}
			}
		}
	}
	return best_k, (best_h == need), evals
}

// Local-only Phase B for C1 (3-factor), C2 (random), C3 (coordinate perturb)
@(private)
f2_seq_train_simple_comp :: proc "contextless" (
	comp: F2_Competitor_Id,
	k_init: ^[F2_MAX_EDGES]u32,
	cfg: F2_Lattice_Cfg,
	tt, amp: u32,
	tau: i32,
	max_evals: u32,
	seed: u64,
	nc: ^u32,
	ops: ^u64,
) -> (best_k: [F2_MAX_EDGES]u32, ok: bool, evals: u32) {
	rng := seed
	k := k_init^
	best_k = k
	bh, bl := f2_loss_2in(f2_eval_2in_ticks(&k, cfg, amp, F2_TICKS, nc, ops), tt, tau)
	evals = 1
	if bh == 4 { return k, true, evals }

	switch comp {
	case .C1_LOCAL_ELIG_3FACTOR:
		for evals < max_evals {
			cand := k
			ne := 1 + int((pfa.pfa_splitmix64(&rng) >> 16) & 3)
			if ne == 4 { ne = 2 }
			for _ in 0 ..< ne {
				e := int((pfa.pfa_splitmix64(&rng) >> 16) & 31)
				for e >= cfg.n_edges { e -= cfg.n_edges }
				mag := i32(1 + ((pfa.pfa_splitmix64(&rng) >> 16) & 15))
				if ((pfa.pfa_splitmix64(&rng) >> 16) & 1) == 0 { mag = -mag }
				cand[e] = f2_clamp_k(i32(cand[e]) + mag)
			}
			ch, cl := f2_loss_2in(f2_eval_2in_ticks(&cand, cfg, amp, F2_TICKS, nc, ops), tt, tau)
			evals += 1
			if cl < bl || (cl == bl && ch >= bh && ((pfa.pfa_splitmix64(&rng) >> 16) & 3) == 0) {
				k = cand; bh = ch; bl = cl
				if bh == 4 { return k, true, evals }
			}
		}
		return k, false, evals

	case .C2_RANDOM_MATCHED:
		for evals < max_evals {
			cand := f2_rand_k(&rng, cfg.n_edges)
			ch, _ := f2_loss_2in(f2_eval_2in_ticks(&cand, cfg, amp, F2_TICKS, nc, ops), tt, tau)
			evals += 1
			if ch == 4 { return cand, true, evals }
		}
		return best_k, false, evals

	case .C3_COORDINATE_PERTURB:
		for step := u32(0); evals < max_evals; step += 1 {
			rad := i32(12)
			if step >= 60 { rad = 6 }
			if step >= 160 { rad = 3 }
			if step >= 300 { rad = 1 }
			e := int(step)
			for e >= cfg.n_edges { e -= cfg.n_edges }
			sgn := i32(1) if (pfa.pfa_splitmix64(&rng) & 1) == 0 else i32(-1)
			cand := k
			cand[e] = f2_clamp_k(i32(cand[e]) + sgn * rad)
			ch, cl := f2_loss_2in(f2_eval_2in_ticks(&cand, cfg, amp, F2_TICKS, nc, ops), tt, tau)
			evals += 1
			if ch == 4 { return cand, true, evals }
			if cl < bl || (cl == bl && ch >= bh && (pfa.pfa_splitmix64(&rng) & 3) == 0) {
				k = cand; bh = ch; bl = cl
			}
		}
		return k, false, evals

	case .C0_NO_UPDATE, .C4_OPZO_JOINT_UPPER, .C5_LINEAR_EXACT_RATIONAL, .C6_LUT_PERCEPTRON_MATCHED, .C7_SEQ_NAIVE, .C8_SEQ_PROTECTED:
		return k, (bh == 4), evals
	}
	return k, false, evals
}

// Check robustness neighborhood: amp +-1, +-2 and ticks +-1, +-2
@(private)
f2_check_robust_neighborhood :: proc "contextless" (
	k: ^[F2_MAX_EDGES]u32,
	cfg: F2_Lattice_Cfg,
	tt_a, amp_a: u32, tau_a: i32,
	tt_b, amp_b: u32, tau_b: i32,
	nc: ^u32,
	ops: ^u64,
) -> (amp1_ok, amp2_ok, tick1_ok, tick2_ok: bool) {
	amp1_ok = true
	for d in ([2]i32{-1, 1}) {
		ha, _ := f2_loss_2in(f2_eval_2in_ticks(k, cfg, u32(i32(amp_a) + d), F2_TICKS, nc, ops), tt_a, tau_a)
		hb, _ := f2_loss_2in(f2_eval_2in_ticks(k, cfg, u32(i32(amp_b) + d), F2_TICKS, nc, ops), tt_b, tau_b)
		if ha != 4 || hb != 4 { amp1_ok = false }
	}
	amp2_ok = amp1_ok
	if amp2_ok {
		for d in ([2]i32{-2, 2}) {
			ha, _ := f2_loss_2in(f2_eval_2in_ticks(k, cfg, u32(i32(amp_a) + d), F2_TICKS, nc, ops), tt_a, tau_a)
			hb, _ := f2_loss_2in(f2_eval_2in_ticks(k, cfg, u32(i32(amp_b) + d), F2_TICKS, nc, ops), tt_b, tau_b)
			if ha != 4 || hb != 4 { amp2_ok = false }
		}
	}
	tick1_ok = true
	for dt in ([2]i32{-1, 1}) {
		tk := u32(i32(F2_TICKS) + dt)
		ha, _ := f2_loss_2in(f2_eval_2in_ticks(k, cfg, amp_a, tk, nc, ops), tt_a, tau_a)
		hb, _ := f2_loss_2in(f2_eval_2in_ticks(k, cfg, amp_b, tk, nc, ops), tt_b, tau_b)
		if ha != 4 || hb != 4 { tick1_ok = false }
	}
	tick2_ok = tick1_ok
	if tick2_ok {
		for dt in ([2]i32{-2, 2}) {
			tk := u32(i32(F2_TICKS) + dt)
			ha, _ := f2_loss_2in(f2_eval_2in_ticks(k, cfg, amp_a, tk, nc, ops), tt_a, tau_a)
			hb, _ := f2_loss_2in(f2_eval_2in_ticks(k, cfg, amp_b, tk, nc, ops), tt_b, tau_b)
			if ha != 4 || hb != 4 { tick2_ok = false }
		}
	}
	return
}

@(private)
f2_run_seq_scenario :: proc "contextless" (
	sc: F2_Seq_Scenario_Id,
	c8_witnesses: ^[F2_DEV_SEEDS][F2_MAX_EDGES]u32,
	save_witnesses: bool,
) -> (srep: F2_Seq_Scenario_Report) {
	srep.scenario = sc
	cfg := f2_cfg_3x3()

	// Scenario parameters: (A, B, optional C/D)
	tt_a := F2_TT_XOR; amp_a := u32(32); tau_a := F2_BASE_TAU
	tt_b := F2_TT_AND; amp_b := u32(128); tau_b := F2_BASE_TAU * 4
	tt_c := F2_TT_OR;  amp_c := u32(64);  tau_c := F2_BASE_TAU * 2
	has_c := false

	switch sc {
	case .SEQ_FORWARD:
		tt_a = F2_TT_XOR; amp_a = 32;  tau_a = F2_BASE_TAU
		tt_b = F2_TT_AND; amp_b = 128; tau_b = F2_BASE_TAU * 4
	case .SEQ_REVERSE:
		tt_a = F2_TT_AND; amp_a = 128; tau_a = F2_BASE_TAU * 4
		tt_b = F2_TT_XOR; amp_b = 32;  tau_b = F2_BASE_TAU
	case .SEQ_CHAIN:
		tt_a = F2_TT_XOR; amp_a = 32;  tau_a = F2_BASE_TAU
		tt_b = F2_TT_AND; amp_b = 128; tau_b = F2_BASE_TAU * 4
		tt_c = F2_TT_OR;  amp_c = 64;  tau_c = F2_BASE_TAU * 2
		has_c = true
	case .SEQ_SAME_S_CONFLICT:
		tt_a = F2_TT_XOR; amp_a = 32; tau_a = F2_BASE_TAU
		tt_b = F2_TT_AND; amp_b = 32; tau_b = F2_BASE_TAU
	}

	comb_arr: [9][F2_TOT_SEEDS]i64
	mmin_arr: [9][F2_TOT_SEEDS]i64

	dev_a_hits: [9]u32; dev_b_hits: [9]u32; dev_both_hits: [9]u32
	conf_a_hits: [9]u32; conf_b_hits: [9]u32; conf_both_hits: [9]u32; conf_all3_hits: [9]u32
	all_both_hits: [9]u32; rank_inv_cnt: [9]u32
	amp1_cnt: [9]u32; amp2_cnt: [9]u32; tick1_cnt: [9]u32; tick2_cnt: [9]u32

	for ci := 0; ci < 9; ci += 1 {
		cs := &srep.comps[ci]
		comp := F2_Competitor_Id(ci)
		cs.comp = comp
		cs.scenario = sc
		cs.is_continual = (comp != .C4_OPZO_JOINT_UPPER)
		cs.n_dev = F2_DEV_SEEDS
		cs.n_conf = F2_CONF_SEEDS
		switch comp {
		case .C0_NO_UPDATE: cs.state_bytes = 12
		case .C1_LOCAL_ELIG_3FACTOR: cs.state_bytes = 24
		case .C2_RANDOM_MATCHED: cs.state_bytes = 24
		case .C3_COORDINATE_PERTURB: cs.state_bytes = 24
		case .C4_OPZO_JOINT_UPPER: cs.state_bytes = 60
		case .C5_LINEAR_EXACT_RATIONAL: cs.state_bytes = 156
		case .C6_LUT_PERCEPTRON_MATCHED: cs.state_bytes = 12
		case .C7_SEQ_NAIVE: cs.state_bytes = 60
		case .C8_SEQ_PROTECTED:
			cs.state_bytes = 84
			cs.extra_prot_bytes = 24 // K_A (12B) + sens[e] (12B)
		}
	}

	// Hoist deterministic equal-byte linear perceptron fit (C6) once per scenario
	fit_perc :: proc "contextless" (tt, amp: u32, tau: i32, ops: ^u64) -> (w: [3]i32, ev: u64) {
		sc_p := i32(amp >> 5)
		if sc_p < 1 { sc_p = 1 }
		best_hp: u32 = 0
		best_lp := i32(0x7FFF_FFFF)
		for w0 := i32(-4); w0 <= 4; w0 += 1 {
			for w1 := i32(-4); w1 <= 4; w1 += 1 {
				for b := i32(-4); b <= 4; b += 1 {
					ev += 1; ops^ += 12
					zp := [4]i32{b * sc_p, (w0 + b) * sc_p, (w1 + b) * sc_p, (w0 + w1 + b) * sc_p}
					h, l := f2_loss_2in(zp, tt, tau)
					if h > best_hp || (h == best_hp && l < best_lp) {
						best_hp = h; best_lp = l; w = [3]i32{w0, w1, b}
					}
				}
			}
		}
		return
	}
	eval_perc :: #force_inline proc "contextless" (w: [3]i32, amp: u32, ops: ^u64) -> [4]i32 {
		sc_p := i32(amp >> 5)
		if sc_p < 1 { sc_p = 1 }
		ops^ += 12
		return [4]i32{
			w[2] * sc_p,
			(w[0] + w[2]) * sc_p,
			(w[1] + w[2]) * sc_p,
			(w[0] + w[1] + w[2]) * sc_p,
		}
	}
	perc_ops_base: u64 = 0
	_, ep1_h := fit_perc(tt_a, amp_a, tau_a, &perc_ops_base)
	w2_h, ep2_h := fit_perc(tt_b, amp_b, tau_b, &perc_ops_base)
	perc_ev_base := ep1_h + ep2_h
	perc_w_base := w2_h
	if sc == .SEQ_CHAIN {
		_, ep3_h := fit_perc(tt_c, amp_c, tau_c, &perc_ops_base)
		w4_h, ep4_h := fit_perc(tt_a, amp_a, tau_a, &perc_ops_base)
		perc_ev_base += ep3_h + ep4_h
		perc_w_base = w4_h
	}

	for sd := 0; sd < F2_TOT_SEEDS; sd += 1 {
		seed := u64(0xF2A0_0001) + u64(sd) * 0x9E37_79B9 + u64(sc) * 0x1000_0003

		// Shared paired Phase-A OPZO solution for C7 and C8!
		nc_pa: u32 = 0; ops_pa: u64 = 0
		k_pa, _, ev_pa := f2_phase_a_train_opzo(cfg, tt_a, amp_a, tau_a, 1000, seed ~ 0xAA01, &nc_pa, &ops_pa)

		// Compute local Phase-A sensitivity mask sens[e] strictly using Phase-A samples (charged to C8!)
		nc_se: u32 = 0; ops_se: u64 = 0
		sens_a, ev_se := f2_compute_phase_a_sens(&k_pa, cfg, tt_a, amp_a, tau_a, &nc_se, &ops_se)

		k_c8_seed: [F2_MAX_EDGES]u32

		// Run C8 before C5 so C5 evaluates the exact linear twin on C8's frozen K!
		comp_order := [9]int{0, 1, 2, 3, 4, 6, 7, 8, 5}
		for oi := 0; oi < 9; oi += 1 {
			ci := comp_order[oi]
			cs := &srep.comps[ci]
			comp := F2_Competitor_Id(ci)
			nc_loc: u32 = 0
			ops_loc: u64 = 0
			ev_loc: u64 = 0
			k_final: [F2_MAX_EDGES]u32
			f2_init_k(&k_final, cfg.n_edges, 32)

			za: [4]i32; zb: [4]i32; zc: [4]i32
			ok_a := false; ok_b := false; ok_c := false
			ha: u32 = 0; hb: u32 = 0
			perc_w: [3]i32

			switch comp {
			case .C0_NO_UPDATE:
				ev_loc = 2
				za = f2_eval_2in_ticks(&k_final, cfg, amp_a, F2_TICKS, &nc_loc, &ops_loc)
				zb = f2_eval_2in_ticks(&k_final, cfg, amp_b, F2_TICKS, &nc_loc, &ops_loc)

			case .C1_LOCAL_ELIG_3FACTOR, .C2_RANDOM_MATCHED, .C3_COORDINATE_PERTURB:
				k0 := k_final
				k1, _, e1 := f2_seq_train_simple_comp(comp, &k0, cfg, tt_a, amp_a, tau_a, 450, seed ~ u64(ci * 17 + 1), &nc_loc, &ops_loc)
				k2, _, e2 := f2_seq_train_simple_comp(comp, &k1, cfg, tt_b, amp_b, tau_b, 450, seed ~ u64(ci * 17 + 2), &nc_loc, &ops_loc)
				ev_loc = u64(e1 + e2)
				k_final = k2
				if sc == .SEQ_CHAIN {
					k3, _, e3 := f2_seq_train_simple_comp(comp, &k_final, cfg, tt_c, amp_c, tau_c, 350, seed ~ u64(ci * 17 + 3), &nc_loc, &ops_loc)
					k4, _, e4 := f2_seq_train_simple_comp(comp, &k3, cfg, tt_a, amp_a, tau_a, 350, seed ~ u64(ci * 17 + 4), &nc_loc, &ops_loc)
					ev_loc += u64(e3 + e4)
					k_final = k4
				}
				za = f2_eval_2in_ticks(&k_final, cfg, amp_a, F2_TICKS, &nc_loc, &ops_loc)
				zb = f2_eval_2in_ticks(&k_final, cfg, amp_b, F2_TICKS, &nc_loc, &ops_loc)

			case .C4_OPZO_JOINT_UPPER:
				kj, _, ej := f2_joint_offline_opzo(
					cfg, tt_a, amp_a, tau_a, tt_b, amp_b, tau_b,
					has_c, tt_c, amp_c, tau_c, 2700, seed ~ 0x4401, &nc_loc, &ops_loc,
				)
				ev_loc = u64(ej)
				k_final = kj
				za = f2_eval_2in_ticks(&k_final, cfg, amp_a, F2_TICKS, &nc_loc, &ops_loc)
				zb = f2_eval_2in_ticks(&k_final, cfg, amp_b, F2_TICKS, &nc_loc, &ops_loc)

			case .C5_LINEAR_EXACT_RATIONAL:
				// Exact rational linear twin check on C8's learned K (proving scale invariance of linear dynamics!)
				k_final = k_c8_seed
				lza := f2_eval_linear_q32(&k_final, cfg, amp_a, &ops_loc)
				lzb := f2_eval_linear_q32(&k_final, cfg, amp_b, &ops_loc)
				for i := 0; i < 4; i += 1 {
					za[i] = i32(pfa.pfa_round_div_i128(lza[i], 1 << 32))
					zb[i] = i32(pfa.pfa_round_div_i128(lzb[i], 1 << 32))
				}
				ev_loc = 2

			case .C6_LUT_PERCEPTRON_MATCHED:
				ev_loc = perc_ev_base
				ops_loc += perc_ops_base
				perc_w = perc_w_base
				za = eval_perc(perc_w, amp_a, &ops_loc)
				zb = eval_perc(perc_w, amp_b, &ops_loc)

			case .C7_SEQ_NAIVE:
				nc_loc += nc_pa; ops_loc += ops_pa; ev_loc += u64(ev_pa)
				kb, _, eb := f2_phase_b_naive_opzo(&k_pa, cfg, tt_b, amp_b, tau_b, 800, seed ~ 0x7702, &nc_loc, &ops_loc)
				ev_loc += u64(eb)
				k_final = kb
				if sc == .SEQ_CHAIN {
					kc, _, ec := f2_phase_b_naive_opzo(&k_final, cfg, tt_c, amp_c, tau_c, 600, seed ~ 0x7703, &nc_loc, &ops_loc)
					kd, _, ed := f2_phase_b_naive_opzo(&kc, cfg, tt_a, amp_a, tau_a, 600, seed ~ 0x7704, &nc_loc, &ops_loc)
					ev_loc += u64(ec + ed)
					k_final = kd
				}
				za = f2_eval_2in_ticks(&k_final, cfg, amp_a, F2_TICKS, &nc_loc, &ops_loc)
				zb = f2_eval_2in_ticks(&k_final, cfg, amp_b, F2_TICKS, &nc_loc, &ops_loc)

			case .C8_SEQ_PROTECTED:
				nc_loc += nc_pa + nc_se; ops_loc += ops_pa + ops_se
				ev_loc += u64(ev_pa + ev_se)
				kb, _, eb := f2_phase_b_protected_opzo(&k_pa, &sens_a, cfg, tt_b, amp_b, tau_b, 1200, seed ~ 0x8802, &nc_loc, &ops_loc)
				ev_loc += u64(eb)
				k_final = kb
				if sc == .SEQ_CHAIN {
					sens_b, esb := f2_compute_phase_a_sens(&k_final, cfg, tt_b, amp_b, tau_b, &nc_loc, &ops_loc)
					ev_loc += u64(esb)
					sens_ab: [F2_MAX_EDGES]u8
					for e := 0; e < cfg.n_edges; e += 1 {
						sm := u32(sens_a[e]) + u32(sens_b[e])
						sens_ab[e] = u8(255 if sm > 255 else sm)
					}
					kc, _, ec := f2_phase_b_protected_opzo(&k_final, &sens_ab, cfg, tt_c, amp_c, tau_c, 600, seed ~ 0x8803, &nc_loc, &ops_loc)
					ev_loc += u64(ec)
					sens_c, esc := f2_compute_phase_a_sens(&kc, cfg, tt_c, amp_c, tau_c, &nc_loc, &ops_loc)
					ev_loc += u64(esc)
					sens_abc: [F2_MAX_EDGES]u8
					for e := 0; e < cfg.n_edges; e += 1 {
						sm := u32(sens_ab[e]) + u32(sens_c[e])
						sens_abc[e] = u8(255 if sm > 255 else sm)
					}
					kd, _, ed := f2_phase_b_protected_opzo(&kc, &sens_abc, cfg, tt_a, amp_a, tau_a, 600, seed ~ 0x8804, &nc_loc, &ops_loc)
					ev_loc += u64(ed)
					k_final = kd
				}
				k_c8_seed = k_final
				if save_witnesses && sd < F2_DEV_SEEDS {
					c8_witnesses[sd] = k_final
				}
				za = f2_eval_2in_ticks(&k_final, cfg, amp_a, F2_TICKS, &nc_loc, &ops_loc)
				zb = f2_eval_2in_ticks(&k_final, cfg, amp_b, F2_TICKS, &nc_loc, &ops_loc)
			}

			ha, _ = f2_loss_2in(za, tt_a, tau_a)
			hb, _ = f2_loss_2in(zb, tt_b, tau_b)
			ok_a = (ha == 4)
			ok_b = (hb == 4)
			both := ok_a && ok_b
			if has_c {
				if comp == .C5_LINEAR_EXACT_RATIONAL {
					lzc := f2_eval_linear_q32(&k_final, cfg, amp_c, &ops_loc)
					for i := 0; i < 4; i += 1 { zc[i] = i32(pfa.pfa_round_div_i128(lzc[i], 1 << 32)) }
				} else if comp == .C6_LUT_PERCEPTRON_MATCHED {
					sc_pc := i32(amp_c >> 5)
					if sc_pc < 1 { sc_pc = 1 }
					ops_loc += 12
					zc = [4]i32{
						perc_w[2] * sc_pc,
						(perc_w[0] + perc_w[2]) * sc_pc,
						(perc_w[1] + perc_w[2]) * sc_pc,
						(perc_w[0] + perc_w[1] + perc_w[2]) * sc_pc,
					}
				} else {
					zc = f2_eval_2in_ticks(&k_final, cfg, amp_c, F2_TICKS, &nc_loc, &ops_loc)
				}
				hc, _ := f2_loss_2in(zc, tt_c, tau_c)
				ok_c = (hc == 4)
			}

			if sd < F2_DEV_SEEDS {
				if ok_a { dev_a_hits[ci] += 1 }
				if ok_b { dev_b_hits[ci] += 1 }
				if both { dev_both_hits[ci] += 1 }
			} else {
				if ok_a { conf_a_hits[ci] += 1 }
				if ok_b { conf_b_hits[ci] += 1 }
				if both { conf_both_hits[ci] += 1 }
				if has_c && both && ok_c { conf_all3_hits[ci] += 1 }
			}
			if both { all_both_hits[ci] += 1 }
			if f2_has_rank_inversion(za, zb) { rank_inv_cnt[ci] += 1 }

			comb_arr[ci][sd] = i64((ha + hb) * 125)
			ma := f2_margin_2in(za, tt_a, tau_a)
			mb := f2_margin_2in(zb, tt_b, tau_b)
			mmin_arr[ci][sd] = i64(ma if ma < mb else mb)

			// Robustness neighborhood check (skipped for C5/C6 which use analytical/perceptron rules)
			if comp != .C5_LINEAR_EXACT_RATIONAL && comp != .C6_LUT_PERCEPTRON_MATCHED {
				if both {
					a1, a2, t1, t2 := f2_check_robust_neighborhood(&k_final, cfg, tt_a, amp_a, tau_a, tt_b, amp_b, tau_b, &nc_loc, &ops_loc)
					if a1 { amp1_cnt[ci] += 1 }
					if a2 { amp2_cnt[ci] += 1 }
					if t1 { tick1_cnt[ci] += 1 }
					if t2 { tick2_cnt[ci] += 1 }
				}
			}

			cs.total_evals += ev_loc
			cs.ops += ops_loc
			if nc_loc > cs.max_neg_clamps { cs.max_neg_clamps = nc_loc }
		}
	}

	for ci := 0; ci < 9; ci += 1 {
		cs := &srep.comps[ci]
		cs.dev_a_pm     = pfa.pfa_permille(u64(dev_a_hits[ci]), F2_DEV_SEEDS)
		cs.dev_b_pm     = pfa.pfa_permille(u64(dev_b_hits[ci]), F2_DEV_SEEDS)
		cs.dev_both_pm  = pfa.pfa_permille(u64(dev_both_hits[ci]), F2_DEV_SEEDS)
		cs.conf_a_pm    = pfa.pfa_permille(u64(conf_a_hits[ci]), F2_CONF_SEEDS)
		cs.conf_b_pm    = pfa.pfa_permille(u64(conf_b_hits[ci]), F2_CONF_SEEDS)
		cs.conf_both_pm = pfa.pfa_permille(u64(conf_both_hits[ci]), F2_CONF_SEEDS)
		cs.conf_all3_pm = pfa.pfa_permille(u64(conf_all3_hits[ci]), F2_CONF_SEEDS)
		cs.all_both_pm  = pfa.pfa_permille(u64(all_both_hits[ci]), F2_TOT_SEEDS)
		cs.rank_inv_pm  = pfa.pfa_permille(u64(rank_inv_cnt[ci]), F2_TOT_SEEDS)
		cs.rob_amp_pm1_pm  = pfa.pfa_permille(u64(amp1_cnt[ci]), F2_TOT_SEEDS)
		cs.rob_amp_pm2_pm  = pfa.pfa_permille(u64(amp2_cnt[ci]), F2_TOT_SEEDS)
		cs.rob_tick_pm1_pm = pfa.pfa_permille(u64(tick1_cnt[ci]), F2_TOT_SEEDS)
		cs.rob_tick_pm2_pm = pfa.pfa_permille(u64(tick2_cnt[ci]), F2_TOT_SEEDS)
		me, _ := pfa.pfa_div_u64(cs.total_evals, F2_TOT_SEEDS)
		cs.mean_evals = me

		sc_comb := pfa.pfa_summarize_i64(comb_arr[ci][:])
		sc_mmin := pfa.pfa_summarize_i64(mmin_arr[ci][:])
		cs.med_comb_pm = sc_comb.med; cs.q25_comb_pm = sc_comb.q25; cs.q75_comb_pm = sc_comb.q75
		cs.med_margin_min = sc_mmin.med; cs.q25_margin_min = sc_mmin.q25; cs.q75_margin_min = sc_mmin.q75

		cs.gate_80 = .PASS if cs.conf_both_pm >= 800 else .FAIL
	}

	c7 := srep.comps[int(F2_Competitor_Id.C7_SEQ_NAIVE)]
	c8 := srep.comps[int(F2_Competitor_Id.C8_SEQ_PROTECTED)]
	srep.c8_vs_c7_delta_pm = i64(c8.conf_both_pm) - i64(c7.conf_both_pm)
	if sc == .SEQ_SAME_S_CONFLICT {
		// Honest conflict control: expected 0% coexistence at identical S=32!
		srep.c8_gate = .PASS if (c8.conf_both_pm == 0 && srep.comps[4].conf_both_pm == 0) else .FAIL
	} else {
		srep.c8_gate = .PASS if (c8.conf_both_pm >= 800 && srep.c8_vs_c7_delta_pm > 0) else .FAIL
	}
	return
}

// ============================================================================
// Part 4: Living-Query Erosion (8, 32, 128), 16x Precision Upgrade, Blind Ctx
// ============================================================================

@(private)
f2_run_interference_suite :: proc "contextless" (
	witnesses: ^[F2_DEV_SEEDS][F2_MAX_EDGES]u32,
	nc: ^u32,
	ops: ^u64,
) -> (ir: F2_Interference_Report) {
	cfg := f2_cfg_3x3()
	ir.n_witnesses = F2_DEV_SEEDS
	tau_a := F2_BASE_TAU
	tau_b := F2_BASE_TAU * 4

	base_both: u32 = 0
	l8_x: u32 = 0; l8_a: u32 = 0; l8_b: u32 = 0; l8_dk: u64 = 0
	l32_x: u32 = 0; l32_a: u32 = 0; l32_b: u32 = 0; l32_dk: u64 = 0
	l128_x: u32 = 0; l128_a: u32 = 0; l128_b: u32 = 0; l128_dk: u64 = 0
	s16_x: u32 = 0; s16_a: u32 = 0; s16_b: u32 = 0; s16_ri: u32 = 0; s16_ext: u32 = 0
	blind_hits: u32 = 0
	scaled_hits: u32 = 0

	for wi := 0; wi < F2_DEV_SEEDS; wi += 1 {
		kw := witnesses[wi]
		za0 := f2_eval_2in_ticks(&kw, cfg, 32, F2_TICKS, nc, ops)
		zb0 := f2_eval_2in_ticks(&kw, cfg, 128, F2_TICKS, nc, ops)
		hx0, _ := f2_loss_2in(za0, F2_TT_XOR, tau_a)
		ha0, _ := f2_loss_2in(zb0, F2_TT_AND, tau_b)
		if hx0 == 4 && ha0 == 4 { base_both += 1 }
		if hx0 == 4 && ha0 == 4 { scaled_hits += 1 }

		// Blind task-context check: test EVERY fixed threshold tau_blind in [-16..48]
		// across unknown scale queries S in {32, 128}
		best_blind_for_w := false
		for tb := i32(-16); tb <= 48; tb += 1 {
			hbx, _ := f2_loss_2in(za0, F2_TT_XOR, tb)
			hba, _ := f2_loss_2in(zb0, F2_TT_AND, tb)
			if hbx == 4 && hba == 4 { best_blind_for_w = true; break }
		}
		if best_blind_for_w { blind_hits += 1 }

		// Living-query erosion: 8, 32, 128 unlabelled living queries
		kl := kw
		for q := u32(0); q < 128; q += 1 {
			inp := q & 3
			amp_q := u32(32) if ((q & 4) == 0) else u32(128)
			_ = f2_eval_living_query_3x3(&kl, inp, amp_q, nc, ops)
			if q == 7 || q == 31 || q == 127 {
				zx := f2_eval_2in_ticks(&kl, cfg, 32, F2_TICKS, nc, ops)
				za := f2_eval_2in_ticks(&kl, cfg, 128, F2_TICKS, nc, ops)
				hx, _ := f2_loss_2in(zx, F2_TT_XOR, tau_a)
				ha, _ := f2_loss_2in(za, F2_TT_AND, tau_b)
				dk := u64(0)
				for e := 0; e < F2_3X3_EDGES; e += 1 {
					dk += u64(pfa.pfa_abs_i32(i32(kl[e]) - i32(kw[e])))
				}
				if q == 7 {
					if hx == 4 { l8_x += 1 }
					if ha == 4 { l8_a += 1 }
					if hx == 4 && ha == 4 { l8_b += 1 }
					l8_dk += dk
				} else if q == 31 {
					if hx == 4 { l32_x += 1 }
					if ha == 4 { l32_a += 1 }
					if hx == 4 && ha == 4 { l32_b += 1 }
					l32_dk += dk
				} else {
					if hx == 4 { l128_x += 1 }
					if ha == 4 { l128_a += 1 }
					if hx == 4 && ha == 4 { l128_b += 1 }
					l128_dk += dk
				}
			}
		}

		// 16x precision-upgrade interference (amp*16, tau*16)
		z16a := f2_eval_2in_ticks(&kw, cfg, 32 << 4, F2_TICKS, nc, ops)
		z16b := f2_eval_2in_ticks(&kw, cfg, 128 << 4, F2_TICKS, nc, ops)
		h16x, _ := f2_loss_2in(z16a, F2_TT_XOR, tau_a << 4)
		h16a, _ := f2_loss_2in(z16b, F2_TT_AND, tau_b << 4)
		if h16x == 4 { s16_x += 1 }
		if h16a == 4 { s16_a += 1 }
		if h16x == 4 && h16a == 4 { s16_b += 1 } else if hx0 == 4 && ha0 == 4 { s16_ext += 1 }
		if f2_has_rank_inversion(z16a, z16b) { s16_ri += 1 }
	}

	ir.baseline_both_pm = pfa.pfa_permille(u64(base_both), F2_DEV_SEEDS)
	ir.live8_xor_pm     = pfa.pfa_permille(u64(l8_x), F2_DEV_SEEDS)
	ir.live8_and_pm     = pfa.pfa_permille(u64(l8_a), F2_DEV_SEEDS)
	ir.live8_both_pm    = pfa.pfa_permille(u64(l8_b), F2_DEV_SEEDS)
	q8, _              := pfa.pfa_div_u64(l8_dk, F2_DEV_SEEDS)
	ir.live8_mean_dk    = u32(q8)

	ir.live32_xor_pm    = pfa.pfa_permille(u64(l32_x), F2_DEV_SEEDS)
	ir.live32_and_pm    = pfa.pfa_permille(u64(l32_a), F2_DEV_SEEDS)
	ir.live32_both_pm   = pfa.pfa_permille(u64(l32_b), F2_DEV_SEEDS)
	q32, _             := pfa.pfa_div_u64(l32_dk, F2_DEV_SEEDS)
	ir.live32_mean_dk   = u32(q32)

	ir.live128_xor_pm   = pfa.pfa_permille(u64(l128_x), F2_DEV_SEEDS)
	ir.live128_and_pm   = pfa.pfa_permille(u64(l128_a), F2_DEV_SEEDS)
	ir.live128_both_pm  = pfa.pfa_permille(u64(l128_b), F2_DEV_SEEDS)
	q128, _            := pfa.pfa_div_u64(l128_dk, F2_DEV_SEEDS)
	ir.live128_mean_dk  = u32(q128)

	ir.s16_xor_pm       = pfa.pfa_permille(u64(s16_x), F2_DEV_SEEDS)
	ir.s16_and_pm       = pfa.pfa_permille(u64(s16_a), F2_DEV_SEEDS)
	ir.s16_both_pm      = pfa.pfa_permille(u64(s16_b), F2_DEV_SEEDS)
	ir.s16_rank_inv_pm  = pfa.pfa_permille(u64(s16_ri), F2_DEV_SEEDS)
	ir.s16_extinct_pm   = pfa.pfa_permille(u64(s16_ext), u64(base_both if base_both > 0 else 1))

	ir.blind_ctx_best_pm = pfa.pfa_permille(u64(blind_hits), F2_DEV_SEEDS)
	ir.scaled_ctx_pm     = pfa.pfa_permille(u64(scaled_hits), F2_DEV_SEEDS)
	ir.blind_ctx_gap_pm  = i64(ir.scaled_ctx_pm) - i64(ir.blind_ctx_best_pm)

	ok_int := (ir.baseline_both_pm >= 800) && (ir.live128_both_pm < ir.baseline_both_pm) &&
		(ir.s16_extinct_pm >= 500) && (ir.blind_ctx_gap_pm >= 500)
	ir.interference_gate = .PASS if ok_int else .FAIL
	return
}

// ============================================================================
// Public Entry Point: run_f2_polymorphia(rep: ^F2_Report)
// ============================================================================

run_f2_polymorphia :: proc(rep: ^F2_Report) {
	rep^ = {}
	nc: u32 = 0
	ops: u64 = 0

	// 1. Reconcile FRONTIER-A001 MUX0 witness & C5 exact rational linear twin
	rep.mux0 = f2_run_mux0_reconcile(&nc, &ops)
	rep.tiers.reconcile_gate = .PASS if rep.mux0.reconcile_ok else .FAIL

	// 2. 2-in all 16 Boolean functions + 3-MAJ + 3-PARITY on 3x3 AND 4x4
	rep.lattice_3x3 = f2_run_lattice_suite(f2_cfg_3x3())
	rep.lattice_4x4 = f2_run_lattice_suite(f2_cfg_4x4())
	rep.tiers.acq_3x3_gate = rep.lattice_3x3.opzo_gate
	rep.tiers.acq_4x4_gate = rep.lattice_4x4.opzo_gate
	for ci := 0; ci < 9; ci += 1 {
		if ci < 7 {
			nc += rep.lattice_3x3.rows[ci].neg_clamps + rep.lattice_4x4.rows[ci].neg_clamps
			ops += rep.lattice_3x3.rows[ci].ops + rep.lattice_4x4.rows[ci].ops
		}
	}

	// 3. Sequential continual & multiplexing trials (32 dev + 128 sealed confirm seeds)
	c8_forward_witnesses: [F2_DEV_SEEDS][F2_MAX_EDGES]u32
	for si := 0; si < 4; si += 1 {
		sc := F2_Seq_Scenario_Id(si)
		rep.seq[si] = f2_run_seq_scenario(sc, &c8_forward_witnesses, sc == .SEQ_FORWARD)
		for ci := 0; ci < 9; ci += 1 {
			nc += rep.seq[si].comps[ci].max_neg_clamps
			ops += rep.seq[si].comps[ci].ops
		}
	}
	rep.tiers.seq_forward_gate  = rep.seq[0].c8_gate
	rep.tiers.seq_reverse_gate  = rep.seq[1].c8_gate
	rep.tiers.seq_chain_gate    = rep.seq[2].c8_gate
	rep.tiers.seq_conflict_gate = rep.seq[3].c8_gate

	// 4. Living-query erosion (8, 32, 128) + 16x precision upgrade + blind task-context check
	rep.interference = f2_run_interference_suite(&c8_forward_witnesses, &nc, &ops)
	rep.tiers.interference_gate = rep.interference.interference_gate

	rep.neg_clamps = nc
	rep.cfl_ok = (nc == 0)
	rep.ops = ops

	dig := u64(0xF200_0002_0000_0001)
	pfa.pfa_fnv_mix(&dig, u64(1 if rep.mux0.reconcile_ok else 0))
	pfa.pfa_fnv_mix(&dig, u64(rep.lattice_3x3.rows[4].learned_2in) | (u64(rep.lattice_4x4.rows[4].learned_2in) << 16))
	for si := 0; si < 4; si += 1 {
		for ci := 0; ci < 9; ci += 1 {
			cs := rep.seq[si].comps[ci]
			pfa.pfa_fnv_mix(&dig, u64(cs.conf_both_pm) | (u64(cs.rank_inv_pm) << 16) | (u64(cs.rob_amp_pm1_pm) << 32))
		}
	}
	pfa.pfa_fnv_mix(&dig, u64(rep.interference.live128_both_pm) | (u64(rep.interference.s16_extinct_pm) << 16) | (u64(rep.interference.blind_ctx_best_pm) << 32))

	flags := u16(rep.tiers.reconcile_gate) |
		(u16(rep.tiers.acq_3x3_gate) << 2) |
		(u16(rep.tiers.acq_4x4_gate) << 4) |
		(u16(rep.tiers.seq_forward_gate) << 6) |
		(u16(rep.tiers.seq_reverse_gate) << 8) |
		(u16(rep.tiers.seq_chain_gate) << 10) |
		(u16(rep.tiers.seq_conflict_gate) << 12) |
		(u16(rep.tiers.interference_gate) << 14)

	rep.receipt = pfa.Pfa_Receipt_64{
		magic     = pfa.PFA_MAGIC,
		lane_id   = 2,
		flags     = flags,
		seed_root = 0xF2A0_0001,
		ops       = ops,
		mem_bytes = size_of(F2_Report),
		metric_a  = i64(rep.seq[0].comps[8].conf_both_pm),
		metric_b  = i64(rep.seq[1].comps[8].conf_both_pm),
		digest    = dig,
		extra     = u64(rep.lattice_3x3.rows[4].learned_2in) | (u64(rep.lattice_4x4.rows[4].learned_2in) << 8) | (u64(rep.interference.s16_extinct_pm) << 16),
	}
}
