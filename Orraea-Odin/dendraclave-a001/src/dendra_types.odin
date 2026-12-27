package dendraclave

// DENDRACLAVE-A001 · Core types and charged memory layout.
// 100% standalone native bare-metal integer Odin package.
// Zero floats, zero division, zero modulo, zero external imports.

MAX_DIM             :: 8
MAX_CHRONICLE       :: 512
MAX_GENS_PER_EPOCH  :: 8
MAX_EPOCHS          :: 8
MAX_BRANCHES        :: 64
MAX_CLASS_OBS       :: 64
AGL2_COUNT          :: 24
AGL2_PAIR_COUNT     :: 276
MAX_FIBER_OUT       :: 256
REFUTE_BUF_CAP      :: 8
DEFAULT_REFUTE_CERT :: 3

// Chronicle entry provenance flags
FLAG_OBSERVED       :: u8(1 << 0)
FLAG_QUARANTINED    :: u8(1 << 1)
FLAG_HAS_KERNEL_BIT :: u8(1 << 2)
FLAG_VERIFIED_HYP   :: u8(1 << 3)
FLAG_CHRONICLE_ONLY :: u8(1 << 4)

// Court verdicts (Approved Lock #1: stationary fail-closed)
VERDICT_UNDECIDED     :: u8(0)
VERDICT_IDENTIFIED    :: u8(1)
VERDICT_AMBIGUOUS     :: u8(2)
VERDICT_CONTRADICTION :: u8(3)

// Link group sentinel for unlinked events
LINK_NONE :: u8(255)

// Affine generator R(x) = M * x ^ b over GF(2)^d, with cached inverse when invertible.
// Exact size: 24 bytes.
Affine_Gen :: struct {
	rows:       [MAX_DIM]u8,
	inv_rows:   [MAX_DIM]u8,
	bias:       u8,
	inv_bias:   u8,
	dim:        u8,
	rank:       u8,
	valid:      u8,
	invertible: u8,
	gen_id:     u8,
	epoch_id:   u8,
}

// Single input-output observation pair with optional public linkage group.
Obs_Pair :: struct {
	x:          u8,
	y:          u8,
	link_group: u8,
	flags:      u8,
}

// Append-only Chronicle record storing immutable admitted transitions and provenance.
// Exact size: 16 bytes.
Chronicle_Entry :: struct {
	event_id:         u32,
	branch_id:        u16,
	epoch_id:         u8,
	gen_hint:         u8,
	x:                u8,
	y:                u8,
	kernel_bits:      u8,
	kernel_bit_count: u8,
	flags:            u8,
	link_group:       u8,
	reserved0:        u8,
	reserved1:        u8,
}

// Immutable archived or currently active causal epoch in Grammar memory.
Grammar_Epoch :: struct {
	gens:            [MAX_GENS_PER_EPOCH]Affine_Gen,
	checksum:        u32,
	created_event:   u32,
	resurrect_count: u32,
	gen_count:       u8,
	dim:             u8,
	sealed:          u8,
	epoch_id:        u8,
}

// Hypothetical or partially verified composite branch in Court memory.
// Strictly separate from immutable Chronicle entries.
Branch_Hypothesis :: struct {
	composed:       Affine_Gen,
	branch_id:      u16,
	verified_count: u16,
	epoch_id:       u8,
	seq_len:        u8,
	is_hypothesis:  u8,
	reserved:       u8,
	gen_seq:        [4]u8,
}

// Result of exact GF(2) left-kernel and extension counting analysis.
Extend_Analysis :: struct {
	dim:                u8,
	obs_count:          u8,
	aug_rank:           u8,
	diff_rank_x:        u8,
	diff_rank_y:        u8,
	affine_ok:          u8,
	ker_l_equal:        u8,
	invertible_ok:      u8,
	unique_recovered:   u8,
	unrestricted_exp:   u8,
	unrestricted_count: u64,
	invertible_count:   u64,
	recovered:          Affine_Gen,
}

