package bionic_metasurface_ocellus

// ============================================================================
// Project Ocelli Dojutsu - Wave 2 Gold: bionic_metasurface_ocellus (a001)
// The Programmable Metasurface Eye
// Zero Jinai, zero thist-space, zero neural weights, zero embeddings.
// Zero `do` statements in package source (enforced by build.ps1).
// ============================================================================

MAX_BM_CHANNELS :: 64
MAX_BM_HYPS     :: 32
MAX_BM_ROWS     :: 16
MAX_BM_SEAM_B   :: 64
MAX_BM_XT_DIM   :: 16

// 2-plane bit-sliced ternary aperture row a in {-1, 0, +1}^N (N <= 64).
// Invariant: (pos_mask & neg_mask) == 0.
// Fog balance: popcnt(pos_mask) == popcnt(neg_mask) in 2 instructions.
// Halo check: ((pos_mask | neg_mask) & dead_halo) == 0 in 2 instructions.
Ternary_Row :: struct #align(16) {
	pos_mask: u64,
	neg_mask: u64,
}

#assert(size_of(Ternary_Row) == 16)
#assert(align_of(Ternary_Row) == 16)

Compile_Status :: enum u8 {
	Compiled                        = 0,
	Aperture_Infeasible_Dead_Blindspot = 1,
	Capacity_Exceeded               = 2,
	Invalid_Input                   = 3,
}

Compiled_Aperture :: struct {
	status:      Compile_Status,
	n_channels:  u8,
	n_rows:      u8,
	fog_cancel:  bool,
	dead_raw:    u64,
	dead_halo:   u64,
	live_mask:   u64,
	rows:        [MAX_BM_ROWS]Ternary_Row,
	fail_pair_a: u8,
	fail_pair_b: u8,
	max_sep:     i64,
}

// Multi-operator fused linear integer row (e.g. LeGall 5/3 detail [-1, +2, -1],
// 2D discrete Laplacian [0,-1,0; -1,+4,-1; 0,-1,0], Haar contrast, edge dipole).
Fused_Spell_Row :: struct {
	n_channels: u8,
	weights:    [MAX_BM_CHANNELS]i64,
	weight_sum: i64,
	fog_safe:   bool,
}

Bareiss_Status :: enum u8 {
	Ok             = 0,
	Div_Error      = 1,
	Overflow_Error = 2,
	Invalid_Input  = 3,
}

Bareiss_Kernel :: struct {
	status:          Bareiss_Status,
	n_rows:          u8,
	n_cols:          u8,
	rank:            u8,
	nullity:         u8,
	d_final:         i128,
	max_pre_div_bits: u16,
	piv_cols:        [MAX_BM_ROWS]u8,
	free_cols:       [MAX_BM_CHANNELS]u8,
	m_rref:          [MAX_BM_ROWS][MAX_BM_CHANNELS]i128,
	u_rref:          [MAX_BM_ROWS][MAX_BM_ROWS]i128,
	ker_basis:       [MAX_BM_CHANNELS][MAX_BM_CHANNELS]i128,
	orig_a:          [MAX_BM_ROWS][MAX_BM_CHANNELS]i128,
}

Rowspace_Status :: enum u8 {
	Aperture_Exact_Witness    = 0,
	Aperture_Blind_Spot_Exposed = 1,
	Invalid_Query             = 2,
}

Rowspace_Result :: struct {
	status:         Rowspace_Status,
	d_final:        i128,
	weights_num:    [MAX_BM_ROWS]i128,
	mirage_delta:   [MAX_BM_CHANNELS]i128,
	mirage_dot_q:   i128,
	collapsed_mask: u64,
}

Shot_Mode :: enum u8 {
	Mode_Multiplex_S_Matrix       = 0,
	Mode_Sparse_Foveal_Pinhole    = 1,
	Mode_Tie_Conservative_Pinhole = 2,
	Mode_Invalid                  = 3,
}

Shot_Decision :: struct {
	mode:       Shot_Mode,
	var_pin_lo: f64,
	var_pin_hi: f64,
	var_s_lo:   f64,
	var_s_hi:   f64,
}

Rump_Status :: enum u8 {
	Certified               = 0,
	Crosstalk_Singular_Refused = 1,
	Invalid_Input           = 2,
}

Rump_Deconv_Result :: struct {
	status:  Rump_Status,
	eta_xt:  f64,
	rho_hi:  f64,
	x_tilde: [MAX_BM_XT_DIM]f64,
}

Baptism_State :: enum u8 {
	Unbaptized_Contingent = 0, // Auth_Contingent + Unoriented_Gauge
	Chirality_Locked      = 1, // Auth_Proven + Chirality_Locked
	Quarantined_Mirage    = 2, // Belnap .Contested
}

Seam02_Capsule :: struct #align(64) {
	w_stable:        [32]u8, // dead_raw, dead_halo, crosstalk params digest
	w_constructed:   [MAX_BM_ROWS]Ternary_Row,
	w_const_count:   u8,
	p_active:        [MAX_BM_ROWS]Ternary_Row,
	p_active_count:  u8,
	free_morph_slots: u8,
	d_seam:          [MAX_BM_SEAM_B]u8,
	d_seam_novel_cnt: u32,
	d_seam_strength: f64,
	baptism:         Baptism_State,
	outer_mac:       [32]u8,
}

Seam_Mac_Status :: enum u8 {
	Ok                 = 0,
	Capsule_Mac_Mismatch = 1,
}

Consolidation_Status :: enum u8 {
	Admitted_Seam_Preserved  = 0,
	Refused_Ossifies_Seam    = 1,
	Refused_Breaks_Current   = 2,
	Refused_FollowOn_Failed  = 3,
}

Spellbook_Receipt :: struct {
	reserve_cap_ok:           bool,
	direct_cost_d:            u32,
	reserve_cap_b:            u32,
	worst_case_cost:          u32,
	lossy_refused:            bool,
	envelope_handoff_ok:      bool,
	cold_h_opened:            bool,
	reopen_payload_bytes:     u64,
	chunks_total:             u32,
	chunks_read:              u32,
	chunks_skipped:           u32,
	spell_archived_mac_ok:    bool,
	spell_retrieved_mac_ok:   bool,
	regime_aba_exact_match:   bool,
	redundant_retired_ok:     bool,
	rank_before_retire:       u8,
	rank_after_retire:        u8,
	proposer_accepted:        bool,
	radius_allowed_committed: bool,
	radius_blocked_secret:    bool,
	radius_blocked_exceeded:  bool,
}
