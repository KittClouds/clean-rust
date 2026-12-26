package symbiogenesis_a002

// ============================================================================
// SYMBIOGENESIS-a002 · Targeted Sweeps Resolving P3, P8, P9 (ASYNC), P10 (ADD)
// Zero floats, zero `do`, zero `/` or `%`.
// ============================================================================

s2_eval_len_for :: proc "contextless" (h: S2_Habitat, n: int) -> (eval_len, shift_len: int) {
	switch h {
	case .H0_PARITY:         return 24, 64
	case .H1_DELAYED_PARITY: return 24, 48
	case .H2_BINARY_ADD:     return 12, 20
	case .H3_REVERSAL:       return n, n
	case .H4_BOUNDED_SORT:   return n, n
	case .H5_COMP_BOOLEAN:   return n, n
	case .H6_CHANGING_RULE:  return 24, 24
	case .H7_ROLE_PIPELINE:  return 24, 48
	}
	return n, n
}

s2_control_topo :: proc "contextless" (ctrl: S2_Control, base: S2_Topology) -> S2_Topology {
	switch ctrl {
	case .MONOLITHIC, .INDEPENDENT: return .INDEPENDENT
	case .MULTISTREAM_MIX:          return .ALL_TO_ALL
	case .MATCHED_RANDOM:           return .RANDOM
	case .COMM_FIXED_SHARED, .COMM_FIXED_DIFF, .SHUFFLED_COMM, .DELAYED_COMM, .ADAPTIVE_PRUNE_G, .ORACLE_CEILING:
		return base
	}
	return base
}

s2_run_config :: proc "contextless" (
	h: S2_Habitat,
	ctrl: S2_Control,
	base_topo: S2_Topology,
	n_cells: int,
	shared_override: int,
	update_m: S2_Update_Mode,
	stop_m: S2_Stop_Mode,
	n_seeds: int,
	prev_root: u64,
) -> (met: S2_Metrics, rec: S2_Receipt_64) {
	is_oracle := ctrl == .ORACLE_CEILING
	eff_n := 1 if (ctrl == .MONOLITHIC) else n_cells
	eff_topo := s2_control_topo(ctrl, base_topo)
	eval_len, shift_len := s2_eval_len_for(h, n_cells)
	budget := 0 if is_oracle else (600 if n_cells <= 16 else 250)
	n_train := 24
	n_eval := 32

	_, sbytes := s2_state_bytes(eff_n)
	met.state_bytes = sbytes

	for si in 0..<n_seeds {
		seed := u64(0x5B20_0000) + u64(h) * 0x10000 + u64(si) * 0x101 + 1
		g: S2_Graph
		s2_build_graph(&g, eff_topo, eff_n, seed ~ 0x7777)

		t: S2_Tissue
		s2_init_tissue(&t, &g, ctrl, seed)
		if shared_override == 0 { t.shared = false }
		else if shared_override == 1 { t.shared = true }
		t.update_m = update_m
		t.stop_m = stop_m

		met.law_bytes = s2_law_bytes(&t)
		met.edges_init = s2_count_edges(&t)

		if !is_oracle {
			_, used := s2_train_tissue(&t, &g, h, false, ctrl == .ADAPTIVE_PRUNE_G, seed, budget, n_train)
			met.cnt.search_evals += used
			met.cnt.obs_count += used * u64(n_train)
		}
		met.edges_final = s2_count_edges(&t)

		if h == .H6_CHANGING_RULE {
			for ei in 0..<n_eval {
				ok, tot, _ := s2_eval_episode(&t, &g, h, eval_len, 0, false, is_oracle, seed + 0xA000 + u64(ei) * 31, &met.cnt)
				met.p1_ok += ok; met.p1_tot += tot
			}
			if !is_oracle {
				_, rused := s2_train_tissue(&t, &g, h, true, false, seed ~ 0xB000, budget >> 1, n_train)
				met.cnt.search_evals += rused
				met.cnt.obs_count += rused * u64(n_train)
			}
			for ei in 0..<n_eval {
				ok2, tot2, sq2 := s2_eval_episode(&t, &g, h, eval_len, 0, true, is_oracle, seed + 0xB000 + u64(ei) * 31, &met.cnt)
				met.p2_ok += ok2; met.p2_tot += tot2
				met.bit_ok += ok2; met.bit_tot += tot2
				met.seq_ok += sq2; met.seq_tot += 1
				oka, tota, _ := s2_eval_episode(&t, &g, h, eval_len, 0, false, is_oracle, seed + 0xA000 + u64(ei) * 31, &met.cnt)
				met.ret_a_ok += oka; met.ret_a_tot += tota
			}
		} else {
			for ei in 0..<n_eval {
				ok, tot, sq := s2_eval_episode(&t, &g, h, eval_len, 0, false, is_oracle, seed + 0xA000 + u64(ei) * 31, &met.cnt)
				met.bit_ok += ok; met.bit_tot += tot
				met.seq_ok += sq; met.seq_tot += 1
			}
			for ei in 0..<n_eval {
				ok, tot, sq := s2_eval_episode(&t, &g, h, shift_len, 1, false, is_oracle, seed + 0xD000 + u64(ei) * 37, &met.cnt)
				met.shift_bit_ok += ok; met.shift_bit_tot += tot
				met.shift_seq_ok += sq; met.shift_seq_tot += 1
			}
			if h == .H4_BOUNDED_SORT {
				for ei in 0..<n_eval {
					ok, tot, sq := s2_eval_episode(&t, &g, h, shift_len, 2, false, is_oracle, seed + 0xE000 + u64(ei) * 41, &met.cnt)
					met.lo_bit_ok += ok; met.lo_bit_tot += tot
					met.lo_seq_ok += sq; met.lo_seq_tot += 1
				}
			}
		}
	}

	flags := u64(update_m) | (u64(stop_m) << 4) | (u64(1 if shared_override == 1 else 0) << 8)
	root := s2_chain_root(
		prev_root,
		(u64(h) << 24) | (u64(ctrl) << 16) | (u64(eff_topo) << 8) | u64(eff_n),
		(met.bit_ok << 32) | met.seq_ok,
		met.cnt.msg_bits ~ (met.cnt.prim_ops << 12) ~ (flags << 56),
	)
	rec = S2_Receipt_64{
		magic_ver   = S2_MAGIC,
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
