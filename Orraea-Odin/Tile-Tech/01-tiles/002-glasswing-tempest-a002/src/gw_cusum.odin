package glasswing_tempest_a002

// Frontier 1: Frozen-Baseline Q8 Integer CUSUM + Rolling Mid-Ramp Settle-Gate
// Plus optional Two-Speed lane (fast abrupt + slow mild-ramp) and one-shot comparator.
// Zero floats, zero heap allocation, zero `do` statements. Tag: Tempest.

GW_Cusum_Mode :: enum u8 {
	Locked           = 0,
	Plastic_Settling = 1,
}

// Exact 16-byte pure-integer Q8 CUSUM gate.
GW_Cusum_Gate :: struct {
	mu_q8:     i32, // stationary error floor (Q8 bits/word)
	cusum:     i32, // accumulated drift statistic (Q8)
	slack_q8:  i32, // allowance k (default 512 = 2.0 bits/word)
	thresh_q8: i32, // alarm threshold h (default 6400 = 25.0 bits/word)
}
#assert(size_of(GW_Cusum_Gate) == 16)

gw_cusum_init :: proc "contextless" (g: ^GW_Cusum_Gate, slack_q8: i32 = 512, thresh_q8: i32 = 6400, init_mu_q8: i32 = 0) {
	g.mu_q8     = init_mu_q8
	g.cusum     = 0
	g.slack_q8  = slack_q8
	g.thresh_q8 = thresh_q8
}

// Returns true when drift alarm fires (resets cusum to 0 upon alarm).
// Frozen-baseline invariant: NEVER chase upward drift while cusum > 0.
gw_cusum_step :: proc "contextless" (g: ^GW_Cusum_Gate, word_bit_errors: int, warmup_ticks: int, tick_in_lock: int) -> bool {
	e_q8 := i32(word_bit_errors) << 8
	if tick_in_lock < warmup_ticks {
		g.mu_q8 += (e_q8 - g.mu_q8) >> 4
		if g.mu_q8 < 0 { g.mu_q8 = 0 }
		return false
	}
	diff := e_q8 - g.mu_q8 - g.slack_q8
	next := g.cusum + diff
	g.cusum = next if next > 0 else 0
	if g.cusum == 0 && e_q8 <= g.mu_q8 + g.slack_q8 {
		g.mu_q8 += (e_q8 - g.mu_q8) >> 6
		if g.mu_q8 < 0 { g.mu_q8 = 0 }
	}
	if g.cusum >= g.thresh_q8 {
		g.cusum = 0
		return true
	}
	return false
}

// Exact 32-byte Two-Speed Integer CUSUM:
//   fast lane: slack=1024 (4.0 bits/word), thresh=4096 (16.0 bits) -> <= 2-tick abrupt swaps
//   slow lane: slack=384  (1.5 bits/word), thresh=7168 (28.0 bits) -> mild 20% gradual ramps
GW_Two_Speed_Cusum :: struct {
	fast: GW_Cusum_Gate,
	slow: GW_Cusum_Gate,
}
#assert(size_of(GW_Two_Speed_Cusum) == 32)

gw_tsc_init :: proc "contextless" (t: ^GW_Two_Speed_Cusum, init_mu_q8: i32 = 0) {
	gw_cusum_init(&t.fast, 1024, 4096, init_mu_q8)
	gw_cusum_init(&t.slow, 384,  7168, init_mu_q8)
}

gw_tsc_set_mu :: proc "contextless" (t: ^GW_Two_Speed_Cusum, mu_q8: i32) {
	t.fast.mu_q8 = mu_q8
	t.fast.cusum = 0
	t.slow.mu_q8 = mu_q8
	t.slow.cusum = 0
}

gw_tsc_step :: proc "contextless" (t: ^GW_Two_Speed_Cusum, word_bit_errors: int, warmup_ticks: int, tick_in_lock: int) -> (alarm: bool, lane: u8) {
	af := gw_cusum_step(&t.fast, word_bit_errors, warmup_ticks, tick_in_lock)
	as := gw_cusum_step(&t.slow, word_bit_errors, warmup_ticks, tick_in_lock)
	if af {
		t.slow.cusum = 0
		return true, 1
	}
	if as {
		t.fast.cusum = 0
		return true, 2
	}
	return false, 0
}

// Compact Rolling Mid-Ramp Settle-Gate (keeps 64-tick sliding ring in 64 B!).
// Only seals and returns to .Locked when BOTH:
//   1. sum64 <= 64 (<= 1.0 bit/word average)
//   2. sum_second_32 <= sum_first_32 + 4 (non-increasing trend)
GW_Settle_Gate :: struct {
	win64:     [64]u8,
	wpos:      u8,
	wfill:     u8,
	sum64:     u16,
	ramp_age:  u16,
	mode:      GW_Cusum_Mode,
	last_lane: u8,
	flush_cnt: u16,
	pad_end:   u16,
}

gw_settle_reset :: proc "contextless" (s: ^GW_Settle_Gate) {
	s^ = {}
	s.mode = .Locked
}

gw_settle_enter :: proc "contextless" (s: ^GW_Settle_Gate, lane: u8) {
	s.win64 = {}
	s.wpos = 0
	s.wfill = 0
	s.sum64 = 0
	s.ramp_age = 0
	s.flush_cnt = 0
	s.mode = .Plastic_Settling
	s.last_lane = lane
}

// Feed one tick of observed word bit-errors while in .Plastic_Settling.
// Returns (should_flush_moments, should_relock, new_mu_q8).
gw_settle_observe :: proc "contextless" (
	s:            ^GW_Settle_Gate,
	bit_err:      int,
	min_settle:   int = 128,
	flush_period: int = 128,
	seal_sum64:   int = 64,
) -> (do_flush: bool, do_relock: bool, new_mu_q8: i32) {
	if s.mode != .Plastic_Settling {
		return false, false, 0
	}
	old := u16(s.win64[s.wpos])
	eb := u8(bit_err) if bit_err < 255 else 255
	s.win64[s.wpos] = eb
	s.wpos = (s.wpos + 1) & 63
	s.sum64 = s.sum64 + u16(eb) - old
	if s.wfill < 64 { s.wfill += 1 }
	if s.ramp_age < 65535 { s.ramp_age += 1 }

	if int(s.ramp_age) >= min_settle && s.wfill == 64 && int(s.sum64) <= seal_sum64 {
		// Split 64-tick window into first 32 and second 32 chronologically.
		first32 := 0
		second32 := 0
		for i in 0..<64 {
			idx := (int(s.wpos) + i) & 63
			if i < 32 { first32 += int(s.win64[idx]) }
			else { second32 += int(s.win64[idx]) }
		}
		if second32 <= first32 + 4 {
			new_mu_q8 = (i32(s.sum64) << 8) / 64
			s.mode = .Locked
			s.ramp_age = 0
			return false, true, new_mu_q8
		}
	}
	if flush_period > 0 && int(s.ramp_age) >= min_settle && (int(s.ramp_age) % flush_period) == 0 && int(s.sum64) > seal_sum64 {
		if s.flush_cnt < 65535 { s.flush_cnt += 1 }
		return true, false, 0
	}
	return false, false, 0
}