// Result of exact predecessor fiber rewind (invertible or non-invertible).
Fiber_Result :: struct {
	elems:                      [MAX_FIBER_OUT]u8,
	count:                      u16,
	reachable:                  u8,
	unique_pred:                u8,
	restored_via_chronicle_bit: u8,
	restored_via_inverse:       u8,
	chronicle_bits_used:        u8,
	rank:                       u8,
	kernel_basis:               [MAX_DIM]u8,
	free_cols:                  [MAX_DIM]u8,
	free_count:                 u8,
	section_x0:                 u8,
}

// Court memory for small-world exhaustive family tracking and online refutation certification.
Court_State :: struct {
	all_agl2:           [AGL2_COUNT]Affine_Gen,
	surviving_pairs:    [AGL2_PAIR_COUNT][2]u8,
	surviving_count:    u16,
	agl2_ready:         u8,
	verdict:            u8,
	refute_buf:         [REFUTE_BUF_CAP]Obs_Pair,
	refute_count:       u8,
	refute_threshold:   u8,
	quarantined_noise:  u16,
	spurious_forks:     u16,
	silent_regimes:     u16,
	certified_forks:    u16,
	resurrections:      u16,
	reserved:           u16,
}

// Reusable scratch workspace for GF(2) elimination and left-kernel comparison.
// Charged directly inside Dendraclave_Core (zero hidden globals or heap buffers).
GF2_Scratch :: struct {
	basis_z:     [MAX_DIM + 1]u16,
	basis_y:     [MAX_DIM + 1]u8,
	basis_used:  [MAX_DIM + 1]u8,
	dx:          [MAX_CLASS_OBS]u8,
	dy:          [MAX_CLASS_OBS]u8,
	ker_x_basis: [MAX_CLASS_OBS]u64,
	ker_y_basis: [MAX_CLASS_OBS]u64,
	piv_x_mask:  [MAX_DIM]u64,
	piv_y_mask:  [MAX_DIM]u64,
	piv_x_val:   [MAX_DIM]u8,
	piv_y_val:   [MAX_DIM]u8,
	piv_x_used:  [MAX_DIM]u8,
	piv_y_used:  [MAX_DIM]u8,
}

// Master Organism 01 state: 100% of live memory charged inside <= 65,536 B.
Dendraclave_Core :: struct {
	chronicle:       [MAX_CHRONICLE]Chronicle_Entry,
	epochs:          [MAX_EPOCHS]Grammar_Epoch,
	branches:        [MAX_BRANCHES]Branch_Hypothesis,
	court:           Court_State,
	scratch:         GF2_Scratch,
	billed_ops:      u64,
	chronicle_count: u32,
	next_event_id:   u32,
	branch_count:    u16,
	epoch_count:     u8,
	active_epoch:    u8,
	dim:             u8,
	stationary_mode: u8,
	reserved0:       u8,
	reserved1:       u8,
}

#assert(size_of(Affine_Gen) == 24)
#assert(size_of(Chronicle_Entry) == 16)
#assert(size_of(Dendraclave_Core) <= 65536)

// Crucible report structures

D01_Report :: struct {
	ok:                       bool,
	d1_t0_unrestricted:       u64,
	d1_t0_invertible:         u64,
	d2_t1_unrestricted:       u64,
	d2_t1_invertible:         u64,
	d2_t1_enumerated:         u64,
	d2_t1_repeat_unchanged:   bool,
	d2_full_unrestricted:     u64,
	d2_full_invertible:       u64,
	d2_full_exact_recovered:  bool,
	d3_t2_unrestricted:       u64,
	d3_t2_invertible:         u64,
	d3_full_exact_recovered:  bool,
	d6_t4_unrestricted:       u64,
	d6_t4_invertible:         u64,
	d6_full_exact_recovered:  bool,
	trap_d2_rank_dx:          u8,
	trap_d2_rank_dy:          u8,
	trap_d2_ker_l_equal:      bool,
	trap_d2_rejected:         bool,
	trap_d3_rank_dx:          u8,
	trap_d3_rank_dy:          u8,
	trap_d3_rejected:         bool,
	trap_proj_affine_ok:      bool,
	trap_proj_inv_rejected:   bool,
}

