package symbiogenesis

// ============================================================================
// SYMBIOGENESIS-a001 · Experimental Sweeps (A..E) with Paired Seeds
//   Sweep A: N in {4,8,16,32,64} x 6 geometries (graph invariants + H4/H5)
//   Sweep B: Full 9-arm control matrix (incl. labelled ORACLE_CEILING) x 7 habitats
//   Sweep C: Factorial axes (SHARED vs DIFF, STATIC vs ADAPTIVE G, SYNC vs ASYNC,
//            FIXED vs EARLY_STOP)
//   Sweep D: H6_CHANGING_RULE nonstationary retention / negative transfer
//   Sweep E: Long-horizon extrapolation & biased input distribution shift
// Zero floats, zero `do`, zero `/` or `%`.
// ============================================================================

sym_eval_len_for :: proc "contextless" (h: Sym_Habitat, n: int) -> (eval_len, shift_len: int) {
	switch h {
	case .H0_PARITY:         return 24, 64
	case .H1_DELAYED_PARITY: return 24, 48
	case .H2_BINARY_ADD:     return 12, 20
	case .H3_REVERSAL:       return n, n
	case .H4_BOUNDED_SORT:   return n, n
	case .H5_COMP_BOOLEAN:   return n, n
	case .H6_CHANGING_RULE:  return 24, 24
	}
	return n, n
}

sym_train_budget_for :: proc "contextless" (ctrl: Sym_Control, n: int) -> int {
	// Matched search budget per learner (slightly more headroom for larger DIFF law!).
	if ctrl == .ORACLE_CEILING { return 0 }
	if ctrl == .COMM_FIXED_SHARED || ctrl == .MONOLITHIC || ctrl == .INDEPENDENT { return 600 }
	if n <= 8  { return 800 }
	if n <= 16 { return 600 }
	return 400
}

sym_control_topo :: proc "contextless" (ctrl: Sym_Control, base: Sym_Topology) -> Sym_Topology {
	switch ctrl {
	case .MONOLITHIC:        return .INDEPENDENT
	case .INDEPENDENT:       return .INDEPENDENT
	case .MULTISTREAM_MIX:   return .ALL_TO_ALL
	case .MATCHED_RANDOM:    return .RANDOM
	case .COMM_FIXED_SHARED, .COMM_FIXED_DIFF, .SHUFFLED_COMM, .DELAYED_COMM, .ORACLE_CEILING:
		return base
	}
	return base
}

