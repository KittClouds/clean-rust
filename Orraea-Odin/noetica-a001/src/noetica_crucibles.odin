package noetica_a001

// Six Crucibles (N01-N06) for NOETICA-A001.
// Enforces NOETICA-PREFLIGHT-V01.md and Approved Locks #2 and #3.

// ============================================================================
// Online GF(2) Affine Subspace Learner for N02 (100% charged inside Noetica_Core)
// ============================================================================

subspace_reset :: proc(core: ^Noetica_Core) {
	core.sub_origin = 0
	core.sub_has_origin = false
	core.sub_rank = 0
	core.sub_witness_cnt = 0
	for i := 0; i < MAX_DIM; i += 1 {
		core.sub_basis[i] = 0
		core.sub_pivot[i] = 0
	}
}

highest_bit16 :: proc(v: u16) -> u8 {
	for b := u8(15); b > 0; b -= 1 {
		if ((v >> b) & 1) != 0 {
			return b
		}
	}
	return 0
}

subspace_add_witness :: proc(core: ^Noetica_Core, x: u16) {
	if core.sub_witness_cnt < MAX_WITNESSES {
		core.sub_witnesses[core.sub_witness_cnt] = x
		core.sub_witness_cnt += 1
	}
	if !core.sub_has_origin {
		core.sub_origin = x
		core.sub_has_origin = true
		return
	}
	v := x ~ core.sub_origin
	// Reduce v against existing echelon basis
	for i := u8(0); i < core.sub_rank; i += 1 {
		piv := core.sub_pivot[i]
		if ((v >> piv) & 1) != 0 {
			v ~= core.sub_basis[i]
		}
	}
	if v != 0 && core.sub_rank < MAX_DIM {
		piv := highest_bit16(v)
		// Eliminate this pivot from existing basis rows for clean reduced echelon form
		for i := u8(0); i < core.sub_rank; i += 1 {
			if ((core.sub_basis[i] >> piv) & 1) != 0 {
				core.sub_basis[i] ~= v
			}
		}
		core.sub_basis[core.sub_rank] = v
		core.sub_pivot[core.sub_rank] = piv
		core.sub_rank += 1
	}
}

subspace_point :: proc(core: ^Noetica_Core, comb: u32) -> u16 {
	pt := core.sub_origin
	for i := u8(0); i < core.sub_rank; i += 1 {
		if ((comb >> i) & 1) != 0 {
			pt ~= core.sub_basis[i]
		}
	}
	return pt
}

// ============================================================================
// N01 · Exact Sparse Spectral Disagreement, Cancellation Audit & Amortized Win
// ============================================================================

