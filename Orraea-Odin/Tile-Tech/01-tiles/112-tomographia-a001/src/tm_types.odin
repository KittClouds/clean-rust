package tomographia_a001

// ============================================================================
// TOMOGRAPHIA-A001 · PHYSIS · MYCELIUM (The Slime Mold Observatory)
//   Standalone under Orraea-Odin/tomographia-a001/ (071-physis, physis-a002..a004 untouched).
//   Pure integer, zero floats, zero `do`, zero `/` or `%` inside src/*.odin.
//   CFL-safe 8x8 2D square gel: 4 * 112 / 512 = 0.875 <= 1 (exact monotone).
//   Separates L0 (existence), L1 (histogram), L2 (spatial), L3 (experience class)
//   and separates Silent Spectroscopy (aggregate M(n)) from Boundary-Only Tomography.
// ============================================================================

TM1_MAGIC   :: u32(0x544D_0001) // "TM" v1
TM_N        :: 8
TM_CELLS    :: 64
TM_SEAMS_1D :: 56  // 8 * 7 horizontal seams, 7 * 8 vertical seams -> 112 total seams
TM_MAX_EX   :: 108 // k_max(112) - k_min(4) = 108

Tm1_Receipt_64 :: struct #align(64) {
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
#assert(size_of(Tm1_Receipt_64) == 64 && align_of(Tm1_Receipt_64) == 64)

Adapt_Law :: enum u8 {
	PHYSIS_GRADIENT = 0, // Softens on |u_i - u_j| >= theta
	TERO_FLUX       = 1, // Softens on |Q_e| = (K_e * |u_i - u_j|) >> s_k >= theta_q
}

Gel_Params :: struct {
	k_min:      u32, // 4
	k_max:      u32, // 112
	s_k:        u32, // 9 -> 4 * 112 / 512 = 0.875 <= 1
	s_u:        u32, // 4
	s_relax:    u32, // 6
	theta:      u32, // gradient threshold (PHYSIS) or flux threshold (TERO)
	delta_open: u32,
	law:        Adapt_Law,
}

Grid_8 :: struct {
	u:  [TM_CELLS]u32,
	kh: [TM_CELLS]u32, // horiz seam (r,c)-(r,c+1) for c < 7
	kv: [TM_CELLS]u32, // vert  seam (r,c)-(r+1,c) for r < 7
}

// T0: Silent Spectroscopy result for one tissue
T0_Tissue_Result :: struct {
	name_id:      u32, // 0=COLD, 1=POINT, 2=STRIPE_H, 3=PLANE_H, 4=CROSSED_AB, 5=RANDOM
	l0_detected:  bool,
	l0_expected:  bool,
	m0_mass:      u32,
	hist_l1_err:  u32, // sum_n |h_rec(n) - h_true(n)| (MUST be 0!)
	nonzero_bins: u32,
	ops:          u32,
}

// T1: Indistinguishable Memory Pair (identical h(n) & M(n), distinct spatial layout!)
T1_Pair_Result :: struct {
	pair_id:          u32, // 0=TRANSPOSE, 1=SCRAMBLE, 2=SHIFTED
	hist_l1_diff:     u32, // MUST be 0
	m_curve_l1_diff:  u32, // MUST be 0 (aggregate spectroscopy 100% blind!)
	spatial_l1_diff:  u32, // MUST be > 0 (genuinely different spatial memories!)
	boundary_l1_diff: u32, // Boundary-only tomography separation (> 0 breaks nullspace!)
	ops:              u32,
}

// T2: Boundary Tomography (60 blind tissues = 6 classes x 10 seeds), Frozen vs Living probes
T2_Regime_Result :: struct {
	n_tissues:       u32,
	l0_correct:      u32, // experienced vs cold
	l2_orient_ok:    u32, // H vs V vs ISO from boundary probes only
	l2_quad_ok:      u32, // hottest quadrant match (non-cold tissues, /50)
	l3_class_ok:     u32, // 6-way experience class recovery (/60)
	mean_disturb_l1: u32, // mean ||K_post - K_pre||_1 induced by probing (0 for frozen, >0 for living!)
	max_disturb_l1:  u32,
	ops:             u32,
}

// T3: Acquired Observation (96 blind tissues, matched budget B=4 probes), Frozen vs Living
T3_Policy_Result :: struct {
	policy_id:       u32, // 0=FIXED, 1=RANDOM, 2=ADAPTIVE
	n_tissues:       u32, // 96
	orient_ok:       u32, // H vs V
	band_ok:         u32, // LOW (0..3) vs HIGH (4..7)
	joint_ok:        u32, // BOTH orient AND band exact!
	mean_disturb_l1: u32,
	ops:             u32,
}

// T4: Physarum Correspondence (Gradient-driven PHYSIS vs Flux-driven Tero-inspired)
T4_Law_Result :: struct {
	law:                Adapt_Law,
	g1_cold_reach:      u32, // 1D carving from cold k_min=4
	g1_warm_reach:      u32, // 1D carving from primed k_min=16 (tests Tero cold-start barrier!)
	g4_first_carve:     u32,
	g4_second_carve:    u32, // after wave_sum == 0
	g4b_sym_defects:    u32,
	g4b_stripe_dk:      i32, // does flux-driven Tero invert or preserve stripe anisotropy?
	g4b_plane_dk:       i32,
	g4b_plane_a_hor:    u32,
	g4b_plane_b_ver:    u32,
	coll_diag_cold:     u32,
	coll_diag_ab:       u32,
	coll_lturn_cold:    u32,
	coll_lturn_ab:      u32,
	coll_refract_l1:    u32,
	neg_clamps:         u32,
	ops:                u32,
}

Tm1_Full_Report :: struct {
	t0:           [6]T0_Tissue_Result,
	t1:           [3]T1_Pair_Result,
	t2_frozen:    T2_Regime_Result,
	t2_living:    T2_Regime_Result,
	t3_frozen:    [3]T3_Policy_Result,
	t3_living:    [3]T3_Policy_Result,
	t4_physis:    T4_Law_Result,
	t4_tero:      T4_Law_Result,
	neg_clamps:   u32,
	receipt:      Tm1_Receipt_64,
}
