package copy_wheel_ocellus

// ============================================================================
// Project Ocelli Dojutsu - Wave 2 Silver (Fang Signature Eye):
// copy_wheel_ocellus (a001)
// Zero Jinai, zero thist-space, zero neural weights, zero embeddings.
// Zero `do` statements in package source (enforced by build.ps1).
// ============================================================================

MAX_CW_LEN     :: 64
MAX_CW_DEG     :: 12
MAX_MEALY_Q    :: 16
MAX_MEALY_IN   :: 4
MAX_MEALY_OUT  :: 4
MAX_GRIMOIRE   :: 16

PRIMES_CRT :: [4]u64{
	2_147_483_647, // 2^31 - 1
	2_147_483_629,
	2_147_483_587,
	2_147_483_579,
}

Copy_Wheel_Verdict :: enum u8 {
	Playbook_Acquiring          = 0,
	Playbook_Locked_Fp          = 1,
	Playbook_Locked_Rational    = 2,
	Playbook_Locked_Mealy       = 3,
	Playbook_Locked_Spectral    = 4,
	Playbook_Recalled_Grimoire  = 5,
	Playbook_Feint_Detected     = 6,
	Stochastic_Or_High_Rank     = 7,
	Unresolved_Suffix_Separated = 8,
}

// Exact 192 B (3 cache lines), #align(64), zero heap pointers.
Rational_Playbook_128 :: struct #align(64) {
	denom:      i128,      // 16 B: exact positive common denominator
	coeffs:     [8]i128,   // 128 B: exact numerator weights a_1..a_L
	degree:     u8,        // 0..8
	k_confirm:  u8,        // verified held-out confirmation ticks
	verdict:    Copy_Wheel_Verdict,
	_pad:       [5]u8,
	lock_tick:  u64,
	origin_tag: u64,
	_pad2:      [24]u8,
}

#assert(size_of(Rational_Playbook_128) == 192)
#assert(align_of(Rational_Playbook_128) == 64)

Fp_Playbook :: struct {
	prime:     u64,
	degree:    u8,
	k_confirm: u8,
	bit_budget: u8,
	verdict:   Copy_Wheel_Verdict,
	coeffs:    [MAX_CW_LEN + 1]u64, // C = [1, c_1, ..., c_L]
	profile:   [MAX_CW_LEN]u8,
	seq_len:   u8,
}

Crt_Rational_Result :: struct {
	verdict:             Copy_Wheel_Verdict,
	degree:              u8,
	denom:               i128,
	coeffs:              [MAX_CW_DEG]i128, // a_1..a_L (denom*seq[t] = sum a_k*seq[t-k])
	primes_used:         u8,
	bad_prime_triggered: bool,
	max_crt_bits:        u16,
	overflow_refused:    bool,
}

Mealy_Model :: struct {
	n_states:   u8,
	n_inputs:   u8,
	init_state: u8,
	trans:      [MAX_MEALY_Q][MAX_MEALY_IN]u8,
	out:        [MAX_MEALY_Q][MAX_MEALY_IN]u8,
}

DP_Policy :: struct {
	horizon:  u8,
	n_states: u8,
	opt_val:  i64,
	pi:       [32][MAX_MEALY_Q]u8, // pi[h_rem - 1][q]
	v:        [33][MAX_MEALY_Q]i64,
}

Passive_Merge_Status :: enum u8 {
	Guarded_Compatible    = 0,
	Insufficient_Overlap  = 1,
	Suffix_Conflict       = 2,
}

Spectral_Law :: struct {
	verdict:    Copy_Wheel_Verdict,
	a1:         f64,
	a2:         f64,
	r_est:      f64,
	omega_est:  f64,
	snr:        f64,
	rel_err:    f64,
}

Grimoire_Trace_Receipt :: struct {
	fresh_a_lock_tick:    i32,
	fresh_a_len:          u32,
	feint_1_tick:         i32,
	feint_1_expected:     i128,
	feint_1_observed:     i128,
	fresh_b_lock_tick:    i32,
	fresh_b_len:          u32,
	feint_2_tick:         i32,
	feint_2_expected:     i128,
	feint_2_observed:     i128,
	recall_a_tick:        i32,
	recall_a_len:         u32,
	cold_h_opened:        bool,
	reopen_payload_bytes: u64,
	chunks_total:         u32,
	chunks_read:          u32,
	chunks_skipped:       u32,
	lossy_refused:        bool,
	envelope_handoff_ok:  bool,
}