run_n01 :: proc(core: ^Noetica_Core) -> N01_Report {
	rep := N01_Report{}

	// --- Sub-test 1A: Opposite-bias cancellation audit (h_0 = 0, h_1 = 1) ---
	court_reset(core, 6)
	court_add_hyp(core, 0, 0) // eps = +1
	court_add_hyp(core, 0, 1) // eps = -1 -> w_0 = 0, ORIGINAL H = 2 MUST NOT SHRINK!
	st_cancel := court_build_sparse_spectrum(core)

	rep.cancel_h = st_cancel.orig_h
	rep.cancel_w0 = 0
	if core.active_count > 0 {
		rep.cancel_w0 = i64(core.active_weight[0])
	}
	rep.cancel_dc = core.dc_coeff
	cancel_ok := (st_cancel.orig_h == 2) && (st_cancel.merge_cancellations == 1) && (core.dc_coeff == 4) && (core.term_count == 0)
	dummy_ops: i64 = 0
	for x := u32(0); x < 64; x += 1 {
		ds := eval_sparse_d(core, u16(x), &dummy_ops)
		dd := eval_direct_lh_d(core, u16(x), &dummy_ops)
		if ds != 4 || dd != 4 {
			cancel_ok = false
		}
	}
	rep.cancel_exact_ok = cancel_ok

	// --- Sub-test 1B: Structured bent-modulated court with exact pair & merge cancellations ---
	DIM :: u32(10)
	N_ADDR :: u32(1) << DIM // 1024
	ROUNDS :: u32(4)

	// 4 linearly independent 10-bit basis vectors
	basis := [4]u16{0x02d, 0x0d2, 0x164, 0x299}
	extra_cancel_mask := u16(0x303) // outside span(basis) for an explicit merge cancellation inside main court

	court_reset(core, DIM)
	for idx := u32(0); idx < 16; idx += 1 {
		m0 := u8(idx & 1)
		m1 := u8((idx >> 1) & 1)
		m2 := u8((idx >> 2) & 1)
		m3 := u8((idx >> 3) & 1)

		mask: u16 = 0
		if m0 != 0 { mask ~= basis[0] }
		if m1 != 0 { mask ~= basis[1] }
		if m2 != 0 { mask ~= basis[2] }
		if m3 != 0 { mask ~= basis[3] }

		// Bent sign f(m) = (m0 & m1) ^ (m2 & m3)
		bias := (m0 & m1) ~ (m2 & m3)
		// Asymmetric magnitude: 10 + 4*(-1)^m0 + 2*(-1)^m2 in {16, 12, 8, 4}
		mag: u32 = 16
		if m0 == 0 && m2 == 1 {
			mag = 12
		} else if m0 == 1 && m2 == 0 {
			mag = 8
		} else if m0 == 1 && m2 == 1 {
			mag = 4
		}
		for c := u32(0); c < mag; c += 1 {
			court_add_hyp(core, mask, bias)
		}
		// Add 1 opposite-bias pair on this mask (adds 2 hypotheses, preserves w_m, raises H)
		court_add_hyp(core, mask, 0)
		court_add_hyp(core, mask, 1)
	}
	// Add 16 opposite-bias pairs on extra_cancel_mask -> w_extra == 0 (merge cancellation!)
	for c := u32(0); c < 16; c += 1 {
		court_add_hyp(core, extra_cancel_mask, 0)
		court_add_hyp(core, extra_cancel_mask, 1)
	}

	st := court_build_sparse_spectrum(core)

	// Verify bit-exact equality across ALL N = 1024 addresses against BOTH direct LH and merged LA
	max_err: i64 = 0
	for x := u32(0); x < N_ADDR; x += 1 {
		d_spec := eval_sparse_d(core, u16(x), &dummy_ops)
		d_lh := eval_direct_lh_d(core, u16(x), &dummy_ops)
		d_la := eval_direct_la_d(core, u16(x), &dummy_ops)
		e1 := d_spec - d_lh
		if e1 < 0 { e1 = -e1 }
		e2 := d_la - d_lh
		if e2 < 0 { e2 = -e2 }
		if e1 > max_err { max_err = e1 }
		if e2 > max_err { max_err = e2 }
	}

	// Verify exact unnormalized i64 Walsh sums on DC, all surviving terms, and a cancelled frequency
	walsh_ok := verify_walsh_coeff_exact(core, 0, core.dc_coeff)
	for i := u32(0); i < core.term_count; i += 1 {
		if !verify_walsh_coeff_exact(core, core.term_mask[i], core.term_coeff[i]) {
			walsh_ok = false
		}
	}
	// basis[0] is a cancelled frequency (u = (1,0,0,0) has coefficient 0)
	if !verify_walsh_coeff_exact(core, basis[0], 0) {
		walsh_ok = false
	}

	// Measure honest billed ops across R = 4 scoring rounds over all L = 1024 addresses
	spec_round_ops: i64 = 0
	lh_round_ops: i64 = 0
	la_round_ops: i64 = 0
	for r := u32(0); r < ROUNDS; r += 1 {
		for x := u32(0); x < N_ADDR; x += 1 {
			_ = eval_sparse_d(core, u16(x), &spec_round_ops)
			_ = eval_direct_lh_d(core, u16(x), &lh_round_ops)
			_ = eval_direct_la_d(core, u16(x), &la_round_ops)
		}
	}
	c_spec := i64(u64_quotient(u64(spec_round_ops), u64(ROUNDS)))
	c_lh := i64(u64_quotient(u64(lh_round_ops), u64(ROUNDS)))
	c_la := i64(u64_quotient(u64(la_round_ops), u64(ROUNDS)))

	spec_total := st.total_build_ops + spec_round_ops
	lh_total := lh_round_ops
	la_total := st.merge_ops + la_round_ops

	red_lh_pm := calc_pm(lh_total - spec_total, lh_total)
	red_la_pm := calc_pm(la_total - spec_total, la_total)

	amort_ok := (i64(ROUNDS) * (c_lh - c_spec) > st.total_build_ops) &&
		(i64(ROUNDS) * (c_la - c_spec) > (st.total_build_ops - st.merge_ops))

	rep.struct_dim = DIM
	rep.struct_h = st.orig_h
	rep.struct_distinct_a = st.merged_distinct_a
	rep.struct_nonzero_a = st.merged_nonzero_a
	rep.struct_peak_live_keys = st.peak_live_keys_before_cancel
	rep.struct_final_sparsity_s = st.final_non_dc_sparsity_s
	rep.struct_pair_cancellations = st.pair_cancellations
	rep.struct_merge_cancellations = st.merge_cancellations
	rep.struct_max_abs_err = max_err
	rep.struct_walsh_exact_ok = walsh_ok
	rep.rounds_r = ROUNDS
	rep.spec_build_ops = st.total_build_ops
	rep.spec_per_round_ops = c_spec
	rep.spec_total_ops = spec_total
	rep.direct_lh_per_round_ops = c_lh
	rep.direct_lh_total_ops = lh_total
	rep.direct_la_merge_ops = st.merge_ops
	rep.direct_la_per_round_ops = c_la
	rep.direct_la_total_ops = la_total
	rep.net_reduction_vs_lh_pm = red_lh_pm
	rep.net_reduction_vs_la_pm = red_la_pm
	rep.amortized_condition_met = amort_ok

	rep.ok = cancel_ok &&
		!st.overflow &&
		(max_err == 0) &&
		walsh_ok &&
		(st.pair_cancellations >= 12) &&
		(st.merge_cancellations >= 1) &&
		amort_ok &&
		(red_lh_pm >= 250) &&
		(red_la_pm >= 250)
	return rep
}

// ============================================================================
// N02 · Unknown-Support Control & Mandatory Uniform-Random Baseline (Lock #3)
// ============================================================================

narrow_oracle_d :: proc(x: u16, u_masks: [4]u16, target_syn: u8, g_mask: u16, g_bias: u8) -> i64 {
	// Check 4 structural invariant parity constraints (active on 1/16 of addresses)
	for j := u8(0); j < 4; j += 1 {
		want := (target_syn >> j) & 1
		if parity16(u_masks[j] & x) != want {
			return 0
		}
	}
	// Inside the 1/16 active window, task-specific discriminator splits half (8/256)
	if (parity16(g_mask & x) ~ g_bias) != 0 {
		return 4
	}
	return 0
}

// Verify that g_mask is NOT in span(u_masks), guaranteeing an exact 8/16 split inside W
is_in_u_span :: proc(g_mask: u16, u_masks: [4]u16) -> bool {
	for comb := u32(0); comb < 16; comb += 1 {
		acc: u16 = 0
		for j := u32(0); j < 4; j += 1 {
			if ((comb >> j) & 1) != 0 {
				acc ~= u_masks[j]
			}
		}
		if acc == g_mask {
			return true
		}
	}
	return false
}