D02_Report :: struct {
	ok:                          bool,
	agl2_total_maps:             u32,
	agl2_total_pairs:            u32,
	unlinked_families_surviving: u32,
	unlinked_forced_bit_mask:    u8,
	unlinked_false_singletons:   u32,
	linked_a_families_surviving: u32,
	linked_a_identified_true:    bool,
	linked_b_families_surviving: u32,
	linked_b_identified_true:    bool,
	deficient_families:          u32,
	deficient_false_singletons:  u32,
	full_frame_families:         u32,
	oracle_labelled_ops:         u64,
	unlabelled_discovery_ops:    u64,
	inconsistent_verdict:        u8,
	inconsistent_families:       u32,
	stationary_silent_regimes:   u32,
	stationary_epochs_count:     u32,
}

D03_Report :: struct {
	ok:                       bool,
	dim:                      u8,
	num_generators:           u8,
	unseen_branch_count:      u32,
	total_domain_states:      u32,
	unseen_preds_tested:      u32,
	unseen_preds_exact:       u32,
	dendra_train_obs:         u32,
	baseline_train_obs:       u32,
	dendra_acq_ops:           u64,
	dendra_compose_ops:       u64,
	dendra_total_ops:         u64,
	baseline_total_ops:       u64,
	ops_reduction_pm:         u64,
	ops_le_half:              bool,
	chronicle_events_train:   u32,
	chronicle_events_after_v: u32,
	hypotheses_separated:     bool,
	raw_dense_bytes:          u64,
	raw_pair_bytes:           u64,
	dendra_charged_bytes:     u64,
	compress_dense_x100:      u64,
	compress_pair_x100:       u64,
	compress_ge_4x:           bool,
}

D04_Report :: struct {
	ok:                           bool,
	rewind_steps_tested:          u32,
	rewind_steps_exact:           u32,
	composite_state_exact:        bool,
	composite_factor_ambiguous:   bool,
	proj2_fiber_size:             u32,
	proj2_expected_size:          u32,
	proj4_fiber_size:             u32,
	proj4_expected_size:          u32,
	fabricated_unique_preds:      u32,
	unreachable2_fiber_size:      u32,
	unreachable4_fiber_size:      u32,
	chron2_restored_exact:        bool,
	chron2_credited_chronicle:    bool,
	chron2_bits_used:             u8,
	chron4_restored_exact:        bool,
	chron4_credited_chronicle:    bool,
	chron4_bits_used:             u8,
	collision_state_fiber_size:   u32,
	collision_state_unique:       bool,
	collision_gen_matches:        u32,
	collision_event_unique:       bool,
	converse_state_fiber_size:    u32,
	converse_branch_resolves_all: bool,
	score_state_pm:               u32,
	score_gen_seq_pm:             u32,
	score_branch_prov_pm:         u32,
}

D05_Report :: struct {
	ok:                       bool,
	refute_cert_threshold:    u32,
	noise_ticks_injected:     u32,
	quarantined_noise:        u32,
	spurious_forks:           u32,
	certified_forks:          u32,
	total_epochs_created:     u32,
	epoch_a_learn_ops:        u64,
	epoch_b_learn_ops:        u64,
	resurrect_relearn_ops:    u64,
	resurrected_epoch_id:     u8,
	epoch_a_pre_exact:        u32,
	epoch_a_pre_total:        u32,
	epoch_b_exact:            u32,
	epoch_b_total:            u32,
	epoch_a_post_exact:       u32,
	epoch_a_post_total:       u32,
	epoch_a_archive_intact:   bool,
	chronicle_events_total:   u32,
}

D06_Report :: struct {
	ok:                        bool,
	dim:                       u8,
	domain_size:               u32,
	affine_certified:          bool,
	false_certifications:      u32,
	degraded_to_chronicle:     bool,
	chronicle_exact_recall:    u32,
	raw_dense_bytes:           u64,
	raw_pair_bytes:            u64,
	chronicle_charged_bytes:   u64,
	compress_dense_x100:       u64,
	compress_pair_x100:        u64,
	honest_incompressible_lt1: bool,
}

Full_Report :: struct {
	core_bytes:  u64,
	passed_cnt:  u32,
	all_ok:      bool,
	origin_root: u64,
	d01:         D01_Report,
	d02:         D02_Report,
	d03:         D03_Report,
	d04:         D04_Report,
	d05:         D05_Report,
	d06:         D06_Report,
}
