package quantum_mind_ocellus

// ============================================================================
// Project Ocelli Dojutsu - Wave 2 Crown Jewel: quantum_mind_ocellus (a001)
// The Thinking Quantum Mind's Eye
// Zero-float exact F2 dual cores, 4-way contextuality triage, gauge-invariant
// Cech H^1 atlas, 64-qubit Weyl symplectic Pauli algebra, CBWA v2.5 +
// Mnemosyne a007 Cold-H ANAMNESIS, and 64 B ocellus_abi_v2 receipts.
// ============================================================================

MAX_QM_VARS     :: 64
MAX_QM_CONTEXTS :: 64
MAX_QM_CORES    :: 32
MAX_QM_CHARTS   :: 16

// Certified upper bound on ln(10_000) / 2 = 2 * ln(10) (alpha = 1e-4).
// Exact u64 IEEE-754 bit pattern verified at 80 dps in mpmath.
HALF_LN_1E4_HI :: f64(4.60517018598809180)
HALF_LN_1E4_BITS :: u64(0x40126bb1bbb55516)

// Pure-integer 64-qubit Weyl operator W(x, z, p) = i^p * X^x * Z^z.
// 24 bytes packed, zero floats, zero heap pointers.
Weyl_Pauli :: struct {
	x:     u64,
	z:     u64,
	phase: u8,
	_pad:  [7]u8,
}

#assert(size_of(Weyl_Pauli) == 24)
#assert(align_of(Weyl_Pauli) == 8)

Context_System_64 :: struct {
	n_vars:         u8,
	n_ctx:          u8,
	rows:           [MAX_QM_CONTEXTS]u64,
	rhs:            [MAX_QM_CONTEXTS]u8,
	sat_lo:         [MAX_QM_CONTEXTS]f64,
	sat_hi:         [MAX_QM_CONTEXTS]f64,
	shots:          [MAX_QM_CONTEXTS]u32,
	// Causal & history annotations for Blade 2 triage firewall
	causal_order_edge: bool,
	causal_drift:      f64,
	nd_max_drift:      f64,
	nd_tol:            f64,
	history_id:        [MAX_QM_CONTEXTS]u32,
	has_history_tags:  bool,
}

F2_Solve_Status :: enum u8 {
	SAT   = 0,
	UNSAT = 1,
}

F2_Solve_Result :: struct {
	status:      F2_Solve_Status,
	assignment:  u64,
	dual_mask:   u64,
	rank:        u8,
	core_size:   u8,
	irreducible: bool,
	valid_cert:  bool,
}

Dual_Core_Set :: struct {
	count: u8,
	masks: [MAX_QM_CORES]u64,
}

Triage_Verdict :: enum u8 {
	Classical_Consistent          = 0,
	Causal_Disturbance_Or_Drift   = 1,
	Observer_Disturbance_Signaling = 2,
	Hidden_History_Stratified     = 3,
	Noisy_Classical_Consistent    = 4,
	Impossible_Tapestry_Certified = 5,
	Refused_Lossy_Summary         = 6,
	Invalid_Input                 = 7,
}

Triage_Result :: struct {
	verdict:          Triage_Verdict,
	dual_mask:        u64,
	core_size:        u8,
	cf_dual_lo:       f64,
	hoeffding_eps_hi: f64,
	cf_emp_lo:        f64,
	cores_checked:    u8,
	lossy_summary:    bool,
	min_splits:       i32,
}

Ladder_Tier :: enum u8 {
	Tier0_Classical_SAT          = 0,
	Tier1_Quantum_Pauli_Lift     = 1,
	Tier2_Super_Quantum_No_Lift  = 2,
	Tier2_Unresolved_Lift        = 3,
}

Super_Quantum_Check :: struct {
	no_lift_proven: bool,
	witness_u:      u8,
	witness_v:      u8,
}

Pauli_Lift_Status :: enum u8 {
	Verified               = 0,
	Not_Hermitian          = 1,
	Non_Commuting_Context  = 2,
	Wrong_Context_Product  = 3,
	Invalid_Input          = 4,
}

Pauli_Lift_Check :: struct {
	ok:               bool,
	status:           Pauli_Lift_Status,
	bad_ctx:          u8,
	bad_var_a:        u8,
	bad_var_b:        u8,
	expected_phase:   u8,
	got_phase:        u8,
}

Atlas_Chart :: struct {
	eq_mask:   u64,
	var_mask:  u64,
	x0:        u64,
	ker_count: u8,
	ker_basis: [16]u64,
}

Cech_H1_Result :: struct {
	n_charts:          u8,
	charts:            [MAX_QM_CHARTS]Atlas_Chart,
	gluing_status:     F2_Solve_Status,
	dual_gluing_mask:  u64,
	total_gluing_eqs:  u16,
	total_ker_vars:    u16,
	valid:             bool,
}

Query_Scope_Verdict :: enum u8 {
	Local_Chart_Proven        = 0,
	Context_Dependent_Outcome = 1,
	Unresolved_No_Chart       = 2,
}

Anamnesis_Receipt :: struct {
	lossy_refused:              bool,
	marginal_collapsed_to_half: bool,
	envelope_handoff_ok:        bool,
	cold_h_opened:              bool,
	reopen_payload_bytes:       u64,
	chunks_total:               u32,
	chunks_read:                u32,
	chunks_skipped:             u32,
	episodes_reconstituted:     u32,
	episodes_verified_lifted:   u32,
	episodes_failed_lifted:     u32,
	proposer_accepted:          bool,
	radius_allowed_committed:   bool,
	radius_blocked_secret:      bool,
	radius_blocked_exceeded:    bool,
	zero_copy_cbwa_ok:          bool,
}