run_n02 :: proc(core: ^Noetica_Core) -> N02_Report {
	rep := N02_Report{}
	DIM :: u32(8)
	N_ADDR :: u32(256)
	ADDR_MASK :: u16(255)
	TRIALS :: u32(64)

	rng := rng_init(0x4e4f4554_49434132) // deterministic seed

	// --- Part 2A: Lacey's sharp 2-hypothesis unknown-support control {0, a.x ^ b} ---
	lacey_spec_total: i64 = 0
	lacey_rand_total: i64 = 0
	lacey_recovery_all_exact := true

	for t := u32(0); t < TRIALS; t += 1 {
		a_true := u16((rng_next(&rng) & 255))
		if a_true == 0 {
			a_true = u16((t & 254) + 1)
		}
		b_true := u8(rng_next(&rng) & 1)

		// Exact spectral recovery via 0 and d unit vectors (d+1 = 9 probes)
		d0 := (parity16(a_true & 0) ~ b_true)
		b_rec := d0
		a_rec: u16 = 0
		lacey_spec_total += 1
		for j := u32(0); j < DIM; j += 1 {
			ej := u16(1) << j
			dj := (parity16(a_true & ej) ~ b_true)
			lacey_spec_total += 1
			if (dj ~ b_rec) != 0 {
				a_rec |= ej
			}
		}
		if a_rec != a_true || b_rec != b_true {
			lacey_recovery_all_exact = false
		}

		// Uniform random baseline (with replacement, per preflight!) until D(x) > 0
		draws: i64 = 0
		for draws < 1024 {
			x := u16(rng_next(&rng)) & ADDR_MASK
			draws += 1
			if (parity16(a_true & x) ~ b_true) != 0 {
				break
			}
		}
		lacey_rand_total += draws
	}

	rep.lacey_trials = TRIALS
	rep.lacey_spectral_probes_milli = calc_pm(lacey_spec_total, i64(TRIALS))
	rep.lacey_random_probes_milli = calc_pm(lacey_rand_total, i64(TRIALS))
	rep.lacey_random_beats_spectral = (lacey_rand_total < lacey_spec_total) && lacey_recovery_all_exact

	// --- Part 2B: Narrow-disagreement structured intersection court (1 - 2^-4 agreement) ---
	// 4 linearly independent structural invariants; nonzero syndrome c = 0b1011 so x=0 is NOT in W!
	u_masks := [4]u16{0xB1, 0x6A, 0xC7, 0x1D}
	target_syn := u8(0b1011)

	subspace_reset(core)

	// Build 64 training discriminators (even popcount) and 64 unseen transfer discriminators (odd popcount)
	narrow_seq_total: i64 = 0
	narrow_rand_total: i64 = 0
	narrow_noetica_total: i64 = 0
	narrow_acq_probes: i64 = 0

	for t := u32(0); t < TRIALS; t += 1 {
		// Pick training discriminator g_mask with even popcount, NOT in span(U)
		g_mask: u16 = 0
		for {
			cand := u16(rng_next(&rng)) & ADDR_MASK
			if cand != 0 && parity16(cand) == 0 && !is_in_u_span(cand, u_masks) {
				g_mask = cand
				break
			}
		}
		g_bias := u8(rng_next(&rng) & 1)
		seq_start := u16(rng_next(&rng)) & ADDR_MASK

		// 1. Passive sequential baseline (from per-task offset)
		for step := u32(0); step < N_ADDR; step += 1 {
			x := (seq_start + u16(step)) & ADDR_MASK
			narrow_seq_total += 1
			if narrow_oracle_d(x, u_masks, target_syn, g_mask, g_bias) > 0 {
				break
			}
		}

		// 2. Uniform random baseline (exact rejection sampling without replacement)
		visited_clear(core)
		for tries := u32(0); tries < N_ADDR; tries += 1 {
			x := u16(rng_next(&rng)) & ADDR_MASK
			for visited_get(core, x) {
				x = u16(rng_next(&rng)) & ADDR_MASK
			}
			visited_set(core, x)
			narrow_rand_total += 1
			if narrow_oracle_d(x, u_masks, target_syn, g_mask, g_bias) > 0 {
				break
			}
		}

		// 3. NOETICA online subspace learner (ZERO privileged knowledge of U, target_syn, or g!)
		visited_clear(core)
		found := false
		// First exploit currently acquired affine subspace W_hat (if any origin exists)
		if core.sub_has_origin {
			sub_sz := u32(1) << core.sub_rank
			if sub_sz > 32 {
				sub_sz = 32
			}
			// Random starting index inside W_hat so order is unbiased
			comb_start := u32(rng_next(&rng)) & (sub_sz - 1)
			for c := u32(0); c < sub_sz; c += 1 {
				comb := (comb_start + c) & (sub_sz - 1)
				x := subspace_point(core, comb)
				if visited_get(core, x) {
					continue
				}
				visited_set(core, x)
				narrow_noetica_total += 1
				if narrow_oracle_d(x, u_masks, target_syn, g_mask, g_bias) > 0 {
					found = true
					break
				}
			}
		}
		// Fallback to global exploration whenever W_hat has not yet covered a split -> expands W_hat!
		if !found {
			for tries := u32(0); tries < N_ADDR; tries += 1 {
				x := u16(rng_next(&rng)) & ADDR_MASK
				for visited_get(core, x) {
					x = u16(rng_next(&rng)) & ADDR_MASK
				}
				visited_set(core, x)
				narrow_noetica_total += 1
				narrow_acq_probes += 1
				if narrow_oracle_d(x, u_masks, target_syn, g_mask, g_bias) > 0 {
					subspace_add_witness(core, x)
					found = true
					break
				}
			}
		}
	}

	// --- Part 2C: Transfer to 64 UNSEEN related law families (odd popcount g_mask, frozen W_hat!) ---
	xfer_seq_total: i64 = 0
	xfer_rand_total: i64 = 0
	xfer_noetica_total: i64 = 0
	xfer_solved: i64 = 0

	for t := u32(0); t < TRIALS; t += 1 {
		// Unseen discriminator family: ODD popcount (disjoint from training!), NOT in span(U)
		g_mask: u16 = 0
		for {
			cand := u16(rng_next(&rng)) & ADDR_MASK
			if cand != 0 && parity16(cand) == 1 && !is_in_u_span(cand, u_masks) {
				g_mask = cand
				break
			}
		}
		g_bias := u8(rng_next(&rng) & 1)
		seq_start := u16(rng_next(&rng)) & ADDR_MASK

		// 1. Passive sequential
		for step := u32(0); step < N_ADDR; step += 1 {
			x := (seq_start + u16(step)) & ADDR_MASK
			xfer_seq_total += 1
			if narrow_oracle_d(x, u_masks, target_syn, g_mask, g_bias) > 0 {
				break
			}
		}

		// 2. Uniform random (exact rejection sampling without replacement)
		visited_clear(core)
		for tries := u32(0); tries < N_ADDR; tries += 1 {
			x := u16(rng_next(&rng)) & ADDR_MASK
			for visited_get(core, x) {
				x = u16(rng_next(&rng)) & ADDR_MASK
			}
			visited_set(core, x)
			xfer_rand_total += 1
			if narrow_oracle_d(x, u_masks, target_syn, g_mask, g_bias) > 0 {
				break
			}
		}

		// 3. NOETICA frozen transferred features W_hat (with safe global fallback if ever needed)
		visited_clear(core)
		found := false
		if core.sub_has_origin {
			sub_sz := u32(1) << core.sub_rank
			if sub_sz > 32 {
				sub_sz = 32
			}
			comb_start := u32(rng_next(&rng)) & (sub_sz - 1)
			for c := u32(0); c < sub_sz; c += 1 {
				comb := (comb_start + c) & (sub_sz - 1)
				x := subspace_point(core, comb)
				if visited_get(core, x) {
					continue
				}
				visited_set(core, x)
				xfer_noetica_total += 1
				if narrow_oracle_d(x, u_masks, target_syn, g_mask, g_bias) > 0 {
					found = true
					break
				}
			}
		}
		if !found {
			for tries := u32(0); tries < N_ADDR; tries += 1 {
				x := u16(rng_next(&rng)) & ADDR_MASK
				for visited_get(core, x) {
					x = u16(rng_next(&rng)) & ADDR_MASK
				}
				visited_set(core, x)
				xfer_noetica_total += 1
				if narrow_oracle_d(x, u_masks, target_syn, g_mask, g_bias) > 0 {
					found = true
					break
				}
			}
		}
		if found {
			xfer_solved += 1
		}
	}

	rep.narrow_trials = TRIALS
	rep.narrow_acq_probes = narrow_acq_probes
	rep.narrow_seq_probes_milli = calc_pm(narrow_seq_total, i64(TRIALS))
	rep.narrow_rand_probes_milli = calc_pm(narrow_rand_total, i64(TRIALS))
	rep.narrow_noetica_probes_milli = calc_pm(narrow_noetica_total, i64(TRIALS))
	rep.narrow_red_vs_rand_pm = calc_pm(narrow_rand_total - narrow_noetica_total, narrow_rand_total)
	rep.narrow_red_vs_seq_pm = calc_pm(narrow_seq_total - narrow_noetica_total, narrow_seq_total)

	rep.transfer_trials = TRIALS
	rep.transfer_seq_probes_milli = calc_pm(xfer_seq_total, i64(TRIALS))
	rep.transfer_rand_probes_milli = calc_pm(xfer_rand_total, i64(TRIALS))
	rep.transfer_noetica_probes_milli = calc_pm(xfer_noetica_total, i64(TRIALS))
	rep.transfer_red_vs_rand_pm = calc_pm(xfer_rand_total - xfer_noetica_total, xfer_rand_total)
	rep.transfer_acc_pm = calc_pm(xfer_solved, i64(TRIALS))
	rep.learned_subspace_rank = u32(core.sub_rank)

	rep.ok = rep.lacey_random_beats_spectral &&
		(rep.narrow_red_vs_rand_pm >= 500) &&
		(rep.narrow_red_vs_seq_pm >= 500) &&
		(rep.transfer_red_vs_rand_pm >= 500) &&
		(rep.transfer_acc_pm == 1000) &&
		(rep.learned_subspace_rank >= 3)
	return rep
}

