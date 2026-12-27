package noetica_a001

// NOETICA-A001 · Organism 02 of The Plastineer Pentad
// "The machine sees what it doesn't know without destroying what it knows"
// 100% standalone native bare-metal integer Odin implementation.
// Strict hygiene: ZERO floats, ZERO `do`, ZERO `/` or `%` in src/*.odin,
// ZERO external donor imports, 100% of live auxiliary storage charged inside Noetica_Core.

MAX_DIM       :: 12
MAX_ADDR      :: 1 << MAX_DIM // 4096
MAX_HYP       :: 1024
MERGE_CAP     :: 2048
MERGE_MASK    :: MERGE_CAP - 1
SPEC_CAP      :: 2048
SPEC_MASK     :: SPEC_CAP - 1
MAX_TERMS     :: 1024
MAX_WITNESSES :: 64
VISITED_BYTES :: MAX_ADDR >> 3 // 512 bytes = 4096 bits

OBS_BLANK :: u8(0)
OBS_ZERO  :: u8(1)
OBS_ONE   :: u8(2)

VERDICT_ABSTAIN :: u8(0)
VERDICT_ZERO    :: u8(1)
VERDICT_ONE     :: u8(2)

Build_Stats :: struct {
	orig_h:                      u32,
	merged_distinct_a:           u32,
	merged_nonzero_a:            u32,
	merge_cancellations:         u32,
	peak_live_keys_before_cancel: u32,
	final_non_dc_sparsity_s:     u32,
	pair_cancellations:          u32,
	merge_ops:                   i64,
	pair_ops:                    i64,
	compact_ops:                 i64,
	total_build_ops:             i64,
	overflow:                    bool,
}

Noetica_Core :: struct {
	dim:               u32,
	hyp_count:         u32,
	active_count:      u32,
	term_count:        u32,
	dc_coeff:          i64,

	// Hypothesis court: affine binary h_i(x) = parity(mask & x) ^ bias
	hyp_mask:          [MAX_HYP]u16,
	hyp_bias:          [MAX_HYP]u8,
	hyp_alive:         [MAX_HYP]u8,

	// Charged open-addressed mask merge table (signed weights w_m)
	merge_key:         [MERGE_CAP]u16,
	merge_weight:      [MERGE_CAP]i16,
	merge_used:        [MERGE_CAP]u8,
	merge_touched:     [MAX_HYP]u16,
	merge_touched_cnt: u32,

	// Compacted distinct nonzero merged masks
	active_mask:       [MAX_HYP]u16,
	active_weight:     [MAX_HYP]i16,

	// Charged open-addressed sparse spectral accumulator (wide i64 coeffs)
	spec_key:          [SPEC_CAP]u16,
	spec_coeff:        [SPEC_CAP]i64,
	spec_used:         [SPEC_CAP]u8,
	spec_touched:      [SPEC_CAP]u16,
	spec_touched_cnt:  u32,

	// Compacted final nonzero non-DC spectral terms
	term_mask:         [MAX_TERMS]u16,
	term_coeff:        [MAX_TERMS]i64,

	// Online GF(2) affine disagreement subspace learner (N02)
	sub_origin:        u16,
	sub_has_origin:    bool,
	sub_rank:          u8,
	sub_basis:         [MAX_DIM]u16,
	sub_pivot:         [MAX_DIM]u8,
	sub_witnesses:     [MAX_WITNESSES]u16,
	sub_witness_cnt:   u32,
	visited_bits:      [VISITED_BYTES]u8,

	// Public worst-case observer displacement & epistemic court state (N03-N05)
	obs_z_hat:         i64,
	obs_z_hat_lo:      i64,
	obs_step:          i64,
	epi_alive:         [4]u8,

	// Honest build and accounting ledger
	stats:             Build_Stats,
}

#assert(size_of(Noetica_Core) <= 65536)

// Deterministic splitmix64 PRNG (zero floats, zero div/mod)
Rng64 :: struct {
	state: u64,
}

rng_init :: proc(seed: u64) -> Rng64 {
	return Rng64{state = seed}
}

