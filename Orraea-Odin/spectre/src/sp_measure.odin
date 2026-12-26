package spectre

// ============================================================================
// Entangled Basis Readout (V_Bell^dag = H0 o CX01) & Deterministic Born Collapse
// Zero floats, zero `do`, zero RNG (uses Reality Sigma prime-stride phase cursor).
// ============================================================================

// Exact deterministic Born-rule Z-basis collapse using prime-stride phase cursor.
sp_collapse_z_deterministic :: proc "contextless" (s: ^Spectre_State_64) -> bool {
	dim := 1 << s.n_qubits
	total := u64(1) << u64(s.p2_norm)
	// Prime-stride deterministic threshold in [0, total) (zero RNG!).
	cursor := ((s.tick_t * 37 + u64(s.carry[0]) * 73 + u64(s.op_count) * 19 + 11) % 256)
	thresh := (cursor * total) / 256
	cum: u64 = 0
	picked := dim - 1
	for i in 0 ..< dim {
		a := i64(s.amp[i])
		cum += u64(a * a)
		if cum > thresh {
			picked = i
			break
		}
	}
	for i in 0 ..< dim { s.amp[i] = 0 }
	s.amp[picked] = 1
	s.p2_norm = 0
	s.last_meas = u16(picked)
	s.flags |= SP_SF_CLIFFORD_ONLY | SP_SF_NORM_OK
	s.custody_digest = sp_state_digest(s)
	return sp_check_norm(s)
}

// Prepare one of the 4 canonical 2-qubit Bell states (|Phi+>, |Phi->, |Psi+>, |Psi->)
// starting strictly from |00> using exact {X, H, CX}.
//   idx=0: |Phi+> = (|00> + |11>) / sqrt(2)
//   idx=1: |Phi-> = (|00> - |11>) / sqrt(2)
//   idx=2: |Psi+> = (|01> + |10>) / sqrt(2)
//   idx=3: |Psi-> = (|01> - |10>) / sqrt(2)
sp_prepare_bell :: proc "contextless" (idx: u8) -> Spectre_State_64 {
	s := sp_init_basis(2, 0)
	if (idx & 2) != 0 { _ = sp_apply_x(&s, 1) } // flip q1 for Psi
	if (idx & 1) != 0 { _ = sp_apply_x(&s, 0) } // flip q0 so H0 gives |- > phase
	_ = sp_apply_h(&s, 0)
	_ = sp_apply_cx(&s, 0, 1)
	return s
}

// Bell-basis readout unitary V_Bell^dag = H0 o CX01 (apply CX01 first, then H0!).
// Maps all 4 Bell states to exact p2=0 computational basis states:
//   |Phi+> -> |00> (0), |Phi-> -> |01> (1), |Psi+> -> |10> (2), |Psi-> -> |11> (3).
sp_readout_bell :: proc "contextless" (s: ^Spectre_State_64) -> (basis_out: u16, exact_p2_zero: bool) {
	_ = sp_apply_cx(s, 0, 1)
	_ = sp_apply_h(s, 0)
	exact_p2_zero = (s.p2_norm == 0)
	dim := 1 << s.n_qubits
	for i in 0 ..< dim {
		if s.amp[i] != 0 {
			basis_out = u16(i)
			s.last_meas = basis_out
			break
		}
	}
	return basis_out, exact_p2_zero && sp_check_norm(s)
}

// Classical Z-only readout blindness check on Bell pair:
// |Phi+> and |Phi-> both give EXACTLY 50% |00> / 50% |11> in Z basis!
sp_z_probs_bell :: proc "contextless" (s: ^Spectre_State_64) -> [4]u64 {
	out: [4]u64
	for i in 0 ..< 4 {
		n, _ := sp_prob_exact(s, i)
		out[i] = n
	}
	return out
}