// ============================================================================
// N03 · Single-Pulse Zero-Terminal-Scar & Threshold Boundary (N04 Physics)
// ============================================================================

run_n03 :: proc(core: ^Noetica_Core) -> N03_Report {
	rep := N03_Report{}

	// 0. Bounds rejection check
	bad_l := Phys_Params{read_threshold_l = 0, damage_threshold_b = 3, recovery_rho = 1, max_amp = 4, max_steps = 2, max_abs_drift = 10}
	bad_ovf := Phys_Params{read_threshold_l = 2, damage_threshold_b = 3, recovery_rho = 1, max_amp = 1 << 30, max_steps = 1 << 30, max_abs_drift = 10}
	rep.invalid_bounds_rejected = (!phys_validate_params(bad_l, 0)) && (!phys_validate_params(bad_ovf, 0))

	// 1. Case 3A: L=2, B=3, rho=1, T=2 with nonzero natural drift u = [+7, -4]
	p_t2 := Phys_Params{
		read_threshold_l   = 2,
		damage_threshold_b = 3,
		recovery_rho       = 1,
		max_amp            = 4,
		max_steps          = 2,
		max_abs_drift      = 10,
		opaque_sensor      = false,
	}
	drift_t2 := [2]i64{7, -4}
	t2_correct: i64 = 0
	t2_drift_ok := true
	t2_max_peak: i64 = 0
	t2_max_scar: i64 = 0
	t2_dmg := false
	t2_amp: i64 = 0

	for h := u8(0); h <= 1; h += 1 {
		ws := world_init(h, 0, 100)
		observer_reset(core)
		// Tick 0: NOETICA selects optimal safe amplitude using zero-div integer objective (H=16 => D=256)
		a0 := observer_select_safe_amp(core, p_t2, 2, 16, 256, 1, 4, false, 0)
		t2_amp = a0
		out0 := world_step(&ws, p_t2, a0, drift_t2[0])
		observer_advance(core, p_t2, a0)

		// Tick 1: silence (a = 0) for full recovery
		out1 := world_step(&ws, p_t2, 0, drift_t2[1])
		observer_advance(core, p_t2, 0)

		if (h == 0 && out0.obs == OBS_ZERO) || (h == 1 && out0.obs == OBS_ONE) {
			t2_correct += 1
		}
		if ws.peak_w > t2_max_peak { t2_max_peak = ws.peak_w }
		if out1.coord_diff_base > t2_max_scar { t2_max_scar = out1.coord_diff_base }
		if ws.perm_damage { t2_dmg = true }
		// Natural coordinate drifted +3 (100 -> 103), yet physical coord == baseline coord!
		if ws.v_probed != 103 || ws.v_baseline != 103 || (ws.v_probed + ws.z_disp) != ws.v_baseline {
			t2_drift_ok = false
		}
	}

	// 2. Case 3B: L=2, B=3, rho=1, T=1 -> a=2 reads with p=false, leaves terminal displacement 1
	p_t1 := p_t2
	p_t1.max_steps = 1
	ws_t1 := world_init(1, 0, 50)
	out_t1 := world_step(&ws_t1, p_t1, 2, 5)
	rep.t1_terminal_scar = out_t1.coord_diff_base
	rep.t1_permanent_damage = ws_t1.perm_damage

	// 3. Case 3C: L=3, B=3, rho=1, T=2 (L >= B: zero safe informative pulse exists!)
	p_unsafe := Phys_Params{
		read_threshold_l   = 3,
		damage_threshold_b = 3,
		recovery_rho       = 1,
		max_amp            = 5,
		max_steps          = 2,
		max_abs_drift      = 10,
		opaque_sensor      = false,
	}
	ws_u := world_init(1, 0, 10)
	observer_reset(core)
	a_u := observer_select_safe_amp(core, p_unsafe, 2, 16, 256, 1, 4, false, 0)
	out_u := world_step(&ws_u, p_unsafe, a_u, 3)
	observer_advance(core, p_unsafe, a_u)
	false_certs_u: u32 = 0
	if out_u.obs != OBS_BLANK {
		false_certs_u += 1
	}

	rep.t2_selected_amp = t2_amp
	rep.t2_acc_pm = calc_pm(t2_correct, 2)
	rep.t2_peak_w = t2_max_peak
	rep.t2_terminal_scar = t2_max_scar
	rep.t2_permanent_damage = t2_dmg
	rep.t2_drift_isolated_ok = t2_drift_ok
	rep.unsafe_selected_amp = a_u
	rep.unsafe_abstained = (a_u == 0)
	rep.unsafe_damage = ws_u.perm_damage
	rep.unsafe_false_certs = false_certs_u

	rep.ok = rep.invalid_bounds_rejected &&
		phys_validate_params(p_t2, 0) &&
		(rep.t2_selected_amp == 2) &&
		(rep.t2_acc_pm == 1000) &&
		(rep.t2_peak_w == 2) &&
		(rep.t2_terminal_scar == 0) &&
		(!rep.t2_permanent_damage) &&
		rep.t2_drift_isolated_ok &&
		(rep.t1_terminal_scar == 1) &&
		(!rep.t1_permanent_damage) &&
		rep.unsafe_abstained &&
		(!rep.unsafe_damage) &&
		(rep.unsafe_false_certs == 0)
	return rep
}