rng_next :: proc(r: ^Rng64) -> u64 {
	r.state += 0x9e3779b97f4a7c15
	z := r.state
	z = (z ~ (z >> 30)) * 0xbf58476d1ce4e5b9
	z = (z ~ (z >> 27)) * 0x94d049bb133111eb
	return z ~ (z >> 31)
}

// Parity of (a & x) as u8 in {0, 1} using pure bit-folding
parity16 :: proc(v: u16) -> u8 {
	x := v
	x ~= x >> 8
	x ~= x >> 4
	x ~= x >> 2
	x ~= x >> 1
	return u8(x & 1)
}

// Character chi_a(x) = (-1)^(parity(a & x)) in {-1, +1}
chi16 :: proc(mask: u16, x: u16) -> i64 {
	if parity16(mask & x) == 0 {
		return 1
	}
	return -1
}

// Multiplicative hash for 16-bit masks into power-of-two table
hash_mask16 :: proc(k: u16, table_mask: u32) -> u32 {
	h := u32(k) * 0x9e3779b1
	h ~= h >> 16
	return h & table_mask
}

// Exact shift-subtract integer quotient (for reporting permille/milli metrics ONLY;
// NEVER uses `/` or `%` operators; core decision kernels never call division at all).
u64_quotient :: proc(num: u64, den: u64) -> u64 {
	if den == 0 || num < den {
		return 0
	}
	q: u64 = 0
	rem: u64 = 0
	for bit := 63; bit >= 0; bit -= 1 {
		rem = (rem << 1) | ((num >> u64(bit)) & 1)
		if rem >= den {
			rem -= den
			q |= u64(1) << u64(bit)
		}
	}
	return q
}

// Compute permille floor(num * 1000 / den) using zero `/` operators
calc_pm :: proc(num: i64, den: i64) -> i64 {
	if num <= 0 || den <= 0 {
		return 0
	}
	return i64(u64_quotient(u64(num) * 1000, u64(den)))
}

// FNV-1a 64-bit hash helpers for deterministic origin_root
FNV_OFFSET :: u64(14695981039346656037)
FNV_PRIME  :: u64(1099511628211)

fnv_mix_u64 :: proc(h: u64, v: u64) -> u64 {
	x := h
	for i := 0; i < 8; i += 1 {
		b := (v >> u64(i * 8)) & 0xff
		x ~= b
		x *= FNV_PRIME
	}
	return x
}

fnv_mix_i64 :: proc(h: u64, v: i64) -> u64 {
	return fnv_mix_u64(h, transmute(u64)v)
}

fnv_mix_bool :: proc(h: u64, v: bool) -> u64 {
	if v {
		return fnv_mix_u64(h, 1)
	}
	return fnv_mix_u64(h, 0)
}

// Visited bitmap helpers (charged inside Noetica_Core.visited_bits)
visited_clear :: proc(core: ^Noetica_Core) {
	for i := 0; i < VISITED_BYTES; i += 1 {
		core.visited_bits[i] = 0
	}
}

visited_get :: proc(core: ^Noetica_Core, x: u16) -> bool {
	idx := u32(x) >> 3
	bit := u8(1) << (u8(x) & 7)
	return (core.visited_bits[idx] & bit) != 0
}

visited_set :: proc(core: ^Noetica_Core, x: u16) {
	idx := u32(x) >> 3
	bit := u8(1) << (u8(x) & 7)
	core.visited_bits[idx] |= bit
}

// Crucible report structs
N01_Report :: struct {
	cancel_h:                     u32,
	cancel_w0:                    i64,
	cancel_dc:                    i64,
	cancel_exact_ok:              bool,
	struct_dim:                   u32,
	struct_h:                     u32,
	struct_distinct_a:            u32,
	struct_nonzero_a:             u32,
	struct_peak_live_keys:        u32,
	struct_final_sparsity_s:      u32,
	struct_pair_cancellations:    u32,
	struct_merge_cancellations:   u32,
	struct_max_abs_err:           i64,
	struct_walsh_exact_ok:        bool,
	rounds_r:                     u32,
	spec_build_ops:               i64,
	spec_per_round_ops:           i64,
	spec_total_ops:               i64,
	direct_lh_per_round_ops:      i64,
	direct_lh_total_ops:          i64,
	direct_la_merge_ops:          i64,
	direct_la_per_round_ops:      i64,
	direct_la_total_ops:          i64,
	net_reduction_vs_lh_pm:       i64,
	net_reduction_vs_la_pm:       i64,
	amortized_condition_met:      bool,
	ok:                           bool,
}

