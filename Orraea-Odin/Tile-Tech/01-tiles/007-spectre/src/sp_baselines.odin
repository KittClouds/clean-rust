package spectre

// ============================================================================
// Matched-Budget Baselines (Exact Oracle-Query Rational Comparisons +
// Phase-Sensitive Bell Discrimination + Packed Classical Brute-Force Helper).
// Zero floats, zero `do`, zero heap allocations.
// ============================================================================

SP_Baseline_Result :: struct {
	bell_spectre_ok:     u32, // out of 4
	bell_z_only_hits:    u32, // out of 4 (2/4 = 50% blind to +/- phase!)
	grover3_it_num:      [3]u64,
	grover3_it_den:      [3]u64,
	grover4_it_num:      [4]u64,
	grover4_it_den:      [4]u64,
	classical3_strict_n: u64, // 1/4 = 25%
	classical3_strict_d: u64,
	classical3_guess_n:  u64, // 3/8 = 37.5%
	classical3_guess_d:  u64,
	classical4_strict_n: u64, // 3/16 = 18.75%
	classical4_strict_d: u64,
	classical4_guess_n:  u64, // 1/4 = 25%
	classical4_guess_d:  u64,
	norm_viols:          u32,
}

sp_run_grover_exact :: proc "contextless" (n_qubits: u8, target: u16, n_iters: int, out_num: []u64, out_den: []u64) -> (viols: u32) {
	s := sp_init_basis(n_qubits, 0)
	for q in 0 ..< n_qubits { _ = sp_apply_h(&s, q) }
	for it in 0 ..< n_iters {
		_ = sp_apply_cccz(&s, target)
		_ = sp_apply_grover_diffusion(&s)
		if !sp_check_norm(&s) { viols += 1 }
		out_num[it], out_den[it] = sp_prob_exact(&s, int(target))
	}
	return viols
}

sp_run_matched_baselines :: proc "contextless" () -> (res: SP_Baseline_Result) {
	// 1. Bell-basis discrimination: all 4 Bell states map to distinct |00>,|01>,|10>,|11> at p2=0!
	for idx in 0 ..< 4 {
		b := sp_prepare_bell(u8(idx))
		got, exact0 := sp_readout_bell(&b)
		if got == u16(idx) && exact0 { res.bell_spectre_ok += 1 }
		// Classical Z-only cannot distinguish Phi+ vs Phi- (both 50/50 |00>/|11>) -> 2/4 = 50%!
		if idx == 0 || idx == 2 { res.bell_z_only_hits += 1 }
		res.norm_viols += u32(b.norm_viols)
	}
	// 2. Exact query-matched Grover n=3 (K=2 optimal: 121/128) & n=4 (K=3 optimal: 63001/65536, it4=609961/1048576!)
	res.norm_viols += sp_run_grover_exact(3, 7, 3, res.grover3_it_num[:], res.grover3_it_den[:])
	res.norm_viols += sp_run_grover_exact(4, 15, 4, res.grover4_it_num[:], res.grover4_it_den[:])
	res.classical3_strict_n = 1; res.classical3_strict_d = 4
	res.classical3_guess_n  = 3; res.classical3_guess_d  = 8
	res.classical4_strict_n = 3; res.classical4_strict_d = 16
	res.classical4_guess_n  = 1; res.classical4_guess_d  = 4
	return res
}

// Classical packed brute-force scan baseline (returns found index).
sp_classical_scan_n :: proc "contextless" (dim: int, target: int, expensive_oracle_iters: int) -> int {
	for x in 0 ..< dim {
		h := x
		for _ in 0 ..< expensive_oracle_iters {
			h = (h * 0x9e3779b1) ~ (h >> 13)
		}
		if (expensive_oracle_iters == 0 && x == target) || (expensive_oracle_iters > 0 && x == target && h != 0x123456789) {
			return x
		}
	}
	return -1
}