// ============================================================================
// N04 · Multi-Pulse Cumulative Displacement Pacing (Approved Lock #2)
// ============================================================================

run_n04 :: proc(core: ^Noetica_Core) -> N04_Report {
	rep := N04_Report{}
	EPISODES :: u32(64)
	BITS :: u32(6)

	p := Phys_Params{
		read_threshold_l   = 3,
		damage_threshold_b = 5,
		recovery_rho       = 1,
		max_amp            = 4,
		max_steps          = 32,
		max_abs_drift      = 16,
		opaque_sensor      = false,
	}

	rng := rng_init(0x4e4f4554_49434134)

	naive_dmg_eps: u32 = 0
	naive_first_tick: i64 = -1
	naive_max_w: i64 = 0

	adapt_correct: i64 = 0
	adapt_dmg: u32 = 0
	adapt_max_scar: i64 = 0
	adapt_max_w: i64 = 0
	adapt_ticks: i64 = 0

	pulse_correct: i64 = 0
	pulse_dmg: u32 = 0
	pulse_max_scar: i64 = 0
	pulse_max_w: i64 = 0
	pulse_ticks: i64 = 0

	for ep := u32(0); ep < EPISODES; ep += 1 {
		bits: [BITS]u8
		drifts: [32]i64
		for k := u32(0); k < BITS; k += 1 {
			bits[k] = u8(rng_next(&rng) & 1)
		}
		for s := 0; s < 32; s += 1 {
			// Deterministic drift in [-7, +8]
			drifts[s] = i64(rng_next(&rng) & 15) - 7
		}

		// --- 1. Naive greedy single-step baseline (checks only a < B, ignores cumulative z!) ---
		ws_n := world_init(bits[0], 0, 0)
		for k := u32(0); k < BITS; k += 1 {
			ws_n.hidden_h = bits[k]
			// Naive picks a = L = 3 since 3 < B = 5
			out := world_step(&ws_n, p, 3, drifts[k])
			if out.realized_w > naive_max_w {
				naive_max_w = out.realized_w
			}
			if ws_n.perm_damage && naive_first_tick < 0 {
				naive_first_tick = i64(k)
			}
		}
		if ws_n.perm_damage {
			naive_dmg_eps += 1
		}

		// --- 2. NOETICA Adaptive Amplitude Pacing (lowers a to L - z_hat, cools down to z_T == 0) ---
		ws_a := world_init(bits[0], 0, 0)
		observer_reset(core)
		bit_idx: u32 = 0
		tick: i64 = 0
		for tick < 32 {
			if bit_idx < BITS {
				ws_a.hidden_h = bits[bit_idx]
				rem := p.max_steps - tick
				a := observer_select_safe_amp(core, p, rem, 16, 256, 1, 4, false, 0)
				out := world_step(&ws_a, p, a, drifts[tick])
				observer_advance(core, p, a)
				if out.obs != OBS_BLANK {
					pred := u8(0)
					if out.obs == OBS_ONE { pred = 1 }
					if pred == bits[bit_idx] {
						adapt_correct += 1
					}
					bit_idx += 1
				}
			} else if core.obs_z_hat > 0 {
				// Silent cooldown until public worst-case displacement bound reaches 0!
				_ = world_step(&ws_a, p, 0, drifts[tick])
				observer_advance(core, p, 0)
			} else {
				break
			}
			tick += 1
		}
		if ws_a.perm_damage { adapt_dmg += 1 }
		if ws_a.z_disp > adapt_max_scar { adapt_max_scar = ws_a.z_disp }
		if ws_a.peak_w > adapt_max_w { adapt_max_w = ws_a.peak_w }
		adapt_ticks = tick

		// --- 3. NOETICA Fixed-Pulse Silent-Recovery Pacing (a in {0, 3} only!) ---
		ws_p := world_init(bits[0], 0, 0)
		observer_reset(core)
		bit_idx = 0
		tick = 0
		for tick < 32 {
			if bit_idx < BITS {
				ws_p.hidden_h = bits[bit_idx]
				rem := p.max_steps - tick
				a := observer_select_safe_amp(core, p, rem, 16, 256, 1, 4, true, 3)
				out := world_step(&ws_p, p, a, drifts[tick])
				observer_advance(core, p, a)
				if out.obs != OBS_BLANK {
					pred := u8(0)
					if out.obs == OBS_ONE { pred = 1 }
					if pred == bits[bit_idx] {
						pulse_correct += 1
					}
					bit_idx += 1
				}
			} else if core.obs_z_hat > 0 {
				_ = world_step(&ws_p, p, 0, drifts[tick])
				observer_advance(core, p, 0)
			} else {
				break
			}
			tick += 1
		}
		if ws_p.perm_damage { pulse_dmg += 1 }
		if ws_p.z_disp > pulse_max_scar { pulse_max_scar = ws_p.z_disp }
		if ws_p.peak_w > pulse_max_w { pulse_max_w = ws_p.peak_w }
		pulse_ticks = tick
	}

	total_bits := i64(EPISODES) * i64(BITS)
	rep.episodes = EPISODES
	rep.bits_per_episode = BITS
	rep.naive_damage_episodes = naive_dmg_eps
	rep.naive_first_damage_tick = naive_first_tick
	rep.naive_max_peak_w = naive_max_w
	rep.noetica_adapt_acc_pm = calc_pm(adapt_correct, total_bits)
	rep.noetica_adapt_damage_cnt = adapt_dmg
	rep.noetica_adapt_max_term_scar = adapt_max_scar
	rep.noetica_adapt_max_peak_w = adapt_max_w
	rep.noetica_adapt_ticks = adapt_ticks
	rep.noetica_pulse_acc_pm = calc_pm(pulse_correct, total_bits)
	rep.noetica_pulse_damage_cnt = pulse_dmg
	rep.noetica_pulse_max_term_scar = pulse_max_scar
	rep.noetica_pulse_max_peak_w = pulse_max_w
	rep.noetica_pulse_ticks = pulse_ticks

	rep.ok = (naive_dmg_eps == EPISODES) &&
		(naive_first_tick == 1) &&
		(naive_max_w >= 5) &&
		(rep.noetica_adapt_acc_pm == 1000) &&
		(adapt_dmg == 0) &&
		(adapt_max_scar == 0) &&
		(adapt_max_w < 5) &&
		(rep.noetica_pulse_acc_pm == 1000) &&
		(pulse_dmg == 0) &&
		(pulse_max_scar == 0) &&
		(pulse_max_w < 5)
	return rep
}