sym_run_config :: proc "contextless" (
	h: Sym_Habitat,
	ctrl: Sym_Control,
	base_topo: Sym_Topology,
	n_cells: int,
	shared_override: int,   // -1 = control default, 0 = diff, 1 = shared
	adaptive_g: bool,
	update_m: Sym_Update_Mode,
	stop_m: Sym_Stop_Mode,
	n_seeds: int,
	prev_root: u64,
) -> (met: Sym_Metrics, rec: Sym_Receipt_64) {
	is_oracle := ctrl == .ORACLE_CEILING
	eff_n := 1 if (ctrl == .MONOLITHIC) else n_cells
	eff_topo := sym_control_topo(ctrl, base_topo)
	eval_len, shift_len := sym_eval_len_for(h, n_cells)
	budget := sym_train_budget_for(ctrl, eff_n)
	n_train := 16
	n_eval := 32

	sb, sbytes := sym_state_bytes(eff_n)
	met.state_bits = sb
	met.state_bytes = sbytes

	for si in 0..<n_seeds {
		// Paired RNG seed identical across ALL controls for fair comparison!
		seed := u64(0x5B10_0000) + u64(h) * 0x10000 + u64(si) * 0x101 + 1
		g: Sym_Graph
		sym_build_graph(&g, eff_topo, eff_n, seed ~ 0x7777)

		t: Sym_Tissue
		sym_init_tissue(&t, &g, ctrl, seed)
		if shared_override == 0 { t.shared = false }
		else if shared_override == 1 { t.shared = true }
		t.adaptive_g = adaptive_g
		t.update_m = update_m
		t.stop_m = stop_m

		met.law_bytes = sym_law_bytes(&t)

		if !is_oracle {
			_, used := sym_train_tissue(&t, &g, h, false, seed, budget, n_train)
			met.cnt.search_evals += used
			met.cnt.obs_count += used * u64(n_train)
		}

		if h == .H6_CHANGING_RULE {
			// Evaluate Phase 1 (Rule A)
			for ei in 0..<n_eval {
				ok, tot, _ := sym_eval_episode(&t, &g, h, eval_len, false, false, is_oracle, seed + 0xA000 + u64(ei) * 31, &met.cnt)
				met.p1_bit_ok += ok; met.p1_bit_tot += tot
			}
			// Unannounced switch to Rule B (NO notification, NO reset!)
			if !is_oracle {
				_, rec_used := sym_train_tissue(&t, &g, h, true, seed ~ 0xB000, budget >> 1, n_train)
				met.recov_evals += rec_used
				met.cnt.search_evals += rec_used
				met.cnt.obs_count += rec_used * u64(n_train)
			}
			// Evaluate Phase 2 (Rule B) + Retention of Rule A (negative transfer check!)
			for ei in 0..<n_eval {
				ok2, tot2, s2 := sym_eval_episode(&t, &g, h, eval_len, false, true, is_oracle, seed + 0xB000 + u64(ei) * 31, &met.cnt)
				met.p2_bit_ok += ok2; met.p2_bit_tot += tot2
				met.bit_ok += ok2; met.bit_tot += tot2
				met.seq_ok += s2; met.seq_tot += 1

				oka, tota, _ := sym_eval_episode(&t, &g, h, eval_len, false, false, is_oracle, seed + 0xA000 + u64(ei) * 31, &met.cnt)
				met.ret_a_ok += oka; met.ret_a_tot += tota
			}
		} else {
			// Standard evaluation (longer unseen length / uniform)
			for ei in 0..<n_eval {
				ok, tot, sq := sym_eval_episode(&t, &g, h, eval_len, false, false, is_oracle, seed + 0xA000 + u64(ei) * 31, &met.cnt)
				met.bit_ok += ok; met.bit_tot += tot
				met.seq_ok += sq; met.seq_tot += 1
			}
			// Distribution-shift / longer-extrapolation evaluation (biased p=0.75 or longer!)
			for ei in 0..<n_eval {
				ok, tot, sq := sym_eval_episode(&t, &g, h, shift_len, true, false, is_oracle, seed + 0xD000 + u64(ei) * 37, &met.cnt)
				met.shift_bit_ok += ok; met.shift_bit_tot += tot
				met.shift_seq_ok += sq; met.shift_seq_tot += 1
			}
		}
	}

	flags := u64(0)
	if adaptive_g { flags |= 1 }
	if update_m == .ASYNC { flags |= 2 }
	if stop_m == .EARLY_STOP { flags |= 4 }
	if shared_override == 1 || (shared_override == -1 && ctrl == .COMM_FIXED_SHARED) { flags |= 8 }

	root := sym_chain_root(
		prev_root,
		(u64(h) << 24) | (u64(ctrl) << 16) | (u64(base_topo) << 8) | u64(eff_n),
		(met.bit_ok << 32) | met.seq_ok,
		met.cnt.msg_bits ~ (met.cnt.prim_ops << 12) ~ (flags << 56),
	)
	rec = Sym_Receipt_64{
		magic_ver   = SYM_MAGIC_VERSION,
		habitat_id  = u8(h),
		control_id  = u8(ctrl),
		topo_id     = u8(eff_topo),
		n_cells     = u8(eff_n),
		bit_ok      = u32(met.bit_ok),
		bit_tot     = u32(met.bit_tot),
		seq_ok      = u32(met.seq_ok),
		seq_tot     = u32(met.seq_tot),
		state_bytes = met.state_bytes,
		law_bytes   = met.law_bytes,
		msg_bits    = met.cnt.msg_bits,
		prim_ops    = met.cnt.prim_ops,
		flags       = flags,
		origin_root = root,
	}
	return
}