N02_Report :: struct {
	lacey_trials:                 u32,
	lacey_spectral_probes_milli:  i64,
	lacey_random_probes_milli:    i64,
	lacey_random_beats_spectral:  bool,
	narrow_trials:                u32,
	narrow_acq_probes:            i64,
	narrow_seq_probes_milli:      i64,
	narrow_rand_probes_milli:     i64,
	narrow_noetica_probes_milli:  i64,
	narrow_red_vs_rand_pm:        i64,
	narrow_red_vs_seq_pm:         i64,
	transfer_trials:              u32,
	transfer_seq_probes_milli:    i64,
	transfer_rand_probes_milli:   i64,
	transfer_noetica_probes_milli: i64,
	transfer_red_vs_rand_pm:      i64,
	transfer_acc_pm:              i64,
	learned_subspace_rank:        u32,
	ok:                           bool,
}

N03_Report :: struct {
	t2_selected_amp:        i64,
	t2_acc_pm:              i64,
	t2_peak_w:              i64,
	t2_terminal_scar:       i64,
	t2_permanent_damage:    bool,
	t2_drift_isolated_ok:   bool,
	t1_terminal_scar:       i64,
	t1_permanent_damage:    bool,
	unsafe_selected_amp:    i64,
	unsafe_abstained:       bool,
	unsafe_damage:          bool,
	unsafe_false_certs:     u32,
	invalid_bounds_rejected: bool,
	ok:                     bool,
}

N04_Report :: struct {
	episodes:                   u32,
	bits_per_episode:           u32,
	naive_damage_episodes:      u32,
	naive_first_damage_tick:    i64,
	naive_max_peak_w:           i64,
	noetica_adapt_acc_pm:       i64,
	noetica_adapt_damage_cnt:   u32,
	noetica_adapt_max_term_scar: i64,
	noetica_adapt_max_peak_w:   i64,
	noetica_adapt_ticks:        i64,
	noetica_pulse_acc_pm:       i64,
	noetica_pulse_damage_cnt:   u32,
	noetica_pulse_max_term_scar: i64,
	noetica_pulse_max_peak_w:   i64,
	noetica_pulse_ticks:        i64,
	ok:                         bool,
}

N05_Report :: struct {
	trials_per_case:              u32,
	case1_transcript_identical:   bool,
	case1_noetica_abstained:      u32,
	case1_noetica_false_certs:    u32,
	case1_noetica_damage:         u32,
	case1_incomplete_acc_pm:      i64,
	case1_incomplete_false_certs: u32,
	case2_noetica_resolved:       u32,
	case2_noetica_acc_pm:         i64,
	case2_noetica_false_certs:    u32,
	case2_noetica_damage:         u32,
	case2_max_term_scar:          i64,
	case3_noetica_abstained:      u32,
	case3_noetica_false_certs:    u32,
	case3_noetica_damage:         u32,
	case3_unsafe_baseline_damage: u32,
	ok:                           bool,
}

N06_Report :: struct {
	dense_dim:                u32,
	dense_h:                  u32,
	dense_distinct_a:         u32,
	dense_peak_live_keys:     u32,
	dense_final_sparsity_s:   u32,
	dense_max_abs_err:        i64,
	rounds_r:                 u32,
	spec_build_ops:           i64,
	spec_per_round_ops:       i64,
	spec_total_ops:           i64,
	direct_lh_per_round_ops:  i64,
	direct_lh_total_ops:      i64,
	spec_loses_to_direct:     bool,
	c_spec_gt_c_direct:       bool,
	ok:                       bool,
}

Noetica_Report :: struct {
	core_bytes:  u64,
	passed_cnt:  u32,
	all_ok:      bool,
	origin_root: u64,
	n01:         N01_Report,
	n02:         N02_Report,
	n03:         N03_Report,
	n04:         N04_Report,
	n05:         N05_Report,
	n06:         N06_Report,
}