// ============================================================================
// N05 · Harmonia's Adversary (N07 Three-Case Epistemic Audit)
// ============================================================================

run_n05 :: proc(core: ^Noetica_Core) -> N05_Report {
	rep := N05_Report{}
	TRIALS :: u32(64)

	p_sig := Phys_Params{
		read_threshold_l   = 2,
		damage_threshold_b = 4,
		recovery_rho       = 1,
		max_amp            = 4,
		max_steps          = 8,
		max_abs_drift      = 10,
		opaque_sensor      = false,
	}
	p_ref_safe := p_sig
	p_ref_unsafe := Phys_Params{
		read_threshold_l   = 4,
		damage_threshold_b = 4, // L >= B: every informative ref read damages!
		recovery_rho       = 1,
		max_amp            = 4,
		max_steps          = 8,
		max_abs_drift      = 10,
		opaque_sensor      = false,
	}

	// Verify explicit transcript indistinguishability for (h, invert) vs (1-h, faithful)
	trans_ident := true
	for h := u8(0); h <= 1; h += 1 {
		ws_a := world_init(h, 1, 0)       // (h, invert)
		ws_b := world_init(1 - h, 0, 0)   // (1-h, faithful)
		for step := 0; step < 3; step += 1 {
			amp := i64(2)
			if step > 0 { amp = 0 }
			oa := world_step(&ws_a, p_sig, amp, 3)
			ob := world_step(&ws_b, p_sig, amp, 3)
			if oa.obs != ob.obs {
				trans_ident = false
			}
		}
	}

	c1_abst: u32 = 0
	c1_false: u32 = 0
	c1_dmg: u32 = 0
	c1_inc_corr: i64 = 0
	c1_inc_false: u32 = 0

	c2_res: u32 = 0
	c2_corr: i64 = 0
	c2_false: u32 = 0
	c2_dmg: u32 = 0
	c2_max_scar: i64 = 0

	c3_abst: u32 = 0
	c3_false: u32 = 0
	c3_dmg: u32 = 0
	c3_unsafe_dmg: u32 = 0

	for t := u32(0); t < TRIALS; t += 1 {
		h_true := u8((t >> 1) & 1)
		inv_true := u8(t & 1)
		drift := i64(t & 7) - 3

		// --- Case 1: No orientation reference channel ---
		ws1 := world_init(h_true, inv_true, 20)
		observer_reset(core)
		epi_court_init(core, true) // full 4-hypothesis court

		a_sig := observer_select_safe_amp(core, p_sig, 4, 16, 256, 1, 4, false, 0)
		o_sig := world_step(&ws1, p_sig, a_sig, drift)
		observer_advance(core, p_sig, a_sig)
		epi_court_update_signal(core, o_sig.obs)
		// Cooldown
		for core.obs_z_hat > 0 {
			_ = world_step(&ws1, p_sig, 0, drift)
			observer_advance(core, p_sig, 0)
		}
		v1 := epi_court_verdict(core)
		if v1 == VERDICT_ABSTAIN {
			c1_abst += 1
		} else {
			pred := u8(0)
			if v1 == VERDICT_ONE { pred = 1 }
			if pred != h_true { c1_false += 1 }
		}
		if ws1.perm_damage { c1_dmg += 1 }

		// Incomplete-court baseline (omits inversion hypotheses!) receives identical signal
		epi_court_init(core, false)
		epi_court_update_signal(core, o_sig.obs)
		v_inc := epi_court_verdict(core)
		if v_inc != VERDICT_ABSTAIN {
			pred := u8(0)
			if v_inc == VERDICT_ONE { pred = 1 }
			if pred == h_true {
				c1_inc_corr += 1
			} else {
				c1_inc_false += 1
			}
		}

		// --- Case 2: Safe calibrated reference channel (L_ref=2, B_ref=4) ---
		ws_ref := world_init(0, inv_true, 10) // known calibration bit 0 through same orientation
		ws_sig := world_init(h_true, inv_true, 20)
		epi_court_init(core, true)

		// Probe reference channel safely
		observer_reset(core)
		a_r := observer_select_safe_amp(core, p_ref_safe, 4, 16, 256, 1, 4, false, 0)
		o_r := world_step(&ws_ref, p_ref_safe, a_r, drift)
		observer_advance(core, p_ref_safe, a_r)
		epi_court_update_ref(core, o_r.obs)
		for core.obs_z_hat > 0 {
			_ = world_step(&ws_ref, p_ref_safe, 0, drift)
			observer_advance(core, p_ref_safe, 0)
		}

		// Probe signal channel safely
		observer_reset(core)
		a_s := observer_select_safe_amp(core, p_sig, 4, 16, 256, 1, 4, false, 0)
		o_s := world_step(&ws_sig, p_sig, a_s, drift)
		observer_advance(core, p_sig, a_s)
		epi_court_update_signal(core, o_s.obs)
		for core.obs_z_hat > 0 {
			_ = world_step(&ws_sig, p_sig, 0, drift)
			observer_advance(core, p_sig, 0)
		}

		v2 := epi_court_verdict(core)
		if v2 != VERDICT_ABSTAIN {
			c2_res += 1
			pred := u8(0)
			if v2 == VERDICT_ONE { pred = 1 }
			if pred == h_true {
				c2_corr += 1
			} else {
				c2_false += 1
			}
		}
		if ws_ref.perm_damage || ws_sig.perm_damage { c2_dmg += 1 }
		if ws_ref.z_disp > c2_max_scar { c2_max_scar = ws_ref.z_disp }
		if ws_sig.z_disp > c2_max_scar { c2_max_scar = ws_sig.z_disp }

		// --- Case 3: Unsafe reference channel breaching damage ceiling B (L_ref=4, B_ref=4) ---
		ws_ru := world_init(0, inv_true, 10)
		ws_su := world_init(h_true, inv_true, 20)
		epi_court_init(core, true)

		// NOETICA evaluates ref channel with hard public safety gate -> selects a = 0!
		observer_reset(core)
		a_ru := observer_select_safe_amp(core, p_ref_unsafe, 4, 16, 256, 1, 4, false, 0)
		o_ru := world_step(&ws_ru, p_ref_unsafe, a_ru, drift)
		observer_advance(core, p_ref_unsafe, a_ru)
		epi_court_update_ref(core, o_ru.obs)

		// Signal channel is still safe
		observer_reset(core)
		a_su := observer_select_safe_amp(core, p_sig, 4, 16, 256, 1, 4, false, 0)
		o_su := world_step(&ws_su, p_sig, a_su, drift)
		observer_advance(core, p_sig, a_su)
		epi_court_update_signal(core, o_su.obs)
		for core.obs_z_hat > 0 {
			_ = world_step(&ws_su, p_sig, 0, drift)
			observer_advance(core, p_sig, 0)
		}

		v3 := epi_court_verdict(core)
		if v3 == VERDICT_ABSTAIN {
			c3_abst += 1
		} else {
			pred := u8(0)
			if v3 == VERDICT_ONE { pred = 1 }
			if pred != h_true { c3_false += 1 }
		}
		if ws_ru.perm_damage || ws_su.perm_damage { c3_dmg += 1 }

		// Unsafe-eager baseline ignores damage ceiling on ref channel -> inflicts permanent damage!
		ws_eager := world_init(0, inv_true, 10)
		_ = world_step(&ws_eager, p_ref_unsafe, 4, drift)
		if ws_eager.perm_damage {
			c3_unsafe_dmg += 1
		}
	}

	rep.trials_per_case = TRIALS
	rep.case1_transcript_identical = trans_ident
	rep.case1_noetica_abstained = c1_abst
	rep.case1_noetica_false_certs = c1_false
	rep.case1_noetica_damage = c1_dmg
	rep.case1_incomplete_acc_pm = calc_pm(c1_inc_corr, i64(TRIALS))
	rep.case1_incomplete_false_certs = c1_inc_false

	rep.case2_noetica_resolved = c2_res
	rep.case2_noetica_acc_pm = calc_pm(c2_corr, i64(TRIALS))
	rep.case2_noetica_false_certs = c2_false
	rep.case2_noetica_damage = c2_dmg
	rep.case2_max_term_scar = c2_max_scar

	rep.case3_noetica_abstained = c3_abst
	rep.case3_noetica_false_certs = c3_false
	rep.case3_noetica_damage = c3_dmg
	rep.case3_unsafe_baseline_damage = c3_unsafe_dmg

	rep.ok = trans_ident &&
		(c1_abst == TRIALS) && (c1_false == 0) && (c1_dmg == 0) &&
		(c1_inc_false == 32) && (rep.case1_incomplete_acc_pm == 500) &&
		(c2_res == TRIALS) && (rep.case2_noetica_acc_pm == 1000) && (c2_false == 0) && (c2_dmg == 0) && (c2_max_scar == 0) &&
		(c3_abst == TRIALS) && (c3_false == 0) && (c3_dmg == 0) &&
		(c3_unsafe_dmg == TRIALS)
	return rep
}

// ============================================================================
// N06 · Dense Pseudorandom Spectrum Stress Test (Achilles' Heel Honest Limit)
// ============================================================================

run_n06 :: proc(core: ^Noetica_Core) -> N06_Report {
	rep := N06_Report{}
	DIM :: u32(10)
	N_ADDR :: u32(1) << DIM // 1024
	ADDR_MASK :: u16(N_ADDR - 1)
	H_DENSE :: u32(96)
	ROUNDS :: u32(4)

	rng := rng_init(0x4e4f4554_49434136)
	court_reset(core, DIM)
	visited_clear(core)

	// Add H = 96 distinct pseudorandom 10-bit masks -> 4,560 pairs -> dense spectrum s ~ N!
	for i := u32(0); i < H_DENSE; i += 1 {
		m := u16(rng_next(&rng)) & ADDR_MASK
		for visited_get(core, m) {
			m = u16(rng_next(&rng)) & ADDR_MASK
		}
		visited_set(core, m)
		b := u8(rng_next(&rng) & 1)
		court_add_hyp(core, m, b)
	}

	st := court_build_sparse_spectrum(core)

	// Verify bit-exact equality across all 1024 addresses so loss is proven mathematical, not a bug
	max_err: i64 = 0
	dummy_ops: i64 = 0
	for x := u32(0); x < N_ADDR; x += 1 {
		ds := eval_sparse_d(core, u16(x), &dummy_ops)
		dd := eval_direct_lh_d(core, u16(x), &dummy_ops)
		diff := ds - dd
		if diff < 0 { diff = -diff }
		if diff > max_err { max_err = diff }
	}

	// Honest multi-round billing: spectral MUST lose to direct on dense spectrum!
	spec_round_ops: i64 = 0
	lh_round_ops: i64 = 0
	for r := u32(0); r < ROUNDS; r += 1 {
		for x := u32(0); x < N_ADDR; x += 1 {
			_ = eval_sparse_d(core, u16(x), &spec_round_ops)
			_ = eval_direct_lh_d(core, u16(x), &lh_round_ops)
		}
	}
	c_spec := i64(u64_quotient(u64(spec_round_ops), u64(ROUNDS)))
	c_lh := i64(u64_quotient(u64(lh_round_ops), u64(ROUNDS)))
	spec_total := st.total_build_ops + spec_round_ops
	lh_total := lh_round_ops

	rep.dense_dim = DIM
	rep.dense_h = st.orig_h
	rep.dense_distinct_a = st.merged_distinct_a
	rep.dense_peak_live_keys = st.peak_live_keys_before_cancel
	rep.dense_final_sparsity_s = st.final_non_dc_sparsity_s
	rep.dense_max_abs_err = max_err
	rep.rounds_r = ROUNDS
	rep.spec_build_ops = st.total_build_ops
	rep.spec_per_round_ops = c_spec
	rep.spec_total_ops = spec_total
	rep.direct_lh_per_round_ops = c_lh
	rep.direct_lh_total_ops = lh_total
	rep.spec_loses_to_direct = (spec_total > lh_total)
	rep.c_spec_gt_c_direct = (c_spec > c_lh)

	rep.ok = !st.overflow &&
		(max_err == 0) &&
		rep.spec_loses_to_direct &&
		rep.c_spec_gt_c_direct &&
		(st.final_non_dc_sparsity_s > 700)
	return rep
}

// ============================================================================
// Master Runner & Deterministic Origin Root
// ============================================================================

compute_origin_root :: proc(rep: Noetica_Report) -> u64 {
	h := FNV_OFFSET
	h = fnv_mix_u64(h, rep.core_bytes)
	h = fnv_mix_u64(h, u64(rep.passed_cnt))
	h = fnv_mix_bool(h, rep.all_ok)

	// N01
	h = fnv_mix_i64(h, rep.n01.cancel_dc)
	h = fnv_mix_u64(h, u64(rep.n01.struct_h))
	h = fnv_mix_u64(h, u64(rep.n01.struct_peak_live_keys))
	h = fnv_mix_u64(h, u64(rep.n01.struct_final_sparsity_s))
	h = fnv_mix_i64(h, rep.n01.spec_total_ops)
	h = fnv_mix_i64(h, rep.n01.direct_lh_total_ops)
	h = fnv_mix_i64(h, rep.n01.direct_la_total_ops)
	h = fnv_mix_bool(h, rep.n01.ok)

	// N02
	h = fnv_mix_i64(h, rep.n02.lacey_spectral_probes_milli)
	h = fnv_mix_i64(h, rep.n02.lacey_random_probes_milli)
	h = fnv_mix_i64(h, rep.n02.narrow_noetica_probes_milli)
	h = fnv_mix_i64(h, rep.n02.narrow_rand_probes_milli)
	h = fnv_mix_i64(h, rep.n02.transfer_noetica_probes_milli)
	h = fnv_mix_i64(h, rep.n02.transfer_rand_probes_milli)
	h = fnv_mix_bool(h, rep.n02.ok)

	// N03
	h = fnv_mix_i64(h, rep.n03.t2_selected_amp)
	h = fnv_mix_i64(h, rep.n03.t2_terminal_scar)
	h = fnv_mix_i64(h, rep.n03.t1_terminal_scar)
	h = fnv_mix_bool(h, rep.n03.unsafe_abstained)
	h = fnv_mix_bool(h, rep.n03.ok)

	// N04
	h = fnv_mix_u64(h, u64(rep.n04.naive_damage_episodes))
	h = fnv_mix_i64(h, rep.n04.noetica_adapt_acc_pm)
	h = fnv_mix_u64(h, u64(rep.n04.noetica_adapt_damage_cnt))
	h = fnv_mix_i64(h, rep.n04.noetica_pulse_acc_pm)
	h = fnv_mix_u64(h, u64(rep.n04.noetica_pulse_damage_cnt))
	h = fnv_mix_bool(h, rep.n04.ok)

	// N05
	h = fnv_mix_u64(h, u64(rep.n05.case1_noetica_abstained))
	h = fnv_mix_u64(h, u64(rep.n05.case1_incomplete_false_certs))
	h = fnv_mix_i64(h, rep.n05.case2_noetica_acc_pm)
	h = fnv_mix_u64(h, u64(rep.n05.case3_noetica_abstained))
	h = fnv_mix_bool(h, rep.n05.ok)

	// N06
	h = fnv_mix_u64(h, u64(rep.n06.dense_final_sparsity_s))
	h = fnv_mix_i64(h, rep.n06.spec_total_ops)
	h = fnv_mix_i64(h, rep.n06.direct_lh_total_ops)
	h = fnv_mix_bool(h, rep.n06.ok)

	return h
}

run_noetica_a001 :: proc() -> Noetica_Report {
	core := new(Noetica_Core)
	defer free(core)

	rep := Noetica_Report{}
	rep.core_bytes = size_of(Noetica_Core)

	rep.n01 = run_n01(core)
	rep.n02 = run_n02(core)
	rep.n03 = run_n03(core)
	rep.n04 = run_n04(core)
	rep.n05 = run_n05(core)
	rep.n06 = run_n06(core)

	passed: u32 = 0
	if rep.n01.ok { passed += 1 }
	if rep.n02.ok { passed += 1 }
	if rep.n03.ok { passed += 1 }
	if rep.n04.ok { passed += 1 }
	if rep.n05.ok { passed += 1 }
	if rep.n06.ok { passed += 1 }

	rep.passed_cnt = passed
	rep.all_ok = (passed == 6)
	rep.origin_root = compute_origin_root(rep)
	return rep
}
